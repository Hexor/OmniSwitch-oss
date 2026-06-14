//
//  DirectSource.swift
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

/// License key authorization source (Direct channel: free trial → license key activation → permanent offline use).
///
/// Authorization derivation priority:
///  1. Local token exists and `OfflineToken.verify` passes → `.licensed`;
///  2. Otherwise `used >= limit` → `.expired`;
///  3. Otherwise → `.trial(used, limit)`.
///
/// ⚠️ **Offline fail-open**: As long as the local token passes verification, the user is considered authorized — never downgrade a paying user due to network issues.
@MainActor
final class DirectSource: EntitlementSource {
    private let counter = TrialCounter()
    private let api = LicenseAPI()

    /// Cached authorization info after local token verification passes (nil = not activated).
    private var cachedLicense: LicenseInfo?

    /// Most recent server-reported activation summary (for display on the "License" page only; not used for authorization decisions).
    private(set) var lastSummary: LicenseAPI.Summary?

    // Keychain / UserDefaults keys
    private static let tokenKey = "license.token"           // Keychain: raw token string
    private static let lastValidatedKey = "OmniSwitch.license.lastValidated"
    private static let summaryUsedKey = "OmniSwitch.license.activationsUsed"
    private static let summaryLimitKey = "OmniSwitch.license.activationsLimit"
    private static let hadLicenseKeyKey = "OmniSwitch.license.hadLicenseKey"   // ever activated on this Mac (beta-expired vs pure-trial distinction)

    /// Daily online revalidation throttle. Note: **14 days is the beta token lifetime (the `exp` window); 1 day is just how often we re-check.**
    /// Each successful check swaps in a fresh token (beta → renewed `exp`, standard → still no `exp`), so a beta token survives as long as this Mac reaches the server at least once every 14 days; standard tokens never expire regardless.
    private static let verifyInterval: TimeInterval = 24 * 60 * 60

    /// App version (reported with activation requests).
    private static let appVersion =
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"

    init() {
        reloadToken()
        loadSummary()
    }

    // MARK: - EntitlementSource

    var entitlement: Entitlement {
        if let info = cachedLicense { return .licensed(info) }
        let used = counter.used
        return used >= counter.limit ? .expired : .trial(used: used, limit: counter.limit)
    }

    func refresh() async {
        reloadToken()
        await revalidate(force: false)
    }

    /// Force an immediate online revalidation, bypassing the daily throttle. Used by the "Retry now" button in the gate / Settings.
    func forceRevalidate() async {
        reloadToken()
        await revalidate(force: true)
    }

    func noteInvocation() {
        counter.increment()
    }

    func activate(code: String) async throws -> LicenseInfo {
        let key = LicenseKey.normalize(code)
        let result = try await api.activateDetailed(
            licenseKey: key,
            deviceId: DeviceIdentity.deviceID,
            deviceName: DeviceIdentity.deviceName,
            appVersion: Self.appVersion
        )
        // Verify offline before storing the raw token, to ensure it's a valid token for this machine
        guard let info = OfflineToken.verify(result.token) else { throw ActivationError.tokenInvalid }
        KeychainStore.set(Data(result.token.utf8), forKey: Self.tokenKey)
        cachedLicense = info
        UserDefaults.standard.set(true, forKey: Self.hadLicenseKeyKey)   // mark "ever activated" (drives the reconnect-vs-trial gate copy)
        storeSummary(result.summary)
        markValidatedNow()
        return info
    }

    func deactivate() async throws {
        guard let info = cachedLicense else { return }
        try await api.deactivate(licenseKey: info.licenseKey, deviceId: DeviceIdentity.deviceID)
        clearLocalLicense()
    }

    // MARK: - Token read from disk / revalidation

    private func reloadToken() {
        if let data = KeychainStore.get(Self.tokenKey),
           let token = String(data: data, encoding: .utf8) {
            cachedLicense = OfflineToken.verify(token)   // Verification fails → nil (falls back to trial/expired)
        } else {
            cachedLicense = nil
        }
    }

    /// Daily online revalidation (or forced, bypassing the throttle).
    /// On `valid:true` → swap in the fresh token and refresh `cachedLicense` (beta renews `exp`; standard stays exp-less = permanent).
    /// **Only clear the local token when the server explicitly returns `valid:false`** (refund / revocation / device remotely deactivated); any network/parse error keeps the current state (fail-open).
    private func revalidate(force: Bool) async {
        guard let key = activeLicenseKey else { return }   // never activated → nothing to revalidate
        if !force {
            let last = UserDefaults.standard.object(forKey: Self.lastValidatedKey) as? Date
            if let last, Date().timeIntervalSince(last) < Self.verifyInterval { return }
        }
        do {
            let (valid, _, token) = try await api.validate(licenseKey: key, deviceId: DeviceIdentity.deviceID)
            if valid, let token, let fresh = OfflineToken.verify(token) {
                KeychainStore.set(Data(token.utf8), forKey: Self.tokenKey)   // swap in fresh token: beta → renewed exp, standard → still no exp (permanent)
                cachedLicense = fresh
                markValidatedNow()
            } else if valid == false {
                clearLocalLicense()   // server explicitly unauthorized: revoked / beta expired / this device remotely deactivated
            }
            // valid but token missing / fails verification → keep current state (fail-open)
        } catch {
            // Network failure / LICENSE_NOT_FOUND (404) / any error → keep current state (fail-open)
        }
    }

    /// License key used for revalidation: from the verified `cachedLicense` if present, otherwise decoded from a (possibly expired) token still in the Keychain.
    /// The fallback is what lets a beta user recover after the 14-day `exp` window lapses offline (token expired but key still recoverable).
    private var activeLicenseKey: String? {
        if let info = cachedLicense { return info.licenseKey }
        if let data = KeychainStore.get(Self.tokenKey),
           let token = String(data: data, encoding: .utf8) {
            return OfflineToken.licenseKey(from: token)
        }
        return nil
    }

    private func clearLocalLicense() {
        KeychainStore.delete(Self.tokenKey)
        cachedLicense = nil
        lastSummary = nil
        let d = UserDefaults.standard
        d.removeObject(forKey: Self.lastValidatedKey)
        d.removeObject(forKey: Self.summaryUsedKey)
        d.removeObject(forKey: Self.summaryLimitKey)
        d.removeObject(forKey: Self.hadLicenseKeyKey)   // server said unauthorized (or user deactivated): no longer "ever activated"
    }

    private func markValidatedNow() {
        UserDefaults.standard.set(Date(), forKey: Self.lastValidatedKey)
    }

    // MARK: - Activation summary persistence (display only)

    private func storeSummary(_ s: LicenseAPI.Summary) {
        lastSummary = s
        let d = UserDefaults.standard
        d.set(s.used, forKey: Self.summaryUsedKey)
        d.set(s.limit, forKey: Self.summaryLimitKey)
    }

    private func loadSummary() {
        let d = UserDefaults.standard
        guard d.object(forKey: Self.summaryLimitKey) != nil else { return }
        lastSummary = LicenseAPI.Summary(
            used: d.integer(forKey: Self.summaryUsedKey),
            limit: d.integer(forKey: Self.summaryLimitKey)
        )
    }

    // MARK: - Reverification state (for gate copy / Settings display)

    /// Whether this Mac was ever successfully activated. Set on activation; cleared only by `clearLocalLicense` (server `valid:false` or user deactivation); **kept when a beta token falls back due to `exp` expiry**.
    /// Distinguishes "beta token expired, needs online reverification" from "pure trial exhausted".
    var hadLicenseKey: Bool {
        UserDefaults.standard.bool(forKey: Self.hadLicenseKeyKey)
    }

    /// Timestamp of the most recent successful online validation / activation (for "Last verified" display).
    var lastValidated: Date? {
        UserDefaults.standard.object(forKey: Self.lastValidatedKey) as? Date
    }
}
