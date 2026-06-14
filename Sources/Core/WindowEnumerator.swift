//
//  WindowEnumerator.swift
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

/// Minimal information about a window (Phase 0).
struct WindowInfo: Identifiable, Hashable {
    let id: CGWindowID      // CoreGraphics window ID, unique across apps, the key to matching AX windows
    let pid: pid_t          // Owning process
    let bundleID: String?   // App bundle ID (stable identifier for persistent key binding; nil for a few processes without a bundle)
    let appName: String     // App name (kCGWindowOwnerName)
    let title: String       // Window title (empty string without Screen Recording permission)
    let bounds: CGRect
}

/// Enumerates visible windows on the current Space using the public API (CGWindowList).
/// - Enumeration itself, id/pid/bounds do not require any permissions;
/// - Window "title" requires Screen Recording permission, otherwise it is empty (does not block Phase 0).
enum WindowEnumerator {
    static func current(excludingPID excluded: pid_t? = nil) -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] else {
            return []
        }
        var result: [WindowInfo] = []
        var bundleCache: [pid_t: String?] = [:]   // Cache bundleID lookups by pid within a single enumeration pass
        for w in raw {
            // Only keep regular app windows (layer == 0), filter out menu bar, Dock, shadows, and other non-window UI elements
            guard let layer = (w[kCGWindowLayer] as? NSNumber)?.intValue, layer == 0 else { continue }
            guard let id = (w[kCGWindowNumber] as? NSNumber)?.uint32Value else { continue }
            guard let pid = (w[kCGWindowOwnerPID] as? NSNumber)?.int32Value else { continue }
            if let excluded, pid == excluded { continue }

            let appName = (w[kCGWindowOwnerName] as? String) ?? "?"
            let title = (w[kCGWindowName] as? String) ?? ""

            var bounds = CGRect.zero
            if let boundsDict = w[kCGWindowBounds],
               let rect = CGRect(dictionaryRepresentation: boundsDict as! CFDictionary) {
                bounds = rect
            }
            // Filter out very small windows (mostly tool/palette windows)
            if bounds.width < 60 || bounds.height < 60 { continue }

            let bundleID: String?
            if let cached = bundleCache[pid] {
                bundleID = cached
            } else {
                let b = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
                bundleCache[pid] = b
                bundleID = b
            }

            result.append(WindowInfo(id: id, pid: pid, bundleID: bundleID, appName: appName, title: title, bounds: bounds))
        }
        return result
    }
}
