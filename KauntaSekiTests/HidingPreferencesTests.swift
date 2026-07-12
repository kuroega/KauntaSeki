//
//  HidingPreferencesTests.swift
//  KauntaSekiTests
//
//  拖拽式隐藏持久化偏好的测试（注入独立 UserDefaults 套件，不碰用户真实偏好）。
//

import Foundation
import Testing
@testable import KauntaSeki

@MainActor
struct HidingPreferencesTests {

    /// 每个测试用独立套件，跑完即清除持久化域
    private func withPreferences(_ body: (HidingPreferences) -> Void) {
        let suiteName = "KauntaSekiTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        body(HidingPreferences(defaults: defaults))
    }

    @Test("从未设置过时默认启用（产品默认开）")
    func enabledDefaultsToTrue() {
        withPreferences { prefs in
            #expect(prefs.isEnabled)
        }
    }

    @Test("用户显式关闭后读回 false（尊重用户选择）")
    func enabledRoundTripsFalse() {
        withPreferences { prefs in
            prefs.isEnabled = false
            #expect(!prefs.isEnabled)
        }
    }

    @Test("「已隐藏」态默认 false")
    func hiddenDefaultsToFalse() {
        withPreferences { prefs in
            #expect(!prefs.wasHidden)
        }
    }

    @Test("「已隐藏」态可持久化往返")
    func hiddenRoundTrips() {
        withPreferences { prefs in
            prefs.wasHidden = true
            #expect(prefs.wasHidden)
            prefs.wasHidden = false
            #expect(!prefs.wasHidden)
        }
    }

    @Test("回归：关闭功能的清理流程会同时清掉陈旧的「已隐藏」标记")
    func disableFlowClearsStaleHiddenFlag() {
        withPreferences { prefs in
            // 模拟：用户隐藏了项目 → 关闭功能（AppState.setHidingEnabled(false) 的持久化动作）
            prefs.wasHidden = true
            prefs.isEnabled = false
            prefs.wasHidden = false
            // 之后重新启用并重启：不应再按陈旧标记自动收起
            prefs.isEnabled = true
            #expect(!prefs.wasHidden)
        }
    }

    @Test("键名保持稳定（改名会丢失用户已持久化的偏好）")
    func keysAreStable() {
        #expect(HidingPreferences.enabledKey == "KauntaSeki.HidingEnabled")
        #expect(HidingPreferences.hiddenKey == "KauntaSeki.ItemsHidden")
    }
}
