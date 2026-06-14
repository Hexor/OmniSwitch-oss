//
//  SwitcherViewModel.swift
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
import SwiftUI
import Combine

/// Switching panel state machine (two-level drill-down, no Enter key required throughout):
///  - First screen `.apps`: top area selects App; bottom area splits into left/right columns (Clipboard / Snippets), **directly tiling the most recent items**.
///    Entry key acts as prefix: after pressing the entry key, a number directly selects the visible item (e.g. V, 1); pressing the entry key twice (V, V) enters the second-layer full list.
///  - `.windows(pid)`: windows of a multi-window App, accessible by number;
///  - `.clipboard` / `.snippets`: full list, paste by number (1-9, a-z index).
@MainActor
final class SwitcherViewModel: ObservableObject {
    enum Stage: Equatable {
        case apps
        case windows(pid_t)
        case clipboard
        case snippets
        case links
        case commands
    }

    /// Prefix state on the first screen: "entry key pressed, waiting for second key".
    enum Prefix: Equatable { case clipboard, snippet, link, command }

    @Published private(set) var apps: [AppEntry] = []
    @Published private(set) var stage: Stage = .apps
    @Published private(set) var pending: Prefix?      // First screen prefix: waiting for direct number pick / re-press entry key to enter second layer
    @Published private(set) var thumbnails: [CGWindowID: NSImage] = [:]
    @Published private(set) var screenRecordingGranted = Permissions.isScreenRecordingGranted

    // Paste/link area data (snapshotted at invocation, static during display to avoid flickering)
    @Published private(set) var clipItems: [ClipboardHistory.Item] = []
    @Published private(set) var snippetItems: [Snippet] = []
    @Published private(set) var linkItems: [QuickLink] = []
    @Published private(set) var commandItems: [Command] = []
    @Published private(set) var clipboardKey: Character = "v"
    @Published private(set) var snippetKey: Character = "b"
    @Published private(set) var linkKey: Character = "q"
    @Published private(set) var commandKey: Character = "m"

    var drilledApp: AppEntry? {
        if case .windows(let pid) = stage { return apps.first { $0.pid == pid } }
        return nil
    }

    func reset(_ apps: [AppEntry]) {
        self.apps = apps
        stage = .apps
        pending = nil
        let ids = apps.flatMap { $0.windows.map(\.id) }
        thumbnails = ThumbnailService.shared.cachedImages(for: ids)
        screenRecordingGranted = Permissions.isScreenRecordingGranted
        clipItems = ClipboardHistory.shared.items
        snippetItems = SnippetStore.shared.snippets
        linkItems = LinkStore.shared.links
        commandItems = CommandStore.shared.commands
        clipboardKey = SettingsStore.shared.clipboardKey
        snippetKey = SettingsStore.shared.snippetKey
        linkKey = SettingsStore.shared.linkKey
        commandKey = SettingsStore.shared.commandKey
    }

    enum InputResult {
        case fire(WindowInfo)                 // Window hit → switch
        case awaiting                         // Entered prefix wait state (first screen highlights a column, not closing)
        case drilled                          // Entered second layer (with animation)
        case pasteClip(ClipboardHistory.Item) // Clipboard item hit → paste
        case pasteSnippet(Snippet)            // Snippet hit → paste
        case openLink(QuickLink)              // Quick link hit → open
        case runCommand(Command)             // Command hit → execute
        case launchApp(bundleID: String, appName: String)  // Closed app → launch
        case rejected                         // No match
    }

    func input(_ ch: Character) -> InputResult {
        let c = ch.lowercased().first ?? ch
        switch stage {
        case .apps:
            if let p = pending { return resolvePrefixed(c, p) }
            // App first-level letter
            if let app = apps.first(where: { $0.letter == c }) {
                if app.isMulti { drill(to: .windows(app.pid)); return .drilled }
                return .fire(app.windows[0])
            }
            // Entry key → enter prefix wait state (meaningful only if list is non-empty); entry keys take priority over closed-app reverse lookup
            if c == clipboardKey, !clipItems.isEmpty { pending = .clipboard; return .awaiting }
            if c == snippetKey, !snippetItems.isEmpty { pending = .snippet; return .awaiting }
            if c == linkKey, !linkItems.isEmpty { pending = .link; return .awaiting }
            if c == commandKey, !commandItems.isEmpty { pending = .command; return .awaiting }
            // No match among running apps → reverse lookup of closed apps (letter assigned but no current window)
            if let bid = SettingsStore.shared.bundleID(forLetter: c) {
                return .launchApp(bundleID: bid, appName: SettingsStore.shared.names[bid] ?? bid)
            }
            return .rejected

        case .windows(let pid):
            guard let app = apps.first(where: { $0.pid == pid }) else { return .rejected }
            if let i = index(of: c), i < app.windows.count { return .fire(app.windows[i]) }
            return .rejected

        case .clipboard:
            if let i = index(of: c), i < clipItems.count { return .pasteClip(clipItems[i]) }
            return .rejected

        case .snippets:
            if let i = index(of: c), i < snippetItems.count { return .pasteSnippet(snippetItems[i]) }
            return .rejected

        case .links:
            if let i = index(of: c), i < linkItems.count { return .openLink(linkItems[i]) }
            return .rejected

        case .commands:
            if let i = index(of: c), i < commandItems.count { return .runCommand(commandItems[i]) }
            return .rejected
        }
    }

    /// Second key under prefix state: re-press same entry key → enter second layer; number key → direct pick (first screen number semantics are globally valid).
    private func resolvePrefixed(_ c: Character, _ p: Prefix) -> InputResult {
        switch p {
        case .clipboard:
            if c == clipboardKey { pending = nil; drill(to: .clipboard); return .drilled }
            if let i = index(of: c), i < clipItems.count { pending = nil; return .pasteClip(clipItems[i]) }
            pending = nil; return .rejected
        case .snippet:
            if c == snippetKey { pending = nil; drill(to: .snippets); return .drilled }
            if let i = index(of: c), i < snippetItems.count { pending = nil; return .pasteSnippet(snippetItems[i]) }
            pending = nil; return .rejected
        case .link:
            if c == linkKey { pending = nil; drill(to: .links); return .drilled }
            if let i = index(of: c), i < linkItems.count { pending = nil; return .openLink(linkItems[i]) }
            pending = nil; return .rejected
        case .command:
            if c == commandKey { pending = nil; drill(to: .commands); return .drilled }
            if let i = index(of: c), i < commandItems.count { pending = nil; return .runCommand(commandItems[i]) }
            pending = nil; return .rejected
        }
    }

    @discardableResult
    func back() -> Bool {
        if pending != nil { pending = nil; return true }   // Cancel prefix wait first
        switch stage {
        case .apps:
            return false
        case .windows, .clipboard, .snippets, .links, .commands:
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { stage = .apps }
            return true
        }
    }

    // For mouse clicks to directly enter the second layer (equivalent to keyboard prefix)
    func enterWindows(_ pid: pid_t) { drill(to: .windows(pid)) }
    func enterClipboard() { pending = nil; drill(to: .clipboard) }
    func enterSnippets() { pending = nil; drill(to: .snippets) }
    func enterLinks() { pending = nil; drill(to: .links) }
    func enterCommands() { pending = nil; drill(to: .commands) }

    private func drill(to target: Stage) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { stage = target }
    }

    private func index(of c: Character) -> Int? {
        LabelEngine.indexChars.firstIndex(of: c)
    }
}
