//
//  LicenseService.swift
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
import Combine

/// Authorization facade singleton: **the whole app only talks to this**.
/// Hides the difference between Direct (license key) and Setapp sources, exposing only a single `entitlement` and activate/deactivate entry points.
@MainActor
final class LicenseService: ObservableObject {
    static let shared = LicenseService()

    /// Current authorization state (observed by both UI and gate controls).
    @Published private(set) var entitlement: Entitlement

    /// Concrete source: injected via compile-time flag (defaults to Direct).
    private let source: EntitlementSource

    private init() {
        #if SETAPP
        source = SetappSource()
        #else
        source = DirectSource()
        #endif
        entitlement = source.entitlement
    }

    /// Refresh the authorization state from the source and sync to `@Published`.
    func refresh() async {
        await source.refresh()
        entitlement = source.entitlement
    }

    /// Whether the panel can be invoked: `.licensed` → true; `.expired` → false; `.trial` → true unless reverification is required.
    var canInvoke: Bool {
        switch entitlement {
        case .licensed: return true
        case .expired:  return false
        case .trial:    return !needsReverification   // normal trial is usable; a lapsed beta token (had a key but no longer authorized) must reconnect first
        }
    }

    /// Needs online reverification: was activated before but is no longer authorized — typically a beta token whose 14-day `exp` window lapsed offline.
    /// Standard perpetual tokens carry no `exp` and stay `.licensed` offline forever, so they never hit this.
    var needsReverification: Bool {
        if case .licensed = entitlement { return false }
        return hadLicenseKey
    }

    /// Called by `OverlayController` on each invocation to record a count.
    /// Only counts in trial state: already activated/expired states no longer increment. After counting, syncs the `@Published` (may transition from `.trial` to `.expired`).
    func noteInvocation() {
        guard case .trial = entitlement else { return }
        source.noteInvocation()
        entitlement = source.entitlement
    }

    /// Activate with a license key: on success, entitlement immediately flips to `.licensed`. On failure, returns `ActivationError`.
    func activate(code: String) async -> Result<LicenseInfo, ActivationError> {
        do {
            let info = try await source.activate(code: code)
            entitlement = source.entitlement
            return .success(info)
        } catch let e as ActivationError {
            return .failure(e)
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }

    /// Deactivate on this device: on success, clears the local token and falls back to trial/expired state.
    func deactivate() async -> Result<Void, ActivationError> {
        do {
            try await source.deactivate()
            entitlement = source.entitlement
            return .success(())
        } catch let e as ActivationError {
            return .failure(e)
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }

    /// For display on the "License" page: most recent server-reported activation summary (may be nil).
    var activationSummary: LicenseAPI.Summary? {
        (source as? DirectSource)?.lastSummary
    }

    /// Whether this Mac was ever activated (distinguishes a lapsed beta token from pure trial exhaustion).
    var hadLicenseKey: Bool {
        (source as? DirectSource)?.hadLicenseKey ?? false
    }

    /// Most recent successful online validation / activation time (for "Last verified" display).
    var lastValidated: Date? {
        (source as? DirectSource)?.lastValidated
    }

    /// Revalidate online on every app launch, bypassing the daily throttle, then sync `@Published`.
    /// Honors a server-side `valid:false` (refund / revocation / remote deactivation) by dropping the local license;
    /// any network failure or server error keeps the current state (fail-open) — offline / paying users are never downgraded.
    func revalidateAtLaunch() async {
        await forceRevalidateAndSync()
    }

    /// Manual "Retry now" (gate / Settings): force one online revalidation bypassing the daily throttle, then sync `@Published`.
    func retryValidation() async {
        await forceRevalidateAndSync()
    }

    /// Shared force-revalidation: bypass the daily throttle, then sync the `@Published` entitlement.
    private func forceRevalidateAndSync() async {
        if let direct = source as? DirectSource {
            await direct.forceRevalidate()
        } else {
            await source.refresh()
        }
        entitlement = source.entitlement
    }
}
