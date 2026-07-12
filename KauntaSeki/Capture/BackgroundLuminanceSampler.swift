//
//  BackgroundLuminanceSampler.swift
//  KauntaSeki
//
//  采样 KauntaSeki Bar 背后那块屏幕的平均亮度，用于决定图标/文字着深色还是浅色。
//

import AppKit
import CoreVideo
import ScreenCaptureKit

/// 背景亮度采样器
///
/// 为什么需要：我们隔离捕获到的菜单栏 glyph 恒是黑色模板。仅靠 `.primary`（随浅/深色**模式**）
/// 无法覆盖「浅色模式 + 深色墙纸」——背景黑、图标也黑就看不清。
/// 这里直接用 ScreenCaptureKit 截取 Bar **背后**那块区域（排除我们自己的面板窗口），
/// 算平均亮度，交给视图层据此选黑/白着色。
@MainActor
final class BackgroundLuminanceSampler {

    /// 采样 `barFrame` 背后屏幕的平均亮度，返回该背景是否「偏暗」。
    /// - Parameters:
    ///   - barFrame: Bar 面板的屏幕 frame（AppKit 全局坐标，左下原点）。
    ///   - excludeWindowNumber: 我们自己的面板窗口号，采样时排除，避免采到自家玻璃。
    /// - Returns: `true` 偏暗（应着浅色）/ `false` 偏亮（应着深色）/ `nil` 采样失败。
    func isBackgroundDark(barFrame: CGRect, excludeWindowNumber: Int) async -> Bool? {
        guard barFrame.width > 0, barFrame.height > 0 else { return nil }
        guard let screen = screenContaining(barFrame) else { return nil }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(
                false, // 保留桌面（墙纸）窗口，确保背后是墙纸时能采到
                onScreenWindowsOnly: true
            )
        } catch {
            return nil
        }

        // 该屏对应的 SCDisplay
        let displayID = screen.displayID
        guard let scDisplay = content.displays.first(where: { $0.displayID == displayID })
                ?? content.displays.first else {
            return nil
        }

        // 排除我们自己的 Bar 面板窗口（否则采到的是自家玻璃而非背后内容）
        let excluded = content.windows.filter { $0.windowID == CGWindowID(excludeWindowNumber) }
        let filter = SCContentFilter(display: scDisplay, excludingWindows: excluded)

        // ===== 坐标换算：AppKit 全局(左下原点) → SCK sourceRect(相对 display 左上, 点) =====
        let displayFrame = screen.frame
        let sourceRect = CGRect(
            x: barFrame.minX - displayFrame.minX,
            y: displayFrame.maxY - barFrame.maxY, // 翻转：到 display 顶边的距离
            width: barFrame.width,
            height: barFrame.height
        )

        let config = SCStreamConfiguration()
        config.sourceRect = sourceRect
        // 仅用于求平均，无需 retina 分辨率；按点尺寸即可
        config.width = max(1, Int(barFrame.width))
        config.height = max(1, Int(barFrame.height))
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.ignoreShadowsSingleWindow = true

        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            return nil
        }

        guard let luma = averageLuminance(of: cgImage) else { return nil }
        // 阈值取 0.5：玻璃会把背景向中间压，略偏向「判暗→着白」更稳妥
        return luma < 0.5
    }

    // MARK: - 私有

    /// 找到包含（或最接近）该 frame 的屏幕
    private func screenContaining(_ frame: CGRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
    }

    /// 把整块区域缩到 1×1 取平均色，再算感知亮度（0...1）
    ///
    /// 内存安全：与 `MenuBarItemCapturer` 同理，用显式 raw buffer 而非 `&array`，
    /// 避免 `CGContext.draw` 后读到悬空指针。
    /// （internal 供单元测试用合成位图验证亮度公式）
    func averageLuminance(of image: CGImage) -> Double? {
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 4, alignment: 4)
        defer { buffer.deallocate() }
        memset(buffer, 0, 4)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: buffer,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))

        let p = buffer.assumingMemoryBound(to: UInt8.self)
        let r = Double(p[0]), g = Double(p[1]), b = Double(p[2])
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
    }
}

private extension NSScreen {
    /// 该屏的 CGDirectDisplayID（用于匹配 SCDisplay）
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ?? CGMainDisplayID()
    }
}
