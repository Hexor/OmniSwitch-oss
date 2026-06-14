# Acknowledgments

OmniSwitch stands on the shoulders of Apple's frameworks, the macOS reverse-engineering community, and a few excellent open-source projects. Thank you.

## alt-tab-macos (technical inspiration)

[**lwouis/alt-tab-macos**](https://github.com/lwouis/alt-tab-macos) (GPL-3.0) is a mature, well-engineered window switcher. While building OmniSwitch we **studied its technical approach** — the *ideas* and *which macOS APIs to call* — to understand what is possible on the platform.

We want to be precise about what that means:

- **What we learned:** general concepts and facts about the platform — e.g. that an Accessibility window element can be matched to a CoreGraphics window via `_AXUIElementGetWindow`; that thumbnails are best refreshed off-screen to avoid flicker; that private APIs should be isolated and made to degrade gracefully. These are *ideas, methods, and API facts*, which are not protected by copyright.
- **What we did NOT do:** we did **not** copy alt-tab's source code into OmniSwitch. OmniSwitch is an independent implementation, written from scratch in a different architecture (SwiftUI vs. AppKit/NSView), with a different feature set, a different licensing/trial subsystem, and no shared source files or identifiers.

We are grateful to lwouis and the alt-tab contributors for advancing what's possible in this space, and for keeping their work open.

> If you ever spot anything in OmniSwitch that looks like a verbatim copy of GPL'd code from any project, please open an issue or email us — we take this seriously and will fix it immediately.

## System APIs & public knowledge

- **`_AXUIElementGetWindow`** — a long-known Apple private symbol used across many open-source macOS projects (Hammerspoon, yabai, and others) to map an `AXUIElement` to its `CGWindowID`. We isolate it in [`Sources/Core/PrivateAPI.swift`](Sources/Core/PrivateAPI.swift) with a graceful-degradation plan, and we source the technique from public references such as the Hammerspoon community rather than from any single project's source.
- **ScreenCaptureKit, CGWindowList, the Accessibility (AX) API, Carbon hotkeys, IOKit, CryptoKit, Security/Keychain** — Apple frameworks that do the real work.

## Tools

- [**XcodeGen**](https://github.com/yonaskolb/XcodeGen) — generates the Xcode project from `project.yml`.
- **Icon Composer** — the layered app icon (`Sources/AppIcon.icon`).

---

If we've missed a credit, it's an oversight — please open an issue and we'll add it.
