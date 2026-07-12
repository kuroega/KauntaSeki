//
//  MenuBarHidingController.swift
//  KauntaSeki
//
//  阶段 3：用「公开 API」实现 Bartender 式的拖拽隐藏原始菜单栏项目。
//

import AppKit

/// 菜单栏隐藏控制器（公开 API，无 Private API）
///
/// ## 机制：撑开器 + ⌘ 拖拽（与 Hidden Bar / Ice 同源）
///
/// 系统状态项从**右往左**排布。我们创建两枚自己的 `NSStatusItem`：
/// - `toggleItem`（始终可见的箭头）：用户点击它切换“隐藏 / 显示”。它必须位于撑开器**右侧**，
///   这样隐藏时不会被自己顶出屏幕。
/// - `expanderItem`（长度可变的“撑开器”）：隐藏时把它的 `length` 撑到远大于屏幕宽度，
///   由于状态项右对齐排布，它会把**左侧**的所有项目整体顶出屏幕左边缘 → 视觉上消失；
///   显示时把 `length` 收回一条窄缝，左侧项目回到屏幕。
///
/// 用户用 macOS **原生的 ⌘ 拖拽** 把想隐藏的项目拖到撑开器**左侧**、想常驻的留在 toggle **右侧**。
/// 我们自己的两枚项目用 `autosaveName` 固定位置；其余项目位置由系统持久化。
///
/// ## 为什么不像 Bartender 那样“直接把别家项目拖进我们的 Bar”
///
/// - **没有公开 API** 能移动 / 设置**其它进程**的 `NSStatusItem` 位置。Bartender 依赖 Private API
///   （注入、私有的菜单栏布局接口）才能做到无缝拖入它自己的容器。
/// - 本实现刻意只用公开 API，代价是隐藏靠“⌘ 拖到分隔符左侧”，而非直接拖进 Bar。
///   好处：不碰 Private API → 不随 macOS 大版本崩、无注入风险、可上架沙盒外分发。
///
/// ## 已知边界（见 `下一步`）
/// - 隐藏后的项目在屏幕外（X 为负），`SCShareableContent(onScreenWindowsOnly: true)` 抓不到，
///   故 Bar 里改用「显示期间缓存的真实像素」或属主 App 图标兜底。
/// - 初次启动时 toggle / expander 的左右次序由系统决定，可能需要用户 ⌘ 拖一次摆正。
@MainActor
final class MenuBarHidingController {

    /// 始终可见的箭头开关（点击切换隐藏 / 显示）
    private var toggleItem: NSStatusItem?

    /// 长度可变的撑开器（隐藏时撑大顶出左侧项目）
    private var expanderItem: NSStatusItem?

    /// 当前是否处于「隐藏态」
    private(set) var isHidden = false

    /// 隐藏功能是否已安装（创建了状态项）
    var isInstalled: Bool { toggleItem != nil }

    /// 撑开器在「隐藏态」的长度：远大于任何屏幕宽度，确保左侧项目被彻底顶出
    private let expandedLength: CGFloat = 10_000

    /// 撑开器在「显示态」的长度：留一条窄缝作为视觉分隔
    private let collapsedLength: CGFloat = 6

    /// 切换回调：参数为「即将进入隐藏态」与否。
    /// AppState 用它在「即将隐藏」前抓一遍真实像素、在「回到显示」后刷新扫描。
    var onToggle: ((_ willHide: Bool) -> Void)?

    // MARK: - 安装 / 卸载

    /// 安装隐藏功能（创建两枚状态项）。重复调用安全。
    func install() {
        guard toggleItem == nil else { return }
        let bar = NSStatusBar.system

        // 先创建 toggle —— 它应位于撑开器右侧（系统通常把后创建的项目排到左侧，
        // 故 toggle 先建、expander 后建，初始即 toggle 在右、expander 在左）。
        let toggle = bar.statusItem(withLength: NSStatusItem.variableLength)
        toggle.autosaveName = "KauntaSeki.HideToggle"
        if let button = toggle.button {
            button.image = chevronImage(hidden: isHidden)
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(toggleTapped)
            button.toolTip = "KauntaSeki：点击隐藏 / 显示其左侧的菜单栏项目"
        }
        toggleItem = toggle

        let expander = bar.statusItem(withLength: collapsedLength)
        expander.autosaveName = "KauntaSeki.HideExpander"
        // 撑开器画一条细竖线作为「拖拽分隔线」：用户把要隐藏的项目 ⌘ 拖到它**左侧**。
        // 隐藏态（撑大）时清掉图标，避免竖线漂在巨宽空白的中间。
        expander.button?.title = ""
        expander.button?.image = isHidden ? nil : dividerImage()
        expanderItem = expander

        applyLength()
    }

    /// 卸载隐藏功能：先恢复显示，再移除状态项，保证不会把别家项目留在屏幕外。
    func uninstall() {
        isHidden = false
        if let expanderItem {
            NSStatusBar.system.removeStatusItem(expanderItem)
        }
        if let toggleItem {
            NSStatusBar.system.removeStatusItem(toggleItem)
        }
        expanderItem = nil
        toggleItem = nil
    }

    // MARK: - 隐藏 / 显示

    /// 设置隐藏态。`hidden == true` 时撑开器顶出左侧项目。
    func setHidden(_ hidden: Bool) {
        // 即使状态不变也允许重新应用长度（防御系统重排后失同步）
        onToggle?(hidden)
        isHidden = hidden
        applyLength()
        toggleItem?.button?.image = chevronImage(hidden: hidden)
        // 隐藏态撑大时清掉分隔线（否则竖线会漂在巨宽空白中间）；显示态恢复
        expanderItem?.button?.image = hidden ? nil : dividerImage()
    }

    /// 切换隐藏态
    @objc private func toggleTapped() {
        setHidden(!isHidden)
    }

    // MARK: - 私有

    /// 把当前隐藏态映射到撑开器长度
    private func applyLength() {
        expanderItem?.length = isHidden ? expandedLength : collapsedLength
    }

    /// 箭头图标：
    /// - 隐藏态 → `chevron.right`（提示“点此把左侧项目拉回来”）
    /// - 显示态 → `chevron.left`（提示“点此把项目向左收起”）
    private func chevronImage(hidden: Bool) -> NSImage? {
        let name = hidden ? "chevron.right" : "chevron.left"
        let description = hidden ? "显示被隐藏的菜单栏项目" : "隐藏菜单栏项目"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        image?.isTemplate = true
        return image
    }

    /// 撑开器的分隔线图标：一条细竖线（模板图，随菜单栏明暗自适应）。
    /// 它标记「拖拽边界」——左侧 = 隐藏区。
    private func dividerImage() -> NSImage {
        let size = NSSize(width: 7, height: 16)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.black.setFill()
        // 居中一条 1pt 竖线，上下留 3pt
        NSRect(x: (size.width - 1) / 2, y: 3, width: 1, height: size.height - 6).fill()
        image.unlockFocus()
        image.isTemplate = true // 作为模板，由系统按菜单栏明暗自动着色
        return image
    }
}
