//
//  AppState.swift
//  KauntaSeki
//
//  全局应用状态：Bar 显隐 + 菜单栏项目快照 + 真实像素 + 两个 TCC 权限。
//

import SwiftUI
import Observation

/// 全局应用状态
///
/// 持有四件事：
/// 1. `isBarVisible`：KauntaSeki Bar 当前是否显示。
/// 2. `items`：本次扫描得到的所有菜单栏状态项目。
/// 3. `itemImages`：经 ScreenCaptureKit 抓到的每个项目的**真实像素**（按 id 索引）。
/// 4. `permission` / `screenRecordingPermission`：两个 TCC 权限对象。
@Observable
final class AppState {

    // MARK: - 可观察状态

    /// KauntaSeki Bar 是否显示中
    private(set) var isBarVisible: Bool = false

    /// 当前扫描到的所有菜单栏项目
    private(set) var items: [MenuBarItem] = []

    /// 真实像素缓存：键 = `MenuBarItem.id`，值 = SCK 抓取到的 NSImage
    /// 视图层优先用这里的图像，缺失时再回退到 `MenuBarItem.displayImage`（属主 App 图标）
    private(set) var itemImages: [String: NSImage] = [:]

    /// 混色图标（如 iStat）的深色背景专用变体：深色背景下视图改用它（深色灰字提亮、彩色保留）
    private(set) var itemDarkVariants: [String: NSImage] = [:]

    /// Bar 实际展示的项目：**只含被「拖拽式隐藏」顶出屏幕的项目**，而非所有菜单栏项目。
    ///
    /// 判据与排序见 `BarItemsFilter`：与任一屏幕 X 区间都不相交 = 已被顶出；
    /// 按 `minX` 排序，让 Bar 内顺序与原菜单栏从左到右一致。
    /// 因此「显示态」下 Bar 为空，「隐藏态」下 Bar 列出被隐藏的那些。
    var barItems: [MenuBarItem] {
        BarItemsFilter.hiddenItems(
            in: items,
            screenXIntervals: NSScreen.screens.map { $0.frame.minX ..< $0.frame.maxX }
        )
    }

    /// 上次扫描完成的时间
    private(set) var lastScanDate: Date?

    /// 辅助功能权限（决定能否扫描 / 转发点击）
    let permission: AccessibilityPermission

    /// 屏幕录制权限（决定能否抓取真实像素）
    let screenRecordingPermission: ScreenRecordingPermission

    /// 阶段 3：拖拽式隐藏功能是否已启用（创建了撑开器 / 箭头开关）
    private(set) var isHidingEnabled: Bool = false

    /// 阶段 3：原始项目当前是否处于「隐藏态」
    private(set) var isItemsHidden: Bool = false

    /// Bar 背后背景是否偏暗：决定单色图标/文字着浅色(true)还是深色(false)；
    /// `nil` 表示尚未采样到，视图层退回随模式自适应的 `.primary`
    private(set) var isBarBackgroundDark: Bool?

    // MARK: - 非观察依赖

    @ObservationIgnored
    private lazy var barController = KauntaSekiBarController()

    @ObservationIgnored
    private lazy var hidingController = MenuBarHidingController()

    @ObservationIgnored
    private lazy var statusItemController = MenuBarStatusItemController()

    @ObservationIgnored
    private let scanner = MenuBarItemScanner()

    @ObservationIgnored
    private let capturer = MenuBarItemCapturer()

    @ObservationIgnored
    private let luminanceSampler = BackgroundLuminanceSampler()

    @ObservationIgnored
    private let menuMirror = MenuMirror()

    /// 用于在新一轮抓取启动时取消上一轮未完成的抓取
    @ObservationIgnored
    private var captureTask: Task<Void, Never>?

    /// 块式通知观察者的 token。块式观察者不会随对象销毁自动移除，
    /// 必须持有 token 并在 `deinit` 显式移除，否则通知中心会永久持有回调块。
    @ObservationIgnored
    private var backgroundObservers: [any NSObjectProtocol] = []

    // MARK: - 初始化

    init() {
        self.permission = AccessibilityPermission()
        self.screenRecordingPermission = ScreenRecordingPermission()
        permission.refresh()
        screenRecordingPermission.refresh()
        rescan()
        observeBackgroundChanges()
    }

    /// 监听「Bar 背后内容会变」的系统事件，及时重采样背景亮度。
    ///
    /// 关键 corner case：进入浏览器全屏（如 YouTube）会切换到独立 Space，
    /// Bar 背后从浅色墙纸变成黑色视频，但仅靠「显示时采样」不会重采 → 着色停留在旧值（黑）。
    /// Space 切换 / App 激活都会改变 Bar 背后内容，故在这些事件上重采。
    private func observeBackgroundChanges() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,   // 进/出全屏、切 Space
            NSWorkspace.didActivateApplicationNotification, // 切换前台 App
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // 通知在主线程投递；跳一拍到 MainActor 并避免与系统动画抢时序
                Task { @MainActor in self?.resampleBackgroundIfVisible() }
            }
            backgroundObservers.append(token)
        }
    }

    /// `isolated deinit`（SE-0371）：在 MainActor 上执行清理，才能安全读取 actor 隔离的 token 数组
    isolated deinit {
        let center = NSWorkspace.shared.notificationCenter
        for token in backgroundObservers {
            center.removeObserver(token)
        }
    }

    /// Bar 可见时重采样背景亮度（隐藏时无意义，跳过）
    /// 全屏 / Space 切换有约 0.5–0.7s 动画，单次定时难免可能采在动画中途，
    /// 故采两次（早 + 稳定后），后一次必落在最终状态上（后到的结果覆盖前者）。
    private func resampleBackgroundIfVisible() {
        guard isBarVisible else { return }
        sampleBarBackground(delayMilliseconds: 350)
        sampleBarBackground(delayMilliseconds: 950)
    }

    // MARK: - 菜单栏图标

    /// 安装 KauntaSeki 自己的菜单栏图标（左键切换 Bar、右键选项）。
    /// 由 AppDelegate 在启动完成后调用（此时 NSApp 已就绪）。
    func installStatusItem() {
        statusItemController.install(appState: self)
    }

    // MARK: - Bar 显隐

    /// 切换 Bar 显隐
    func toggleBar() {
        setBarVisible(!isBarVisible)
    }

    /// 显式设置 Bar 显隐
    func setBarVisible(_ visible: Bool) {
        guard visible != isBarVisible else { return }
        isBarVisible = visible
        if visible {
            // 显示前刷新一次，让用户看到最新项目 + 真实像素
            rescan()
            barController.show(appState: self)
            sampleBarBackground()
        } else {
            barController.hide()
        }
    }

    /// 采样 Bar 背后背景亮度，更新 `isBarBackgroundDark`（驱动单色图标着色）
    /// - Parameter delayMilliseconds: 采样前的等待。显示时一帧即可；
    ///   Space 切换（如进全屏）有动画，需更长等待让背后内容稳定后再采。
    private func sampleBarBackground(delayMilliseconds: Int = 150) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard isBarVisible,
                  let frame = barController.barFrame,
                  let windowNumber = barController.barWindowNumber else { return }
            if let dark = await luminanceSampler.isBackgroundDark(
                barFrame: frame,
                excludeWindowNumber: windowNumber
            ) {
                isBarBackgroundDark = dark
            }
        }
    }

    // MARK: - 扫描

    /// 重新扫描所有 App 的菜单栏状态项目，并启动一轮真实像素抓取
    func rescan() {
        permission.refresh()
        screenRecordingPermission.refresh()

        guard permission.isTrusted else {
            items = []
            itemImages = [:]
            itemDarkVariants = [:]
            lastScanDate = Date()
            return
        }

        items = scanner.scan()
        lastScanDate = Date()

        // 清理已消失项目对应的过期像素
        let currentIDs = Set(items.map { $0.id })
        itemImages = itemImages.filter { currentIDs.contains($0.key) }
        itemDarkVariants = itemDarkVariants.filter { currentIDs.contains($0.key) }

        // 异步抓取真实像素（不阻塞 UI；用户先看到属主 App 图标，~500ms 后被真实像素替换）
        triggerCapture()
    }

    /// 重新扫描当前（在屏幕上的）项目并抓取真实像素，**等待抓取完成**。
    ///
    /// 用于「收起前先抓像素」：被隐藏的项目会被顶出屏幕，而 SCK 抓不到屏幕外窗口，
    /// 若不预抓，隐藏后 Bar 只能回退显示属主 App 图标（用户反馈的「图标都不对」）。
    /// 趁项目还在屏幕上同步抓好并缓存，隐藏后 Bar 即显示真实图标。
    private func captureCurrentItemsAndWait() async {
        permission.refresh()
        guard permission.isTrusted else { return }

        let fresh = scanner.scan()
        items = fresh
        lastScanDate = Date()
        let currentIDs = Set(fresh.map { $0.id })
        itemImages = itemImages.filter { currentIDs.contains($0.key) }
        itemDarkVariants = itemDarkVariants.filter { currentIDs.contains($0.key) }

        screenRecordingPermission.refresh()
        guard screenRecordingPermission.isTrusted else { return }

        captureTask?.cancel() // 取消可能在跑的异步抓取，避免与本次重复
        let captured = await capturer.captureAll(items: fresh)
        for (id, image) in captured.base { itemImages[id] = image }
        for (id, image) in captured.darkVariants { itemDarkVariants[id] = image }
    }

    /// 启动一轮像素抓取；自动取消上一轮未完成的抓取
    private func triggerCapture() {
        guard screenRecordingPermission.isTrusted else { return }

        captureTask?.cancel()
        let snapshot = items
        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let captured = await self.capturer.captureAll(items: snapshot)
            // 任务可能在等待期间被取消（用户已切换到新一轮 rescan）
            guard !Task.isCancelled else { return }
            // 合并而非替换：保留这一轮抓不到的项目原有的图像（如果有）
            for (id, image) in captured.base {
                self.itemImages[id] = image
            }
            for (id, image) in captured.darkVariants {
                self.itemDarkVariants[id] = image
            }
        }
    }

    // MARK: - 阶段 3：拖拽式隐藏

    /// 拖拽式隐藏的持久化偏好（键名与默认值语义见 `HidingPreferences`）
    @ObservationIgnored
    private let hidingPreferences = HidingPreferences()

    /// 应用启动偏好：默认自动「启用拖拽式隐藏」，并恢复上次的隐藏/显示态。
    ///
    /// - `| / <` 两枚状态项的**位置**由 `NSStatusItem.autosaveName` 由系统自动持久化、自动恢复，
    ///   无需用户每次重启重新拖拽（其它 App 的图标位置由系统按 App 各自记忆）。
    /// - 是否启用、是否已隐藏，由本方法从 UserDefaults 恢复。
    /// 用户曾显式关闭过则尊重其选择（未设置时默认 true）。
    /// 由 AppDelegate 在启动完成后调用（此时 NSApp 已就绪，可创建状态项）。
    func applyLaunchPreferences() {
        guard hidingPreferences.isEnabled else { return }
        setHidingEnabled(true)

        // 恢复上次的「已隐藏」态：稍等其它 App 的状态项注册完，确保它们也一并被顶出屏幕
        if hidingPreferences.wasHidden {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(800))
                guard isHidingEnabled, !isItemsHidden else { return }
                // 关键：收起前趁项目仍在屏幕上抓真实像素并等待完成，
                // 否则收起后它们在屏幕外，SCK 抓不到，Bar 只能显示属主 App 图标。
                await captureCurrentItemsAndWait()
                hidingController.setHidden(true)
            }
        }
    }

    /// 启用 / 关闭隐藏功能。启用时安装撑开器 + 箭头开关；关闭时移除并恢复显示。
    func setHidingEnabled(_ enabled: Bool) {
        guard enabled != isHidingEnabled else { return }
        isHidingEnabled = enabled
        // 持久化用户选择，供下次启动恢复
        hidingPreferences.isEnabled = enabled

        if enabled {
            // 切换回调：同步状态、持久化、重扫
            hidingController.onToggle = { [weak self] willHide in
                guard let self else { return }
                self.isItemsHidden = willHide
                // 持久化隐藏态，供下次启动恢复
                self.hidingPreferences.wasHidden = willHide
                // 隐藏/显示后菜单栏重排：延迟重扫以更新各项屏幕坐标（决定哪些进 Bar），
                // 并在回到屏幕时拿回真实像素（隐藏态抓不到屏幕外窗口）
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    self.rescan()
                }
            }
            hidingController.install()
            isItemsHidden = hidingController.isHidden
        } else {
            hidingController.uninstall()
            isItemsHidden = false
            // 关闭功能即恢复显示，持久化的「已隐藏」标记必须一并清除：
            // 否则之后重新启用并重启时，会按这枚陈旧标记把项目错误地自动收起
            hidingPreferences.wasHidden = false
        }
        rescan()
    }

    /// 切换「隐藏 / 显示」原始项目（与箭头开关等效）
    func toggleItemsHidden() {
        guard isHidingEnabled else { return }
        hidingController.setHidden(!isItemsHidden)
    }

    // MARK: - 点击转发

    /// 触发原始菜单栏项目的一次点击：**优先把菜单镜像到 Bar 图标处弹出**（Bartender 式）。
    ///
    /// - 点击点 = 此刻光标位置（我们不移动光标，所以正好在被点的 Bar 图标上），镜像菜单弹在此处。
    /// - **不再为隐藏项目自动展开**：AX 读菜单与项目是否在屏幕上无关，隐藏项也能直接镜像；
    ///   展开/收起只由用户点 `<` 箭头控制。
    /// - 仅当镜像「完全无法处理」（连元素都没解析到）才回退到顶部原位点击。
    ///   读取时若打开了真实菜单但无法镜像，则把它留在顶部可用，不再补点击（避免把菜单点没了）。
    func performClick(on item: MenuBarItem) {
        // 同步捕获点击点（屏幕坐标，左下原点）；延迟后再读会因光标可能移动而失准
        let clickLocation = NSEvent.mouseLocation

        Task { @MainActor in
            let outcome = await menuMirror.present(for: item, at: clickLocation)
            if case .unavailable = outcome {
                MenuBarItemScanner.performClick(on: item)
            }
            // 项目可能在点击后重布局（图标变化、新项目出现），稍后再扫一次
            try? await Task.sleep(for: .milliseconds(200))
            rescan()
        }
    }
}
