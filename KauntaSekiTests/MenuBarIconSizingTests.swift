//
//  MenuBarIconSizingTests.swift
//  KauntaSekiTests
//
//  Bar 图标渲染尺寸计算的测试：钳制、取整、非法输入兜底。
//

import CoreGraphics
import Testing
@testable import KauntaSeki

@MainActor
struct MenuBarIconSizingTests {

    private let maxHeight: CGFloat = 18
    private let fallback: CGFloat = 17

    @Test("正常 glyph 保持真实尺寸，绝不放大")
    func keepsRealSizeWhenWithinLimit() {
        let size = MenuBarIconSizing.renderSize(
            imageSize: CGSize(width: 22, height: 16), maxHeight: maxHeight, fallback: fallback
        )
        #expect(size == CGSize(width: 22, height: 16))
    }

    @Test("超高 glyph 等比缩小到 maxHeight")
    func shrinksOversizedGlyph() {
        let size = MenuBarIconSizing.renderSize(
            imageSize: CGSize(width: 72, height: 36), maxHeight: maxHeight, fallback: fallback
        )
        // 36 → 18（缩小 2×），宽度同步 72 → 36
        #expect(size == CGSize(width: 36, height: 18))
    }

    @Test("渲染尺寸取整到整点（Liquid Glass 布局收敛的前提）")
    func roundsToWholePoints() {
        let size = MenuBarIconSizing.renderSize(
            imageSize: CGSize(width: 22.68, height: 15.12), maxHeight: maxHeight, fallback: fallback
        )
        #expect(size.width == size.width.rounded())
        #expect(size.height == size.height.rounded())
        #expect(size == CGSize(width: 23, height: 15))
    }

    @Test("非法尺寸（零 / NaN / 无穷）回退到方形兜底")
    func invalidSizesFallBack() {
        let expected = CGSize(width: fallback, height: fallback)
        #expect(MenuBarIconSizing.renderSize(imageSize: .zero, maxHeight: maxHeight, fallback: fallback) == expected)
        #expect(MenuBarIconSizing.renderSize(
            imageSize: CGSize(width: CGFloat.nan, height: 16), maxHeight: maxHeight, fallback: fallback
        ) == expected)
        #expect(MenuBarIconSizing.renderSize(
            imageSize: CGSize(width: 22, height: CGFloat.infinity), maxHeight: maxHeight, fallback: fallback
        ) == expected)
        #expect(MenuBarIconSizing.renderSize(
            imageSize: CGSize(width: -5, height: 16), maxHeight: maxHeight, fallback: fallback
        ) == expected)
    }

    @Test("极小 glyph 至少渲染 1pt，不出现 0 尺寸")
    func neverZeroSize() {
        let size = MenuBarIconSizing.renderSize(
            imageSize: CGSize(width: 0.3, height: 0.3), maxHeight: maxHeight, fallback: fallback
        )
        #expect(size.width >= 1)
        #expect(size.height >= 1)
    }
}
