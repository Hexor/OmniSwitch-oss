//
//  LinkStore.swift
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

import AppKit
import Combine

/// A quick link: a name + a URL.
/// URL supports http(s) (opens in default browser) and any custom scheme (e.g. `slack://channel?...`),
/// routed to the corresponding app via LaunchServices — equivalent to `open "<url>"` in the terminal.
/// Named QuickLink instead of Link to avoid a naming conflict with SwiftUI's `Link` view.
struct QuickLink: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String = ""
    var url: String = ""
}

/// Quick links store: persisted to `Application Support/OmniSwitch/links.json`.
///
/// **Manual save model** (same as SnippetStore): `links` is the in-memory current value; the settings page edits a draft copy, calls `commit(_:)` on "Save" to persist.
@MainActor
final class LinkStore: ObservableObject {
    static let shared = LinkStore()

    @Published private(set) var links: [QuickLink] = []

    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let baseDir = support.appendingPathComponent("OmniSwitch", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        fileURL = baseDir.appendingPathComponent("links.json")
        load()
    }

    /// Replace with the draft and persist (filters out rows where both name and URL are empty).
    func commit(_ newLinks: [QuickLink]) {
        links = newLinks.filter { !$0.url.trimmingCharacters(in: .whitespaces).isEmpty
                                 || !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([QuickLink].self, from: data) else { return }
        links = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(links) else { return }
        try? data.write(to: fileURL)
        SaveIndicator.shared.flash()
    }
}

/// Opens a link: routes through LaunchServices (`NSWorkspace.open`).
/// - http(s) / plain domain without scheme → default browser;
/// - Custom scheme (slack://, mailto:, raycast://, etc.) → the app registered for that scheme.
enum LinkOpener {
    @discardableResult
    static func open(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { NSSound.beep(); return false }

        // Plain domain/path without scheme (e.g. "github.com") defaults to https.
        var candidate = trimmed
        if let probe = URL(string: trimmed), probe.scheme == nil {
            candidate = "https://" + trimmed
        }

        if let url = URL(string: candidate) {
            return NSWorkspace.shared.open(url)
        }
        // Fallback: try percent-encoding for unencoded characters like spaces or non-ASCII.
        if let encoded = candidate.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: encoded) {
            return NSWorkspace.shared.open(url)
        }
        NSSound.beep()
        return false
    }
}
