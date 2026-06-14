//
//  ThumbnailService.swift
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
import ScreenCaptureKit

/// Captures window thumbnails using the public API ScreenCaptureKit (macOS 14+).
/// Fetches concurrently, returns incrementally, caches by window ID. Skips if Screen Recording permission is not granted (upper layer shows a placeholder).
///
/// Note: alt-tab falls back to private `CGSHWCaptureWindowList` on macOS 15 due to an SCK bug;
/// we currently use public SCK; robustness fallback for macOS 15 is deferred to Phase 3.
@MainActor
final class ThumbnailService {
    static let shared = ThumbnailService()
    private var cache: [CGWindowID: NSImage] = [:]

    func cached(_ id: CGWindowID) -> NSImage? { cache[id] }

    /// Get cached thumbnails for the given window IDs (used for instant pre-fill when invoking the panel).
    func cachedImages(for ids: [CGWindowID]) -> [CGWindowID: NSImage] {
        var result: [CGWindowID: NSImage] = [:]
        for id in ids where cache[id] != nil { result[id] = cache[id] }
        return result
    }

    /// Concurrently capture thumbnails for the given windows; each captured image is delivered incrementally via `onImage` (main thread) and written to cache.
    func capture(_ windows: [WindowInfo], onImage: @escaping (CGWindowID, NSImage) -> Void) async {
        guard Permissions.isScreenRecordingGranted else { return }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            NSLog("[OmniSwitch] failed to get SCShareableContent:\(error.localizedDescription)")
            return
        }

        let byID = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })

        await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
            for w in windows {
                guard let scWindow = byID[w.id] else { continue }
                group.addTask { (w.id, await Self.captureOne(scWindow)) }
            }
            for await (id, image) in group {
                guard let image else { continue }
                cache[id] = image
                onImage(id, image)
            }
        }
    }

    nonisolated private static func captureOne(_ window: SCWindow) async -> NSImage? {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        // Scale to max dimension ~ 720 pixels while maintaining aspect ratio (sharp even in the enlarged grid)
        let w = window.frame.width, h = window.frame.height
        let scale = min(1, 720 / max(w, h, 1))
        config.width = max(1, Int(w * scale))
        config.height = max(1, Int(h * scale))
        config.showsCursor = false
        config.scalesToFit = true
        do {
            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        } catch {
            return nil
        }
    }
}
