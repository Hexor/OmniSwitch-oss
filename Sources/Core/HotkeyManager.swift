//
//  HotkeyManager.swift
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
import CoreGraphics

/// Hotkey configuration: two modes — chord (e.g. ⌃⌥W) or double-tap a modifier key (e.g. double-tap ⌘).
enum HotkeyConfig: Codable, Equatable {
    case combo(keyCode: UInt32, carbonModifiers: UInt32)
    case doubleModifier(ModifierKey)

    enum ModifierKey: String, Codable, CaseIterable {
        case command, option, control, shift

        /// The NSEvent modifier flag corresponding to this key.
        var flag: NSEvent.ModifierFlags {
            switch self {
            case .command: return .command
            case .option:  return .option
            case .control: return .control
            case .shift:   return .shift
            }
        }
        var symbol: String {
            switch self {
            case .command: return "⌘"
            case .option:  return "⌥"
            case .control: return "⌃"
            case .shift:   return "⇧"
            }
        }
        var displayName: String {
            switch self {
            case .command: return "⌘ Command"
            case .option:  return "⌥ Option"
            case .control: return "⌃ Control"
            case .shift:   return "⇧ Shift"
            }
        }
    }

    /// Human-readable string for the menu / settings page (e.g. "⌃⌥W", "Double-tap ⌘").
    var displayString: String {
        switch self {
        case .combo(let keyCode, let mods):
            return HotkeyConfig.modifierSymbols(mods) + HotkeyConfig.keyName(keyCode)
        case .doubleModifier(let m):
            return "Double-tap " + m.symbol
        }
    }

    static func modifierSymbols(_ carbonMods: UInt32) -> String {
        var s = ""
        if carbonMods & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonMods & UInt32(optionKey)  != 0 { s += "⌥" }
        if carbonMods & UInt32(shiftKey)   != 0 { s += "⇧" }
        if carbonMods & UInt32(cmdKey)     != 0 { s += "⌘" }
        return s
    }

    /// Virtual key code to display name (covers letters, digits, and common special keys, sufficient for the settings page).
    static func keyName(_ code: UInt32) -> String {
        let map: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
            kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
            kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
            kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: "Space", kVK_Return: "↩", kVK_Escape: "⎋", kVK_Tab: "⇥",
            kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12",
        ]
        return map[Int(code)] ?? "Key\(code)"
    }
}

/// Unified hotkey registrar: registers according to `SettingsStore.hotkey`; calls `apply` on config change via `SettingsStore.setHotkey` to re-register.
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()

    private var onTrigger: (() -> Void)?
    private var combo: GlobalHotkey?
    private var doubleWatcher: DoubleModifierWatcher?

    private init() {}

    /// Start: bind the trigger callback and register once with the current configuration.
    func start(onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
        apply(SettingsStore.shared.hotkey)
    }

    /// Register according to configuration; tears down the old registration first (the two modes are mutually exclusive).
    func apply(_ config: HotkeyConfig) {
        combo = nil
        doubleWatcher?.stop()
        doubleWatcher = nil

        guard let onTrigger else { return }
        switch config {
        case .combo(let keyCode, let mods):
            combo = GlobalHotkey(keyCode: keyCode, modifiers: mods, callback: onTrigger)
            NSLog(combo == nil ? "[OmniSwitch] ⚠️ chord registration failed" : "[OmniSwitch] hotkey registered:\(config.displayString)")
        case .doubleModifier(let mod):
            let w = DoubleModifierWatcher(modifier: mod, action: onTrigger)
            w.start()
            doubleWatcher = w
            NSLog("[OmniSwitch] hotkey registered:\(config.displayString) (requires accessibility permission)")
        }
    }
}

/// Double-tap modifier key watcher: triggers when the same modifier key is pressed twice "cleanly" within `interval`.
///
/// False-trigger prevention: if any regular key press occurs between the two presses (e.g., the C in ⌘C), or if other modifier keys are held during the press, it does not count as a double-tap.
/// Uses a session-level `CGEventTap` (requires accessibility permission) so it keeps firing even when the app owns the
/// foreground with no key window — the exact state a Dock icon (`.regular` policy) puts it in after the Settings window closes,
/// where NSEvent global/local monitors both fall silent.
@MainActor
final class DoubleModifierWatcher {
    private let modifier: HotkeyConfig.ModifierKey
    private let action: () -> Void
    private let interval: TimeInterval = 0.3

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var healthTimer: Timer?
    private var wasDown = false
    private var lastDownTime: TimeInterval = 0
    private var sawKeyDownSincePress = false

    init(modifier: HotkeyConfig.ModifierKey, action: @escaping () -> Void) {
        self.modifier = modifier
        self.action = action
    }

    func start() {
        // Listen via a session-level CGEventTap rather than NSEvent monitors.
        //
        // Why not NSEvent monitors: a *global* monitor never observes events routed to our own app, and a
        // *local* monitor only fires while one of our windows is key. With a Dock icon (`.regular` policy) the
        // app can be the frontmost application yet own no key window (e.g. right after the Settings window
        // closes) — in that state both monitors fall silent and the double-tap hotkey stops working. A
        // CGEventTap intercepts at the session layer, before per-application routing, so it keeps firing
        // regardless of activation policy or key-window state. Requires Accessibility permission (already required).
        let mask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let watcher = Unmanaged<DoubleModifierWatcher>.fromOpaque(refcon).takeUnretainedValue()
                MainActor.assumeIsolated { watcher.handle(type: type, event: event) }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            NSLog("[OmniSwitch] ⚠️ double-tap watcher: CGEventTap creation failed (check accessibility permission)")
            return
        }
        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        // Watchdog: the system can silently disable an event tap under load or after certain inputs, and the
        // disable notification isn't always delivered. Poll and re-arm so the hotkey never stays dead.
        // (Same defensive pattern Hammerspoon / AltTab use for their taps.)
        healthTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let tap = self.eventTap, !CGEvent.tapIsEnabled(tap: tap) else { return }
                NSLog("[OmniSwitch] ⚠️ double-tap watchdog: tap was disabled → re-enabling")
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        }
    }

    func stop() {
        healthTimer?.invalidate()
        healthTimer = nil
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        runLoopSource = nil
        eventTap = nil
    }

    /// CGEventTap entry point (always invoked on the main run loop). Routes taps into the double-tap logic
    /// and re-arms the tap if the system ever disables it (timeout / user input).
    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            NSLog("[OmniSwitch] ⚠️ double-tap tap disabled (type=\(type.rawValue)) → re-enabling")
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard let ns = NSEvent(cgEvent: event) else { return }
        switch type {
        case .keyDown:      sawKeyDownSincePress = true   // a real key between taps cancels the double-tap (e.g. the C in ⌘C)
        case .flagsChanged: handleFlags(ns)
        default:            break
        }
    }

    private func handleFlags(_ e: NSEvent) {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let target = modifier.flag
        let isDown = flags.contains(target)
        defer { wasDown = isDown }
        // Only trigger on the press edge (false → true)
        guard isDown, !wasDown else { return }
        // Other modifier keys are held during press → not a clean double-tap, reset the timer
        if !flags.subtracting(target).isEmpty { lastDownTime = 0; sawKeyDownSincePress = false; return }

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastDownTime <= interval && !sawKeyDownSincePress {
            NSLog("[OmniSwitch] double-tap \(modifier) detected → trigger")
            action()
            lastDownTime = 0
        } else {
            lastDownTime = now
        }
        sawKeyDownSincePress = false   // Start a new interval to monitor whether it gets interrupted
    }
}
