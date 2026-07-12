//
//  MenuBarItemCapturer.swift
//  KauntaSeki
//
//  用 ScreenCaptureKit 抓取每个菜单栏项目的真实像素，
//  替代 Stage 1 的「属主 App 图标」兜底，解决「控制中心多个模块图标重复」问题。
//

import AppKit
import CoreVideo
import ScreenCaptureKit

/// 菜单栏项目像素捕获器
///
/// 设计要点：
/// - **按窗口捕获**（`SCContentFilter(desktopIndependentWindow:)`），而不是按屏幕区域裁剪。
///   按窗口捕获的好处：图像自带 alpha，菜单栏背景被自动剔除，
///   落在 KauntaSeki Bar 的 Liquid Glass 上不会带菜单栏底色。
/// - **匹配策略**：用「属主 PID + 中心点距离」把 AX 项目对应到具体 SCWindow。
///   每个 `NSStatusItem` 都是独立 NSWindow（控制中心 5 个内置模块也各自独立窗口）。
/// - **串行抓取**：`SCShareableContent` / `SCWindow` 不是 `Sendable`，无法用 TaskGroup
///   在并行任务间传递。改为顺序 `await` —— 每次抓取中间会释放主线程，UI 不冻结；
///   总耗时 ≈ N × ~50ms，~20 个项目约 1 秒，可接受。
/// - **优雅降级**：单个项目抓取失败不影响其他项目；上层用属主 App 图标兜底。
@MainActor
final class MenuBarItemCapturer {

    /// 裁剪后的 glyph 中间结果。尺寸换算推迟到 `captureAll` 统一进行，
    /// 因为「像素 / 点」比例 K 需要跨所有项目自校准（见 `captureAll`）。
    /// （internal 而非 private：`trimTransparentBorder` 需要在单元测试中用合成位图验证）
    struct TrimmedGlyph {
        /// 裁掉透明边后的位图
        let cgImage: CGImage
        /// 裁剪后的像素尺寸（cropW × cropH）
        let pixelSize: CGSize
        /// 「像素 / 点」候选比例 = 整窗像素宽 / AX 点宽。
        /// 贴合窗（AX 宽 == 窗宽）给出真实 K；带横向留白的窗（控制中心等）此值偏大。
        let pxPerPointCandidate: CGFloat
        /// 是否为「深色单色剪影」glyph（电池 / Wi-Fi / 控制中心 / 搜索 等）。
        /// 这类 glyph 我们隔离捕获到的恒是黑色模板，需在视图层按外观重新着色（见 `KauntaSekiBarView`）。
        /// 彩色图标、带不透明底的徽章（如输入法方块）不在此列，保留原样。
        let isTemplate: Bool
        /// 「混色」图标（彩色 + 深色灰字/边框，如 iStat Menus）的**深色背景专用变体**：
        /// 深色灰度部分已反相提亮、彩色部分保留。深色背景下用它，浅色背景下用原图。
        /// 非混色图标为 nil。
        let darkVariant: CGImage?
    }

    /// `captureAll` 的结果：基础图 + 混色图标的深色背景变体（按 id 索引）
    struct CaptureResult {
        var base: [String: NSImage] = [:]
        /// 仅混色图标有值；深色背景下视图改用它
        var darkVariants: [String: NSImage] = [:]
    }

    /// 抓取所有项目的真实像素
    /// - Parameter items: 要抓取的项目快照
    /// - Returns: 成功抓取的项目映射；失败项不出现在结果中
    func captureAll(items: [MenuBarItem]) async -> CaptureResult {
        guard !items.isEmpty else { return CaptureResult() }

        // 一次性拿到所有可共享内容，N 次抓取共享同一份 content，避免重复昂贵的系统调用
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(
                true,
                onScreenWindowsOnly: true
            )
        } catch {
            // 通常是屏幕录制未授权；静默返回空，让 UI 层用 fallback 图标
            return CaptureResult()
        }

        // ===== Pass 1：抓取 + 裁剪，收集中间结果与「像素/点」候选比例 =====
        var glyphs: [(id: String, glyph: TrimmedGlyph)] = []
        for item in items {
            // 上层可能在等待期间触发新一轮 rescan，支持中途取消
            if Task.isCancelled { break }
            // 每次 await 都把主线程让回事件循环，确保 UI 响应不被串行抓取阻塞
            if let glyph = await capture(item: item, in: content) {
                glyphs.append((item.id, glyph))
            }
        }
        guard !glyphs.isEmpty else { return CaptureResult() }

        // ===== 统一「像素 / 点」比例 K（稳健化）=====
        //
        // K 对**同屏所有项目**是同一个常数（捕获分辨率一致）。
        // candidate = 整窗像素宽 / AX 点宽：
        // - 贴合窗（时钟、常规单图标 App，AX 宽 == 窗宽）→ candidate == 真实 K。
        // - 带横向透明留白的窗（控制中心 / Now Playing / iStat Menus / 电池 / Wi-Fi，
        //   AX 宽 < 窗宽）→ candidate > K。
        // 真实 K = 候选分布的**下沿**（最贴合者）。直接取严格 min 有风险：万一某项 AX 宽
        // 反常地**大于**窗宽，candidate 会低于真实 K，把整排图标放大。故做稳健化——
        // 取低分位数（约 15%）而非绝对最小：丢弃极少数偏低离群点，仍落在贴合簇内。
        let k = robustPixelsPerPoint(glyphs.map(\.glyph.pxPerPointCandidate))

        // ===== Pass 2：用统一 K 把每个 glyph 的像素尺寸换算回真实点尺寸 =====
        var result = CaptureResult()
        for (id, glyph) in glyphs {
            let size = NSSize(
                width: max(1, glyph.pixelSize.width / k),
                height: max(1, glyph.pixelSize.height / k)
            )
            let image = NSImage(cgImage: glyph.cgImage, size: size)
            // 深色单色剪影标记为模板，交给视图层按外观着色；其余保留原像素
            image.isTemplate = glyph.isTemplate
            result.base[id] = image
            // 混色图标的深色背景变体（与基础图同尺寸）
            if let dv = glyph.darkVariant {
                result.darkVariants[id] = NSImage(cgImage: dv, size: size)
            }
        }
        return result
    }

    /// 从候选「像素/点」比例中稳健估计统一 K。
    /// 取升序排列后约第 15 百分位的元素：既贴近分布下沿（真实 K），
    /// 又能跳过个别反常偏低的离群点（避免把整排放大）。
    /// （internal 供单元测试直接验证分位数逻辑）
    func robustPixelsPerPoint(_ candidates: [CGFloat]) -> CGFloat {
        let valid = candidates.filter { $0.isFinite && $0 > 0 }.sorted()
        guard let first = valid.first else { return 2.0 }
        // 元素很少时退化为最小值；足够多时跳过最低 ~15%
        let index = min(valid.count - 1, Int(Double(valid.count) * 0.15))
        let k = valid[index]
        return k.isFinite && k > 0 ? k : first
    }

    /// 抓取单个项目，返回裁剪后的中间结果（尺寸换算延后到 `captureAll`）
    private func capture(item: MenuBarItem, in content: SCShareableContent) async -> TrimmedGlyph? {
        let itemCenter = CGPoint(x: item.screenFrame.midX, y: item.screenFrame.midY)

        // ===== 双轮匹配 =====
        //
        // Pass 1（严格）：按属主 PID 找候选窗口；中心距离 < 30pt；高度 < 40pt。
        //   覆盖 99% 的常规 App 状态项目。
        //
        // Pass 2（宽松）：任何 PID 的窗口，只要位置中心距离 < 5pt 且尺寸像状态项目。
        //   覆盖 AX owner 与 SCK owner PID 不一致的特殊情况，例如：
        //   系统输入法的 AX 项目可能由 `TextInputMenuAgent` 归属，
        //   但实际窗口归属另一个系统进程；严格 PID 匹配会漏掉。
        let pidMatches = content.windows.filter { window in
            window.owningApplication?.processID == item.ownerPID
        }
        var scWindow = pidMatches.first { window in
            window.frame.height < 40 &&
                hypot(window.frame.midX - itemCenter.x,
                      window.frame.midY - itemCenter.y) < 30
        }
        if scWindow == nil {
            scWindow = content.windows.first { window in
                window.frame.height < 40 &&
                    window.frame.width < 200 && // 排除菜单栏背景之类的横长窗口
                    window.frame.minY < 50 &&
                    hypot(window.frame.midX - itemCenter.x,
                          window.frame.midY - itemCenter.y) < 5
            }
        }
        guard let scWindow else { return nil }

        let frame = scWindow.frame
        guard frame.width > 0, frame.height > 0 else { return nil }

        // 按 retina 倍率（默认 2x）抓取，保留高分辨率细节
        let scale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2.0

        // 单窗口过滤器：图像只包含该窗口本身的像素，背景透明
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)

        let config = SCStreamConfiguration()
        config.width = Int(frame.width * scale)
        config.height = Int(frame.height * scale)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true

        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            return nil
        }

        // ===== 透明边框裁剪 =====
        //
        // 必要性：控制中心系窗口（电池/Wi-Fi/通知中心/控制中心）的窗口宽度
        // 通常远大于可见图标本身，剩余区域全是 alpha=0 的 padding。
        // 不裁就会在 22pt 高度框内 `.scaledToFit()` 后图标被压成中间一小块。
        //
        // 传入 `item.screenFrame`（来自 Accessibility，恒为真实逻辑点）算「像素/点」候选比例，
        // 真正的尺寸换算延后到 `captureAll` 用跨项目统一的 K 进行。
        return trimTransparentBorder(cgImage: cgImage, screenFrame: item.screenFrame)
    }

    // MARK: - 透明边框裁剪

    /// 把 CGImage 的全透明边框裁掉，返回裁剪结果 + 「像素/点」候选比例。
    /// 完全没内容时返回 `nil`（典型场景：Now Playing 在无媒体播放时窗口全透明）。
    ///
    /// 候选比例语义：`pxPerPointCandidate = 整窗像素宽 / screenFrame.width(AX 真实点宽)`。
    /// 用**宽度**而非高度：状态项窗口水平方向与 AX 帧贴合，垂直方向常含 notch 留白不可靠。
    /// 用 AX `screenFrame`（恒为真实逻辑点）而非 `SCWindow.frame`（缩放分辨率下是物理像素）。
    /// 真正的统一换算见 `captureAll`。
    ///
    /// 内存安全要点：
    /// - 用 `UnsafeMutableRawPointer.allocate` 显式分配缓冲区，`defer deallocate` 严格管理生命周期。
    /// - 不能用 `var pixels = [UInt8](...); CGContext(data: &pixels, ...)`：
    ///   Swift Array 的 `&` inout 指针仅在那行表达式期间有保证，
    ///   `context.draw(...)` 后再读 `pixels[i]` 触发悬空指针 UB，会让 SwiftUI 的
    ///   后续渲染（特别是 Liquid Glass）在不相关的位置崩溃。
    /// （internal 供单元测试用合成位图验证裁剪 / 模板判定 / 混色变体）
    func trimTransparentBorder(
        cgImage: CGImage,
        screenFrame: CGRect
    ) -> TrimmedGlyph? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }
        guard screenFrame.width > 0 else { return nil }

        // 整窗像素宽 / AX 点宽：贴合窗给真实 K，含留白窗偏大（captureAll 取最小者）
        let pxPerPointCandidate = CGFloat(width) / screenFrame.width

        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        let totalBytes = bytesPerRow * height

        // 显式分配 raw buffer；指针在 defer dealloc 之前都保证有效
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: totalBytes, alignment: 8)
        defer { buffer.deallocate() }
        memset(buffer, 0, totalBytes)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue:
            CGImageAlphaInfo.premultipliedLast.rawValue
        )
        guard let context = CGContext(
            data: buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            // 无法建上下文做裁剪：退而用整窗位图，尺寸仍走统一 K
            return TrimmedGlyph(
                cgImage: cgImage,
                pixelSize: CGSize(width: width, height: height),
                pxPerPointCandidate: pxPerPointCandidate,
                isTemplate: false,
                darkVariant: nil
            )
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // 扫描像素：一边求非透明包围盒，一边累计颜色/亮度统计（用于判定深色单色剪影）。
        // premultipliedLast + DeviceRGB → 字节序为 R,G,B,A。
        let pixels = buffer.assumingMemoryBound(to: UInt8.self)
        let alphaThreshold: UInt8 = 8
        var minX = width, minY = height, maxX = -1, maxY = -1
        var cleanPixels = 0       // alpha>200 的干净采样（premult≈真实色）
        var coloredPixels = 0     // 干净采样中带明显色度者
        var darkPixels = 0        // 干净采样中偏暗者（luma < 110）
        var lightPixels = 0       // 干净采样中偏亮者（luma > 170）
        var darkGrayPixels = 0    // 干净采样中「偏暗且近灰度」者（深色字/边框，混色图标里需重上色的部分）
        for y in 0..<height {
            let rowStart = y * bytesPerRow
            for x in 0..<width {
                let i = rowStart + x * bytesPerPixel
                let alpha = pixels[i + 3]
                guard alpha > alphaThreshold else { continue }
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                if alpha > 200 {
                    cleanPixels += 1
                    let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
                    let hi = max(r, max(g, b)), lo = min(r, min(g, b))
                    let isColor = hi - lo > 40
                    if isColor { coloredPixels += 1 }   // 色度 → 彩色
                    // 亮度 0.299R+0.587G+0.114B（整数近似）
                    let luma = (299 * Int(r) + 587 * Int(g) + 114 * Int(b)) / 1000
                    if luma < 110 {
                        darkPixels += 1
                        if !isColor { darkGrayPixels += 1 }
                    } else if luma > 170 {
                        lightPixels += 1
                    }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }

        // 留 1px 反走样边距,避免锐利边缘被切掉
        let padX = 1
        let padY = 1
        let cropX = max(0, minX - padX)
        let cropY = max(0, minY - padY)
        let cropW = min(width - cropX, maxX - cropX + 1 + padX)
        let cropH = min(height - cropY, maxY - cropY + 1 + padY)
        guard cropW > 0, cropH > 0 else { return nil }

        // ===== 判定「深色单色剪影」=====
        // 仅当三者同时成立才视为可重新着色的模板：
        // 1) 近乎灰度（彩色像素占比 < 8%）—— 排除彩色图标（iStat 蓝条等）；
        // 2) 主体偏暗（暗像素占比 > 55%）—— 隔离捕获恒为黑、深色背景看不清的那类（含电池/控制中心这种较实心的形状）；
        // 3) 非双色徽章（亮像素占比 < 15%）—— 排除「深底 + 亮字」的输入法方块（整体着色会把字糊掉）；
        //    纯深色形状（电池/控制中心/时钟字）几乎没有亮像素，可安全重新着色。
        // 注意：不再用「实心度（占包围盒比例）」判据——它会误伤电池/控制中心这种较实心但纯深色的图标。
        let colorFrac = cleanPixels > 0 ? Double(coloredPixels) / Double(cleanPixels) : 0
        let darkFrac = cleanPixels > 0 ? Double(darkPixels) / Double(cleanPixels) : 0
        let lightFrac = cleanPixels > 0 ? Double(lightPixels) / Double(cleanPixels) : 0
        let darkGrayFrac = cleanPixels > 0 ? Double(darkGrayPixels) / Double(cleanPixels) : 0

        let isGrayscale = colorFrac < 0.08
        let isTemplate = isGrayscale && darkFrac > 0.55 && lightFrac < 0.15

        // 「混色」图标：彩色 + 可观的深色灰字/边框，且非双色徽章。
        // 例：iStat Menus（蓝条 + 深色 SSD 字与边框）。这类不能整体着色（会丢彩色），
        // 需逐像素只把「深色灰度」部分重上色，彩色保留。
        let isMixed = !isTemplate && colorFrac >= 0.08 && darkGrayFrac > 0.12 && lightFrac < 0.15

        let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        guard let cropped = cgImage.cropping(to: cropRect) else {
            return TrimmedGlyph(
                cgImage: cgImage,
                pixelSize: CGSize(width: width, height: height),
                pxPerPointCandidate: pxPerPointCandidate,
                isTemplate: isTemplate,
                darkVariant: nil
            )
        }

        // 混色图标：生成「深色背景专用变体」——把深色灰度像素反相提亮、彩色像素保留
        let darkVariant: CGImage? = isMixed
            ? makeDarkBackgroundVariant(
                buffer: buffer, width: width, height: height,
                bytesPerRow: bytesPerRow, bytesPerPixel: bytesPerPixel,
                cropRect: cropRect
            )
            : nil

        // 返回裁剪后的位图与像素尺寸；真实点尺寸换算在 captureAll 用统一 K 完成
        return TrimmedGlyph(
            cgImage: cropped,
            pixelSize: CGSize(width: cropW, height: cropH),
            pxPerPointCandidate: pxPerPointCandidate,
            isTemplate: isTemplate,
            darkVariant: darkVariant
        )
    }

    /// 为「混色」图标生成深色背景专用变体：
    /// 逐像素——近灰度像素按亮度**反相**（深→浅），彩色像素原样保留，alpha 保留。
    /// 这样 iStat 这类「深字 + 彩条」图标在深色背景下：字/边框变浅可见，彩条保持原色。
    ///
    /// 内存安全：与本类其它处一致，用显式 raw buffer；`ctx.makeImage()` 会复制位图，
    /// 因此返回的 CGImage 在 out 释放后仍有效。
    private func makeDarkBackgroundVariant(
        buffer: UnsafeMutableRawPointer,
        width: Int, height: Int,
        bytesPerRow: Int, bytesPerPixel: Int,
        cropRect: CGRect
    ) -> CGImage? {
        let total = bytesPerRow * height
        let out = UnsafeMutableRawPointer.allocate(byteCount: total, alignment: 8)
        defer { out.deallocate() }

        let src = buffer.assumingMemoryBound(to: UInt8.self)
        let dst = out.assumingMemoryBound(to: UInt8.self)

        for y in 0..<height {
            let row = y * bytesPerRow
            for x in 0..<width {
                let i = row + x * bytesPerPixel
                let a = Int(src[i + 3])
                if a == 0 {
                    dst[i] = 0; dst[i + 1] = 0; dst[i + 2] = 0; dst[i + 3] = 0
                    continue
                }
                // 去预乘还原真实色
                let r = min(255, Int(src[i]) * 255 / a)
                let g = min(255, Int(src[i + 1]) * 255 / a)
                let b = min(255, Int(src[i + 2]) * 255 / a)
                let hi = max(r, max(g, b)), lo = min(r, min(g, b))
                if hi - lo <= 40 {
                    // 近灰度 → 反相亮度后重新预乘
                    let luma = (299 * r + 587 * g + 114 * b) / 1000
                    let nv = 255 - luma
                    let pv = UInt8(nv * a / 255)
                    dst[i] = pv; dst[i + 1] = pv; dst[i + 2] = pv
                    dst[i + 3] = UInt8(a)
                } else {
                    // 彩色 → 原样保留（已是预乘值）
                    dst[i] = src[i]; dst[i + 1] = src[i + 1]; dst[i + 2] = src[i + 2]
                    dst[i + 3] = UInt8(a)
                }
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: out, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let full = ctx.makeImage() else {
            return nil
        }
        return full.cropping(to: cropRect)
    }
}
