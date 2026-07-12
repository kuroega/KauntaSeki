//
//  MenuBarItemTests.swift
//  KauntaSekiTests
//
//  MenuBarItem 数据模型的相等性语义测试。
//

import AppKit
import Testing
@testable import KauntaSeki

@MainActor
struct MenuBarItemTests {

    /// 构造测试项目的便捷工厂
    private func makeItem(
        id: String = "com.example.app#0",
        title: String = "Example",
        frame: CGRect = CGRect(x: 100, y: 0, width: 30, height: 24),
        image: NSImage? = nil
    ) -> MenuBarItem {
        MenuBarItem(
            id: id,
            ownerPID: 1234,
            indexInOwner: 0,
            ownerBundleID: "com.example.app",
            ownerAppName: "Example",
            title: title,
            screenFrame: frame,
            displayImage: image
        )
    }

    @Test("相等性只看 id / title / screenFrame")
    func equalityKeyFields() {
        let a = makeItem()
        let b = makeItem()
        #expect(a == b)

        #expect(makeItem(id: "other") != a)
        #expect(makeItem(title: "Other") != a)
        #expect(makeItem(frame: CGRect(x: 200, y: 0, width: 30, height: 24)) != a)
    }

    @Test("NSImage 引用差异不影响相等性")
    func equalityIgnoresImage() {
        let a = makeItem(image: nil)
        let b = makeItem(image: NSImage(size: NSSize(width: 10, height: 10)))
        #expect(a == b)
    }
}
