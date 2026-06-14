//
//  TrialCounter.swift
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

/// Trial counter: records cumulative panel invocation count.
///
/// **Uses Keychain instead of UserDefaults for persistence** — deleting and reinstalling the app should not reset the trial count (prevents abuse).
/// Stored as UTF-8 decimal string (for easy manual inspection/testing; decoding is also compatible with legacy binary format).
struct TrialCounter {
    /// Free trial limit: 200 invocations.
    let limit = 200

    /// Keychain account (service defined in `KeychainStore`).
    private let key = "trial.used"

    /// Current usage count; defaults to 0 if unreadable or parse failure.
    var used: Int {
        guard let data = KeychainStore.get(key) else { return 0 }
        if let s = String(data: data, encoding: .utf8),
           let n = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return n
        }
        return 0
    }

    /// Increment by 1 and write back to Keychain.
    func increment() {
        let next = used + 1
        if let data = String(next).data(using: .utf8) {
            KeychainStore.set(data, forKey: key)
        }
    }
}
