//
//  MenuMirrorLogicTests.swift
//  KauntaSekiTests
//
//  菜单镜像的纯逻辑测试：分隔符判定规则。
//

import Testing
@testable import KauntaSeki

@MainActor
struct MenuMirrorLogicTests {

    @Test("空标题且无子菜单 → 分隔符")
    func emptyTitleNoChildrenIsSeparator() {
        #expect(MenuMirror.isSeparatorNode(title: "", hasChildren: false))
    }

    @Test("有标题 → 不是分隔符")
    func titledItemIsNotSeparator() {
        #expect(!MenuMirror.isSeparatorNode(title: "偏好设置…", hasChildren: false))
    }

    @Test("空标题但挂着子菜单 → 不是分隔符")
    func emptyTitleWithChildrenIsNotSeparator() {
        #expect(!MenuMirror.isSeparatorNode(title: "", hasChildren: true))
    }

    @Test("空格标题不视为空（保留原菜单语义）")
    func whitespaceTitleIsNotSeparator() {
        #expect(!MenuMirror.isSeparatorNode(title: " ", hasChildren: false))
    }
}
