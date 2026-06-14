//
//  LicenseAPI.swift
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

/// Direct channel constants (product page, etc.), used by purchase buttons and hard gate navigation.
enum LicenseURLs {
    /// Product page (for purchase buttons and hard gate "Buy" navigation).
    static let productPage = "https://orbit-terminus.pages.dev/product?slug=omniswitch"
}

/// License key normalization: case-insensitive, hyphens/spaces ignored → unify to **uppercase, no hyphens** before sending to the API.
enum LicenseKey {
    static func normalize(_ raw: String) -> String {
        raw.uppercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// Readable errors during activation/validation. The UI uses `errorDescription` directly to prompt the user.
enum ActivationError: LocalizedError, Equatable {
    case notFound          // LICENSE_NOT_FOUND
    case revoked           // LICENSE_REVOKED
    case limitReached      // ACTIVATION_LIMIT_REACHED
    case server(String)    // Other server errors (with a readable message)
    case network(String)   // Network failure (timeout/disconnected etc.)
    case malformed         // Malformed server response (missing token field etc.)
    case tokenInvalid      // Token obtained but local offline verification failed (key mismatch / token modified)

    var errorDescription: String? {
        switch self {
        case .notFound:     return "License key not found. Please check and try again."
        case .revoked:      return "This license key has been revoked. Please contact support."
        case .limitReached: return "Device limit reached (3). Deactivate another device and try again."
        case .server(let m): return m.isEmpty ? "The server returned an error. Please try again later." : m
        case .network(let m): return "Network error: \(m)"
        case .malformed:    return "Unexpected server response. Please try again later."
        case .tokenInvalid: return "License token verification failed. Make sure the app is up to date or contact support."
        }
    }
}

/// License backend API wrapper (`URLSession` async). Implements the published license API contract.
/// production-only: base URL points to the live server, no sandbox configured.
struct LicenseAPI {
    /// Production base URL (Wave 0 backend already deployed).
    static let baseURL = "https://orbit-terminus-api.work/v1"

    /// Activation quota reported by the server after successful activation (displays activated device count on the "License" page).
    struct Summary: Equatable {
        let used: Int
        let limit: Int
    }

    // MARK: - Endpoints

    /// Activate: POST `/v1/licenses/activate`. Returns the **raw token string** (the contract requires the app to store the raw string and verify offline).
    func activate(licenseKey: String, deviceId: String, deviceName: String, appVersion: String) async throws -> String {
        try await activateDetailed(licenseKey: licenseKey, deviceId: deviceId, deviceName: deviceName, appVersion: appVersion).token
    }

    /// Activate (full): Returns both the token and quota summary for UI display.
    func activateDetailed(licenseKey: String, deviceId: String, deviceName: String, appVersion: String)
        async throws -> (token: String, summary: Summary)
    {
        let json = try await post("/licenses/activate", body: [
            "license_key": licenseKey,
            "device_id": deviceId,
            "device_name": deviceName,
            "app_version": appVersion,
        ])
        guard let token = json["token"] as? String, !token.isEmpty else { throw ActivationError.malformed }
        let license = json["license"] as? [String: Any]
        let summary = Summary(
            used: license?["activations_used"] as? Int ?? 0,
            limit: license?["activations_limit"] as? Int ?? 0
        )
        return (token, summary)
    }

    /// Validate: POST `/v1/licenses/validate`. Returns (valid, status string, fresh token).
    /// `valid:true` carries a fresh `token` (beta → renewed `exp`, standard → still no `exp`); `valid:false` (revoked / beta expired / device remotely deactivated) → `token:nil`.
    /// `license` not found still throws `.notFound` (404) from `post()`; callers treat it as fail-open ("keep current state").
    func validate(licenseKey: String, deviceId: String) async throws -> (valid: Bool, status: String, token: String?) {
        let json = try await post("/licenses/validate", body: [
            "license_key": licenseKey,
            "device_id": deviceId,
        ])
        let valid = json["valid"] as? Bool ?? false
        let status = json["status"] as? String ?? "unknown"
        return (valid, status, json["token"] as? String)
    }

    /// Deactivate this device: POST `/v1/licenses/deactivate`. Success releases one activation slot.
    @discardableResult
    func deactivate(licenseKey: String, deviceId: String) async throws -> Int {
        let json = try await post("/licenses/deactivate", body: [
            "license_key": licenseKey,
            "device_id": deviceId,
        ])
        return json["activations_used"] as? Int ?? 0
    }

    // MARK: - Internal: Unified POST + error envelope parsing

    private func post(_ path: String, body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: LicenseAPI.baseURL + path) else { throw ActivationError.network("Invalid URL") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 20

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw ActivationError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw ActivationError.malformed }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

        if (200..<300).contains(http.statusCode) { return json }

        // Unified error envelope: { "error": { "code", "message" } }
        if let err = json["error"] as? [String: Any], let code = err["code"] as? String {
            let message = err["message"] as? String ?? ""
            switch code {
            case "LICENSE_NOT_FOUND":        throw ActivationError.notFound
            case "LICENSE_REVOKED":          throw ActivationError.revoked
            case "ACTIVATION_LIMIT_REACHED": throw ActivationError.limitReached
            default:                         throw ActivationError.server(message)
            }
        }
        throw ActivationError.server("Server error (HTTP \(http.statusCode))")
    }
}
