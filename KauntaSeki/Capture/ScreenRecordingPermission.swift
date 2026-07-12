//
//  ScreenRecordingPermission.swift
//  KauntaSeki
//
//  屏幕录制权限的查询、请求与系统设置跳转。
//

import AppKit
import CoreGraphics
import Observation

/// 屏幕录制（Screen Recording）TCC 权限
///
/// 为什么需要：阶段 2 用 `ScreenCaptureKit` 抓取每个菜单栏项目的真实像素，
/// SCK 的任何捕获能力都依赖屏幕录制授权。
///
/// 注意：
/// - `CGPreflightScreenCaptureAccess()` 是静默查询；
/// - `CGRequestScreenCaptureAccess()` 会弹出系统对话框；
/// - 用户在系统设置中**首次开启**屏幕录制后，必须**重启 KauntaSeki** 才能让 SCK 真正可用
///   （这是 TCC 的设计：进程在启动时拿到权限快照，运行中授权对当前进程不生效）。
@Observable
final class ScreenRecordingPermission {

    /// 当前进程是否已获得屏幕录制授权
    private(set) var isTrusted: Bool = false

    init() {
        refresh()
    }

    /// 静默刷新当前授权状态（不弹窗）
    func refresh() {
        isTrusted = CGPreflightScreenCaptureAccess()
    }

    /// 主动请求授权：会弹出系统对话框，用户授权后**必须重启 App**
    @discardableResult
    func requestPrompt() -> Bool {
        let granted = CGRequestScreenCaptureAccess()
        isTrusted = granted
        return granted
    }

    /// 直接打开「系统设置 → 隐私与安全性 → 屏幕录制」面板
    func openSystemSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
