<div align="center">

<img src="docs/app-icon.svg" width="120" alt="KauntaSeki 图标：圆相与吧台上的三个座位">

# KauntaSeki

**菜单栏下面的第二行。被挤出去的图标，在这儿有个座位。**

[English](README.md) · 简体中文

[![macOS](https://img.shields.io/badge/macOS-26.4%2B-blue?logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![UI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-8A2BE2)](https://developer.apple.com/design/)
[![API](https://img.shields.io/badge/100%25-Public%20API-2ea44f)](#代价)
[![Tests](https://img.shields.io/badge/Swift%20Testing-55%20cases-success)](#测试)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue)](LICENSE)

<img src="docs/demo.svg" alt="KauntaSeki 演示：点击 ‹ 收起菜单栏图标，第二行玻璃条展示真实图标，点击图标菜单就地弹出" width="840">

<sub>示意动画，12 秒循环。收起，展开，菜单就地弹出。</sub>

</div>

---

## 这是什么

KauntaSeki 是 macOS Tahoe 上的 Bartender 替代品。它不许诺整理你的数字生活，只做一件事：把你藏起来的菜单栏图标，放到菜单栏正下方的一条玻璃上——原样，可点。

它做的事：

- 被隐藏的项目显示在第二行玻璃条上，与系统菜单栏 1:1 等大。
- 图标是 ScreenCaptureKit 逐窗捕获的真实像素，不拿属主 App 图标凑数。
- 点击 Bar 里的图标，原始菜单镜像到点击处弹出，选中后转发回真实菜单执行。
- 隐藏用 macOS 原生的 ⌘ 拖拽划界，点 `‹` 收起，状态跨重启。
- 点击转发不动你的光标。合成事件落点，光标原地不动。
- 图标着色看的是 Bar 背后屏幕的实测亮度，不是猜深浅色模式。
- 没有第三方依赖。

## 它怎么做到

没有黑魔法。三件事，全是公开 API。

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
        MIRROR["MenuMirror<br/>AX 读取菜单，原生 NSMenu 镜像弹出"]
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

一，发现。`AXExtrasMenuBar` 枚举每个 App 的状态项，拿 frame 判断可见性，滤掉幽灵节点。

二，隐藏。一枚自己的 `NSStatusItem` 把长度撑到 10,000pt。状态项右对齐排布，它左边的一切被顶出屏幕左缘。与 Ice、Hidden Bar 同源，没有注入。

三，呈现与转发。SCK 按窗口捕获，像素自带 alpha。点击时用 AX 读出真实菜单的结构，建一个原生 `NSMenu` 在点击处弹出，选中后按索引路径回真实菜单执行。

## 代价

Bartender 的无缝体验是私有 API 换来的。私有 API 的价钱写在标签背面：注入、随 macOS 大版本崩、苹果不欠你任何承诺。

这个项目不付这个价钱。于是隐藏靠 ⌘ 拖拽划界而不是拖进 Bar，镜像遇到个别 App 会退化成原位弹出。体验打了折。折价换来的东西也摆在桌面上：不注入，不赌苹果不改，一直发得出去。

| | Bartender | Ice / Hidden Bar | KauntaSeki |
|---|---|---|---|
| 隐藏机制 | 私有 API 搬移项目 | 撑开器 | 撑开器 |
| 菜单弹出位置 | 私有 SkyLight 搬移窗口 | 原位 | AX 镜像到 Bar 图标处 |
| 图标呈现 | 私有合成 | 无二级 Bar | SCK 真实像素二级 Bar |
| 大版本升级风险 | 高 | 低 | 低 |

一切以时间、地点、条件为转移。私有 API 赌的是条件不变，公开 API 认的是条件会变。各是各的因果。

## 开始用

| | |
|---|---|
| 系统 | macOS 26.4 及以上 |
| 工具链 | Xcode 26.5 / Swift 6 |

```bash
git clone https://github.com/kuroega/KauntaSeki.git
cd KauntaSeki
xcodebuild build -project KauntaSeki.xcodeproj -scheme KauntaSeki -configuration Release
```

自己编译，签名用的是作者的 Team。换成你自己的：Xcode 里 Signing & Capabilities 选你的 Team，或者命令行末尾加 `DEVELOPMENT_TEAM=<你的 Team ID>`。

或者从 [Releases](https://github.com/kuroega/KauntaSeki/releases) 下载 DMG。Developer ID 签名，经 Apple 公证，Gatekeeper 放行。拖进「应用程序」，双击就开。

两个权限，各管各的。

| 权限 | 换来什么 | 不给会怎样 |
|---|---|---|
| 辅助功能 | 枚举状态项、转发点击、读菜单 | 核心功能没有 |
| 屏幕录制 | 真实像素 | 退回属主 App 图标 |

不给就没有，给了就有，没有中间态。屏幕录制首次授权后要重启 App——TCC 在进程启动时取权限快照，这是系统的规矩，不是这个 App 的脾气。

## 怎么用

| 操作 | 效果 |
|---|---|
| ⌘ 拖拽图标到 `\|` 左侧 | 划入「可隐藏」区 |
| 点 `‹` | 收起或放出 `\|` 左侧的图标 |
| 左键点 KauntaSeki 图标 | 开关第二行 Bar |
| 右键点 KauntaSeki 图标 | 选项菜单 |
| 点 Bar 里的图标 | 原菜单在该图标处弹出 |

隐藏状态、`|` 与 `‹` 的位置，跨重启自动恢复。

## 结构

```
KauntaSeki/
├── State/            全局状态、数据模型、隐藏判定、偏好持久化
├── Accessibility/    AX 扫描、点击转发、菜单镜像、权限
├── Capture/          SCK 捕获、透明边裁剪、模板与混色判定、背景亮度
├── Hiding/           撑开器与箭头
├── Bar/              玻璃面板（NSPanel + SwiftUI）
└── MenuBar/          KauntaSeki 自己的菜单栏图标
```

踩过的坑写在源码注释里：SCK 缩放分辨率的像素点换算、glassEffect 子像素尺寸的布局递归崩溃、AX 搜索的防卡死、迟到的光标瞬移。坑不写下来，下一个人还要再掉一次。

## 测试

```bash
xcodebuild test -project KauntaSeki.xcodeproj -scheme KauntaSeki -destination 'platform=macOS'
```

55 个用例，纯逻辑，不碰任何 TCC 权限，CI 直接跑。测试不证明没有 bug，只把已经弄懂的规律钉住，防止明天忘了。

## 路线图

- [x] Stage 1 — AX 发现与点击转发
- [x] Stage 2 — SCK 真实像素
- [x] Stage 3 — 拖拽式隐藏、菜单镜像、光标保持、自适应着色
- [ ] Stage 4 — 逐项目配置（系统菜单栏、Bar、隐藏，三态）

## 界限

这些不是待修的缺陷，是上面那笔交易的找零。

- 隐藏的项目在屏幕外，SCK 抓不到。显示可见期间的缓存，缓存没有就退回属主图标。
- 菜单镜像只认菜单。弹 popover 或自绘窗口的项目，回原位触发。
- 子菜单多为懒加载，镜像常常只有顶层完整。
- 多屏不同缩放比时，像素点换算共用一个系数。

## 许可

[GPL-3.0](LICENSE)。可以用，可以改，可以分发；衍生作品必须以同样的许可开源。条件先摆在桌面上，省得后面扯。

---

<div align="center">
<sub>名字来自日语カウンター席，吧台席。图标上那个圆相留了一个缺口——软件同理，圆满没有，能用是本分。</sub>
</div>
