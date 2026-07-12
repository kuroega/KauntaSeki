<div align="center">

# KauntaSeki

**カウンター席 — 给每个被挤出菜单栏的图标，一个自己的吧台座位。**

macOS Tahoe 上极轻量的 Bartender 替代品：一条悬浮在菜单栏正下方的 Liquid Glass 第二行，
收纳被你藏起来的菜单栏图标 —— 全程只用公开 API。

[![macOS](https://img.shields.io/badge/macOS-26.4%2B-blue?logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![UI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-8A2BE2)](https://developer.apple.com/design/)
[![API](https://img.shields.io/badge/100%25-Public%20API-2ea44f)](#设计原则为什么坚持公开-api)
[![Tests](https://img.shields.io/badge/Swift%20Testing-55%20cases-success)](#测试)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue)](LICENSE)

<img src="docs/demo.svg" alt="KauntaSeki 演示：点击 ‹ 收起菜单栏图标 → 第二行 Liquid Glass Bar 展示真实图标 → 点击图标菜单就地镜像弹出" width="840">

<sub>▲ 示意动画（12s 循环）：收起 → Bar 展开 → 菜单就地镜像弹出</sub>

</div>

---

## ✨ 特性

- **第二行菜单栏** — 点击菜单栏图标，被隐藏的项目以真实像素浮现在菜单栏正下方的玻璃条上，与系统菜单栏 1:1 等大。
- **真实图标，不是替身** — ScreenCaptureKit 逐窗捕获每个状态项的真实像素（自动裁掉透明留白），而非用属主 App 图标凑数。
- **点击即弹菜单，就在 Bar 上** — 点击 Bar 里的图标，原始项目的菜单被「镜像」到点击处弹出（Bartender 式体验），选中后转发给真实菜单执行。
- **拖拽式隐藏** — 用 macOS 原生的 ⌘ 拖拽把图标拖到分隔线 `|` 左侧，点箭头 `‹` 一键收起 / 展开；隐藏状态跨重启记忆。
- **光标不瞬移** — 点击转发用「合成事件 + 立即 warp 回原位」消除光标跳变，用户视角下光标纹丝不动。
- **背景自适应着色** — 采样 Bar 背后屏幕的实际亮度（而非只看深/浅色模式），单色图标自动选黑/白，混色图标（如 iStat）逐像素生成深色背景变体。
- **无第三方依赖** — 纯 SwiftUI / AppKit / ApplicationServices / ScreenCaptureKit 手写。

## 🔍 工作原理

三个公开 API 的组合拳：

```mermaid
flowchart TB
    subgraph 系统菜单栏
        OTHER["其它 App 的状态项"]
        EXP["撑开器 |（长度可变）"]
        CHEV["箭头 ‹（点击切换）"]
    end

    subgraph KauntaSeki
        SCAN["MenuBarItemScanner<br/>Accessibility 枚举所有状态项"]
        CAP["MenuBarItemCapturer<br/>ScreenCaptureKit 逐窗捕获真实像素"]
        HIDE["MenuBarHidingController<br/>撑开器把左侧项目顶出屏幕"]
        STATE["AppState<br/>全局状态"]
        BAR["KauntaSeki Bar<br/>Liquid Glass 悬浮面板"]
        MIRROR["MenuMirror<br/>AX 读取菜单 → 原生 NSMenu 镜像弹出"]
        LUMA["BackgroundLuminanceSampler<br/>采样 Bar 背后亮度"]
    end

    SCAN --> STATE
    CAP --> STATE
    LUMA --> STATE
    STATE --> BAR
    HIDE -. "length = 10000" .-> EXP
    EXP -. 顶出屏幕左缘 .-> OTHER
    BAR -- 点击图标 --> MIRROR
    MIRROR -- AXPress 转发 --> OTHER
```

1. **发现**：`AXExtrasMenuBar` 枚举每个 App 的状态项（含 frame、标题），按「是否落在菜单栏区域」过滤幽灵节点。
2. **隐藏**：Ice / Hidden Bar 同源的「撑开器」方案 —— 我们自己的一枚 `NSStatusItem` 把长度撑到 10,000pt，
   状态项右对齐排布，于是它**左侧**的所有项目被整体顶出屏幕左缘。没有注入、没有私有布局接口。
3. **呈现与转发**：SCK 按窗口捕获真实像素（背景自带 alpha）；点击 Bar 图标时用 AX 读出真实菜单结构，
   构建原生 `NSMenu` 在点击处弹出，选中后按索引路径导航回真实菜单 `AXPress` 执行。

## 🚀 快速开始

### 要求

| | |
|---|---|
| 系统 | macOS 26.4+（Tahoe，Liquid Glass 依赖） |
| 工具链 | Xcode 26.5+ / Swift 6 |
| 权限 | 辅助功能（必需）+ 屏幕录制（可选，用于真实像素） |

### 构建

```bash
git clone https://github.com/kuroega/KauntaSeki.git
cd KauntaSeki
xcodebuild build -project KauntaSeki.xcodeproj -scheme KauntaSeki -configuration Release
```

或直接用 Xcode 打开 `KauntaSeki.xcodeproj` → Run。

### 首次运行的两个权限

| 权限 | 用途 | 不给会怎样 |
|---|---|---|
| **辅助功能** | 枚举其它 App 的状态项、转发点击、镜像菜单 | 核心功能不可用（Bar 会引导授权） |
| **屏幕录制** | 捕获状态项的真实像素 | 降级显示属主 App 图标 |

> ⚠️ 屏幕录制权限**首次开启后需重启 KauntaSeki** —— TCC 在进程启动时快照权限，运行中授权对当前进程不生效。

## 📖 使用

| 操作 | 效果 |
|---|---|
| **⌘ 拖拽**菜单栏图标到 `\|` 左侧 | 标记为「可隐藏」（macOS 原生拖拽，无需学习成本） |
| 点击箭头 **`‹`** | 收起 / 展开 `\|` 左侧的所有图标 |
| **左键**点击 KauntaSeki 图标 | 显示 / 隐藏第二行 Bar |
| **右键**点击 KauntaSeki 图标 | 选项菜单（隐藏开关、权限、重新扫描、退出） |
| 点击 **Bar 里的图标** | 原始项目的菜单在该图标处镜像弹出 |

隐藏 / 显示状态、`|` 与 `‹` 的位置都会跨重启自动恢复。

## 🏗 架构

```
KauntaSeki/
├── State/            # AppState（全局状态）、MenuBarItem 模型、
│                     # BarItemsFilter（隐藏判定）、HidingPreferences（持久化）
├── Accessibility/    # AX 扫描、点击转发（光标保持）、菜单镜像、权限
├── Capture/          # SCK 逐窗捕获、透明边裁剪、模板/混色判定、背景亮度采样
├── Hiding/           # 撑开器 + 箭头（拖拽式隐藏）
├── Bar/              # Liquid Glass 面板（NSPanel + SwiftUI）
└── MenuBar/          # KauntaSeki 自己的菜单栏图标（左键切换 / 右键菜单）
```

关键实现细节都写在源码注释里（中文），包括若干踩坑记录：
SCK 缩放分辨率下的像素/点自校准、`.glassEffect()` 子像素尺寸布局递归崩溃、
AX 广度优先搜索的防卡死四件套、迟到的光标瞬移校正等。

## 🧪 测试

```bash
xcodebuild test -project KauntaSeki.xcodeproj -scheme KauntaSeki -destination 'platform=macOS'
```

55 个 Swift Testing 用例，全部是纯逻辑测试（合成位图驱动），**不需要任何 TCC 权限**，CI 可直接跑：
隐藏判定（含多显示器回归）、扫描 ID 策略与去重、透明边裁剪、模板/混色图标判定、
深色变体逐像素验证、亮度公式、偏好持久化等。

## 🧭 设计原则：为什么坚持公开 API

| | Bartender | Ice / Hidden Bar | KauntaSeki |
|---|---|---|---|
| 隐藏机制 | 私有 API 直接搬移项目 | 撑开器 | 撑开器 |
| 菜单弹出位置 | 私有 SkyLight 搬移窗口 | 原位 | **AX 镜像到 Bar 图标处** |
| 图标呈现 | 私有合成 | 无二级 Bar | **SCK 真实像素二级 Bar** |
| macOS 大版本升级风险 | 高 | 低 | 低 |

代价是明确的：隐藏靠「⌘ 拖到分隔线左侧」而非直接拖进 Bar，菜单镜像对个别 App 会退化为顶部弹出。
换来的是：不注入、不随 macOS 大版本崩、可分发。

## 🗺 路线图

- [x] **Stage 1** — AX 发现 + 点击转发
- [x] **Stage 2** — SCK 真实像素捕获
- [x] **Stage 3** — 拖拽式隐藏 + 菜单镜像 + 光标保持 + 自适应着色
- [ ] **Stage 4** — 逐项目配置 UI（系统菜单栏 / KauntaSeki Bar / 完全隐藏 三态）

## ⚠️ 已知限制

- 被隐藏的项目在屏幕外，SCK 抓不到 —— Bar 显示「可见期间缓存的像素」，缓存缺失时回退属主 App 图标。
- 菜单镜像只覆盖菜单型状态项；弹出 popover / 自绘窗口的项目会回退为在原位触发。
- 子菜单多为懒加载，镜像菜单可能只有顶层完整。
- 单屏假设：跨多屏幕（不同缩放比）的像素/点换算取同一 K。

## 📄 许可

本项目以 [GNU General Public License v3.0](LICENSE) 发布。
你可以自由使用、修改与分发，但衍生作品必须以相同许可开源。

---

<div align="center">
<sub>名字来自日语 <b>カウンター席</b>（吧台席）—— 被藏起来的图标们，在吧台后排也该有个座位。</sub>
</div>
