//
//  OmniSwitchApp.swift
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

import SwiftUI

@main
struct OmniSwitchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Use the native MenuBarExtra for the menu bar entry (consistent with macOS design).
        // Settings does not use SwiftUI's Settings scene; it is managed by SettingsWindowController instead (see that file for details).
        MenuBarExtra("OmniSwitch", image: "MenuBarIcon") {
            MenuContent()
        }
    }
}

private struct MenuContent: View {
    @ObservedObject private var store = SettingsStore.shared
    @State private var checkingUpdate = false

    var body: some View {
        Button("Show Switcher  (\(store.hotkey.displayString))") {
            OverlayController.shared.show()
        }
        Button("Settings…") {
            SettingsWindowController.shared.show()
        }
        .keyboardShortcut(",", modifiers: .command)
        Divider()

        // Update check (hidden on Setapp flavor)
        #if !SETAPP
        if UpdateChecker.shared.hasUpdate, case .updateAvailable(let ver, let url, _) = UpdateChecker.shared.lastResult {
            Button("New Version v\(ver) · Download") {
                NSWorkspace.shared.open(URL(string: url)!)
            }
        }
        Button("Check for Updates…") {
            guard !checkingUpdate else { return }
            checkingUpdate = true
            Task { @MainActor in
                let result = await UpdateChecker.shared.checkManually()
                checkingUpdate = false
                switch result {
                case .upToDate:
                    let alert = NSAlert()
                    alert.messageText = "You're Up to Date"
                    alert.informativeText = "OmniSwitch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") is the latest version."
                    alert.alertStyle = .informational
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                case .updateAvailable(let ver, let url, _):
                    let alert = NSAlert()
                    alert.messageText = "New Version v\(ver) Available"
                    alert.informativeText = "Would you like to download the latest version?"
                    alert.alertStyle = .informational
                    alert.addButton(withTitle: "Download")
                    alert.addButton(withTitle: "Later")
                    if alert.runModal() == .alertFirstButtonReturn {
                        NSWorkspace.shared.open(URL(string: url)!)
                    }
                case .error(let msg):
                    let alert = NSAlert()
                    alert.messageText = "Update Check Failed"
                    alert.informativeText = msg
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                }
            }
        }
        .disabled(checkingUpdate)
        Divider()
        #endif

        Button("Print All Windows to Console") {
            Switcher.shared.dumpWindows()
        }
        Button(Permissions.isAccessibilityTrusted ? "Accessibility: Granted ✓" : "Accessibility: Grant Access…") {
            Permissions.promptAccessibility()
            Permissions.openAccessibilitySettings()
        }
        Button(Permissions.isScreenRecordingGranted ? "Screen Recording: Granted ✓" : "Screen Recording: Grant for Thumbnails/Titles…") {
            Permissions.requestScreenRecording()
            Permissions.openScreenRecordingSettings()
        }
        Divider()
        Button("Quit OmniSwitch") { NSApp.terminate(nil) }
    }
}
