//
//  MenuMirror.swift
//  KauntaSeki
//
//  把原始菜单栏项目的菜单「镜像」到 KauntaSeki Bar 图标处弹出（Bartender 式体验，纯公开 API）。
//

import AppKit
import ApplicationServices

/// 菜单镜像器
///
/// ## 目标
/// 点击 Bar 里的图标时，让菜单在**该图标位置**弹出，而不是在顶部原始项目处。
///
/// ## 原理（全程公开 Accessibility API，无私有 API）
/// 1. 用 AX 读出原始项目的菜单结构（标题 / 启用 / 勾选 / 分隔符 / 子菜单）。
/// 2. 用读到的结构构建一个**原生 NSMenu**，在 Bar 图标处（= 点击点，光标不动所以就在图标上）弹出。
/// 3. 用户选中后，再用 AX 在真实菜单里 `AXPress` 对应项，触发真实动作。
///
/// ## 关键设计：找不到/读不了时「就地留在顶部」而非再点一次
/// 读取菜单可能需要先 `AXPress` 打开它（菜单弹在顶部）。若随后仍无法镜像，**绝不能**再投递一次
/// 点击去打开——那会落在已打开的菜单上把它**关掉**（表现为「弹出后立刻消失」）。因此读取失败时
/// 返回 `.leftOpenAtTop`，让真实菜单留在顶部可用，调用方不再补点击。
@MainActor
final class MenuMirror {

    /// 一次镜像的结果
    enum Outcome {
        /// 已在 Bar 图标处弹出镜像菜单
        case mirrored
        /// 无法镜像，但读取时已把真实菜单打开在顶部——留着它，调用方**不要**再点击
        case leftOpenAtTop
        /// 完全没处理（连元素都没解析到）——调用方可回退到顶部点击
        case unavailable
    }

    /// 镜像菜单里被选中项的索引路径（popUp 模态跟踪期间由 action 记录，结束后转发）
    private var selectedIndexPath: [Int]?

    // MARK: - 公共 API

    /// 为 `item` 在 `screenLocation`（屏幕坐标，左下原点）弹出镜像菜单。
    func present(for item: MenuBarItem, at screenLocation: CGPoint) async -> Outcome {
        guard let statusElement = MenuBarItemScanner.resolveElement(for: item) else {
            return .unavailable
        }

        let located = await locatePopulatedMenu(statusElement: statusElement, pid: item.ownerPID)
        guard let menuElement = located.menu else {
            // 走到这里说明闭合态读不到、于是 AXPress 打开过——菜单很可能正显示在顶部，留着它。
            return .leftOpenAtTop
        }

        let nodes = readMenu(menuElement, basePath: [])
        if located.didOpen { close(menuElement) } // 读完先关掉真实菜单，避免和镜像菜单同时出现

        guard nodes.contains(where: { !$0.isSeparator }) else {
            return located.didOpen ? .leftOpenAtTop : .unavailable
        }

        let menu = buildMenu(from: nodes)
        selectedIndexPath = nil
        // 在点击点弹出（光标没动，就落在 Bar 图标上）。popUp 为模态，返回即菜单已关闭。
        menu.popUp(positioning: nil, at: screenLocation, in: nil)

        if let path = selectedIndexPath {
            await forward(item: item, indexPath: path)
        }
        return .mirrored
    }

    // MARK: - 菜单结构模型

    private struct MenuNode {
        let title: String
        let isSeparator: Bool
        let isEnabled: Bool
        let isChecked: Bool
        /// 从根菜单到本项的子节点索引路径（含分隔符计数，保证转发时重新导航一致）
        let indexPath: [Int]
        let children: [MenuNode]
    }

    // MARK: - 定位菜单

    /// 定位项目已填充的菜单。先尝试「不打开就读」，否则 `AXPress` 打开后轮询。
    /// - Returns: `didOpen` 表示是我们打开的（需调用方关闭 / 留在顶部）。
    private func locatePopulatedMenu(statusElement: AXUIElement, pid: pid_t) async -> (menu: AXUIElement?, didOpen: Bool) {
        if let menu = findPopulatedMenu(statusElement: statusElement, pid: pid) {
            return (menu, false)
        }
        perform(statusElement, action: kAXPressAction as String)
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(20))
            if let menu = findPopulatedMenu(statusElement: statusElement, pid: pid) {
                return (menu, true)
            }
        }
        return (nil, false)
    }

    /// 在「状态项」与「AXApplication」子树里**广度优先、严格设限**地找一个已填充的 AXMenu。
    ///
    /// 防卡死设计（曾因深递归卡住 Rectangle/Maccy，故这版处处设限）：
    /// - **广度优先**：先查浅层（直接子节点常就是菜单），命中即返回，不会先一头扎进某个大窗口子树。
    /// - **不下钻窗口**：跳过 AXWindow 等大子树——状态项菜单不会嵌在文档窗口里。
    /// - **节点数 + 墙钟双上限**：最多 `maxNodes` 个、最多 ~0.5s，到点即止。
    /// - **缩短 AX 消息超时**：目标 App 处于菜单模态时，单次跨进程调用最多阻塞 ~0.3s 而非默认数秒。
    private func findPopulatedMenu(statusElement: AXUIElement, pid: pid_t) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        // 限制单次消息超时，避免被模态中的 App 卡住主线程
        AXUIElementSetMessagingTimeout(appElement, 0.3)
        AXUIElementSetMessagingTimeout(statusElement, 0.3)

        let deadline = Date().addingTimeInterval(0.5)
        let maxDepth = 3
        let maxNodes = 120

        var queue: [(element: AXUIElement, depth: Int)] = [(statusElement, 0), (appElement, 0)]
        var visited = 0
        var head = 0
        while head < queue.count {
            if visited >= maxNodes || Date() > deadline { break }
            let (element, depth) = queue[head]
            head += 1
            for child in axChildren(element) {
                visited += 1
                if visited >= maxNodes || Date() > deadline { break }
                let role = axString(child, kAXRoleAttribute as String) ?? ""
                if role == "AXMenu", !axChildren(child).isEmpty {
                    return child
                }
                // 控制广度优先深度，且不钻进窗口等大子树
                if depth + 1 < maxDepth, role != "AXWindow" {
                    queue.append((child, depth + 1))
                }
            }
        }
        return nil
    }

    // MARK: - 读取

    private func readMenu(_ menu: AXUIElement, basePath: [Int]) -> [MenuNode] {
        let items = axChildren(menu)
        var nodes: [MenuNode] = []
        for (index, menuItem) in items.enumerated() {
            let title = axString(menuItem, kAXTitleAttribute as String) ?? ""
            let enabled = axBool(menuItem, kAXEnabledAttribute as String) ?? true
            let mark = axString(menuItem, "AXMenuItemMarkChar") ?? ""
            let path = basePath + [index]

            // 子菜单：菜单项下若挂着 AXMenu（直接子节点）。常为懒加载，读到的子项可能为空。
            var children: [MenuNode] = []
            if let submenu = directMenuChild(of: menuItem) {
                children = readMenu(submenu, basePath: path)
            }

            // 分隔符：空标题且无子项（图标-only 项极少见，可接受误判风险）
            let isSeparator = Self.isSeparatorNode(title: title, hasChildren: !children.isEmpty)

            nodes.append(MenuNode(
                title: title,
                isSeparator: isSeparator,
                isEnabled: enabled,
                isChecked: !mark.isEmpty,
                indexPath: path,
                children: children
            ))
        }
        return nodes
    }

    // MARK: - 构建 NSMenu

    private func buildMenu(from nodes: [MenuNode]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for node in nodes {
            if node.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: node.title, action: nil, keyEquivalent: "")
            item.isEnabled = node.isEnabled
            item.state = node.isChecked ? .on : .off
            if node.children.isEmpty {
                item.target = self
                item.action = #selector(handleSelection(_:))
                item.representedObject = node.indexPath
            } else {
                item.submenu = buildMenu(from: node.children)
            }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func handleSelection(_ sender: NSMenuItem) {
        selectedIndexPath = sender.representedObject as? [Int]
    }

    /// 分隔符判定（纯函数，便于单元测试）：空标题且无子菜单
    static func isSeparatorNode(title: String, hasChildren: Bool) -> Bool {
        title.isEmpty && !hasChildren
    }

    // MARK: - 转发

    /// 重新定位真实菜单、按索引路径导航并 `AXPress` 目标项（触发动作 + 关闭菜单）。
    private func forward(item: MenuBarItem, indexPath: [Int]) async {
        guard !indexPath.isEmpty,
              let statusElement = MenuBarItemScanner.resolveElement(for: item) else { return }

        let located = await locatePopulatedMenu(statusElement: statusElement, pid: item.ownerPID)
        guard var currentMenu = located.menu else { return }

        for (depth, childIndex) in indexPath.enumerated() {
            let items = axChildren(currentMenu)
            guard childIndex < items.count else { close(currentMenu); return }
            let menuItem = items[childIndex]

            if depth == indexPath.count - 1 {
                perform(menuItem, action: kAXPressAction as String)
                return
            }

            // 中间层：展开子菜单后继续向下
            perform(menuItem, action: kAXPressAction as String)
            var submenu: AXUIElement?
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(20))
                if let s = directMenuChild(of: menuItem) { submenu = s; break }
            }
            guard let submenu else { close(currentMenu); return }
            currentMenu = submenu
        }
    }

    // MARK: - AX 工具（自包含，避免与 Scanner 耦合）

    /// 元素的直接子节点里角色为 `AXMenu` 的那个（用于子菜单检测）
    private func directMenuChild(of element: AXUIElement) -> AXUIElement? {
        axChildren(element).first { axString($0, kAXRoleAttribute as String) == "AXMenu" }
    }

    private func axChildren(_ element: AXUIElement) -> [AXUIElement] {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw) == .success,
              let array = raw as? [AXUIElement] else { return [] }
        return array
    }

    private func axString(_ element: AXUIElement, _ attribute: String) -> String? {
        var raw: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &raw)
        return raw as? String
    }

    private func axBool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var raw: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &raw)
        return raw as? Bool
    }

    private func perform(_ element: AXUIElement, action: String) {
        AXUIElementPerformAction(element, action as CFString)
    }

    private func close(_ menu: AXUIElement) {
        perform(menu, action: kAXCancelAction as String)
    }
}
