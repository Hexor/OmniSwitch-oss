//
//  TextInjector.swift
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
import Carbon.HIToolbox

/// Injects content into the "foreground app before the panel was invoked": writes to the system clipboard → activates the target app → simulates ⌘V paste. Requires accessibility permission.
///
/// Note: currently overwrites the user's clipboard content (no automatic restore); restore logic is deferred to Phase 3.
enum TextInjector {
    /// Paste a preset snippet (text / image).
    @MainActor
    static func paste(_ snippet: Snippet, into app: NSRunningApplication?) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch snippet.kind {
        case .text:
            guard !snippet.text.isEmpty else { NSSound.beep(); return }
            pb.setString(snippet.text, forType: .string)
        case .image:
            guard let img = SnippetStore.shared.image(for: snippet) else { NSSound.beep(); return }
            pb.writeObjects([img])
        }
        activateAndPaste(app)
    }

    /// Paste a text string (for text entries in clipboard history).
    @MainActor
    static func pasteText(_ text: String, into app: NSRunningApplication?) {
        guard !text.isEmpty else { NSSound.beep(); return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        activateAndPaste(app)
    }

    /// Paste an image (for image entries in clipboard history).
    @MainActor
    static func pasteImage(_ image: NSImage, into app: NSRunningApplication?) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        activateAndPaste(app)
    }

    // MARK: - Internal

    @MainActor
    private static func activateAndPaste(_ app: NSRunningApplication?) {
        app?.activate(options: [])
        // Wait for the target app to actually gain focus before sending ⌘V
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { sendCommandV() }
    }

    private static func sendCommandV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let v = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
