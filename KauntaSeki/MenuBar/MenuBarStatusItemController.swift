//
//  MenuBarStatusItemController.swift
//  KauntaSeki
//
//  KauntaSeki 自己的菜单栏图标：左键直接切换 Bar 显隐，右键弹出选项菜单。
//

import AppKit

/// KauntaSeki 主菜单栏图标控制器
///
/// 取代原先的 SwiftUI `MenuBarExtra`——它点击只能弹下拉菜单，无法「点击=动作」。
/// 这里用原生 `NSStatusItem`：
/// - **左键点击** → 直接 `toggleBar()`（显示/隐藏第二行 Bar）。
/// - **右键 / ⌃ 点击** → 弹出选项菜单（隐藏开关、权限、重新扫描、退出）。
@MainActor
final class MenuBarStatusItemController: NSObject {

    private var statusItem: NSStatusItem?
    private weak var appState: AppState?

    /// 创建并安装菜单栏图标。重复调用安全。
    func install(appState: AppState) {
        guard statusItem == nil else { return }
        self.appState = appState

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "KauntaSeki.Main"
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "rectangle.split.2x1.fill",
                accessibilityDescription: "KauntaSeki"
            )
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(handleClick(_:))
            // 让左键与右键都触发 action；在 action 里区分左/右
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "KauntaSeki：点击切换第二行 Bar；右键更多选项"
        }
        statusItem = item
    }

    // MARK: - 点击处理

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)

        if isSecondary {
            showOptionsMenu()
        } else {
            appState?.toggleBar()
        }
    }

    /// 弹出选项菜单：临时挂上 `menu` 再 `performClick`，由系统定位到图标正下方；
    /// 关闭后立即清空，保证下次左键仍是「切换 Bar」而非弹菜单。
    private func showOptionsMenu() {
        guard let statusItem, let appState else { return }
        statusItem.menu = buildOptionsMenu(appState: appState)
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func buildOptionsMenu(appState: AppState) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // 阶段 3：拖拽式隐藏
        let hidingToggle = NSMenuItem(
            title: "启用拖拽式隐藏",
            action: #selector(toggleHidingEnabled),
            keyEquivalent: ""
        )
        hidingToggle.target = self
        hidingToggle.state = appState.isHidingEnabled ? .on : .off
        hidingToggle.isEnabled = appState.permission.isTrusted
        menu.addItem(hidingToggle)

        if appState.isHidingEnabled {
            let toggleHidden = NSMenuItem(
                title: appState.isItemsHidden ? "显示被隐藏的项目" : "隐藏菜单栏项目",
                action: #selector(toggleItemsHidden),
                keyEquivalent: ""
            )
            toggleHidden.target = self
            menu.addItem(toggleHidden)

            let hint = NSMenuItem(
                title: "⌘ 拖拽：把要隐藏的图标拖到箭头(‹)左侧",
                action: nil,
                keyEquivalent: ""
            )
            hint.isEnabled = false
            menu.addItem(hint)
        }

        menu.addItem(.separator())

        // 辅助功能权限
        if appState.permission.isTrusted {
            let item = NSMenuItem(title: "辅助功能权限：已授权 ✓", action: #selector(openAXSettings), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        } else {
            let item = NSMenuItem(title: "辅助功能权限：未授权 — 点此设置", action: #selector(requestAX), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }

        // 屏幕录制权限
        if appState.screenRecordingPermission.isTrusted {
            let item = NSMenuItem(title: "屏幕录制权限：已授权 ✓", action: #selector(openScreenSettings), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        } else {
            let item = NSMenuItem(title: "屏幕录制权限：未授权 — 点此设置（授权后需重启）", action: #selector(requestScreen), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }

        let rescan = NSMenuItem(title: "重新扫描菜单栏项目", action: #selector(rescan), keyEquivalent: "r")
        rescan.target = self
        rescan.isEnabled = appState.permission.isTrusted
        menu.addItem(rescan)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 KauntaSeki", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    // MARK: - 菜单动作

    @objc private func toggleHidingEnabled() {
        guard let appState else { return }
        appState.setHidingEnabled(!appState.isHidingEnabled)
    }

    @objc private func toggleItemsHidden() {
        appState?.toggleItemsHidden()
    }

    @objc private func openAXSettings() {
        appState?.permission.openSystemSettings()
    }

    @objc private func requestAX() {
        guard let appState else { return }
        if !appState.permission.requestPrompt() {
            appState.permission.openSystemSettings()
        }
    }

    @objc private func openScreenSettings() {
        appState?.screenRecordingPermission.openSystemSettings()
    }

    @objc private func requestScreen() {
        guard let appState else { return }
        if !appState.screenRecordingPermission.requestPrompt() {
            appState.screenRecordingPermission.openSystemSettings()
        }
    }

    @objc private func rescan() {
        appState?.rescan()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
