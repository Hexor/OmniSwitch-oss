//
//  ClipboardHistory.swift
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

/// Clipboard history: polls `NSPasteboard.changeCount`, pushes new content (text / image) into history, **persists to disk**.
///
/// - Storage:`Application Support/OmniSwitch/clipboard.json`(text + metadata) + `clipboard_images/`(image files on disk);
/// - Restored on launch; when the limit is exceeded, the oldest items are discarded (and their image files deleted);
/// - The "Clipboard" section in the pasteboard reads `items` here: entry key + number for direct select, or double-tap the entry key for the full list.
///
/// Note: history is stored as plain text and may contain copied sensitive content; users can "Clear Clipboard History" in settings.
@MainActor
final class ClipboardHistory: ObservableObject {
    static let shared = ClipboardHistory()

    /// A single history entry: text or image.
    struct Item: Identifiable {
        enum Kind { case text(String); case image(NSImage) }
        let id: UUID
        let kind: Kind
        fileprivate var imageFile: String?   // Filename after the image is saved to disk

        init(id: UUID = UUID(), kind: Kind, imageFile: String? = nil) {
            self.id = id; self.kind = kind; self.imageFile = imageFile
        }

        var text: String? { if case .text(let s) = kind { return s }; return nil }
        var image: NSImage? { if case .image(let i) = kind { return i }; return nil }
        var isImage: Bool { if case .image = kind { return true }; return false }
    }

    @Published private(set) var items: [Item] = []

    /// History limit (configured via SettingsStore); oldest items are discarded when exceeded.
    var limit: Int = 20 { didSet { trim(); persist() } }

    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount

    private let imagesDir: URL
    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let baseDir = support.appendingPathComponent("OmniSwitch", isDirectory: true)
        imagesDir = baseDir.appendingPathComponent("clipboard_images", isDirectory: true)
        fileURL = baseDir.appendingPathComponent("clipboard.json")
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        load()
    }

    /// Start monitoring (called once when AppDelegate launches).
    func start() {
        guard timer == nil else { return }
        lastChangeCount = NSPasteboard.general.changeCount
        captureCurrent()   // Capture the current clipboard as the newest entry at launch
        let t = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)   // Keep polling even when the panel/menu is shown
        timer = t
    }

    /// Actively capture the current clipboard (called before showing the panel to ensure recently copied content that hasn't been polled yet is in the history).
    func captureNow() { poll() }

    func clear() {
        removeImageFiles(of: items)
        items.removeAll()
        persist()
    }

    // MARK: - Capture

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        captureCurrent()
    }

    private func captureCurrent() {
        let pb = NSPasteboard.general
        let item: Item?
        if let s = pb.string(forType: .string), !s.isEmpty {
            item = Item(kind: .text(s))
        } else if let img = NSImage(pasteboard: pb) {
            item = Item(kind: .image(img))
        } else {
            item = nil
        }
        guard let item else { return }
        // Deduplication: skip if the text is identical to the latest entry (don't stack repeated copies of the same content)
        if let t = item.text, t == items.first?.text { return }
        items.insert(item, at: 0)
        trim()
        persist()
    }

    private func trim() {
        guard items.count > limit else { return }
        removeImageFiles(of: Array(items[limit...]))
        items.removeLast(items.count - limit)
    }

    // MARK: - Persistence

    private struct Stored: Codable {
        let id: UUID
        let isImage: Bool
        let text: String?
        let imageFile: String?
    }

    /// Write in-memory history to disk; save image files first if not already on disk and record the filename.
    private func persist() {
        var stored: [Stored] = []
        for i in items.indices {
            switch items[i].kind {
            case .text(let s):
                stored.append(Stored(id: items[i].id, isImage: false, text: s, imageFile: nil))
            case .image(let img):
                if items[i].imageFile == nil, let data = pngData(img) {
                    let name = items[i].id.uuidString + ".png"
                    try? data.write(to: imagesDir.appendingPathComponent(name))
                    items[i].imageFile = name
                }
                stored.append(Stored(id: items[i].id, isImage: true, text: nil, imageFile: items[i].imageFile))
            }
        }
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: fileURL)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode([Stored].self, from: data) else { return }
        items = stored.compactMap { s in
            if s.isImage {
                guard let file = s.imageFile,
                      let img = NSImage(contentsOf: imagesDir.appendingPathComponent(file)) else { return nil }
                return Item(id: s.id, kind: .image(img), imageFile: file)
            } else {
                return Item(id: s.id, kind: .text(s.text ?? ""), imageFile: nil)
            }
        }
    }

    private func removeImageFiles(of items: [Item]) {
        for it in items {
            if let f = it.imageFile {
                try? FileManager.default.removeItem(at: imagesDir.appendingPathComponent(f))
            }
        }
    }

    private func pngData(_ img: NSImage) -> Data? {
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
