//
//  MenuBarItem.swift
//  KauntaSeki
//
//  单个菜单栏状态项目（NSStatusItem）的数据模型。
//

import AppKit
import Foundation

/// 单个菜单栏状态项目的快照
///
/// 这是一个**值类型**：每次扫描产生一份新快照，AXUIElement 本身不存。
/// 原因：AXUIElement 是 CFType，跨调用复用容易悬空；通过「按需重查找」更稳健。
struct MenuBarItem: Identifiable {

    /// 稳定 ID
    /// 由「属主 bundleID + 该 App 内的索引」组合，单次 App 生命周期内稳定
    let id: String

    /// 拥有此项目的进程 ID（用于重查找 AX 元素）
    let ownerPID: pid_t

    /// 该 App 在自己状态项目集合中的索引（同一 App 多个项目时区分）
    let indexInOwner: Int

    /// 拥有此项目的 App 的 Bundle ID
    let ownerBundleID: String?

    /// 拥有此项目的 App 的本地化名称
    let ownerAppName: String

    /// 项目的 AXTitle（部分项目可能为空字符串）
    let title: String

    /// 项目在屏幕上的位置（macOS Accessibility 坐标系：原点在左上角）
    /// 用于点击转发与后续阶段的「定位原始项目」
    let screenFrame: CGRect

    /// 用于在 KauntaSeki Bar 中显示的图标
    /// 当前阶段：使用属主 App 的 icon 作为占位
    /// 下一阶段：用 ScreenCaptureKit 捕获原始项目的真实像素
    var displayImage: NSImage?
}

extension MenuBarItem: Equatable {
    /// 仅按 ID 与可视化关键字段判断「项目是否变化」，忽略 NSImage 引用差异
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.screenFrame == rhs.screenFrame
    }
}
