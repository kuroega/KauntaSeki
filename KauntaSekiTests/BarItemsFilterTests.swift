//
//  BarItemsFilterTests.swift
//  KauntaSekiTests
//
//  「哪些项目进 Bar」判定的测试：单屏 / 多屏 / 排序 / 边界。
//

import CoreGraphics
import Testing
@testable import KauntaSeki

@MainActor
struct BarItemsFilterTests {

    /// 主屏 X 区间（模拟 1512pt 宽的 MacBook 屏幕）
    private let mainScreen: Range<CGFloat> = 0 ..< 1512

    private func makeItem(id: String, minX: CGFloat, width: CGFloat = 30) -> MenuBarItem {
        MenuBarItem(
            id: id,
            ownerPID: 1,
            indexInOwner: 0,
            ownerBundleID: "com.example.app",
            ownerAppName: "Example",
            title: id,
            screenFrame: CGRect(x: minX, y: 0, width: width, height: 24),
            displayImage: nil
        )
    }

    @Test("屏幕上的项目不进 Bar；被顶出屏幕的进 Bar")
    func hiddenVersusVisible() {
        let visible = makeItem(id: "visible", minX: 1000)
        let hidden = makeItem(id: "hidden", minX: -8500)
        let result = BarItemsFilter.hiddenItems(in: [visible, hidden], screenXIntervals: [mainScreen])
        #expect(result.map(\.id) == ["hidden"])
    }

    @Test("部分可见（跨左边缘）视为在屏幕上，不进 Bar")
    func partiallyVisibleStaysOut() {
        let straddling = makeItem(id: "straddle", minX: -10) // -10 ..< 20，右半在屏内
        let result = BarItemsFilter.hiddenItems(in: [straddling], screenXIntervals: [mainScreen])
        #expect(result.isEmpty)
    }

    @Test("恰好贴住屏幕左边缘之外（maxX == 0）视为已隐藏")
    func flushOffscreenCountsHidden() {
        let flush = makeItem(id: "flush", minX: -30) // -30 ..< 0，与 [0, 1512) 不相交
        let result = BarItemsFilter.hiddenItems(in: [flush], screenXIntervals: [mainScreen])
        #expect(result.map(\.id) == ["flush"])
    }

    @Test("回归：副屏摆在主屏左侧时，副屏上的项目不被误判为已隐藏")
    func leftPositionedSecondaryDisplay() {
        // 旧实现用 `minX < 0` 判断，这两个项目会同时被误塞进 Bar
        let onLeftScreen = makeItem(id: "on-left-screen", minX: -500)   // 在左侧副屏上，可见
        let pushedOut = makeItem(id: "pushed-out", minX: -8500)        // 被撑开器顶出
        let leftScreen: Range<CGFloat> = -1920 ..< 0
        let result = BarItemsFilter.hiddenItems(
            in: [onLeftScreen, pushedOut],
            screenXIntervals: [mainScreen, leftScreen]
        )
        #expect(result.map(\.id) == ["pushed-out"])
    }

    @Test("Bar 内顺序 = 原菜单栏从左到右（按 minX 排序）")
    func sortedByOriginalOrder() {
        // 故意打乱输入顺序（扫描按 App 枚举顺序返回，与屏幕位置无关）
        let items = [
            makeItem(id: "middle", minX: -8200),
            makeItem(id: "rightmost", minX: -8000),
            makeItem(id: "leftmost", minX: -8500),
        ]
        let result = BarItemsFilter.hiddenItems(in: items, screenXIntervals: [mainScreen])
        #expect(result.map(\.id) == ["leftmost", "middle", "rightmost"])
    }

    @Test("拿不到屏幕信息时退回旧判据（minX < 0），不把全部项目当已隐藏")
    func emptyScreensFallback() {
        let visible = makeItem(id: "visible", minX: 1000)
        let hidden = makeItem(id: "hidden", minX: -8500)
        let result = BarItemsFilter.hiddenItems(in: [visible, hidden], screenXIntervals: [])
        #expect(result.map(\.id) == ["hidden"])
    }

    @Test("空输入返回空")
    func emptyItems() {
        #expect(BarItemsFilter.hiddenItems(in: [], screenXIntervals: [mainScreen]).isEmpty)
    }
}
