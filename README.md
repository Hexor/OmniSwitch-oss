<div align="center">

# OmniSwitch

**Jump to any window of any app — and paste your snippets — with a single keyboard chord. No Enter key, ever.**

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Commercial license](https://img.shields.io/badge/license-commercial-green.svg)](COMMERCIAL-LICENSE.md)
[![Platform](https://img.shields.io/badge/platform-macOS%2015%2B-lightgrey.svg)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-5-orange.svg)](https://swift.org)

**[⬇ Download](downloads/OmniSwitch-1.0.1.dmg) · [Buy a license](https://orbit-terminus.pages.dev/product?slug=omniswitch) · [Support](mailto:cupsoda@gmail.com)**

</div>

OmniSwitch is a **native macOS keyboard productivity tool**. Press one global hotkey to bring up a full-screen panel, then drill down to the exact window you want with **a letter and a number — no Enter key required**. The same panel doubles as a paste launcher for clipboard history, preset snippets, and quick links.

It is built entirely with SwiftUI + AppKit, runs as a menu-bar agent, and is **not sandboxed** (it relies on Accessibility and ScreenCaptureKit to enumerate, match, and raise windows precisely).

> **Dual-licensed.** OmniSwitch is free and open source under the **GPL-3.0**, and also available under a **commercial license** for proprietary use and as a paid, signed & notarized build (direct purchase; Setapp coming soon). See [Licensing](#license).

## Highlights

- **Two-level drill-down, no Enter.** Hotkey → grid of apps (each a card with logo, name, and a letter keycap) → press the app's letter. Single-window apps switch instantly; multi-window apps expand into a numbered window grid. Press the number to land on the exact window.
- **Stable window numbering.** Window order is fixed by ascending `CGWindowID` (assigned at creation, never drifts on focus), so "app letter + number" always hits the same window.
- **Keyboard *or* mouse.** Every card is clickable (hover highlight + pointer cursor), fully equivalent to the keyboard path.
- **Paste launcher, same panel.** A clipboard-history column and a preset-snippet column, plus a full-width quick-links row. Entry keys act as prefixes: `V,1` pastes clipboard item 1; `V,V` opens the full list. Same for snippets (`B`) and links (`Q`).
- **Fully customizable.** Remap the global hotkey (any chord, or a double-tap modifier like double-⌘), the per-app letters, the three entry keys, and the clipboard-history limit — all from Settings, with instant "Saved" feedback.

## Features

| Area | What it does |
| --- | --- |
| Window switching | Cross-window jump via precise `CGWindowID` ↔ Accessibility matching + `AXRaise`. Single-window apps are one keystroke away; multi-window apps animate into a window grid. |
| Snippets | A persistent library of text/image snippets, pasted by writing the clipboard → activating the previously-frontmost app → simulating ⌘V. |
| Clipboard history | Polled capture of `NSPasteboard`, persisted to disk (text + images), with an adjustable cap (1–50). |
| Quick links | User-defined URLs opened via LaunchServices — http(s) **and** custom schemes (e.g. `slack://…`). |
| Thumbnails | Window previews captured with ScreenCaptureKit, cached by `CGWindowID`, and pre-warmed while the panel is hidden so it shows instantly without flicker. |

## Screenshots

**App grid — press a letter to jump to an app**

![OmniSwitch app grid](screenshots/01-app-grid.png)

**Window grid — press a number to land on the exact window**

![OmniSwitch window grid](screenshots/02-window-grid.png)

**Clipboard history & snippets, in the same panel**

![OmniSwitch clipboard and snippets](screenshots/03-clipboard.png)

<details>
<summary><b>More screenshots — settings &amp; menu bar</b></summary>

<br>

**General — hotkey, dock icon, permissions**

![Settings: general](screenshots/setting-general-hotkey-dockicon-permissions.png)

**Per-app shortcut letters**

![Settings: app shortcuts](screenshots/setting-app-shortcut.png)

**Snippets**

![Settings: snippets](screenshots/setting-snippets.png)

**Quick links**

![Settings: links](screenshots/setting-link-tab.png)

**Menu bar**

![Menu bar](screenshots/top-menubar.png)

</details>

## Requirements

- **macOS 15 (Sequoia) or later.** Developed/designed against macOS 26 Tahoe (Liquid Glass).
- **Accessibility permission** — required to switch windows.
- **Screen Recording permission** — optional; needed only for window titles and thumbnails.

These are macOS TCC permissions and must be granted by you in **System Settings → Privacy & Security**; no app or script can grant them on your behalf. OmniSwitch guides you to the right pane on first launch.

## Install

- **Download the latest build** — signed & notarized, ready to run: [**OmniSwitch 1.0.1 (.dmg, 2.5 MB)**](downloads/OmniSwitch-1.0.1.dmg). Requires macOS 15+. Open the DMG and drag OmniSwitch into Applications.
- **Buy a license** — support development and get the **commercial license** (use without GPL obligations): see the [product page](https://orbit-terminus.pages.dev/product?slug=omniswitch).
- **Setapp** — _coming soon; not yet available._
- **Build it yourself** from source under the GPL-3.0 — see [Building from source](#building-from-source) below.

## Building from source

The Xcode project is generated by [XcodeGen](https://github.com/yonaskolb/XcodeGen) from [`project.yml`](project.yml); the `.xcodeproj` is **not** checked in.

```bash
brew install xcodegen      # if you don't have it
xcodegen generate          # produces OmniSwitch.xcodeproj
xcodebuild -scheme OmniSwitch -configuration Debug -destination 'platform=macOS' build
```

Or just run the helper script, which generates, builds, and launches:

```bash
./run_xcode.sh
```

> Signing defaults to a development team in `project.yml`. To build under your own account, change `DEVELOPMENT_TEAM` / `CODE_SIGN_IDENTITY` there (or set them in Xcode). Release builds enable the Hardened Runtime for Developer ID notarization.

## License

OmniSwitch is **dual-licensed**:

1. **GNU General Public License v3.0** — see [`LICENSE`](LICENSE). You may use, study, modify, and redistribute OmniSwitch under the GPL. If you distribute a modified version or a work based on it, that work must also be GPL-3.0 and its complete source made available.
2. **Commercial license** — if you want to use OmniSwitch (or parts of it) in a **proprietary/closed-source** product, or you simply want the pre-built signed app without GPL obligations, a commercial license is available. See [`COMMERCIAL-LICENSE.md`](COMMERCIAL-LICENSE.md).

Copyright (C) 2026 Orbit.

## Contributing

Contributions are welcome! Please read [`CONTRIBUTING.md`](CONTRIBUTING.md) first — because OmniSwitch is dual-licensed, contributions require a lightweight contributor agreement (DCO sign-off + a grant that lets the maintainer include your change in the commercial build). By participating you also agree to our [Code of Conduct](CODE_OF_CONDUCT.md).

Found a security issue? Please follow [`SECURITY.md`](SECURITY.md) and report it privately.

## Acknowledgments

OmniSwitch studied the **technical approach** of [lwouis/alt-tab-macos](https://github.com/lwouis/alt-tab-macos) (GPL-3.0) — the ideas and which macOS APIs to call — but does **not** copy its source code. Full credits and the list of system APIs/tools used are in [`ACKNOWLEDGMENTS.md`](ACKNOWLEDGMENTS.md).
