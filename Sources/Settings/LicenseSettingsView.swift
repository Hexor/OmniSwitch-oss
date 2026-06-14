//
//  LicenseSettingsView.swift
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

// MARK: - License Settings Tab

/// License tab in Settings: observes `LicenseService.shared.entitlement` and switches between three states.
struct LicenseSettingsTab: View {
    @ObservedObject private var service = LicenseService.shared

    var body: some View {
        Form {
            switch service.entitlement {
            case .trial(let used, let limit):
                if service.needsReverification { reverifySection() }
                else { trialSection(used: used, limit: limit) }
            case .licensed(let info):
                licensedSection(info)
            case .expired:
                if service.needsReverification { reverifySection() }
                else { expiredSection() }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .windowBackgroundColor))
        .task { await service.refresh() }
    }

    // Trial state: progress bar + activation form
    @ViewBuilder private func trialSection(used: Int, limit: Int) -> some View {
        Section("Trial") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(used) / \(limit) activations used")
                        .font(.body.weight(.medium))
                    Spacer()
                    Text("\(max(limit - used, 0)) left")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(min(used, limit)), total: Double(limit))
                Text("After the free trial, enter a license key to use OmniSwitch forever (each key activates up to 3 devices).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
        Section("Activation") {
            ActivationForm()
        }
    }

    // Activated state: masked license key + product + device count + deactivation
    @ViewBuilder private func licensedSection(_ info: LicenseInfo) -> some View {
        Section("Activated") {
            LabeledContent("Status") {
                if info.isTimeLimited {
                    Label("Beta License", systemImage: "hourglass").foregroundStyle(.orange)
                } else {
                    Label("Lifetime License", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                }
            }
            LabeledContent("Product", value: info.product)
            LabeledContent("License Key", value: LicenseFormat.masked(info.licenseKey))
            LabeledContent("Activated Devices") {
                Text(LicenseFormat.machines(service.activationSummary))
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Activated on This Mac", value: info.activatedAt.formatted(date: .abbreviated, time: .shortened))
            if let last = service.lastValidated {
                LabeledContent("Last Verified", value: last.formatted(.relative(presentation: .named)))
            }
        }
        if info.isTimeLimited {
            Section {
                Label("Beta license — keep it active by connecting to the internet at least once every 14 days.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            DeactivateButton()
        } footer: {
            Text("Deactivating this Mac frees up a slot and returns it to trial mode; the token will be removed from this Mac's Keychain.")
                .font(.caption)
        }
    }

    // Expired state: warning + activation form
    @ViewBuilder private func expiredSection() -> some View {
        Section("Trial Ended") {
            VStack(alignment: .leading, spacing: 6) {
                Label("You've used all 200 free activations", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Enter a license key to resume immediately.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
        Section("Activation") {
            ActivationForm()
        }
    }

    // Reverification needed (e.g. a beta token whose 14-day window lapsed offline): reconnect prompt + retry + activation form (no Buy). Standard perpetual licenses never reach here.
    @ViewBuilder private func reverifySection() -> some View {
        Section("License Verification") {
            VStack(alignment: .leading, spacing: 6) {
                Label("Reconnect to verify your license", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
                Text("Your license needs to be re-verified online. Reconnect to the internet, then retry.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            RetryVerificationButton()
        }
        Section("Activation") {
            ActivationForm(showBuy: false)
        }
    }
}

// MARK: - Activation Form (shared between Settings and trial gate)

/// License key input + Activate / Buy buttons + loading spinner + error display. Calls `onActivated` on success.
struct ActivationForm: View {
    /// Whether to show the "Buy…" button. Hidden in the reconnect gate (the user already owns a license).
    var showBuy: Bool = true
    /// Activation success callback (no-op by default; the trial gate uses it to dismiss the panel and restore invocation).
    var onActivated: (LicenseInfo) -> Void = { _ in }

    @State private var code = ""
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("OMNI-XXXXX-XXXXX-XXXXX-XXXXX", text: $code)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .disableAutocorrection(true)
                .disabled(busy)
                .onSubmit(activate)

            HStack(spacing: 10) {
                Button(action: activate) {
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Activate")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(busy || normalizedCode.isEmpty)

                if showBuy {
                    Button("Buy…") { openProductPage() }
                        .disabled(busy)
                }

                Spacer()
            }

            if let errorText {
                Label(errorText, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private var normalizedCode: String { LicenseKey.normalize(code) }

    private func activate() {
        guard !busy, !normalizedCode.isEmpty else { return }
        busy = true
        errorText = nil
        Task {
            let result = await LicenseService.shared.activate(code: code)
            busy = false
            switch result {
            case .success(let info):
                code = ""
                onActivated(info)
            case .failure(let err):
                errorText = err.errorDescription
            }
        }
    }

    private func openProductPage() {
        if let url = URL(string: LicenseURLs.productPage) { NSWorkspace.shared.open(url) }
    }
}

/// Deactivate-this-Mac button with loading spinner and error display.
private struct DeactivateButton: View {
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        HStack {
            Button(role: .destructive, action: deactivate) {
                if busy { ProgressView().controlSize(.small) } else { Text("Deactivate This Mac") }
            }
            .disabled(busy)
            if let errorText {
                Text(errorText).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func deactivate() {
        busy = true
        errorText = nil
        Task {
            let result = await LicenseService.shared.deactivate()
            busy = false
            if case .failure(let err) = result { errorText = err.errorDescription }
        }
    }
}

/// "Retry now" button for the reverification state: forces one online validation (bypassing the daily throttle).
private struct RetryVerificationButton: View {
    @State private var busy = false

    var body: some View {
        Button(action: retry) {
            if busy { ProgressView().controlSize(.small) } else { Label("Retry now", systemImage: "arrow.clockwise") }
        }
        .disabled(busy)
    }

    private func retry() {
        guard !busy else { return }
        busy = true
        Task {
            await LicenseService.shared.retryValidation()
            busy = false
        }
    }
}

// MARK: - Trial Gate Content (shown on expiry interception panel)

/// Trial gate content. Two modes, chosen by `hadLicenseKey`:
///  - **Reconnect** (was activated before, now unauthorized — typically a beta token whose `exp` lapsed offline): "verify your license" + Retry + key entry; no purchase/trial copy.
///  - **Trial ended** (never activated): the original purchase/activate copy.
/// A standard perpetual license never reaches the reconnect mode (its token has no `exp`, so it stays `.licensed` offline forever).
struct TrialGateView: View {
    var onActivated: () -> Void = {}
    var onClose: () -> Void = {}

    @ObservedObject private var service = LicenseService.shared
    @State private var retrying = false

    var body: some View {
        Group {
            if service.hadLicenseKey {
                reconnectContent
            } else {
                trialEndedContent
            }
        }
        .padding(24)
        .frame(width: 420)
    }

    // Reconnect mode: license needs online reverification.
    @ViewBuilder private var reconnectContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 34))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Verify Your License").font(.title2.weight(.semibold))
                    Text("Reconnect to the internet to verify your license, then reopen.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(action: retry) {
                if retrying {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Retry now", systemImage: "arrow.clockwise")
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(retrying)

            Divider()

            Text("Or enter a license key").font(.caption).foregroundStyle(.secondary)
            ActivationForm(showBuy: false) { _ in onActivated() }

            HStack {
                Spacer()
                Button("Maybe Later") { onClose() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // Trial-ended mode: trial exhausted, never activated.
    @ViewBuilder private var trialEndedContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "lock.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trial Ended").font(.title2.weight(.semibold))
                    Text("You've used all 200 free activations. Enter a license key to resume immediately.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            ActivationForm { _ in onActivated() }

            HStack {
                Spacer()
                Button("Maybe Later") { onClose() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Force one online revalidation; if it restores `.licensed`, dismiss the gate and resume invocation.
    private func retry() {
        guard !retrying else { return }
        retrying = true
        Task {
            await LicenseService.shared.retryValidation()
            retrying = false
            if case .licensed = LicenseService.shared.entitlement { onActivated() }
        }
    }
}

// MARK: - Display Formatting

enum LicenseFormat {
    /// Mask a license key: keep the first and last 4 characters, replace the middle with dots.
    static func masked(_ key: String) -> String {
        let s = key.uppercased()
        guard s.count > 8 else { return s }
        return "\(s.prefix(4))••••••••\(s.suffix(4))"
    }

    /// Formatted device activation count display.
    static func machines(_ summary: LicenseAPI.Summary?) -> String {
        guard let s = summary, s.limit > 0 else { return "This Mac (up to 3 per key)" }
        return "\(s.used) / \(s.limit) devices"
    }
}
