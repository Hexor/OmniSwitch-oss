//
//  CommandStore.swift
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

/// A custom command: a name + a shell command.
/// The command is executed via `/bin/bash -c`, supports any script (./xxx.sh / python xxx.py / ...).
struct Command: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String = ""
    var command: String = ""
}

/// Custom command store: persisted to `Application Support/OmniSwitch/commands.json`.
///
/// **Manual save model** (same as LinkStore / SnippetStore): `commands` is the in-memory current value; the settings page edits a draft copy, calls `commit(_:)` on "Save" to persist.
@MainActor
final class CommandStore: ObservableObject {
    static let shared = CommandStore()

    @Published private(set) var commands: [Command] = []

    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let baseDir = support.appendingPathComponent("OmniSwitch", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        fileURL = baseDir.appendingPathComponent("commands.json")
        load()
    }

    /// Replace with the draft and persist (filters out rows where both name and command are empty).
    func commit(_ newCommands: [Command]) {
        commands = newCommands.filter { !$0.command.trimmingCharacters(in: .whitespaces).isEmpty
                                     || !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Command].self, from: data) else { return }
        commands = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(commands) else { return }
        try? data.write(to: fileURL)
        SaveIndicator.shared.flash()
    }
}

/// Executes a custom shell command: runs via `/bin/bash -c`.
/// Runs on a background thread, returns output and exit code via the completion callback.
enum CommandRunner {
    struct Result {
        let output: String
        let exitCode: Int32
    }

    /// Launch a shell command (background execution, does not block UI).
    /// - Parameters:
    ///   - command: The shell command string to execute.
    ///   - completion: Completion callback (main thread).
    static func run(_ command: String, completion: @escaping (Result) -> Void) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(Result(output: "", exitCode: -1))
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/bash")
            task.arguments = ["-c", trimmed]
            task.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe

            do {
                try task.run()
                task.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                DispatchQueue.main.async {
                    completion(Result(output: output, exitCode: task.terminationStatus))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(Result(output: error.localizedDescription, exitCode: -1))
                }
            }
        }
    }
}
