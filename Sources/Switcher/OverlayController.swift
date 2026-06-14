//
//  OverlayController.swift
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

/// Switching panel controller: show/hide, capture keyboard, switch or paste on hit.
@MainActor
final class OverlayController {
    static let shared = OverlayController()

    private var panel: OverlayPanel?
    private let viewModel = SwitcherViewModel()
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?   // Frontmost app before panel was shown (paste injection target)
    private var isHiding = false                       // Re-entrancy guard: resignKey async notification may fire inside hide()

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        let visible = isVisible
        NSLog("[OmniSwitch] toggle: isVisible=\(visible)")
        visible ? hide(restoreFocus: true) : show()
    }

    func show() {
        // Trial gate: every invocation increments the counter (trial only); when exhausted, show the expired gate instead of switching
        LicenseService.shared.noteInvocation()
        guard LicenseService.shared.canInvoke else {
            TrialGateController.shared.show()
            return
        }

        // Record the frontmost app before invocation (for paste injection); only when transitioning from hidden to visible
        if !isVisible { previousApp = NSWorkspace.shared.frontmostApplication }

        let windows = WindowEnumerator.current(excludingPID: ProcessInfo.processInfo.processIdentifier)
        // App first-level letters must avoid the four entry keys (clipboard/snippet/link/command)
        let reserved: Set<Character> = [SettingsStore.shared.clipboardKey,
                                        SettingsStore.shared.snippetKey,
                                        SettingsStore.shared.linkKey,
                                        SettingsStore.shared.commandKey]
        let apps = LabelEngine.assignApps(windows, reserved: reserved)
        ClipboardHistory.shared.captureNow()   // Capture freshly copied content into history, then snapshot to the panel
        viewModel.reset(apps)   // Show the paste zone even if there are no switchable windows

        let panel = self.panel ?? makePanel()
        self.panel = panel
        positionPanel(panel)

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        NSLog("[OmniSwitch] show done: isActive=\(NSApp.isActive) panelVisible=\(panel.isVisible) panelKey=\(panel.isKeyWindow) policy=\(NSApp.activationPolicy().rawValue)")
    }

    func hide(restoreFocus: Bool = false) {
        guard !isHiding else { return }               // Re-entrancy guard
        isHiding = true
        defer { isHiding = false }

        let prev = previousApp
        removeKeyMonitor()
        panel?.orderOut(nil)

        // Restore focus to the app that was frontmost before the panel — only when the user **actively** closes the panel (Esc / re-press hotkey toggle).
        // Cases where focus is NOT restored:
        //   · Action hit (switch window / paste / open link) — each action activates its own target app;
        //   · Passive loss of focus (user clicked elsewhere) — focus should stay where the user placed it.
        //
        // Pitfall log (why previous attempts failed):
        //   1) Must use **empty options**. `.activateIgnoringOtherApps` is ignored by the system under cooperative activation on macOS 14+;
        //      the two validated call sites (WindowActivator / TextInjector) also use `activate(options: [])`.
        //   2) Must be called **synchronously, immediately after orderOut**, without delay. At this moment OmniSwitch is still the frontmost active app,
        //      so cooperative activation can hand the foreground back; once delayed, OmniSwitch's active state is reclaimed by the system and can't be regained.
        if restoreFocus, let prev, prev.processIdentifier > 0, !prev.isTerminated {
            prev.activate(options: [])
        }

        // Refresh thumbnail cache after hiding the panel, so next invocation displays instantly; user doesn't see the updates
        Task { await prewarm() }
    }

    /// Captures all current windows and writes them to the cache (call when panel is invisible: at launch, after hide).
    func prewarm() async {
        guard Permissions.isScreenRecordingGranted else { return }
        let windows = WindowEnumerator.current(excludingPID: ProcessInfo.processInfo.processIdentifier)
        await ThumbnailService.shared.capture(windows) { _, _ in }
    }

    private func fire(_ target: WindowInfo) {
        hide()
        WindowActivator.raise(target)
    }

    private func performPasteClip(_ item: ClipboardHistory.Item) {
        let target = previousApp
        hide()
        switch item.kind {
        case .text(let s):   TextInjector.pasteText(s, into: target)
        case .image(let img): TextInjector.pasteImage(img, into: target)
        }
    }

    private func performPasteSnippet(_ snippet: Snippet) {
        let target = previousApp
        hide()
        TextInjector.paste(snippet, into: target)
    }

    private func openLink(_ link: QuickLink) {
        hide()
        LinkOpener.open(link.url)
    }

    private func performCommand(_ cmd: Command) {
        hide(restoreFocus: true)   // Command runs in the background without switching the foreground app; focus should return to the previous app
        CommandRunner.run(cmd.command) { result in
            if result.exitCode != 0 {
                // Play alert sound when command execution fails
                DispatchQueue.main.async { NSSound.beep() }
            }
        }
    }

    // MARK: - Mouse Clicks (equivalent to keyboard hits)

    private func makeActions() -> SwitcherActions {
        SwitcherActions(
            selectApp:      { [weak self] in self?.selectApp($0) },
            selectWindow:   { [weak self] in self?.fire($0) },
            pasteClip:      { [weak self] in self?.performPasteClip($0) },
            pasteSnippet:   { [weak self] in self?.performPasteSnippet($0) },
            openLink:       { [weak self] in self?.openLink($0) },
            runCommand:     { [weak self] in self?.performCommand($0) },
            enterClipboard: { [weak self] in self?.viewModel.enterClipboard() },
            enterSnippets:  { [weak self] in self?.viewModel.enterSnippets() },
            enterLinks:     { [weak self] in self?.viewModel.enterLinks() },
            enterCommands:  { [weak self] in self?.viewModel.enterCommands() }
        )
    }

    private func selectApp(_ app: AppEntry) {
        if app.isMulti { viewModel.enterWindows(app.pid) } else { fire(app.windows[0]) }
    }

    // MARK: - Panel

    private func makePanel() -> OverlayPanel {
        // Plain NSHostingView as contentView, with ALL sizing options off and classic autoresizing.
        // The hosting view must never feed size constraints into the window: if the window's layout
        // engine resizes the window *during* the display-cycle layout flush, NSHostingView's frame KVO
        // fires invalidateSafeAreaCornerInsets → setNeedsUpdateConstraints, which AppKit on
        // macOS 26.5.1+ treats as an illegal re-entry and aborts with an NSException
        // (-[NSWindow _postWindowNeedsUpdateConstraints]). Panel size is fully manual (positionPanel).
        let frame = NSRect(x: 0, y: 0, width: 1000, height: 700)
        let hosting = NSHostingView(rootView: SwitcherView(viewModel: viewModel, actions: makeActions()))
        hosting.sizingOptions = []
        // Opt out of safe-area plumbing entirely: the macOS 26 crash fires inside
        // NSHostingView.invalidateSafeAreaCornerInsets() (window rounded-corner safe areas)
        // when the window frame changes during the display-cycle layout flush. With no
        // safe-area regions there is nothing to invalidate. The borderless full-screen-ish
        // panel never needs safe areas anyway.
        hosting.safeAreaRegions = []
        hosting.translatesAutoresizingMaskIntoConstraints = true
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = frame
        // Keep the hosting view OUT of the contentView slot: as the contentView, NSHostingView
        // is directly coupled to the theme frame's rounded-corner/safe-area bookkeeping. A plain
        // NSView container decouples it from the window.
        let container = NSView(frame: frame)
        container.autoresizesSubviews = true
        container.addSubview(hosting)
        // `.nonactivatingPanel`: the panel can become key and receive keyboard input WITHOUT the app being the
        // foreground/active app. Essential for `.regular` (Dock-icon) mode — an LSUIElement app flipped to
        // `.regular` at runtime may never get "properly activated", so `NSApp.activate(...)` is ignored under
        // macOS cooperative activation and an ordinary window can't become key (panel shows but won't take
        // keystrokes). A non-activating panel sidesteps that and behaves identically in `.accessory` mode.
        let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = container
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovableByWindowBackground = false
        // Hide panel when focus is lost (user clicked elsewhere / switched to another window)
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isVisible else { return }
                self.hide()
            }
        }
        return panel
    }

    private func positionPanel(_ panel: OverlayPanel) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let vf = screen.visibleFrame
        // Integral size/origin only: a fractional window frame makes the layout engine "correct" it
        // by a sub-pixel inside every display-cycle layout flush — the same in-layout window resize
        // that crashes on macOS 26.5.1+ (see makePanel).
        let size = NSSize(width: floor(vf.width * 0.8), height: floor(vf.height * 0.8))
        panel.setContentSize(size)
        panel.setFrameOrigin(NSPoint(x: floor(vf.midX - size.width / 2), y: floor(vf.midY - size.height / 2)))
    }

    // MARK: - Keyboard Capture

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: hide(restoreFocus: true); return true       // Esc: close, restore focus to the previous app
        case 51, 117: viewModel.back(); return true         // Backspace: go back to previous layer
        default: break
        }
        if !event.modifierFlags.intersection([.command, .control, .option]).isEmpty { return true }
        guard let ch = event.charactersIgnoringModifiers?.first, ch.isLetter || ch.isNumber else { return true }
        switch viewModel.input(ch) {
        case .fire(let target):        fire(target)
        case .awaiting:                break   // Entry key pressed, waiting for second key (number for direct pick / re-press entry key to enter second layer)
        case .drilled:                 break
        case .pasteClip(let item):     performPasteClip(item)
        case .pasteSnippet(let s):     performPasteSnippet(s)
        case .openLink(let link):      openLink(link)
        case .runCommand(let cmd):     performCommand(cmd)
        case .launchApp(let bundleID, _):
            hide()
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let config = NSWorkspace.OpenConfiguration()
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
        case .rejected:                NSSound.beep()
        }
        return true
    }
}

/// A borderless panel that can become key (used for capturing keyboard input).
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
