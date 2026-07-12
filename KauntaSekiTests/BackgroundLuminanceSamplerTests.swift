//
//  BackgroundLuminanceSamplerTests.swift
//  KauntaSekiTests
//
//  平均亮度计算的测试（合成位图驱动，不依赖 ScreenCaptureKit）。
//

import CoreGraphics
import Testing
@testable import KauntaSeki

@MainActor
struct BackgroundLuminanceSamplerTests {

    private let sampler = BackgroundLuminanceSampler()

    @Test("纯白 → 亮度接近 1（应着深色）")
    func whiteIsBright() throws {
        let luma = try #require(sampler.averageLuminance(of: TestImages.solid(width: 8, height: 8, r: 255, g: 255, b: 255)))
        #expect(luma > 0.95)
    }

    @Test("纯黑 → 亮度接近 0（应着浅色）")
    func blackIsDark() throws {
        let luma = try #require(sampler.averageLuminance(of: TestImages.solid(width: 8, height: 8, r: 0, g: 0, b: 0)))
        #expect(luma < 0.05)
    }

    @Test("纯红 → 感知亮度约 0.299（Rec. 601 加权）")
    func redMatchesPerceptualWeight() throws {
        let luma = try #require(sampler.averageLuminance(of: TestImages.solid(width: 8, height: 8, r: 255, g: 0, b: 0)))
        #expect(abs(luma - 0.299) < 0.05)
    }

    @Test("黑白各半 → 平均亮度约 0.5")
    func halfAndHalfAveragesToMiddle() throws {
        let image = TestImages.make(width: 16, height: 8) { x, _ in
            x < 8 ? (0, 0, 0, 255) : (255, 255, 255, 255)
        }
        let luma = try #require(sampler.averageLuminance(of: image))
        #expect(abs(luma - 0.5) < 0.08)
    }
}
