//
//  DeviceIdentity.swift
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
import IOKit

/// Device fingerprint: used for binding during activation (3 devices per license key, enforced server-side).
enum DeviceIdentity {
    /// Retrieves the IOPlatformUUID from IOPlatformExpertDevice (unique per machine, persists across reinstalls, no permissions required).
    /// Returns an empty string if unavailable (callers should handle the empty string gracefully).
    static var deviceID: String {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("IOPlatformExpertDevice")
        )
        guard service != 0 else { return "" }
        defer { IOObjectRelease(service) }

        let prop = IORegistryEntryCreateCFProperty(
            service,
            kIOPlatformUUIDKey as CFString,
            kCFAllocatorDefault,
            0
        )
        guard let uuid = prop?.takeRetainedValue() as? String else { return "" }
        return uuid
    }

    /// Device display name (used in the dashboard to show activated machines).
    static var deviceName: String { Host.current().localizedName ?? "Mac" }
}
