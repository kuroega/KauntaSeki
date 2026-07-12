//
//  HidingPreferences.swift
//  KauntaSeki
//
//  拖拽式隐藏功能的持久化偏好（UserDefaults 封装，可注入便于测试）。
//

import Foundation

/// 拖拽式隐藏的两项持久化偏好
///
/// 从 `AppState` 中拆出的薄封装：把「键名 + 默认值语义」集中一处，
/// 并允许注入独立的 `UserDefaults` 套件，单元测试不会污染用户真实偏好。
struct HidingPreferences {

    /// UserDefaults 键：是否启用拖拽式隐藏（未设置时默认开）
    static let enabledKey = "KauntaSeki.HidingEnabled"

    /// UserDefaults 键：上次退出时是否处于「已隐藏」态（启动时恢复）
    static let hiddenKey = "KauntaSeki.ItemsHidden"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 是否启用拖拽式隐藏。用户从未设置过时默认 `true`（默认开启）；
    /// 用户曾显式关闭过则尊重其选择。
    var isEnabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    /// 上次是否处于「已隐藏」态（未设置时默认 `false`）
    var wasHidden: Bool {
        get { defaults.bool(forKey: Self.hiddenKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.hiddenKey) }
    }
}
