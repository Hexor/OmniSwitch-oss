//
//  TrialGateController.swift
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

/// Trial expiration gate: when `.expired`, the panel invocation is blocked and this standalone window is shown instead (activation code input + purchase).
/// On successful activation, the gate is dismissed and `OverlayController.show()` is called immediately, restoring normal invocation.
@MainActor
final class TrialGateController {
    static let shared = TrialGateController()

    private var panel: NSPanel?

    /// Show the gate window (bring to front if already visible).
    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        positionPanel(panel)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() { panel?.orderOut(nil) }

    private func makePanel() -> NSPanel {
        let root = TrialGateView(
            onActivated: { [weak self] in
                self?.hide()
                OverlayController.shared.show()   // Resume normal invocation immediately after activation
            },
            onClose: { [weak self] in self?.hide() }
        )
        // Fully static window, same recipe as OverlayController.makePanel: fixed size, bare
        // NSHostingView inside a plain container, no sizing options, no safe areas, classic
        // autoresizing. The previous `.preferredContentSize` setup (window tracks SwiftUI content
        // size) fed the titled panel's layout engine into an update-constraints loop on
        // macOS 26.5.1 that AppKit aborts: "The window has been marked as needing another Update
        // Constraints in Window pass, but it has already had more Update Constraints in Window
        // passes than there are views in the window." (user crash log, NSPanel 420×252 = this
        // gate). The content (~330 pt max) simply centers inside the fixed 420×400 frame.
        let frame = NSRect(x: 0, y: 0, width: 420, height: 400)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        hosting.translatesAutoresizingMaskIntoConstraints = true
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = frame
        let container = NSView(frame: frame)
        container.autoresizesSubviews = true
        container.addSubview(hosting)

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "OmniSwitch"
        panel.contentView = container
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false   // Reuse the same instance; close only calls orderOut
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    private func positionPanel(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        let size = panel.frame.size
        // Integral origin: keep the window frame off sub-pixel values (see OverlayController)
        panel.setFrameOrigin(NSPoint(x: floor(vf.midX - size.width / 2), y: floor(vf.midY - size.height / 2)))
    }
}
