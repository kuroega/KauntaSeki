//
//  BarItemsFilter.swift
//  KauntaSeki
//
//  「哪些项目进 Bar」的纯函数判定：被撑开器顶出所有屏幕之外的项目。
//

import CoreGraphics
import Foundation

/// Bar 项目过滤器（纯函数，便于单元测试）
///
/// 判据：被撑开器（10,000pt）顶出后，项目会被推到**所有屏幕的 X 范围之外**（远超最左屏幕左缘）。
///
/// 早期实现用 `minX < 0` 判断，有两个问题：
/// 1. 「副屏摆在主屏左侧」的多显示器布局下会误判——左侧副屏上一切坐标本来就是负的，
///    其菜单栏项目明明可见却全被当成「已隐藏」塞进 Bar。
/// 2. Bar 内顺序跟随扫描（App 枚举）顺序，与菜单栏实际的左右顺序无关。
///
/// 现在改为「与任一屏幕的 X 区间都不相交」+ 按 `minX` 排序。被顶出的项目整体平移、
/// 相对顺序不变，因此排序结果与原菜单栏从左到右的顺序一致。
/// X 区间在 AX（左上原点）与 AppKit（左下原点）两种坐标系下数值相同，无需 Y 翻转。
enum BarItemsFilter {

    /// 从全部扫描项目中选出「已被顶出屏幕」的项目，并按原菜单栏左右顺序排序。
    /// - Parameters:
    ///   - items: 本次扫描得到的全部菜单栏项目
    ///   - screenXIntervals: 所有屏幕的 X 区间（`minX ..< maxX`，全局坐标）
    /// - Returns: 应显示在 Bar 中的项目（顺序 = 原菜单栏从左到右）
    static func hiddenItems(
        in items: [MenuBarItem],
        screenXIntervals: [Range<CGFloat>]
    ) -> [MenuBarItem] {
        // 极端防御：拿不到任何屏幕信息时退回旧判据，避免把全部项目都当成已隐藏
        guard !screenXIntervals.isEmpty else {
            return items
                .filter { $0.screenFrame.minX < 0 }
                .sorted { $0.screenFrame.minX < $1.screenFrame.minX }
        }
        return items
            .filter { item in
                let frame = item.screenFrame
                // 与任一屏幕 X 区间相交（哪怕部分可见）即视为「在屏幕上」
                return !screenXIntervals.contains { interval in
                    frame.maxX > interval.lowerBound && frame.minX < interval.upperBound
                }
            }
            .sorted { $0.screenFrame.minX < $1.screenFrame.minX }
    }
}
