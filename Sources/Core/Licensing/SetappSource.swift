//
//  SetappSource.swift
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

/// Setapp authorization source: Setapp subscribers are always authorized (no trial, no license key).
///
/// Only injected under `#if SETAPP` build; `noteInvocation`/`activate`/`deactivate` use protocol default no-ops.
/// At this stage (Wave 2), the real Setapp SDK is not integrated — always returns `.licensed`.
@MainActor
final class SetappSource: EntitlementSource {
    var entitlement: Entitlement {
        #if SETAPP
        // TODO: Integrate SetappManager to get real subscription status from SDK
        let info = LicenseInfo(
            licenseKey: "setapp",
            product: "omniswitch",
            activatedAt: Date(),
            expiresAt: nil   // Setapp entitlement is not modeled as time-limited (no token `exp`)
        )
        return .licensed(info)
        #else
        // Non-SETAPP builds should not reach here (LicenseService selects DirectSource at compile time),
        // but return a trial fallback for safety.
        .trial(used: 0, limit: 200)
        #endif
    }

    func refresh() async {
        #if SETAPP
        // TODO: Integrate SetappManager to refresh subscription status from SDK
        #endif
    }
}
