//
//  KauntaSekiBarView.swift
//  KauntaSeki
//
//  KauntaSeki Bar 的 SwiftUI 视图，采用 macOS Tahoe Liquid Glass 设计语言。
//

import SwiftUI
import AppKit

/// KauntaSeki Bar 主视图
///
/// 三种显示态：
/// 1. **未授权辅助功能**：显示权限请求引导。
/// 2. **已授权但无项目**：显示「未发现菜单栏项目」占位。
/// 3. **已授权且有项目**：每个项目渲染为图标，整条 Bar 共享同一块 Liquid Glass。
///    图标优先用 ScreenCaptureKit 抓到的真实像素，缺失时回退到属主 App 图标。
struct KauntaSekiBarView: View {

    @Environment(AppState.self) private var appState

    var body: some View {
        contentRow
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .fixedSize()
    }

    @ViewBuilder
    private var contentRow: some View {
        if !appState.permission.isTrusted {
            permissionPromptRow
        } else if appState.barItems.isEmpty {
            emptyRow
        } else {
            itemsRow
        }
    }

    // MARK: - 三种行视图

    private var permissionPromptRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)
            Text("KauntaSeki 需要「辅助功能」权限")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
            Button {
                if !appState.permission.requestPrompt() {
                    appState.permission.openSystemSettings()
                }
            } label: {
                Text("授权")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    private var emptyRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text("没有已隐藏的项目（用 ⌘ 拖到 ‹ 左侧并点 ‹ 收起）")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private var itemsRow: some View {
        // 间距收紧到 10pt:因为图标现在按原始宽高比展开,各自宽度参差不齐,
        // 过大的统一间距会让 Bar 显得空洞。
        let tint = templateTint
        let backgroundIsDark = appState.isBarBackgroundDark == true
        return HStack(spacing: 10) {
            ForEach(appState.barItems) { item in
                // 深色背景下，混色图标（如 iStat）改用「深色背景变体」（深色灰字提亮、彩色保留）
                let base = appState.itemImages[item.id]
                let image = (backgroundIsDark ? appState.itemDarkVariants[item.id] : nil) ?? base
                MenuBarItemButton(
                    item: item,
                    capturedImage: image,
                    templateTint: tint
                ) {
                    appState.performClick(on: item)
                }
            }
        }
    }

    /// 单色剪影 glyph 的着色：按采样到的背景亮度选浅/深；未采样到时退回随模式的 `.primary`
    private var templateTint: Color {
        switch appState.isBarBackgroundDark {
        case .some(true): return .white
        case .some(false): return .black
        case .none: return .primary
        }
    }
}

// MARK: - 图标渲染尺寸（纯函数，便于单元测试）

/// 捕获图标的最终渲染尺寸计算
enum MenuBarIconSizing {

    /// 真实点尺寸优先，超高才等比缩小、绝不放大。
    /// - 非法尺寸（0 / NaN / 无穷）回退到 `fallback` 边长的正方形。
    /// - 关键：渲染尺寸**取整到整点**。子像素尺寸（如 11.34pt）会让外层 `.glassEffect()`
    ///   在某些内容组合下布局测量不收敛、进入同步递归 → DesignLibrary 栈溢出
    ///   （EXC_BAD_ACCESS code=2）。整点尺寸消除该不收敛。
    static func renderSize(imageSize: CGSize, maxHeight: CGFloat, fallback: CGFloat) -> CGSize {
        let w = imageSize.width
        let h = imageSize.height
        guard w.isFinite, h.isFinite, w > 0, h > 0 else {
            return CGSize(width: fallback, height: fallback)
        }
        // 只缩小不放大：真实高度若已 ≤ maxHeight 则保持真实尺寸
        let targetH = min(h, maxHeight)
        let scale = targetH / h
        return CGSize(
            width: max(1, (w * scale).rounded()),
            height: max(1, targetH.rounded())
        )
    }
}

// MARK: - 单个菜单栏项目按钮

/// Bar 中的单个图标按钮
///
/// 设计要点：
/// - **以真实屏幕尺寸渲染，与系统菜单栏 1:1 等大**：捕获器已把 NSImage 的 `size`（逻辑点）
///   设为 glyph 在系统菜单栏上的真实点尺寸（由 AX `screenFrame` × 裁剪像素比例算得，
///   不依赖 `backingScaleFactor`）。直接按这个尺寸渲染即与原始菜单栏完全一致。
///   之前的实现让尺寸经由 SCK 帧 × 缩放因子换算，在「缩放分辨率」屏幕上把图标放大到了约 1.77×。
/// - **`maxIconHeight` 仅作安全钳制**：正常 glyph 都 ≤ 它；只有异常超高项才等比缩小，绝不放大。
/// - **尺寸全部显式给死**：在外层 Bar 的 `.fixedSize()` + `.glassEffect()` 上下文里，
///   让 SwiftUI 自己推断 `.aspectRatio(.fit) + .frame(height:)` 会触发 Liquid Glass
///   布局递归崩溃（DesignLibrary `EXC_BAD_ACCESS code=2`），所以两轴必须显式。
/// - **图标优先级**：SCK 真实像素 > 属主 App 图标 > SF Symbol 占位
/// - 悬停反馈用 Capsule 背景（适配可变宽度）；行高统一、图标垂直居中（同系统菜单栏）
private struct MenuBarItemButton: View {

    let item: MenuBarItem
    let capturedImage: NSImage?
    /// 单色剪影 glyph 的着色（由 Bar 背景亮度决定）
    let templateTint: Color
    let onTap: () -> Void

    @State private var isHovered: Bool = false

    /// 统一行高（同菜单栏厚度量级）；图标在此高度内垂直居中
    private let rowHeight: CGFloat = 22

    /// glyph 允许的最大高度（只用于「缩小过高的异常项」，正常 glyph 都低于它）
    private let maxIconHeight: CGFloat = 18

    /// 兜底图标（App 图标 / SF Symbol）的方形边长
    private let fallbackSize: CGFloat = 17

    /// 计算真实像素的最终渲染尺寸：真实点尺寸优先，超高才等比缩小
    /// `image.size` 已是 glyph 的真实屏幕点尺寸（见捕获器），这里只做安全钳制，绝不放大
    private func capturedRenderSize(_ image: NSImage) -> CGSize {
        MenuBarIconSizing.renderSize(
            imageSize: image.size,
            maxHeight: maxIconHeight,
            fallback: fallbackSize
        )
    }

    var body: some View {
        Button(action: onTap) {
            iconView
                .frame(height: rowHeight)          // 统一行高，glyph 居中
                .padding(.horizontal, 4)
                .background {
                    Capsule(style: .continuous)
                        .fill(.white.opacity(isHovered ? 0.18 : 0))
                }
                .scaleEffect(isHovered ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(helpText)
    }

    @ViewBuilder
    private var iconView: some View {
        if let captured = capturedImage,
           captured.size.width > 0, captured.size.height > 0 {
            let size = capturedRenderSize(captured)
            if captured.isTemplate {
                // 深色单色剪影：作为模板按外观重新着色（`.primary` 随浅/深色模式自适应），
                // 解决「隔离捕获恒为黑、深色背景看不清」。彩色图标与不透明徽章不走这条分支。
                Image(nsImage: captured)
                    .resizable()
                    .renderingMode(.template)
                    .frame(width: size.width, height: size.height)
                    .foregroundStyle(templateTint)
            } else {
                // 彩色 / 带不透明底：按真实像素渲染，两轴显式给死
                Image(nsImage: captured)
                    .resizable()
                    .frame(width: size.width, height: size.height)
            }
        } else if let fallback = item.displayImage {
            Image(nsImage: fallback)
                .resizable()
                .frame(width: fallbackSize, height: fallbackSize)
        } else {
            Image(systemName: "app.fill")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: fallbackSize, height: fallbackSize)
        }
    }

    private var helpText: String {
        if item.title.isEmpty {
            return item.ownerAppName
        } else {
            return "\(item.ownerAppName) — \(item.title)"
        }
    }
}
