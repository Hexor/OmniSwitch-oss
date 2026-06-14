//
//  LicenseRefreshScheduler.swift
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

import Foundation
import AppKit

/// Drives periodic license revalidation in the background.
/// Setapp flavor manages entitlement via its own SDK, so the whole scheduler is `#if !SETAPP` (consistent with `UpdateChecker`).
#if !SETAPP

/// License revalidation scheduler: fires `LicenseService.refresh()` on a timer and on wake-from-sleep.
/// `refresh()` is throttled internally (daily `verifyInterval`), so this guarantees at most one real network call per day even though the timer ticks more often.
/// Only **beta** tokens (the ones carrying `exp`) can ever fail-closed; for standard/perpetual tokens revalidation is purely opportunistic (honors refund/revocation while online, never drops them offline).
@MainActor
final class LicenseRefreshScheduler {
    static let shared = LicenseRefreshScheduler()

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    /// Timer cadence: tick every 6 hours. The actual network call is gated by `verifyInterval` (1 day) inside `refresh()`.
    private static let tickInterval: TimeInterval = 6 * 60 * 60

    private init() {}

    /// Start the scheduler (idempotent). The launch-time revalidation in `AppDelegate` already covers the first run.
    func start() {
        guard timer == nil else { return }

        let t = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { _ in
            Task { @MainActor in await LicenseService.shared.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)   // keep ticking even while a menu/panel is up (matches ClipboardHistory)
        timer = t

        // Re-validate right after waking (e.g. lid closed for several days, then reopened) so a lapsed beta token is caught promptly.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            NSLog("[OmniSwitch] woke from sleep, triggering license revalidation")
            Task { @MainActor in await LicenseService.shared.refresh() }
        }
    }
}

#endif
