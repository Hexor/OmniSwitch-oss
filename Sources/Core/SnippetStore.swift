//
//  SnippetStore.swift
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

/// A paste snippet: text or image. Selected by numeric index in the panel (no longer uses individual letters).
struct Snippet: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable { case text, image }

    var id: UUID = UUID()
    var name: String = ""
    var letter: String = ""            // Legacy field, kept for compatibility; the panel now uses numeric indices instead
    var kind: Kind = .text
    var text: String = ""
    var imageFileName: String?         // stored under Application Support/OmniSwitch/images/
}

/// Snippet library: persisted (JSON + image files, stored in Application Support/OmniSwitch).
///
/// **Manual save model**: `snippets` is the in-memory current value; the settings page edits a draft copy, calls `commit(_:)` on "Save" to persist.
@MainActor
final class SnippetStore: ObservableObject {
    static let shared = SnippetStore()

    @Published private(set) var snippets: [Snippet] = []

    private let imagesDir: URL
    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let baseDir = support.appendingPathComponent("OmniSwitch", isDirectory: true)
        imagesDir = baseDir.appendingPathComponent("images", isDirectory: true)
        fileURL = baseDir.appendingPathComponent("snippets.json")
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Reading

    func image(for snippet: Snippet) -> NSImage? {
        guard let f = snippet.imageFileName else { return nil }
        return NSImage(contentsOf: imagesDir.appendingPathComponent(f))
    }

    /// Save the selected image to disk immediately (for draft reference), returns the filename; does not write snippets.json (waits for commit).
    func saveImageFile(from url: URL) -> String? {
        guard let img = NSImage(contentsOf: url), let data = pngData(img) else { return nil }
        let name = UUID().uuidString + ".png"
        do { try data.write(to: imagesDir.appendingPathComponent(name)); return name }
        catch { return nil }
    }

    // MARK: - Manual Save

    /// Replace with the draft and persist; also delete image files no longer referenced.
    func commit(_ newSnippets: [Snippet]) {
        let oldFiles = Set(snippets.compactMap { $0.imageFileName })
        let newFiles = Set(newSnippets.compactMap { $0.imageFileName })
        for f in oldFiles.subtracting(newFiles) {
            try? FileManager.default.removeItem(at: imagesDir.appendingPathComponent(f))
        }
        snippets = newSnippets
        save()
    }

    // MARK: - Persistence

    private func pngData(_ img: NSImage) -> Data? {
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Snippet].self, from: data) else { return }
        snippets = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(snippets) else { return }
        try? data.write(to: fileURL)
        SaveIndicator.shared.flash()
    }
}
