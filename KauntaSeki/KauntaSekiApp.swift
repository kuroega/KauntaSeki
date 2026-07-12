//
//  KauntaSekiApp.swift
//  KauntaSeki
//
//  App 入口：菜单栏图标改为原生 NSStatusItem（左键切换 Bar、右键选项），由 AppDelegate 创建。
//  Created by Yuxiang Wang on 2026/5/13.
//

import SwiftUI

@main
struct KauntaSekiApp: App {

    /// 用 AppDelegate 在启动完成后创建全局状态与菜单栏图标
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // 菜单栏型 App：无主窗口。保留一个空 Settings 场景以满足 App 协议。
        Settings { EmptyView() }
    }
}

/// 应用委托：持有全局状态，并在启动完成后装上 KauntaSeki 菜单栏图标。
///
/// 为什么不再用 SwiftUI `MenuBarExtra`：它点击只会弹下拉菜单，无法实现「点击图标=直接切换 Bar」。
/// 改用 `MenuBarStatusItemController` 的原生 `NSStatusItem`，左键切换、右键选项。
final class AppDelegate: NSObject, NSApplicationDelegate {

    /// 全局状态（生命周期与 App 一致）
    private var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 单元测试以本 App 为宿主运行时跳过引导：
        // 否则测试一跑就会创建状态项、把用户的菜单栏项目顶出屏幕、改写真实 UserDefaults
        guard !Self.isRunningUnitTests else { return }

        let state = AppState()
        state.installStatusItem()       // 此时 NSApp 已就绪，可安全创建状态项
        state.applyLaunchPreferences()  // 默认自动启用拖拽式隐藏
        appState = state
    }

    /// 当前进程是否作为单元测试宿主在运行（XCTest / Swift Testing 均适用）
    private static var isRunningUnitTests: Bool {
        NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
    }
}
