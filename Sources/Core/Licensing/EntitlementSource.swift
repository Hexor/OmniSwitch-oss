//
//  EntitlementSource.swift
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

/// Authorization source protocol: one implementation each for Direct (license key) and Setapp.
/// `LicenseService` only interacts with this protocol, injecting the concrete source via compile-time flag.
///
/// All `@MainActor`: the authorization state is directly observed by the UI (SwiftUI) and gate controls (OverlayController),
/// serialized on the main thread to avoid read-write races. Network calls use `await URLSession`, which does not block the main thread while suspended.
@MainActor
protocol EntitlementSource {
    /// Current authorization state (derived from local trial count / offline token / Setapp status).
    var entitlement: Entitlement { get }

    /// Refresh the authorization state (read from disk / verify offline token / network when needed).
    func refresh() async

    /// Record an invocation (only needed for the trial channel; default no-op).
    func noteInvocation()

    /// Activate with a license key, returns license info on success (only supported by the direct channel; default throws unsupported).
    func activate(code: String) async throws -> LicenseInfo

    /// Deactivate on this device (release an activation slot; default no-op).
    func deactivate() async throws
}

/// Default implementations: non-direct channels (e.g., Setapp) don't need trial counting or license keys — use no-ops as fallbacks.
extension EntitlementSource {
    func noteInvocation() {}
    func activate(code: String) async throws -> LicenseInfo {
        throw ActivationError.server("This distribution channel doesn't support license keys")
    }
    func deactivate() async throws {}
}
