//
//  MenuBarItemCapturerTests.swift
//  KauntaSekiTests
//
//  捕获器纯逻辑测试：透明边裁剪、模板 / 混色判定、深色变体生成、统一 K 估计。
//  全部用合成位图驱动，不依赖 ScreenCaptureKit 与屏幕录制权限。
//

import CoreGraphics
import Testing
@testable import KauntaSeki

@MainActor
struct MenuBarItemCapturerTests {

    private let capturer = MenuBarItemCapturer()

    /// 常用 AX 帧：宽 20pt（配合 40px 宽位图 → 候选比例 2.0）
    private let screenFrame = CGRect(x: 0, y: 0, width: 20, height: 10)

    // MARK: - 透明边裁剪

    @Test("全透明位图（如无媒体时的 Now Playing）返回 nil")
    func fullyTransparentReturnsNil() {
        let image = TestImages.make(width: 40, height: 20) { _, _ in (0, 0, 0, 0) }
        let glyph = capturer.trimTransparentBorder(cgImage: image, screenFrame: screenFrame)
        #expect(glyph == nil)
    }

    @Test("裁掉透明边框，四周各留 1px 反走样边距")
    func trimsTransparentBorder() throws {
        // 40×20 画布，中央 10×10（x∈[10,19]、y∈[5,14]）为不透明深色方块
        let image = TestImages.make(width: 40, height: 20) { x, y in
            (10...19).contains(x) && (5...14).contains(y) ? (20, 20, 20, 255) : (0, 0, 0, 0)
        }
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: image, screenFrame: screenFrame))
        // 10×10 内容 + 两侧各 1px 边距 = 12×12
        #expect(glyph.pixelSize == CGSize(width: 12, height: 12))
        #expect(glyph.cgImage.width == 12)
        #expect(glyph.cgImage.height == 12)
    }

    @Test("无透明边的位图裁剪后保持原尺寸")
    func noBorderKeepsFullSize() throws {
        let image = TestImages.solid(width: 24, height: 16, r: 20, g: 20, b: 20)
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: image, screenFrame: screenFrame))
        #expect(glyph.pixelSize == CGSize(width: 24, height: 16))
    }

    @Test("候选比例 = 整窗像素宽 / AX 点宽")
    func pxPerPointCandidate() throws {
        let image = TestImages.solid(width: 40, height: 20, r: 20, g: 20, b: 20)
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: image, screenFrame: screenFrame))
        #expect(glyph.pxPerPointCandidate == 2.0) // 40px / 20pt
    }

    @Test("AX 点宽为 0 时返回 nil（无法给出候选比例）")
    func zeroWidthScreenFrameReturnsNil() {
        let image = TestImages.solid(width: 40, height: 20, r: 20, g: 20, b: 20)
        let glyph = capturer.trimTransparentBorder(
            cgImage: image,
            screenFrame: CGRect(x: 0, y: 0, width: 0, height: 10)
        )
        #expect(glyph == nil)
    }

    // MARK: - 模板（深色单色剪影）判定

    @Test("深色单色剪影判定为模板（可按背景亮度重新着色）")
    func darkMonochromeIsTemplate() throws {
        let image = TestImages.solid(width: 24, height: 16, r: 20, g: 20, b: 20)
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: image, screenFrame: screenFrame))
        #expect(glyph.isTemplate)
        #expect(glyph.darkVariant == nil)
    }

    @Test("彩色图标不是模板（不能整体重新着色）")
    func coloredIconIsNotTemplate() throws {
        let image = TestImages.solid(width: 24, height: 16, r: 220, g: 30, b: 30)
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: image, screenFrame: screenFrame))
        #expect(!glyph.isTemplate)
        #expect(glyph.darkVariant == nil) // 纯彩色也不算「混色」
    }

    @Test("亮色徽章不是模板（深底亮字类，整体着色会糊掉）")
    func lightGlyphIsNotTemplate() throws {
        let image = TestImages.solid(width: 24, height: 16, r: 230, g: 230, b: 230)
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: image, screenFrame: screenFrame))
        #expect(!glyph.isTemplate)
    }

    // MARK: - 混色图标与深色背景变体

    /// 左半彩色（红）、右半深色灰字 —— 模拟 iStat Menus 这类「彩条 + 深字」图标
    private func makeMixedIcon() -> CGImage {
        TestImages.make(width: 20, height: 10) { x, _ in
            x < 10 ? (220, 30, 30, 255) : (30, 30, 30, 255)
        }
    }

    @Test("混色图标（彩色 + 深色灰字）生成深色背景变体")
    func mixedIconProducesDarkVariant() throws {
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: makeMixedIcon(), screenFrame: screenFrame))
        #expect(!glyph.isTemplate)
        #expect(glyph.darkVariant != nil)
    }

    @Test("深色变体：灰字反相提亮、彩色保留")
    func darkVariantInvertsGrayKeepsColor() throws {
        let glyph = try #require(capturer.trimTransparentBorder(cgImage: makeMixedIcon(), screenFrame: screenFrame))
        let variant = try #require(glyph.darkVariant)

        // 彩色（红）部分保持原色：R 显著高于 G/B
        let red = TestImages.pixel(in: variant, x: 2, y: 5)
        #expect(red.r > 150)
        #expect(red.g < 100)

        // 深灰（30）部分按亮度反相 → 225，容忍位图往返的微小偏差
        let gray = TestImages.pixel(in: variant, x: 15, y: 5)
        #expect((215...235).contains(Int(gray.r)))
        #expect(abs(Int(gray.r) - Int(gray.g)) <= 5) // 仍是灰度
        #expect(abs(Int(gray.r) - Int(gray.b)) <= 5)
    }

    // MARK: - 统一「像素/点」比例 K

    @Test("无有效候选时退回默认 2.0")
    func kFallsBackWithoutCandidates() {
        #expect(capturer.robustPixelsPerPoint([]) == 2.0)
        #expect(capturer.robustPixelsPerPoint([.nan, .infinity, -1, 0]) == 2.0)
    }

    @Test("单一候选直接采用")
    func kSingleCandidate() {
        #expect(capturer.robustPixelsPerPoint([2.0]) == 2.0)
    }

    @Test("候选很少时取最小值（贴合窗给出真实 K）")
    func kFewCandidatesTakesMin() {
        // 2 个候选：Int(2 × 0.15) = 0 → 取最小
        #expect(capturer.robustPixelsPerPoint([2.5, 2.0]) == 2.0)
    }

    @Test("候选足够多时跳过偏低离群点（约第 15 百分位）")
    func kSkipsLowOutlier() {
        // 1 个反常偏低候选 + 19 个真实 K：Int(20 × 0.15) = 3 → 落在真实簇内
        let candidates: [CGFloat] = [1.0] + Array(repeating: 2.0, count: 19)
        #expect(capturer.robustPixelsPerPoint(candidates) == 2.0)
    }

    @Test("带留白窗的偏大候选不影响下沿估计")
    func kIgnoresHighCandidates() {
        // 贴合窗簇 2.0 + 控制中心类偏大候选：应取下沿 2.0
        let candidates: [CGFloat] = [2.0, 2.0, 2.0, 4.8, 6.2, 9.5]
        #expect(capturer.robustPixelsPerPoint(candidates) == 2.0)
    }
}
