//
//  SettingsView.swift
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

import SwiftUI
import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

/// Settings window: three tabs — General / App Shortcuts / Snippets.
/// - General tab: changes take effect immediately (for testing hotkeys on the fly).
/// - App Shortcuts / Snippets tab: **draft + manual save**; a "Saved" toast appears at the bottom after saving.
struct SettingsView: View {
    @ObservedObject private var saver = SaveIndicator.shared
    @State private var showSaved = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            AppShortcutsTab()
                .tabItem { Label("App Shortcuts", systemImage: "keyboard") }
            SnippetsTab()
                .tabItem { Label("Snippets", systemImage: "doc.on.clipboard") }
            LinksTab()
                .tabItem { Label("Links", systemImage: "link") }
            CommandsTab()
                .tabItem { Label("Commands", systemImage: "terminal") }
            LicenseSettingsTab()
                .tabItem { Label("License", systemImage: "key.fill") }
        }
        .frame(width: 580, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { savedToast }
        .onChange(of: saver.tick) { _, _ in pingSaved() }
    }

    @ViewBuilder private var savedToast: some View {
        if showSaved {
            Label("Saved", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.green.opacity(0.92), in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                .padding(.bottom, 16)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private func pingSaved() {
        withAnimation(.easeOut(duration: 0.2)) { showSaved = true }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if !Task.isCancelled { withAnimation(.easeIn(duration: 0.3)) { showSaved = false } }
        }
    }
}

// MARK: - General (activation hotkey + permissions, immediate effect)

private enum HKMode { case combo, doubleMod }

private struct GeneralSettingsTab: View {
    @ObservedObject private var store = SettingsStore.shared
    @State private var accessibility = Permissions.isAccessibilityTrusted
    @State private var screenRecording = Permissions.isScreenRecordingGranted
    @State private var mode: HKMode = .combo
    @State private var modKey: HotkeyConfig.ModifierKey = .command

    var body: some View {
        Form {
            Section("Activation Hotkey") {
                Picker("Trigger", selection: $mode) {
                    Text("Key Combo").tag(HKMode.combo)
                    Text("Double-tap Modifier").tag(HKMode.doubleMod)
                }
                .pickerStyle(.segmented)

                if mode == .combo {
                    LabeledContent("Hotkey") { HotkeyRecorderButton() }
                    Text("Click the button, then press your shortcut (must include ⌘ / ⌥ / ⌃ / ⇧). Applies immediately.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Picker("Modifier", selection: $modKey) {
                        ForEach(HotkeyConfig.ModifierKey.allCases, id: \.self) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    Text("Double-tap this modifier to open the panel. Requires Accessibility; normal copy/paste won't trigger it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Dock") {
                Toggle("Show in Dock", isOn: Binding(
                    get: { store.showInDock },
                    set: { store.showInDock = $0 }
                ))
                Text("When enabled, OmniSwitch shows a Dock icon. Click the Dock icon to open Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Permissions") {
                permissionRow("Accessibility (required to switch windows and paste)", granted: accessibility) {
                    Permissions.promptAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                permissionRow("Screen Recording (thumbnails / window titles)", granted: screenRecording) {
                    Permissions.requestScreenRecording()
                    Permissions.openScreenRecordingSettings()
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            accessibility = Permissions.isAccessibilityTrusted
            screenRecording = Permissions.isScreenRecordingGranted
            syncModeFromStore()
        }
        .onChange(of: mode) { _, m in applyMode(m) }
        .onChange(of: modKey) { _, k in if mode == .doubleMod { store.setHotkey(.doubleModifier(k)) } }
    }

    private func syncModeFromStore() {
        switch store.hotkey {
        case .combo:                  mode = .combo
        case .doubleModifier(let m):  modKey = m; mode = .doubleMod
        }
    }

    private func applyMode(_ m: HKMode) {
        switch m {
        case .combo:
            if case .combo = store.hotkey { return }
            store.setHotkey(.combo(keyCode: UInt32(kVK_ANSI_W),
                                   carbonModifiers: UInt32(controlKey | optionKey)))
        case .doubleMod:
            store.setHotkey(.doubleModifier(modKey))
        }
    }

    @ViewBuilder
    private func permissionRow(_ title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Grant Access…", action: action)
            }
        }
    }
}

/// Hotkey recording button: click to enter recording mode, capture the next modifier+key combination and save it as the hotkey.
private struct HotkeyRecorderButton: View {
    @ObservedObject private var store = SettingsStore.shared
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(action: toggle) {
            Text(label)
                .font(.system(.body, design: .rounded).weight(.medium))
                .frame(minWidth: 96)
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(recording ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onDisappear(perform: stop)
    }

    private var label: String {
        if recording { return "Press shortcut…" }
        if case .combo = store.hotkey { return store.hotkey.displayString }
        return "Click to Record"
    }

    private func toggle() { recording ? stop() : start() }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            handle(e); return nil
        }
    }

    private func stop() {
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    }

    private func handle(_ e: NSEvent) {
        if e.keyCode == 53 { stop(); return }
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !mods.isEmpty else { return }
        store.setHotkey(.combo(keyCode: UInt32(e.keyCode), carbonModifiers: carbonFlags(mods)))
        stop()
    }

    private func carbonFlags(_ ns: NSEvent.ModifierFlags) -> UInt32 {
        var c: UInt32 = 0
        if ns.contains(.command) { c |= UInt32(cmdKey) }
        if ns.contains(.option)  { c |= UInt32(optionKey) }
        if ns.contains(.control) { c |= UInt32(controlKey) }
        if ns.contains(.shift)   { c |= UInt32(shiftKey) }
        return c
    }
}

// MARK: - App Shortcuts (draft + manual save; leave blank to delete)

private struct AppShortcutsTab: View {
    @ObservedObject private var store = SettingsStore.shared
    @State private var apps: [SettingsStore.AppShortcut] = []
    @State private var draft: [String: String] = [:]      // bundleID -> letter (may be empty)
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("One unique letter per app for instant access; **leave blank to remove the shortcut** (still clickable).")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
                Button("Save", action: save)
                    .keyboardShortcut("s", modifiers: .command)
            }
            .padding(12)
            Divider()
            if apps.isEmpty {
                emptyState("No apps recorded yet", hint: "Open the switcher once to auto-generate initial bindings")
            } else {
                List {
                    ForEach(apps) { app in
                        AppShortcutRow(app: app, text: bindingFor(app.bundleID))
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: reload)
    }

    private func reload() {
        apps = store.allApps
        draft = Dictionary(uniqueKeysWithValues: apps.map {
            ($0.bundleID, $0.letter.map { String($0).uppercased() } ?? "")
        })
        errorText = nil
    }

    private func bindingFor(_ bid: String) -> Binding<String> {
        Binding(get: { draft[bid] ?? "" }, set: { draft[bid] = $0 })
    }

    private func save() {
        switch store.applyLetters(draft) {
        case .success:
            errorText = nil
            reload()
        case .failure(let e):
            switch e {
            case .duplicate:       errorText = "Duplicate letter"
            case .notLetter:       errorText = "Only A–Z or blank"
            case .conflict(let c): errorText = "Letter \(String(c).uppercased()) conflicts with a quick-access key"
            }
        }
    }
}

private struct AppShortcutRow: View {
    let app: SettingsStore.AppShortcut
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            appIcon(for: app.bundleID)
                .resizable().frame(width: 22, height: 22)
            Text(app.name).lineLimit(1)
            Spacer()
            TextField("None", text: $text)
                .frame(width: 50)
                .multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func appIcon(for bundleID: String) -> Image {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
        }
        return Image(systemName: "app.dashed")
    }
}

// MARK: - Snippets (draft + manual save)

private struct SnippetsTab: View {
    @ObservedObject private var store = SnippetStore.shared
    @ObservedObject private var settings = SettingsStore.shared

    @State private var draft: [Snippet] = []
    @State private var clipKey = ""
    @State private var snipKey = ""
    @State private var limit = 20
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Snippets").font(.headline)
                Spacer()
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
                Button(action: addText) { Label("Text", systemImage: "plus") }
                Button(action: pickImage) { Label("Image", systemImage: "photo") }
                Button("Save", action: save)
                    .keyboardShortcut("s", modifiers: .command)
            }
            .padding(12)
            Divider()
            entrySettings.padding(12)
            Divider()
            if draft.isEmpty {
                emptyState("No snippets yet", hint: "Add text or images, then Save. Paste by number from the panel.")
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach($draft) { $snip in
                            SnippetEditor(snippet: $snip,
                                          image: store.image(for: snip),
                                          onDelete: { draft.removeAll { $0.id == snip.id } })
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: reload)
    }

    private var entrySettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 24) {
                labeledField("Clipboard key", text: $clipKey)
                labeledField("Snippet key", text: $snipKey)
                Spacer()
            }
            HStack(spacing: 16) {
                Stepper("Clipboard history limit: \(limit)", value: $limit, in: 1...50).fixedSize()
                Button("Clear Clipboard History") { ClipboardHistory.shared.clear() }
                Spacer()
            }
            Text("From the panel, press a key + number to pick directly (e.g. \(clipKey.isEmpty ? "V" : clipKey.uppercased())1); double-tap the key for the full list. Both keys must be distinct letters. Click Save to apply.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func labeledField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField("", text: text)
                .frame(width: 44)
                .multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func reload() {
        draft = store.snippets
        clipKey = String(settings.clipboardKey).uppercased()
        snipKey = String(settings.snippetKey).uppercased()
        limit = settings.clipboardHistoryLimit
        errorText = nil
    }

    private func addText() {
        var s = Snippet()
        s.name = "New text snippet"
        s.kind = .text
        draft.append(s)
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .gif, .image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let f = store.saveImageFile(from: url) {
            var s = Snippet()
            s.name = url.deletingPathExtension().lastPathComponent
            s.kind = .image
            s.imageFileName = f
            draft.append(s)
        }
    }

    private func save() {
        guard let c = clipKey.lowercased().first, let sk = snipKey.lowercased().first else {
            errorText = "Keys must be letters"; return
        }
        switch settings.setPasteKeys(clipboard: c, snippet: sk) {
        case .failure(let e):
            switch e {
            case .duplicate:        errorText = "Keys must be different"
            case .notLetter:        errorText = "Keys must be letters"
            case .conflict(let ch): errorText = "Key \(String(ch).uppercased()) conflicts with an app letter"
            }
            return
        case .success:
            break
        }
        settings.clipboardHistoryLimit = limit
        store.commit(draft)
        errorText = nil
    }
}

private struct SnippetEditor: View {
    @Binding var snippet: Snippet
    let image: NSImage?
    let onDelete: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: snippet.kind == .image ? "photo" : "text.alignleft")
                        .foregroundStyle(.secondary)
                    TextField("Name", text: $snippet.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                    Spacer()
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
                if snippet.kind == .text {
                    TextEditor(text: $snippet.text)
                        .font(.system(size: 12))
                        .frame(height: 72)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))
                } else if let image {
                    Image(nsImage: image)
                        .resizable().aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 90, alignment: .leading)
                } else {
                    Text("(image file missing)").font(.caption).foregroundStyle(.red)
                }
            }
            .padding(4)
        }
    }
}

// MARK: - Quick Links (draft + manual save)

private struct LinksTab: View {
    @ObservedObject private var store = LinkStore.shared
    @ObservedObject private var settings = SettingsStore.shared

    @State private var draft: [QuickLink] = []
    @State private var linkKey = ""
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Quick Links").font(.headline)
                Spacer()
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
                Button(action: addLink) { Label("Add", systemImage: "plus") }
                Button("Save", action: save)
                    .keyboardShortcut("s", modifiers: .command)
            }
            .padding(12)
            Divider()
            entrySettings.padding(12)
            Divider()
            if draft.isEmpty {
                emptyState("No quick links yet", hint: "Add a URL and Save. Open it by number from the panel.")
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach($draft) { $link in
                            LinkEditor(link: $link, onDelete: { draft.removeAll { $0.id == link.id } })
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: reload)
    }

    private var entrySettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Links key").font(.caption).foregroundStyle(.secondary)
                    TextField("", text: $linkKey)
                        .frame(width: 44)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.roundedBorder)
                }
                Spacer()
            }
            Text("Supports web URLs (https://…) and app URL schemes (e.g. slack://channel?team=…&id=…), opened just like Terminal's `open`. From the panel, press \(linkKey.isEmpty ? "Q" : linkKey.uppercased()) + number to open directly, or double-tap for the full list. The key must be a letter, distinct from the clipboard and snippet keys.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func reload() {
        draft = store.links
        linkKey = String(settings.linkKey).uppercased()
        errorText = nil
    }

    private func addLink() {
        var l = QuickLink()
        l.name = "New link"
        draft.append(l)
    }

    private func save() {
        guard let l = linkKey.lowercased().first else {
            errorText = "Key must be a letter"; return
        }
        switch settings.setLinkKey(l) {
        case .failure(let e):
            switch e {
            case .duplicate:        errorText = "Key must differ from clipboard / snippet keys"
            case .notLetter:        errorText = "Key must be a letter"
            case .conflict(let ch): errorText = "Key \(String(ch).uppercased()) conflicts with an app letter"
            }
            return
        case .success:
            break
        }
        store.commit(draft)
        reload()
        errorText = nil
    }
}

private struct LinkEditor: View {
    @Binding var link: QuickLink
    let onDelete: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "globe").foregroundStyle(.secondary)
                    TextField("Name", text: $link.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)
                    Spacer()
                    Button { LinkOpener.open(link.url) } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .buttonStyle(.borderless)
                    .disabled(link.url.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("Open now")
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
                TextField("https://example.com   or   slack://channel?team=…&id=…", text: $link.url)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .disableAutocorrection(true)
            }
            .padding(4)
        }
    }
}

// MARK: - Custom Commands (draft + manual save)

private struct CommandsTab: View {
    @ObservedObject private var store = CommandStore.shared
    @ObservedObject private var settings = SettingsStore.shared

    @State private var draft: [Command] = []
    @State private var cmdKey = ""
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Custom Commands").font(.headline)
                Spacer()
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
                Button(action: addCommand) { Label("Add", systemImage: "plus") }
                Button("Save", action: save)
                    .keyboardShortcut("s", modifiers: .command)
            }
            .padding(12)
            Divider()
            entrySettings.padding(12)
            Divider()
            if draft.isEmpty {
                emptyState("No commands yet", hint: "Add a shell command and Save. Run it by number from the panel.")
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach($draft) { $cmd in
                            CommandEditor(command: $cmd, onDelete: { draft.removeAll { $0.id == cmd.id } })
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: reload)
    }

    private var entrySettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Commands key").font(.caption).foregroundStyle(.secondary)
                    TextField("", text: $cmdKey)
                        .frame(width: 44)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.roundedBorder)
                }
                Spacer()
            }
            Text("Shell commands run via `/bin/bash -c`. Supports any script (./xxx.sh, python xxx.py, etc.). From the panel, press \(cmdKey.isEmpty ? "M" : cmdKey.uppercased()) + number to run directly, or double-tap for the full list. The key must be a letter, distinct from clipboard, snippet, and link keys.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func reload() {
        draft = store.commands
        cmdKey = String(settings.commandKey).uppercased()
        errorText = nil
    }

    private func addCommand() {
        var c = Command()
        c.name = "New command"
        draft.append(c)
    }

    private func save() {
        guard let k = cmdKey.lowercased().first else {
            errorText = "Key must be a letter"; return
        }
        switch settings.setCommandKey(k) {
        case .failure(let e):
            switch e {
            case .duplicate:        errorText = "Key must differ from clipboard / snippet / link keys"
            case .notLetter:        errorText = "Key must be a letter"
            case .conflict(let ch): errorText = "Key \(String(ch).uppercased()) conflicts with an app letter"
            }
            return
        case .success:
            break
        }
        store.commit(draft)
        reload()
        errorText = nil
    }
}

private struct CommandEditor: View {
    @Binding var command: Command
    let onDelete: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "terminal").foregroundStyle(.secondary)
                    TextField("Name", text: $command.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)
                    Spacer()
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
                TextEditor(text: $command.command)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 60)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))
                    .disableAutocorrection(true)
                Text("e.g. ./backup.sh, python3 ~/script.py, open -a Safari https://example.com")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(4)
        }
    }
}

// MARK: - Shared Utilities

@ViewBuilder
private func emptyState(_ title: String, hint: String) -> some View {
    VStack(spacing: 8) {
        Image(systemName: "tray").font(.system(size: 34)).foregroundStyle(.secondary)
        Text(title).font(.headline)
        Text(hint).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding()
}
