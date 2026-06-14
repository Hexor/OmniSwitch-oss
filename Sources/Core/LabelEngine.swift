//
//  LabelEngine.swift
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

/// An app and its windows (each app occupies one cell on the first screen).
struct AppEntry: Identifiable {
    let pid: pid_t
    let bundleID: String?
    let appName: String
    let letter: Character?       // App's first-level key; nil = user cleared it, no keyboard shortcut (still clickable via mouse)
    let windows: [WindowInfo]    // Sorted by CGWindowID ascending (creation order, stable): number↔window fixed mapping, does not change with activation
    var isMulti: Bool { windows.count > 1 }
    var id: pid_t { pid }
}

/// Label assignment (two-level):
///  - Level 1: each app gets a unique letter (from SettingsStore persistent binding; can be changed or cleared by the user);
///  - Level 2: after entering a multi-window app, its windows use indices 1-9, a-z.
enum LabelEngine {
    static let indexChars = Array("123456789abcdefghijklmnopqrstuvwxyz")

    static func indexChar(_ i: Int) -> Character {
        (i >= 0 && i < indexChars.count) ? indexChars[i] : "?"
    }

    /// - Parameter reserved: Letters reserved for pasteboard entry keys; app first-level letters will avoid them.
    @MainActor
    static func assignApps(_ windows: [WindowInfo], reserved: Set<Character> = []) -> [AppEntry] {
        var order: [pid_t] = []
        var groups: [pid_t: [WindowInfo]] = [:]
        for w in windows {
            if groups[w.pid] == nil { order.append(w.pid) }
            groups[w.pid, default: []].append(w)
        }
        let store = SettingsStore.shared
        var usedThisRound = reserved   // Reserved pasteboard entry keys + fallback: avoid collisions between apps in this round
        var result: [AppEntry] = []
        for pid in order {
            guard let group = groups[pid], let first = group.first else { continue }
            // Sort by CGWindowID ascending for stable window indices: the window ID is assigned at creation and never changes, unaffected by activation/focus,
            // so "App letter + number" always targets the same window (fixes multi-window app number drift).
            let ws = group.sorted { $0.id < $1.id }
            var letter = store.letter(forBundleID: first.bundleID, appName: first.appName)  // May be nil
            if let l = letter, usedThisRound.contains(l) { letter = firstFree(avoiding: usedThisRound) }
            if let l = letter { usedThisRound.insert(l) }
            result.append(AppEntry(pid: pid, bundleID: first.bundleID,
                                   appName: first.appName, letter: letter, windows: ws))
        }
        return result
    }

    private static func firstFree(avoiding used: Set<Character>) -> Character {
        for c in "abcdefghijklmnopqrstuvwxyz" where !used.contains(c) { return c }
        return "?"
    }
}
