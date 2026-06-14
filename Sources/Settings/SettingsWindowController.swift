//
//  SettingsWindowController.swift
//  OmniSwitch
//
//  Copyright (C) 2026 Orbit
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import AppKit
import SwiftUI

/// Self-managed Settings window (bypasses SwiftUI's `Settings` scene).
///
/// Why self-managed: in `.accessory` apps, SwiftUI's `Settings` scene + `SettingsLink` only reliably
/// brings the window to the front the first time. If another window covers it and the user clicks
/// "Settings…" again, the window is neither brought forward nor detectable. Here, `show()` always
/// forces `activate` + `makeKeyAndOrderFront` + `orderFrontRegardless` to guarantee it's on top.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var window: NSWindow?
    private init() {}

    func show() {
        let w = window ?? makeWindow()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()           // force to front even if the app is not active
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView())
        // Window size is fixed via setContentSize below. Without this, NSHostingController defaults to
        // .standardBounds (min/intrinsic/max constraints into the window); any mismatch with the manual
        // size lets the layout engine resize the window mid-display-cycle, which aborts on macOS 26.5.1+
        // (NSHostingView.invalidateSafeAreaCornerInsets → _postWindowNeedsUpdateConstraints exception).
        hosting.sizingOptions = []
        // Opt out of safe-area plumbing (macOS 26 invalidateSafeAreaCornerInsets crash path;
        // see OverlayController.makePanel). Content has its own padding; no visual impact.
        hosting.safeAreaRegions = []
        let w = NSWindow(contentViewController: hosting)
        w.title = "OmniSwitch Settings"
        w.styleMask = [.titled, .closable, .miniaturizable]
        w.titlebarAppearsTransparent = true   // transparent titlebar reveals the window background, blending with tab bar / content
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false     // closing only hides it; keep the instance for reuse
        w.setContentSize(NSSize(width: 580, height: 480))
        w.center()
        return w
    }
}
