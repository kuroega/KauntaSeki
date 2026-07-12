//
//  MenuBarItemScanner.swift
//  KauntaSeki
//
//  通过 Accessibility API 枚举所有运行中 App 的菜单栏状态项目，
//  并把「点击 Bar 图标」转换为对原始项目的真鼠标事件。
//

import AppKit
import ApplicationServices

/// 菜单栏项目扫描器
///
/// 设计要点：
/// - **无状态**：每次 `scan()` 都是一次完整快照；不持有 AXUIElement 跨调用，
///   因为 AX 元素跨调用可能失效（App 退出 / 状态项目重建）。
/// - **按需重查找**：模拟点击时通过 PID + 索引重新定位元素，避免悬空引用。
/// - **可见性过滤**：AXExtrasMenuBar 子元素**不等于**菜单栏可见项目。
///   例如 macOS 控制中心会把所有内部模块（Wi-Fi、蓝牙、AirDrop、Stage Manager…）
///   都暴露为子节点，多数实际只在控制中心弹窗内、菜单栏并不可见。这里以 frame
///   是否真实落在菜单栏区域作为「可见性」判据，过滤掉幽灵项目。
struct MenuBarItemScanner {

    /// 「视为菜单栏区域」的最大 Y 阈值（AX 坐标系，左上角为原点）
    /// 标准菜单栏 ~24pt，notch 机型 ~37pt，预留余量取 60。
    private static let menuBarYThreshold: CGFloat = 60

    // MARK: - 扫描

    /// 扫描所有 App 的状态菜单栏项目
    /// 必须在主线程调用（AX API 与 NSRunningApplication 的契约）
    @MainActor
    func scan() -> [MenuBarItem] {
        let apps = NSWorkspace.shared.runningApplications
        let ownBundleID = Bundle.main.bundleIdentifier
        var results: [MenuBarItem] = []

        for app in apps {
            // 跳过纯后台进程（无 UI、不可能注册状态项目）
            guard app.activationPolicy != .prohibited else { continue }

            // 跳过 KauntaSeki 自己的 MenuBarExtra：
            // - 它在 Bar 里出现会循环显示，没有意义；
            // - SwiftUI MenuBarExtra 的状态项窗口由系统 compositor 接管，
            //   也根本不在 `SCShareableContent.windows` 里，强行扫描注定抓不到真实像素。
            if let ownBundleID, app.bundleIdentifier == ownBundleID {
                continue
            }

            let items = scanApp(app)
            results.append(contentsOf: items)
        }

        // 个别 App 会给多个子项暴露相同的 kAXIdentifier，导致 ID 撞号；
        // 重复 ID 会破坏 SwiftUI ForEach 的 diff 与像素缓存的按 ID 索引，这里强制唯一
        return Self.deduplicateIDs(results)
    }

    /// 扫描单个 App 的状态项目
    @MainActor
    private func scanApp(_ app: NSRunningApplication) -> [MenuBarItem] {
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)

        // 关键属性 `AXExtrasMenuBar`：返回该 App 拥有的「右侧状态栏菜单容器」
        // - 常规菜单栏（File/Edit/View 等）走 `AXMenuBar`，跟我们要找的状态项目无关
        // - 该 App 没有状态项目时返回 nil
        guard let extrasBar = Self.axElement(appElement, attribute: "AXExtrasMenuBar") else {
            return []
        }

        let children = Self.axChildren(of: extrasBar)
        let appName = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        let bundleID = app.bundleIdentifier
        let appIcon = app.icon // 兜底图标；阶段 2 会被 ScreenCaptureKit 抓的真实像素替换

        var items: [MenuBarItem] = []
        for (index, child) in children.enumerated() {
            let frame = Self.axFrame(of: child) ?? .zero

            // ===== 可见性过滤 =====
            // 1) frame 必须有真实宽高（AX 给「幽灵」子节点的 frame 通常是 0×0）
            // 2) frame.minY 必须落在菜单栏区域（避免 Now Playing 等弹窗内子模块混进来）
            guard frame.width > 1, frame.height > 1 else { continue }
            guard frame.minY < Self.menuBarYThreshold else { continue }

            let title = Self.axString(child, attribute: kAXTitleAttribute as String) ?? ""
            let axIdentifier = Self.axString(child, attribute: kAXIdentifierAttribute as String)
            let description = Self.axString(child, attribute: kAXRoleDescriptionAttribute as String)

            let id = Self.makeItemID(
                bundleID: bundleID,
                axIdentifier: axIdentifier,
                pid: pid,
                index: index
            )
            let displayTitle = Self.makeDisplayTitle(
                title: title,
                axIdentifier: axIdentifier,
                roleDescription: description
            )

            items.append(MenuBarItem(
                id: id,
                ownerPID: pid,
                indexInOwner: index,
                ownerBundleID: bundleID,
                ownerAppName: appName,
                title: displayTitle,
                screenFrame: frame,
                displayImage: appIcon
            ))
        }

        return items
    }

    // MARK: - ID 与标题策略（纯函数，便于单元测试）

    /// ID 策略：若 AX 暴露了稳定的 `kAXIdentifier`（如 controlcenter 各模块均有），
    /// 用它构建 ID，跨重启更稳定；否则用 bundleID + 该 App 内的索引；连 bundleID 都没有时退到 PID。
    static func makeItemID(bundleID: String?, axIdentifier: String?, pid: pid_t, index: Int) -> String {
        if let axIdentifier, !axIdentifier.isEmpty, let bundleID {
            return "\(bundleID)::\(axIdentifier)"
        } else if let bundleID {
            return "\(bundleID)#\(index)"
        } else {
            return "pid:\(pid)#\(index)"
        }
    }

    /// 标题展示优先级：AXTitle > AXIdentifier > AXRoleDescription
    /// （用户看到的 tooltip 文案，越具体越好）
    static func makeDisplayTitle(title: String, axIdentifier: String?, roleDescription: String?) -> String {
        if !title.isEmpty {
            return title
        } else if let axIdentifier, !axIdentifier.isEmpty {
            return axIdentifier
        } else if let roleDescription, !roleDescription.isEmpty {
            return roleDescription
        } else {
            return ""
        }
    }

    /// ID 去重：对撞号的后来者追加 `~2`、`~3`… 序号。
    /// 同一会话内扫描顺序稳定，因此追加的后缀也稳定，不会导致像素缓存在两次扫描间失配。
    static func deduplicateIDs(_ items: [MenuBarItem]) -> [MenuBarItem] {
        var seen = Set<String>()
        var result: [MenuBarItem] = []
        result.reserveCapacity(items.count)
        for item in items {
            var uniqueID = item.id
            if seen.contains(uniqueID) {
                var n = 2
                while seen.contains("\(item.id)~\(n)") { n += 1 }
                uniqueID = "\(item.id)~\(n)"
            }
            seen.insert(uniqueID)
            if uniqueID == item.id {
                result.append(item)
            } else {
                result.append(MenuBarItem(
                    id: uniqueID,
                    ownerPID: item.ownerPID,
                    indexInOwner: item.indexInOwner,
                    ownerBundleID: item.ownerBundleID,
                    ownerAppName: item.ownerAppName,
                    title: item.title,
                    screenFrame: item.screenFrame,
                    displayImage: item.displayImage
                ))
            }
        }
        return result
    }

    // MARK: - 点击转发

    /// 让原始菜单栏项目响应一次点击。
    ///
    /// **不再使用 `AXUIElementPerformAction(kAXPressAction)`**：实测仅少数 App
    /// （如 Maccy / Rectangle / 系统输入法切换器）会响应它；大多数 App 的菜单栏
    /// 项目对 AXPress 静默无响应，因为它们的菜单弹出依赖原生 `leftMouseDown`。
    ///
    /// 这里直接通过 `CGEvent` 在原始位置投递 `leftMouseDown` + `leftMouseUp`，
    /// 对所有 App 通用（任何菜单栏项目本就响应鼠标）。
    ///
    /// 阶段 3：**已消除“光标瞬移”**。做法是「记录光标 → 合成点击 → 立刻把光标 warp 回原位」。
    /// 合成事件本身携带了目标坐标，菜单按状态项几何弹出（与光标位置无关），
    /// 因此把光标移回去不影响菜单显示，用户视角下光标“不动”。详见 `postCursorPreservingClick`。
    ///
    /// - Important: 调用前**必须**已获得辅助功能授权（否则 CGEvent 被系统拦截）
    @MainActor
    static func performClick(on item: MenuBarItem) {
        guard let element = resolveElement(for: item) else { return }

        // 现读现取 frame，应对项目在扫描后被移动（系统经常重排菜单栏）
        guard let frame = axFrame(of: element),
              frame.width > 0, frame.height > 0 else {
            return
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)

        postCursorPreservingClick(at: center)
    }

    /// 按需重新定位某个菜单栏项目的 AXUIElement（PID + 该 App 内索引）。
    /// 供点击转发与菜单镜像（`MenuMirror`）共用。
    @MainActor
    static func resolveElement(for item: MenuBarItem) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(item.ownerPID)
        guard let extrasBar = axElement(appElement, attribute: "AXExtrasMenuBar") else {
            return nil
        }
        let children = axChildren(of: extrasBar)
        guard item.indexInOwner < children.count else {
            // 项目集合在扫描后发生了变化，索引已越界。上层应在感知失败后触发 rescan
            return nil
        }
        return children[item.indexInOwner]
    }

    /// 在指定屏幕坐标点投递一次「按下 + 抬起」鼠标事件，**并保持用户可见光标不动**。
    ///
    /// 为什么能消除瞬移：
    /// - 合成的 `CGEvent` 自带 `mouseCursorPosition: point`，菜单栏项目据此在该坐标响应、
    ///   菜单按其自身几何弹出，**与光标实际位置无关**。
    /// - `.cghidEventTap` 注入会把硬件光标也拖到 `point`，于是 down/up 投递后立刻用
    ///   `CGWarpMouseCursorPosition` 把光标移回原位。warp 不产生事件、不触发 hover，
    ///   且发生在同一 runloop 内，用户几乎察觉不到位移。
    /// - warp 之后系统会短暂（~250ms）忽略真实鼠标移动，立即 `CGAssociateMouseAndMouseCursorPosition(1)`
    ///   重新关联，消除“黏滞感”。
    /// - **迟到的瞬移**：部分 App（如远程控制类 `UU远程`）会在**处理完点击后**再把光标移到点击点，
    ///   这发生在我们的同步 warp 之后。故再安排一次**延迟校正 warp**——且仅当光标确实“迟到地”
    ///   停在了点击点附近才拉回（否则会和用户自己的移动打架）。
    ///
    /// 坐标系：CGEvent / AX / `CGEvent(source:).location` 均为左上角原点，与 NSScreen 相反。
    private static func postCursorPreservingClick(at point: CGPoint) {
        let source = CGEventSource(stateID: .hidSystemState)

        // 记录点击前的真实光标位置（全局坐标，左上原点）
        let savedLocation = CGEvent(source: nil)?.location

        // mouseDown：菜单栏项目通常在 mouseDown 即展开菜单
        if let down = CGEvent(
            mouseEventSource: source,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ) {
            down.post(tap: .cghidEventTap)
        }

        // mouseUp：紧跟 mouseDown 投递；菜单栏菜单的可见性由系统接管，
        // 这一对 down/up 等效于一次完整点击，不会立即关闭刚弹出的菜单
        if let up = CGEvent(
            mouseEventSource: source,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) {
            up.post(tap: .cghidEventTap)
        }

        guard let savedLocation else { return }

        // 立刻把光标移回原位 —— 对绝大多数 App 这一步就消除了瞬移
        restoreCursor(to: savedLocation)

        // 延迟校正：处理“迟到的瞬移”。两个时点覆盖不同 App 的处理时机。
        // 仅当光标当前确实停在点击点附近（= 被 App 拽过去了）才拉回，避免干扰用户自己的移动。
        for delay in [0.05, 0.13] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard let current = CGEvent(source: nil)?.location else { return }
                if hypot(current.x - point.x, current.y - point.y) < 8 {
                    restoreCursor(to: savedLocation)
                }
            }
        }
    }

    /// 把光标 warp 回指定位置并立即重新关联，消除 warp 后的“黏滞”
    private static func restoreCursor(to location: CGPoint) {
        CGWarpMouseCursorPosition(location)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    // MARK: - AX 工具方法（私有，仅在本文件内使用）

    /// 读取某个 AX 元素的 AXUIElement 类型属性
    private static func axElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var raw: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &raw)
        // 先验证 CFTypeID 再转换：个别实现有缺陷的 App 会在 AX 属性里返回错误类型，
        // 直接 force-cast 会让我们随对方的 bug 一起崩溃
        guard result == .success, let raw,
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    /// 读取子元素列表
    private static func axChildren(of element: AXUIElement) -> [AXUIElement] {
        var raw: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            element,
            kAXChildrenAttribute as CFString,
            &raw
        )
        guard result == .success, let array = raw as? [AXUIElement] else { return [] }
        return array
    }

    /// 读取字符串类型属性
    private static func axString(_ element: AXUIElement, attribute: String) -> String? {
        var raw: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &raw)
        return raw as? String
    }

    /// 读取元素的屏幕坐标系 frame（位置 + 尺寸）
    /// AX 的坐标系以**左上角为原点**，与 CGEvent 一致，与 NSScreen 相反
    ///
    /// 位置或尺寸任一读不到（或返回了非 AXValue 的异常类型）时返回 `nil`，
    /// 不再拼出一个「半真半假」的 rect——调用方对 nil 已有兜底。
    private static func axFrame(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue)
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue)

        var position = CGPoint.zero
        var size = CGSize.zero
        guard let positionValue, CFGetTypeID(positionValue) == AXValueGetTypeID(),
              AXValueGetValue((positionValue as! AXValue), .cgPoint, &position),
              let sizeValue, CFGetTypeID(sizeValue) == AXValueGetTypeID(),
              AXValueGetValue((sizeValue as! AXValue), .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }
}
