//
//  OfflineToken.swift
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
import CryptoKit

/// Offline token verification: The app validates server-issued tokens locally using its built-in Ed25519 **public key** (the private key stays server-side).
/// Passing verification grants authorization — this is the core of "permanently usable offline."
///
/// Token format (frozen contract): `base64url(payloadJSON) . base64url(ed25519_sig)`.
/// ⚠️ Verify against the **raw bytes decoded from base64url** — **do not re-serialize the JSON** for verification.
enum OfflineToken {
    /// The Ed25519 public key used by the backend to sign tokens (base64url, 32 bytes). Embedded as a compile-time constant — never contains the private key.
    /// This must match the backend's token-signing key exactly; verified end-to-end through real token integration testing.
    private static let publicKeyB64URL = "OJpAN4kvePWyvNDlWUR7AG2ba8iPaO4LweS8faGmLOw"

    /// This product's slug, used to verify the token's `prod` field.
    private static let expectedProduct = "omniswitch"

    /// Verification + parsing. Returns `nil` if any step fails (bad format / signature mismatch / device mismatch / product mismatch / expired time-limited token).
    static func verify(_ token: String) -> LicenseInfo? {
        guard let payload = decodePayload(token) else { return nil }

        // Device fingerprint and product slug must match (prevents token reuse on other machines/products)
        guard payload.did == DeviceIdentity.deviceID,
              payload.prod == expectedProduct
        else { return nil }

        // Time-limited (beta) token past `exp` → invalid (fail-closed); no `exp` (standard perpetual) → valid forever, never expires offline.
        // This single check is the only switch behind "standard licenses are permanent offline, only beta needs revalidation" — the difference is purely whether the token carries `exp`.
        if let exp = payload.exp, Date().timeIntervalSince1970 > Double(exp) { return nil }

        return LicenseInfo(
            licenseKey: payload.lk,
            product: payload.prod,
            activatedAt: Date(timeIntervalSince1970: TimeInterval(payload.iat)),
            expiresAt: payload.exp.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }

    /// Extract the license key (`lk`) from a token, **ignoring `exp`** (works even for an expired beta token).
    /// Still verifies signature + device + product, ensuring it is a valid token we signed for this machine.
    /// Used when a beta token has expired after 14 days offline: `verify` returns nil (no `LicenseInfo`),
    /// but this machine can still re-validate online with this key and swap in a fresh token to restore authorization.
    static func licenseKey(from token: String) -> String? {
        guard let payload = decodePayload(token),
              payload.did == DeviceIdentity.deviceID,
              payload.prod == expectedProduct
        else { return nil }
        return payload.lk
    }

    /// Split `payload.sig` → verify Ed25519 with the built-in public key → decode `Payload`.
    /// Cryptographic verification and decoding only; **no business checks** (`did`/`prod`/`exp` are left to callers).
    private static func decodePayload(_ token: String) -> Payload? {
        // 1. Split by "." into payload + signature
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let payloadBytes = base64urlDecode(String(parts[0])),
              let sigBytes = base64urlDecode(String(parts[1])),
              // 2. Load the built-in public key
              let pubKeyData = base64urlDecode(publicKeyB64URL),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubKeyData),
              // 3. Verify Ed25519 signature against raw payload bytes (no re-serialization)
              publicKey.isValidSignature(sigBytes, for: payloadBytes),
              // 4. Parse JSON only after signature verification passes
              let payload = try? JSONDecoder().decode(Payload.self, from: payloadBytes)
        else { return nil }
        return payload
    }

    /// Token payload (contract-fixed fields); `v` / `plan` are forward-compatibility only, made optional and not checked.
    /// `exp` (Unix seconds) is **present only on time-limited (beta) tokens**; standard perpetual tokens omit it → valid forever.
    private struct Payload: Decodable {
        let lk: String      // License key (normalized)
        let did: String     // Device fingerprint
        let prod: String    // Product slug
        let iat: Int        // Issued at (Unix seconds)
        let exp: Int?       // Expiry (Unix seconds, beta only; absent = perpetual)
        let v: Int?
        let plan: String?
    }

    /// Decode base64url (RFC4648 §5, `-`/`_`, no padding) to raw bytes.
    /// Custom implementation: `-`→`+`, `_`→`/`, then pad with `=` to align on 4-byte boundary before passing to standard base64 decoding.
    static func base64urlDecode(_ s: String) -> Data? {
        var str = s
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = str.count % 4
        if remainder > 0 { str += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: str)
    }
}
