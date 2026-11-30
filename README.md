<div align="center">

<img src="docs/app-icon.svg" width="120" alt="KauntaSeki icon: an ensō and three seats at a bar counter">

# KauntaSeki

**A second row beneath the menu bar. The icons that got pushed out have a seat here.**

English · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-26.4%2B-blue?logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![UI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-8A2BE2)](https://developer.apple.com/design/)
[![API](https://img.shields.io/badge/100%25-Public%20API-2ea44f)](#the-cost)
[![Tests](https://img.shields.io/badge/Swift%20Testing-55%20cases-success)](#tests)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue)](LICENSE)

<img src="docs/demo.svg" alt="KauntaSeki demo: click ‹ to collapse menu bar icons; a glass strip below shows the real icons; clicking one opens its menu in place" width="840">

<sub>Illustrative animation, 12-second loop. Collapse, expand, menu opens in place.</sub>

</div>

---

## What it is

KauntaSeki is a Bartender alternative for macOS Tahoe. It does not promise to organize your digital life. It does one thing: it takes the menu bar icons you hid and puts them on a strip of glass directly below the menu bar — as they are, clickable.

What it does:

- Hidden items appear on a second-row glass bar, at 1:1 size with the system menu bar.
- Icons are real pixels captured per window with ScreenCaptureKit, not the owning app's icon standing in.
- Click an icon in the Bar and its original menu is mirrored at the click point; your choice is forwarded back to the real menu.
- Hiding uses macOS's native ⌘-drag to set the boundary. Click `‹` to collapse. State survives restarts.
- Click forwarding leaves your cursor alone. The synthetic event lands; the pointer stays put.
- Icon tinting follows the measured brightness of the screen behind the Bar, not a guess from light or dark mode.
- No third-party dependencies.

## How it works

No magic. Three things, all public API.

```mermaid
flowchart TB
    subgraph MENUBAR["System menu bar"]
        OTHER["Other apps' status items"]
        EXP["Expander | (variable length)"]
        CHEV["Chevron ‹ (click to toggle)"]
    end

    subgraph KauntaSeki
        SCAN["MenuBarItemScanner<br/>Enumerates status items via Accessibility"]
        CAP["MenuBarItemCapturer<br/>Captures real pixels per window via ScreenCaptureKit"]
        HIDE["MenuBarHidingController<br/>Expander pushes items on its left off screen"]
        STATE["AppState<br/>Global state"]
        BAR["KauntaSeki Bar<br/>Liquid Glass floating panel"]
        MIRROR["MenuMirror<br/>Reads menus via AX, mirrors them as native NSMenu"]
        LUMA["BackgroundLuminanceSampler<br/>Samples brightness behind the Bar"]
    end

    SCAN --> STATE
    CAP --> STATE
    LUMA --> STATE
    STATE --> BAR
    HIDE -. "length = 10000" .-> EXP
    EXP -. pushed past the left edge .-> OTHER
    BAR -- click icon --> MIRROR
    MIRROR -- forwards AXPress --> OTHER
```

One, discovery. `AXExtrasMenuBar` enumerates every app's status items. Their frames decide visibility; ghost nodes are filtered out.

Two, hiding. An `NSStatusItem` of our own stretches to 10,000pt. Status items are laid out right-aligned, so everything to its left is pushed past the left edge of the screen. Same technique as Ice and Hidden Bar. No injection.

Three, presentation and forwarding. SCK captures per window, and the pixels carry their own alpha. On click, AX reads the structure of the real menu, a native `NSMenu` is built and shown at the click point, and the selection is executed on the real menu by index path.

## The cost

Bartender's seamless experience is paid for with private API. The price of private API is printed on the back of the label: injection, breakage with each major macOS release, and Apple owes you nothing.

This project does not pay that price. So hiding is done by ⌘-dragging a boundary rather than dragging items into the Bar, and mirroring falls back to the original position for some apps. The experience is discounted. What the discount buys is on the table too: no injection, no bet that Apple won't change things, always shippable.

| | Bartender | Ice / Hidden Bar | KauntaSeki |
|---|---|---|---|
| Hiding mechanism | Moves items via private API | Expander | Expander |
| Where menus open | Moves windows via private SkyLight | In place | AX mirror at the Bar icon |
| Icon presentation | Private compositing | No second bar | Real SCK pixels on a second bar |
| Risk on major OS upgrades | High | Low | Low |

Everything depends on time, place and conditions. Private API bets the conditions won't change; public API accepts that they will. Each has its own consequences.

## Getting started

| | |
|---|---|
| System | macOS 26.4 or later |
| Toolchain | Xcode 26.5 / Swift 6 |

```bash
git clone https://github.com/kuroega/KauntaSeki.git
cd KauntaSeki
xcodebuild build -project KauntaSeki.xcodeproj -scheme KauntaSeki -configuration Release
```

If you build it yourself, signing uses the author's Team. To use your own: pick your Team under Signing & Capabilities in Xcode, or append `DEVELOPMENT_TEAM=<your Team ID>` to the command.

Or download the DMG from [Releases](https://github.com/kuroega/KauntaSeki/releases). It is signed with Developer ID and notarized by Apple, so Gatekeeper lets it through. Drag it into Applications and double-click.

Two permissions, each with its own job.

| Permission | What it gets you | Without it |
|---|---|---|
| Accessibility | Enumerating status items, forwarding clicks, reading menus | No core functionality |
| Screen Recording | Real pixels | Falls back to the owning app's icon |

Without it, you don't get it. With it, you do. There is no in-between. After granting Screen Recording for the first time, restart the app — TCC snapshots permissions when a process launches. That is the system's rule, not this app's temper.

## Usage

| Action | Effect |
|---|---|
| ⌘-drag an icon to the left of `\|` | Moves it into the hideable zone |
| Click `‹` | Collapses or reveals icons left of `\|` |
| Left-click the KauntaSeki icon | Toggles the second-row Bar |
| Right-click the KauntaSeki icon | Options menu |
| Click an icon in the Bar | Its original menu opens at that icon |

Hidden state and the positions of `|` and `‹` are restored across restarts.

## Structure

```
KauntaSeki/
├── State/            Global state, data models, hiding logic, preference persistence
├── Accessibility/    AX scanning, click forwarding, menu mirroring, permissions
├── Capture/          SCK capture, transparent-edge trimming, template and tint detection, background brightness
├── Hiding/           Expander and chevron
├── Bar/              Glass panel (NSPanel + SwiftUI)
└── MenuBar/          KauntaSeki's own menu bar icon
```

The pitfalls are written down in source comments (in Chinese): pixel-to-point conversion at SCK's scaled resolution, a layout recursion crash from sub-pixel glassEffect sizes, keeping AX searches from hanging, the late cursor teleport. A pitfall left unwritten is one the next person falls into again.

## Tests

```bash
xcodebuild test -project KauntaSeki.xcodeproj -scheme KauntaSeki -destination 'platform=macOS'
```

55 cases, pure logic, no TCC permissions touched, so they run headless. Tests don't prove there are no bugs. They pin down what is already understood, so it isn't forgotten tomorrow.

## Roadmap

- [x] Stage 1 — AX discovery and click forwarding
- [x] Stage 2 — Real SCK pixels
- [x] Stage 3 — Drag-to-hide, menu mirroring, cursor preservation, adaptive tinting
- [ ] Stage 4 — Per-item configuration (system menu bar, Bar, hidden: three states)

## Limits

These are not defects waiting to be fixed. They are the change from the trade above.

- Hidden items are off screen, where SCK can't capture them. The Bar shows a cache from when they were visible; with no cache, it falls back to the owning app's icon.
- Menu mirroring only understands menus. Items that open a popover or a custom window are triggered in their original position.
- Submenus are mostly lazy-loaded, so mirrors are often complete only at the top level.
- On multiple displays with different scale factors, pixel-to-point conversion shares one factor.

## License

[GPL-3.0](LICENSE). You may use it, modify it and distribute it; derivative works must be open-sourced under the same license. The terms are on the table up front, to save arguing later.

---

<div align="center">
<sub>The name comes from the Japanese カウンター席, a counter seat at a bar. The ensō on the icon leaves a gap — so does software. There is no perfection; working is the job.</sub>
</div>
