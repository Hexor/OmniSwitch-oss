//
//  SettingsStore.swift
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
import Carbon.HIToolbox

/// Persistence and assignment hub: App primary letters, summon hotkey, paste-zone entry keys, clipboard history limit.
///
/// App letter design:
///  - First time an app is seen, a unique letter is auto-assigned and persisted;
///  - Users can change letters in settings, or **leave blank = explicitly remove that app's shortcut** (no keycap shown in panel, mouse-only);
///  - `letters[bid]` values: a letter = that letter; `""` = user explicitly cleared; **key absent** = not yet assigned (will be auto-filled).
///
/// Uses **bundleID** as key (pid changes every launch, not suitable for persistence).
@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    /// A row in settings: current letter binding for an app (letter nil = no shortcut).
    struct AppShortcut: Identifiable {
        let bundleID: String
        var name: String
        var letter: Character?
        var id: String { bundleID }
    }

    enum AssignError: Error { case notLetter, duplicate, conflict(Character) }

    @Published private(set) var letters: [String: String] = [:]   // bundleID -> "a"(letter) / ""(explicitly none)
    @Published private(set) var names: [String: String] = [:]      // bundleID -> most recent display name

    /// Summon hotkey (default ⌃⌥W combo).
    @Published private(set) var hotkey: HotkeyConfig =
        .combo(keyCode: UInt32(kVK_ANSI_W), carbonModifiers: UInt32(controlKey | optionKey))

    /// Four primary entry keys for paste/link zones: clipboard (default v), snippets (default b), quick links (default q), commands (default m).
    /// All are letters, mutually distinct, and exclusive with app letters.
    @Published private(set) var clipboardKey: Character = "v"
    @Published private(set) var snippetKey: Character = "b"
    @Published private(set) var linkKey: Character = "q"
    @Published private(set) var commandKey: Character = "m"

    /// Clipboard history limit (1...50).
    @Published var clipboardHistoryLimit: Int = 20 {
        didSet {
            let v = min(max(clipboardHistoryLimit, 1), 50)
            if v != clipboardHistoryLimit { clipboardHistoryLimit = v; return }
            UserDefaults.standard.set(v, forKey: historyLimitKey)
            ClipboardHistory.shared.limit = v
            SaveIndicator.shared.flash()
        }
    }

    /// Whether to show icon in Dock (default false, menu bar agent only).
    @Published var showInDock: Bool = false {
        didSet {
            UserDefaults.standard.set(showInDock, forKey: showInDockKey)
            applyDockPolicy()
            SaveIndicator.shared.flash()
        }
    }

    private let lettersKey = "OmniSwitch.appLetters"
    private let namesKey = "OmniSwitch.appNames"
    private let hotkeyKey = "OmniSwitch.hotkey"
    private let clipboardKeyKey = "OmniSwitch.clipboardKey"
    private let snippetKeyKey = "OmniSwitch.snippetKey"
    private let linkKeyKey = "OmniSwitch.linkKey"
    private let commandKeyKey = "OmniSwitch.commandKey"
    private let historyLimitKey = "OmniSwitch.clipboardHistoryLimit"
    private let showInDockKey = "OmniSwitch.showInDock"

    private init() { load() }

    // MARK: - App Letters: Read / Auto-assign

    /// Get an app's letter (may be nil: user explicitly cleared); auto-assign a unique letter and persist if not yet assigned.
    @discardableResult
    func letter(forBundleID bid: String?, appName: String) -> Character? {
        guard let bid else { return autoLetter(for: appName) }
        var changed = false
        if names[bid] != appName { names[bid] = appName; changed = true }

        let result: Character?
        if let existing = letters[bid] {
            result = existing.first            // "" → nil (explicitly no letter)
        } else {
            let c = autoLetter(for: appName)
            letters[bid] = String(c)
            changed = true
            result = c
        }
        if changed { save() }
        return result
    }

    /// Reverse lookup: find the bundleID for a given letter (used to launch a closed app when its shortcut key is pressed).
    /// The four primary entry keys (clipboard/snippets/links/commands) are never treated as app letters — prevents stale data from hijacking entry keys.
    func bundleID(forLetter letter: Character) -> String? {
        let c = letter.lowercased().first ?? letter
        if c == clipboardKey || c == snippetKey || c == linkKey || c == commandKey { return nil }
        return letters.first(where: { $0.value.lowercased() == String(c) && !$0.value.isEmpty })?.key
    }

    /// Seed initial assignments using all current windows at startup.
    func seed(from windows: [WindowInfo]) {
        var seen = Set<String>()
        for w in windows {
            guard let bid = w.bundleID, !seen.contains(bid) else { continue }
            seen.insert(bid)
            letter(forBundleID: bid, appName: w.appName)
        }
    }

    // MARK: - Settings: Display + Manual Save

    /// All apps for settings page (including cleared ones, letter = nil), sorted by name.
    var allApps: [AppShortcut] {
        letters.keys.map { bid in
            AppShortcut(bundleID: bid, name: names[bid] ?? bid, letter: letters[bid]?.first)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Manually save letter drafts from the "App Shortcuts" tab.
    /// Validation: non-empty must be A–Z and mutually unique; **empty string is valid = remove that app's shortcut**.
    @discardableResult
    func applyLetters(_ drafts: [String: String]) -> Result<Void, AssignError> {
        var norm: [String: String] = [:]
        for (bid, raw) in drafts {
            if let c = raw.lowercased().first {
                guard c.isASCII, c.isLetter else { return .failure(.notLetter) }
                norm[bid] = String(c)
            } else {
                norm[bid] = ""              // empty = explicitly no letter
            }
        }
        let nonEmpty = norm.values.filter { !$0.isEmpty }
        if Set(nonEmpty).count != nonEmpty.count { return .failure(.duplicate) }
        // App letters must not conflict with the four primary entry keys
        let reserved: Set<Character> = [clipboardKey, snippetKey, linkKey, commandKey]
        for v in nonEmpty {
            if let c = v.first, reserved.contains(c) { return .failure(.conflict(c)) }
        }

        for (bid, v) in norm { letters[bid] = v }
        save()
        return .success(())
    }

    /// Manually save the two paste entry keys (used by Snippets tab Save); batch validation avoids cross-conflicts.
    @discardableResult
    func setPasteKeys(clipboard rawC: Character, snippet rawS: Character) -> Result<Void, AssignError> {
        guard let c = normalizedLetter(rawC), let s = normalizedLetter(rawS) else { return .failure(.notLetter) }
        // Two keys must be distinct, and neither may match the link/command entry keys
        guard c != s, c != linkKey, s != linkKey, c != commandKey, s != commandKey else { return .failure(.duplicate) }
        // Entry keys must not conflict with any app letters
        let appLetters = Set(letters.values.compactMap { $0.first })
        if appLetters.contains(c) { return .failure(.conflict(c)) }
        if appLetters.contains(s) { return .failure(.conflict(s)) }
        clipboardKey = c
        snippetKey = s
        let d = UserDefaults.standard
        d.set(String(c), forKey: clipboardKeyKey)
        d.set(String(s), forKey: snippetKeyKey)
        SaveIndicator.shared.flash()
        return .success(())
    }

    /// Manually save the link entry key (used by Links tab Save).
    @discardableResult
    func setLinkKey(_ raw: Character) -> Result<Void, AssignError> {
        guard let l = normalizedLetter(raw) else { return .failure(.notLetter) }
        // Must not match the other three entry keys
        guard l != clipboardKey, l != snippetKey, l != commandKey else { return .failure(.duplicate) }
        // Must not conflict with any app letters
        let appLetters = Set(letters.values.compactMap { $0.first })
        if appLetters.contains(l) { return .failure(.conflict(l)) }
        linkKey = l
        UserDefaults.standard.set(String(l), forKey: linkKeyKey)
        SaveIndicator.shared.flash()
        return .success(())
    }

    /// Manually save the command entry key (used by Commands tab Save).
    @discardableResult
    func setCommandKey(_ raw: Character) -> Result<Void, AssignError> {
        guard let m = normalizedLetter(raw) else { return .failure(.notLetter) }
        // Must not match the other three entry keys
        guard m != clipboardKey, m != snippetKey, m != linkKey else { return .failure(.duplicate) }
        // Must not conflict with any app letters
        let appLetters = Set(letters.values.compactMap { $0.first })
        if appLetters.contains(m) { return .failure(.conflict(m)) }
        commandKey = m
        UserDefaults.standard.set(String(m), forKey: commandKeyKey)
        SaveIndicator.shared.flash()
        return .success(())
    }

    // MARK: - Summon Hotkey (Tab 1, takes effect immediately)

    func setHotkey(_ c: HotkeyConfig) {
        hotkey = c
        if let data = try? JSONEncoder().encode(c) {
            UserDefaults.standard.set(data, forKey: hotkeyKey)
        }
        HotkeyManager.shared.apply(c)
        SaveIndicator.shared.flash()
    }

    // MARK: - Internal

    private func normalizedLetter(_ raw: Character) -> Character? {
        guard let c = raw.lowercased().first, c.isASCII, c.isLetter else { return nil }
        return c
    }

    private func usedLetters() -> Set<Character> {
        Set(letters.values.compactMap { $0.first })
    }

    /// Prefer an unused letter from the app name; fall back to the first available letter in the alphabet.
    private func autoLetter(for name: String) -> Character {
        var used = usedLetters()
        used.insert(clipboardKey); used.insert(snippetKey); used.insert(linkKey); used.insert(commandKey)   // auto-assign also avoids the four entry keys
        for c in name.lowercased() where c.isASCII && c.isLetter && !used.contains(c) { return c }
        for c in "abcdefghijklmnopqrstuvwxyz" where !used.contains(c) { return c }
        return "?"
    }

    private func load() {
        let d = UserDefaults.standard
        letters = (d.dictionary(forKey: lettersKey) as? [String: String]) ?? [:]
        names = (d.dictionary(forKey: namesKey) as? [String: String]) ?? [:]
        if let data = d.data(forKey: hotkeyKey),
           let cfg = try? JSONDecoder().decode(HotkeyConfig.self, from: data) {
            hotkey = cfg
        }
        if let c = d.string(forKey: clipboardKeyKey)?.first { clipboardKey = c }
        if let c = d.string(forKey: snippetKeyKey)?.first { snippetKey = c }
        if let c = d.string(forKey: linkKeyKey)?.first { linkKey = c }
        if let c = d.string(forKey: commandKeyKey)?.first { commandKey = c }
        if d.object(forKey: historyLimitKey) != nil {
            clipboardHistoryLimit = d.integer(forKey: historyLimitKey)
        }
        showInDock = d.bool(forKey: showInDockKey)
        reconcileEntryKeys()
    }

    /// Toggle Dock icon visibility based on setting.
    func applyDockPolicy() {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    }

    /// Migration/self-healing: if any app letter in historical data collides with the four entry keys
    /// (common for assignments made before linkKey was introduced, e.g. Chrome=g),
    /// remove that binding so it gets auto-reassigned next time — maintains the "app letter ≠ entry key" invariant
    /// and avoids false conflicts when saving in settings.
    private func reconcileEntryKeys() {
        let entryKeys: Set<Character> = [clipboardKey, snippetKey, linkKey, commandKey]
        let colliding = letters.filter { entryKeys.contains($0.value.lowercased().first ?? " ") }.map(\.key)
        guard !colliding.isEmpty else { return }
        for bid in colliding { letters.removeValue(forKey: bid) }
        UserDefaults.standard.set(letters, forKey: lettersKey)
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(letters, forKey: lettersKey)
        d.set(names, forKey: namesKey)
        SaveIndicator.shared.flash()
    }
}

/// Save indicator: call `flash()` after any setting is written to disk; the settings page shows a brief "Saved" hint.
@MainActor
final class SaveIndicator: ObservableObject {
    static let shared = SaveIndicator()
    @Published private(set) var tick = 0
    private init() {}
    func flash() { tick &+= 1 }
}
