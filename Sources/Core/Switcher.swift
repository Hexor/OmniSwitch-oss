//
//  Switcher.swift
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

/// Phase 0 orchestrator: prints the window list, cycles to the next window.
/// Purpose: use minimal code to verify whether the core pipeline "enumerate → precisely match → switch" truly works.
@MainActor
final class Switcher {
    static let shared = Switcher()
    private var cycleIndex = 0
    private var ownPID: pid_t { ProcessInfo.processInfo.processIdentifier }

    /// Print all current windows to Console — used to verify enumeration results and whether the title requires Screen Recording permission.
    func dumpWindows() {
        let windows = WindowEnumerator.current(excludingPID: ownPID)
        NSLog("[OmniSwitch] Enumerated \(windows.count) windows:")
        for (i, w) in windows.enumerated() {
            let title = w.title.isEmpty ? "(no title / needs Screen Recording permission)" : w.title
            NSLog("  [\(i)] \(w.appName)  #\(w.id)  '\(title)'  \(Int(w.bounds.width))x\(Int(w.bounds.height))")
        }
    }

    /// Cycle to the next window — directly verifies "can precisely switch to any window of any app".
    func cycleNext() {
        let windows = WindowEnumerator.current(excludingPID: ownPID)
        guard !windows.isEmpty else {
            NSLog("[OmniSwitch] no switchable windows")
            return
        }
        let target = windows[cycleIndex % windows.count]
        cycleIndex += 1
        WindowActivator.raise(target)
    }
}
