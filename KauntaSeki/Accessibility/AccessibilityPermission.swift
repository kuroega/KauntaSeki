//
//  AccessibilityPermission.swift
//  KauntaSeki
//
//  辅助功能权限的查询、请求与系统设置跳转。
//

import AppKit
import ApplicationServices
import Observation

/// 辅助功能（Accessibility）权限管理
///
/// 为什么需要：KauntaSeki 通过 `AXUIElement` API 枚举其他 App 的菜单栏项目并模拟点击，
/// 这些公开 API 都要求宿主进程通过 TCC 获得「辅助功能」授权。
///
/// 注意：
/// - 这是**公开 API**，不属于 Private API；但权限粒度由用户在「系统设置 → 隐私与安全性」中决定。
/// - `AXIsProcessTrusted()` 不弹窗，仅查询。
/// - `AXIsProcessTrustedWithOptions([prompt: true])` 未授权时会弹出引导用户去系统设置的对话框，
///   只应在用户**明确点击「授权」按钮时**调用。
@Observable
final class AccessibilityPermission {

    /// 当前进程是否已获得辅助功能授权
    private(set) var isTrusted: Bool = false

    init() {
        refresh()
    }

    /// 静默刷新当前授权状态（不弹窗）
    func refresh() {
        isTrusted = AXIsProcessTrusted()
    }

    /// 主动请求授权：会弹出系统引导对话框，把用户带到「辅助功能」设置面板。
    /// 用户授权前**返回值为 false**；用户在系统设置中打开开关后，下次 `refresh()` 会变 true。
    @discardableResult
    func requestPrompt() -> Bool {
        // 注意：键名只能用字符串字面量构造，标准 API 不提供 Swift 包装
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options: CFDictionary = [key: kCFBooleanTrue!] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        isTrusted = trusted
        return trusted
    }

    /// 直接打开「系统设置 → 隐私与安全性 → 辅助功能」面板
    /// 提供给「已弹过窗但用户没点开」的二次入口
    func openSystemSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
