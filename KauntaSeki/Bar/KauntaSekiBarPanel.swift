//
//  KauntaSekiBarPanel.swift
//  KauntaSeki
//
//  KauntaSeki Bar 专用面板：无边框、不激活、紧贴菜单栏底部悬浮的 NSPanel 子类。
//

import AppKit

/// KauntaSeki Bar 专用面板
///
/// 设计要点：
/// - `borderless`：完全由内部 SwiftUI 视图绘制内容，没有系统标题栏边框。
/// - `nonactivatingPanel`：点击 Bar 上的图标时**不会**抢占当前 App 的焦点，
///   这是「类菜单栏」类工具应用的关键体验。
/// - 透明背景：让 SwiftUI 的 Liquid Glass 玻璃材质完整呈现，不被系统绘制污染。
/// - `level = .statusBar`：与菜单栏同层级，确保 Bar 浮于所有普通窗口之上。
/// - 跨 Space、跨全屏 App 都可见，但本身不进入 Mission Control 列表。
final class KauntaSekiBarPanel: NSPanel {

    /// 初始化面板
    /// - Parameter contentRect: 面板的初始位置和尺寸（macOS 屏幕坐标系，左下为原点）
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        // 与菜单栏同层级，浮于所有普通窗口之上
        self.level = .statusBar

        // 背景完全透明，玻璃质感由 SwiftUI `.glassEffect()` 负责
        self.backgroundColor = .clear
        self.isOpaque = false

        // 不画系统阴影；Liquid Glass 自带光感，再叠系统阴影会破坏一致性
        self.hasShadow = false

        // 隐藏标题栏（borderless 已无标题栏，这里做冗余防御以兼容未来调整）
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden

        // 在所有 Space 中可见（包括全屏切换），且不进入窗口循环
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .fullScreenAuxiliary,
            .ignoresCycle,
        ]

        // 不出现在「窗口」菜单与 Mission Control 列表中
        self.isExcludedFromWindowsMenu = true

        // 当前 App 失焦时不要自动隐藏
        self.hidesOnDeactivate = false

        // 关闭时不要释放面板，由控制器统一管理生命周期
        self.isReleasedWhenClosed = false

        // 不响应鼠标移动事件以节省资源（后续若做悬停高亮再开启）
        self.acceptsMouseMovedEvents = false
    }

    /// 允许成为关键窗口，使内部 SwiftUI 控件能接收点击与键盘事件
    override var canBecomeKey: Bool { true }

    /// 不允许成为主窗口（避免被当作主文档窗口处理）
    override var canBecomeMain: Bool { false }
}
