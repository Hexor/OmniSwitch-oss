//
//  WindowActivator.swift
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

/// Uses the Accessibility (AX) API to bring the specified window to the front and focus it.
/// Core: uses the private `_AXUIElementGetWindow` to precisely match an AX window object to the target CGWindowID
/// — this is the key step that makes the entire product viable (avoids guessing by frame/title).
enum WindowActivator {
    @discardableResult
    static func raise(_ target: WindowInfo) -> Bool {
        guard Permissions.isAccessibilityTrusted else {
            NSLog("[OmniSwitch] accessibility not authorized, cannot switch windows")
            return false
        }

        let appElement = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)   // Reduce timeout to prevent unresponsive apps from blocking the thread

        // Get all AX windows of this app
        var windowsValue: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue)
        guard err == .success, let axWindows = windowsValue as? [AXUIElement] else {
            NSLog("[OmniSwitch] cannot get AX window list for pid=\(target.pid) (err=\(err.rawValue))")
            return false
        }

        // —— Core matching: CGWindowID ↔ AX window ——
        var matched: AXUIElement?
        for axWindow in axWindows {
            var wid = CGWindowID(0)
            if _AXUIElementGetWindow(axWindow, &wid) == .success, wid == target.id {
                matched = axWindow
                break
            }
        }
        guard let axWindow = matched else {
            NSLog("[OmniSwitch] no AX window matches CGWindowID=\(target.id) (app=\(target.appName))")
            return false
        }

        // If minimized, restore it first
        var minimized: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWindow, kAXMinimizedAttribute as CFString, &minimized) == .success,
           (minimized as? Bool) == true {
            AXUIElementSetAttributeValue(axWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }

        // Bring window to front + set as focused/main window
        AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, axWindow)
        AXUIElementSetAttributeValue(axWindow, "AXMain" as CFString, kCFBooleanTrue)

        // Activate the target app (bring it to the foreground). activate(options:) is deprecated in newer systems but still usable; using it in Phase 0, will replace with private API improvements in Phase 1
        NSRunningApplication(processIdentifier: target.pid)?.activate(options: [])

        NSLog("[OmniSwitch] ✅ switched → \(target.appName) #\(target.id) '\(target.title)'")
        return true
    }
}
