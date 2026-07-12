//
//  KauntaSekiBarController.swift
//  KauntaSeki
//
//  KauntaSeki Bar 的窗口控制器：管理面板生命周期与屏幕定位。
//

import AppKit
import SwiftUI

/// KauntaSeki Bar 控制器
///
/// 职责：
/// - 懒加载 `KauntaSekiBarPanel`。
/// - 让面板尺寸跟随 SwiftUI 内容（`NSHostingController.sizingOptions = .preferredContentSize`），
///   随着 Bar 内图标数量变化自动收缩/拉长。
/// - 计算并应用屏幕位置：**水平居中、紧贴菜单栏下方**，留 `topMargin` 让顶部圆角可见。
final class KauntaSekiBarController {

    /// 当前持有的面板（首次显示时创建并复用）
    private var panel: KauntaSekiBarPanel?

    /// Bar 顶边与菜单栏底边的间隙（pt）
    /// 留一点空隙让上方圆角清晰可见，呈现「悬浮岛」效果
    private let topMargin: CGFloat = 6

    /// Bar 右边与屏幕右边界的间隙（pt）
    /// 与系统菜单栏右侧状态项的视觉边距对齐，但更偏「优雅缝隙」
    private let rightMargin: CGFloat = 10

    // MARK: - 公共 API

    /// 显示 KauntaSeki Bar
    /// - Parameter appState: 全局状态，注入到 SwiftUI 环境
    func show(appState: AppState) {
        let panel = ensurePanel(appState: appState)
        reposition(panel)
        // 即使 App 未激活也强行浮出（菜单栏型 App 的关键能力）
        panel.orderFrontRegardless()
    }

    /// 隐藏 KauntaSeki Bar
    func hide() {
        panel?.orderOut(nil)
    }

    /// 当前 Bar 面板的屏幕 frame（用于采样背后亮度）；未显示时为 nil
    var barFrame: CGRect? { panel?.frame }

    /// 当前 Bar 面板的窗口号（采样背景时排除自身）；未显示时为 nil
    var barWindowNumber: Int? { panel?.windowNumber }

    // MARK: - 私有实现

    /// 确保面板已创建并复用已有实例
    private func ensurePanel(appState: AppState) -> KauntaSekiBarPanel {
        if let panel { return panel }

        // 用 NSHostingController + `.preferredContentSize` 让承载窗口的尺寸
        // 自动跟随 SwiftUI 内容的拟合尺寸，避免手动测量内容宽高
        let controller = NSHostingController(
            rootView: KauntaSekiBarView().environment(appState)
        )
        controller.sizingOptions = [.preferredContentSize]

        // 初始尺寸只是占位，首轮布局后会被 SwiftUI 的真实尺寸接管
        let initialFrame = NSRect(x: 0, y: 0, width: 320, height: 44)
        let newPanel = KauntaSekiBarPanel(contentRect: initialFrame)
        newPanel.contentViewController = controller

        self.panel = newPanel
        return newPanel
    }

    /// 把面板移到屏幕顶部、菜单栏正下方、**右对齐**（距右边缘留优雅缝隙）
    private func reposition(_ panel: KauntaSekiBarPanel) {
        guard let screen = NSScreen.main,
              let controller = panel.contentViewController else { return }

        // 强制完成本轮 SwiftUI 布局，确保 preferredContentSize 已计算
        controller.view.layoutSubtreeIfNeeded()

        let size = resolveContentSize(controller: controller)

        // 关键：纵向用 `visibleFrame.maxY` 取菜单栏底边的 Y 坐标。
        // - 用 `frame.maxY - NSStatusBar.thickness` 在带 notch 的机型上会出错：
        //   `NSStatusBar.thickness` 只返回标准菜单栏厚度（~24pt），但 notch
        //   实际占用约 37pt，会导致 Bar 「钻进」菜单栏并被 notch 遮挡。
        // - `visibleFrame` 已自动扣除菜单栏（含 notch）和 Dock，是 notch-safe 的标准做法。
        let visibleFrame = screen.visibleFrame
        let screenFrame = screen.frame

        // 顶部贴菜单栏底边，再下移 `topMargin` 让顶部圆角清晰可见
        let originY = (visibleFrame.maxY - topMargin - size.height).rounded()

        // 横向右对齐：贴近屏幕右边界，留 `rightMargin` 优雅缝隙
        // 用 `screenFrame.maxX` 而非 `visibleFrame.maxX`，确保右边距相对真实屏幕边缘，
        // 不受 Dock 位置影响（菜单栏右侧状态项同样以屏幕右边界为锚点）
        let originX = (screenFrame.maxX - rightMargin - size.width).rounded()

        panel.setFrame(
            NSRect(x: originX, y: originY, width: size.width, height: size.height),
            display: true
        )
    }

    /// 从 NSHostingController 提取真实内容尺寸，逐级回退保证健壮性
    /// 偶发首轮布局后 `preferredContentSize` 仍为 zero 时，用 `fittingSize` 兜底
    private func resolveContentSize(controller: NSViewController) -> NSSize {
        let preferred = controller.preferredContentSize
        if preferred.width > 0, preferred.height > 0 {
            return preferred
        }
        let fitting = controller.view.fittingSize
        if fitting.width > 0, fitting.height > 0 {
            return fitting
        }
        // 极端兜底：极少触发，但保证不会出现 0 尺寸窗口
        return NSSize(width: 320, height: 44)
    }
}
