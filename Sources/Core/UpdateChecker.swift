//
//  UpdateChecker.swift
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

/// Update checker: queries the backend version API, prompts to download if a new version is available.
/// Setapp flavor disables self-update (managed by Setapp): the whole block is wrapped in `#if !SETAPP`.
#if !SETAPP

/// Update check result.
enum UpdateResult: Equatable {
    case upToDate
    case updateAvailable(version: String, url: String, notes: String?)
    case error(String)
}

/// Version API response model.
private struct LatestRelease: Decodable {
    let version: String
    let url: String
    let notes: String?
    let minOS: String?
    let publishedAt: String?

    enum CodingKeys: String, CodingKey {
        case version, url, notes
        case minOS = "min_os"
        case publishedAt = "published_at"
    }
}

/// Update checker singleton: silently checks once at launch, manual check available from menu/settings.
@MainActor
final class UpdateChecker {
    static let shared = UpdateChecker()

    /// Backend version API base URL.
    private let baseURL = "https://orbit-terminus-api.work/v1"
    private let appSlug = "omniswitch"

    /// The most recent check result (nil = not yet checked).
    private(set) var lastResult: UpdateResult?

    /// Whether an update is available (for the menu to dynamically show a "New Version Available" item).
    var hasUpdate: Bool {
        if case .updateAvailable = lastResult { return true }
        return false
    }

    /// Silent check at launch: only stores the result, does not bother the user with an alert.
    func checkAtLaunch() async {
        do {
            let release = try await fetchLatest()
            if isNewer(release.version) {
                lastResult = .updateAvailable(
                    version: release.version,
                    url: release.url,
                    notes: release.notes
                )
            } else {
                lastResult = .upToDate
            }
        } catch {
            // Silent: don't bother the user on network failure or API error
            lastResult = .error(error.localizedDescription)
        }
    }

    /// Manual check: returns the result for UI display (menu/settings page).
    @discardableResult
    func checkManually() async -> UpdateResult {
        do {
            let release = try await fetchLatest()
            if isNewer(release.version) {
                let result = UpdateResult.updateAvailable(
                    version: release.version,
                    url: release.url,
                    notes: release.notes
                )
                lastResult = result
                return result
            } else {
                lastResult = .upToDate
                return .upToDate
            }
        } catch {
            let result = UpdateResult.error(error.localizedDescription)
            lastResult = result
            return result
        }
    }

    // MARK: - Internal

    private func fetchLatest() async throws -> LatestRelease {
        guard let url = URL(string: "\(baseURL)/apps/\(appSlug)/latest") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        return try decoder.decode(LatestRelease.self, from: data)
    }

    /// Semantic version comparison: compares the current `CFBundleShortVersionString` (e.g. 1.0.0) with the remote version.
    /// Splits by `.` into numeric components and compares segment by segment: remote > local → true.
    private func isNewer(_ remoteVersion: String) -> Bool {
        let local = currentVersion
        let rParts = remoteVersion.split(separator: ".").compactMap { Int($0) }
        let lParts = local.split(separator: ".").compactMap { Int($0) }
        let maxLen = max(rParts.count, lParts.count)
        for i in 0..<maxLen {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r > l { return true }
            if r < l { return false }
        }
        return false // equal
    }

    /// Current app version (from CFBundleShortVersionString in Info.plist, injected by MARKETING_VERSION at build time).
    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}

#endif
