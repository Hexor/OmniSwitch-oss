//
//  Entitlement.swift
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

/// Authorization state: the entire app's "can use" status is expressed by this.
///  - `.trial`   Trial in progress (used/limit = current usage count and cap);
///  - `.licensed` Activated (carries license info derived from the offline token);
///  - `.expired`  Trial exhausted and not activated — panel invocation is blocked by the hard gate.
enum Entitlement: Equatable {
    case trial(used: Int, limit: Int)   // Trial in progress
    case licensed(LicenseInfo)          // Activated
    case expired                        // Trial exhausted and not activated
}

/// Authorized license information. Derived from the offline token at runtime (the token itself lives in the Keychain; this struct is not persisted separately), used for "Activated" state display and validation.
struct LicenseInfo: Equatable, Codable {
    let licenseKey: String      // License key
    let product: String         // Product slug (product identifier in the backend contract)
    let activatedAt: Date       // Local activation time
    /// Token `exp` as a date. Present **only on time-limited (beta) tokens**; nil = standard perpetual license.
    /// Note: this is the offline-trust window end (the beta token's rolling 14-day `exp`), not the license's final expiry — it advances on each successful online revalidation.
    let expiresAt: Date?

    /// Whether this is a time-limited (beta) license. The single switch is whether the token carries `exp` (matches the backend contract: only beta tokens have it).
    var isTimeLimited: Bool { expiresAt != nil }
}
