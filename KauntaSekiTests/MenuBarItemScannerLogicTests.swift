//
//  MenuBarItemScannerLogicTests.swift
//  KauntaSekiTests
//
//  扫描器的纯逻辑测试：ID 策略、标题优先级、ID 去重。
//

import CoreGraphics
import Testing
@testable import KauntaSeki

@MainActor
struct MenuBarItemScannerLogicTests {

    // MARK: - ID 策略

    @Test("有 kAXIdentifier 且有 bundleID 时用 bundleID::identifier")
    func idPrefersAXIdentifier() {
        let id = MenuBarItemScanner.makeItemID(
            bundleID: "com.apple.controlcenter",
            axIdentifier: "com.apple.menuextra.battery",
            pid: 100,
            index: 3
        )
        #expect(id == "com.apple.controlcenter::com.apple.menuextra.battery")
    }

    @Test("kAXIdentifier 为空串时退回 bundleID + 索引")
    func idFallsBackToBundleIndex() {
        let id = MenuBarItemScanner.makeItemID(
            bundleID: "com.example.app", axIdentifier: "", pid: 100, index: 2
        )
        #expect(id == "com.example.app#2")
    }

    @Test("kAXIdentifier 为 nil 时退回 bundleID + 索引")
    func idFallsBackWhenIdentifierNil() {
        let id = MenuBarItemScanner.makeItemID(
            bundleID: "com.example.app", axIdentifier: nil, pid: 100, index: 0
        )
        #expect(id == "com.example.app#0")
    }

    @Test("连 bundleID 都没有时退到 PID + 索引")
    func idFallsBackToPID() {
        let id = MenuBarItemScanner.makeItemID(
            bundleID: nil, axIdentifier: "ignored-without-bundle", pid: 4321, index: 1
        )
        #expect(id == "pid:4321#1")
    }

    // MARK: - 标题优先级

    @Test("AXTitle 优先")
    func titlePrefersAXTitle() {
        let title = MenuBarItemScanner.makeDisplayTitle(
            title: "Wi‑Fi", axIdentifier: "wifi-id", roleDescription: "menu extra"
        )
        #expect(title == "Wi‑Fi")
    }

    @Test("无 AXTitle 时用 AXIdentifier")
    func titleFallsBackToIdentifier() {
        let title = MenuBarItemScanner.makeDisplayTitle(
            title: "", axIdentifier: "wifi-id", roleDescription: "menu extra"
        )
        #expect(title == "wifi-id")
    }

    @Test("无 AXTitle / AXIdentifier 时用 AXRoleDescription")
    func titleFallsBackToRoleDescription() {
        let title = MenuBarItemScanner.makeDisplayTitle(
            title: "", axIdentifier: nil, roleDescription: "menu extra"
        )
        #expect(title == "menu extra")
    }

    @Test("三者皆空时返回空串")
    func titleEmptyWhenNothingAvailable() {
        let title = MenuBarItemScanner.makeDisplayTitle(
            title: "", axIdentifier: "", roleDescription: nil
        )
        #expect(title.isEmpty)
    }

    // MARK: - ID 去重

    private func makeItem(id: String, index: Int = 0, title: String = "") -> MenuBarItem {
        MenuBarItem(
            id: id,
            ownerPID: 999,
            indexInOwner: index,
            ownerBundleID: "com.example.app",
            ownerAppName: "Example",
            title: title,
            screenFrame: CGRect(x: CGFloat(index) * 40, y: 0, width: 30, height: 24),
            displayImage: nil
        )
    }

    @Test("无撞号时原样返回")
    func dedupKeepsUniqueIDs() {
        let items = [makeItem(id: "a"), makeItem(id: "b"), makeItem(id: "c")]
        let result = MenuBarItemScanner.deduplicateIDs(items)
        #expect(result.map(\.id) == ["a", "b", "c"])
    }

    @Test("撞号的后来者依次追加 ~2、~3")
    func dedupAppendsOrdinalSuffix() {
        let items = [makeItem(id: "dup"), makeItem(id: "dup", index: 1), makeItem(id: "dup", index: 2)]
        let result = MenuBarItemScanner.deduplicateIDs(items)
        #expect(result.map(\.id) == ["dup", "dup~2", "dup~3"])
    }

    @Test("去重后所有 ID 唯一（SwiftUI ForEach 的硬性前提）")
    func dedupGuaranteesUniqueness() {
        let items = [
            makeItem(id: "x"), makeItem(id: "x", index: 1),
            makeItem(id: "y"), makeItem(id: "x", index: 2), makeItem(id: "y", index: 3),
        ]
        let result = MenuBarItemScanner.deduplicateIDs(items)
        #expect(Set(result.map(\.id)).count == result.count)
        #expect(result.count == items.count)
    }

    @Test("重写 ID 时其余字段原样保留")
    func dedupPreservesOtherFields() {
        let items = [makeItem(id: "dup", title: "First"), makeItem(id: "dup", index: 7, title: "Second")]
        let result = MenuBarItemScanner.deduplicateIDs(items)
        #expect(result[1].id == "dup~2")
        #expect(result[1].indexInOwner == 7)
        #expect(result[1].title == "Second")
        #expect(result[1].ownerPID == items[1].ownerPID)
        #expect(result[1].screenFrame == items[1].screenFrame)
    }
}
