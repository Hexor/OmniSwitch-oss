//
//  AppDelegate.swift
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
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Record uncaught ObjC exceptions (name/reason/stack) to ~/Library/Logs/OmniSwitch-crash.txt
        // before abort: macOS crash reports omit the exception reason, which is the only way to
        // identify which window/assertion fired (e.g. the macOS 26 display-cycle layout crash).
        NSSetUncaughtExceptionHandler { exception in
            let report = """
            ===== \(Date()) OmniSwitch uncaught exception =====
            Name: \(exception.name.rawValue)
            Reason: \(exception.reason ?? "nil")
            Stack:
            \(exception.callStackSymbols.joined(separator: "\n"))

            """
            NSLog("[OmniSwitch] FATAL uncaught exception: %@", report)
            let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Logs/OmniSwitch-crash.txt")
            if let data = report.data(using: .utf8) {
                if let handle = try? FileHandle(forWritingTo: url) {
                    handle.seekToEndOfFile()
                    handle.write(data)
                    try? handle.close()
                } else {
                    try? data.write(to: url)
                }
            }
        }

        NSApp.setActivationPolicy(.accessory)   // default: menu bar agent, no Dock icon; switched if user opts in later
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)

        // Apply the user's Dock preference
        SettingsStore.shared.applyDockPolicy()

        if !Permissions.isAccessibilityTrusted {
            Permissions.promptAccessibility()    // prompt for accessibility permission on first launch
        }

        Task { @MainActor in
            // Activation hotkey (configurable in Settings; default ⌃⌥W): registered by HotkeyManager, re-registers automatically on config change
            HotkeyManager.shared.start {
                DispatchQueue.main.async { OverlayController.shared.toggle() }
            }

            // Clipboard history listener (data source for the clipboard column in the paste zone)
            ClipboardHistory.shared.limit = SettingsStore.shared.clipboardHistoryLimit
            ClipboardHistory.shared.start()

            // Seed initial app letter bindings from all current windows on launch (the user's first assignment set)
            let windows = WindowEnumerator.current(excludingPID: ProcessInfo.processInfo.processIdentifier)
            SettingsStore.shared.seed(from: windows)

            // Revalidate the license online on every launch (bypasses the daily throttle): an explicit server-side
            // `valid:false` (refund / revocation / remote deactivation) drops the license; any network failure or
            // server error keeps the current state (fail-open), so offline / paying users are never downgraded.
            await LicenseService.shared.revalidateAtLaunch()

            #if !SETAPP
            // Daily license revalidation scheduler (6h timer, throttled to once/day inside refresh, + wake-from-sleep); the launch refresh above already covers the first run
            LicenseRefreshScheduler.shared.start()

            // Silent update check on launch (only shows in menu if a new version is available; no alert on network failure or same version)
            await UpdateChecker.shared.checkAtLaunch()
            #endif
        }

        // Pre-warm thumbnail cache: thumbnails are already loaded on first invocation, avoiding visible loading
        Task { await OverlayController.shared.prewarm() }
    }

    /// Opens the Settings window when the Dock icon is clicked.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }
}
