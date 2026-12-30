// Adapted from NosyNotch (HookInstaller.swift: wrapping the status line)
// https://github.com/ddkbs/nosynotch at fe57a8eb9602f7487cf3de2c5e10bca9428c6631
// Copyright (c) 2026 David Kubus, MIT licence. See CREDITS.md.

import Foundation
import RaceCore

/// Adds our helper to the status line in Claude Code's settings.
///
/// A status line of the user keeps working: it gets the same data, and what it
/// prints and how it ends stay as they were.
enum StatusLine {
    private static let variable = AppIdentity.slug.replacingOccurrences(of: "-", with: "_") + "_in"
    private static let head = "\(variable)=$(cat); "
    private static let send = "printf '%s\\n' \"$\(variable)\" | "
    private static let start = "\(head){ { \(send){ "
    private static let end = "; }; } >/dev/null 2>&1 & }; \(send){"

    /// The user's command stays word for word on its own lines, so nothing has
    /// to be quoted. Ours runs beside it and cannot hold it up. The data always
    /// ends with a new line, for commands that read it line by line.
    static func wrapped(_ original: String, command: String) -> String {
        let (before, after) = around(command)
        return before + original + after
    }

    /// What goes before and behind the user's command.
    static func around(_ command: String) -> (before: String, after: String) {
        ("\(start)\(command)\(end)\n", "\n}")
    }

    /// The user's command again, or nil if this is not exactly how we wrap one.
    static func unwrapped(_ command: String) -> String? {
        guard let lineEnd = command.firstIndex(of: "\n"), command.hasSuffix("\n}") else { return nil }
        let first = command[..<lineEnd], last = command.index(command.endIndex, offsetBy: -2)
        guard lineEnd < last, first.hasPrefix(start), first.hasSuffix(end),
              isExactlyOurs(String(first.dropFirst(start.count).dropLast(end.count))) else { return nil }
        return String(command[command.index(after: lineEnd)..<last])
    }

    /// The user's command when only our first part is there, as if someone forgot
    /// the other one. The shell cannot run that. Nil in any other case, also when
    /// someone put more behind the whole.
    static func withoutEnd(_ command: String) -> String? {
        guard unwrapped(command) == nil, let lineEnd = command.firstIndex(of: "\n"),
              let original = unwrapped(command + "\n}"), !command[lineEnd...].contains("\n}"),
              !hasOurs(original) else { return nil }
        return original
    }

    /// Some commands would swallow the lines after them. Better no limits than a
    /// broken status line.
    static func canWrap(_ command: String) -> Bool {
        let text = command.trimmingCharacters(in: .whitespacesAndNewlines)
        // With only comments between our braces, the shell would find nothing to run.
        let runsSomething = text.split(whereSeparator: \.isNewline)
            .contains { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
        return runsSomething && !text.hasSuffix("\\") && !text.contains("<<")
    }

    /// Also when someone put more around it.
    private static func hasOurs(_ command: String) -> Bool {
        command.contains("/\(HelperLink.fileName)' --service ")
    }

    private static func isExactlyOurs(_ command: String) -> Bool {
        HelperLink.isCommand(command, for: .claudeCode)
    }

    /// Whether the status line still calls our helper.
    static func callsHelper(_ settings: JSONText) -> Bool {
        settings["statusLine"]?["command"]?.text.map(hasOurs) ?? false
    }

    /// Whether this is what our steps lead to: our command, or the user's own
    /// between our two texts. `own` is empty if there was none, and nil if we do
    /// not know. The shell cannot run a text that is there twice or misplaced.
    static func isDone(_ command: String, own: String?, ours: String) -> Bool {
        guard let own else {
            if !hasOurs(command) || command == ours { return true }
            return unwrapped(command).map { !hasOurs($0) } ?? false
        }
        if own.isEmpty { return command == ours }
        return canWrap(own) ? command == wrapped(own, command: ours) : !hasOurs(command)
    }

    /// Whether a shell could read the status line, if our helper is in it. This
    /// only checks the grammar and runs nothing. The command goes in through a
    /// pipe, because it can hold private text and other programs see arguments.
    static func isReadable(_ settings: JSONText) -> Bool {
        guard callsHelper(settings), let command = settings["statusLine"]?["command"]?.text else { return true }
        // Claude documents a shell command without committing to one shell.
        // Warn only if neither of the Mac shells we support can parse it.
        return parses(command, shell: "/bin/sh") || parses(command, shell: "/bin/zsh")
    }

    private static func parses(_ command: String, shell: String) -> Bool {
        let process = Process(), input = Pipe()
        process.executableURL = URL(filePath: shell)
        process.environment = [:]
        process.arguments = ["-fn"]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // It may stop reading at the first mistake. That must not end the app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? process.run()) != nil else { return true }
        try? input.fileHandleForWriting.write(contentsOf: Data((command + "\n").utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// The user's own command. Empty if there is none, nil if it cannot be told
    /// apart from ours.
    static func own(in settings: JSONText) -> String? {
        if let line = settings["statusLine"], parts(of: line) == nil { return nil }
        let command = removing(from: settings)["statusLine"]?["command"]?.text ?? ""
        return hasOurs(command) ? nil : command
    }

    // MARK: Settings

    /// Leaves a status line alone that cannot be wrapped safely.
    static func adding(command: String, to settings: JSONText) -> JSONText {
        var settings = settings
        guard let line = settings["statusLine"] else {
            settings["statusLine"] = .object([
                .init(key: "\"type\"", value: .string("command")),
                .init(key: "\"command\"", value: .string(command)),
            ])
            return settings
        }
        guard var (line, old) = parts(of: line) else { return settings }
        if let original = unwrapped(old) ?? withoutEnd(old) {
            old = original
        } else if hasOurs(old) {
            // The user or another tool may have put more around ours. Then it is theirs.
            guard isExactlyOurs(old) else { return settings }
            line["command"] = .string(command)
            settings["statusLine"] = line
            return settings
        }
        guard canWrap(old) else { return settings }
        let new = wrapped(old, command: command)
        if line["command"]?.text != new { line["command"] = .string(new) }
        settings["statusLine"] = line
        return settings
    }

    static func removing(from settings: JSONText) -> JSONText {
        var settings = settings
        guard case (var line, let command)? = settings["statusLine"].flatMap(parts) else { return settings }
        if let original = unwrapped(command) ?? withoutEnd(command) {
            line["command"] = .string(original)
            settings["statusLine"] = line
        } else if isExactlyOurs(command) {
            settings["statusLine"] = nil
        }
        return settings
    }

    /// The same settings with the command spelled as we write it.
    static func respelled(_ settings: JSONText) -> JSONText {
        var settings = settings
        guard case (var line, let command)? = settings["statusLine"].flatMap(parts) else { return settings }
        line["command"] = .string(command)
        settings["statusLine"] = line
        return settings
    }

    private static func parts(of line: JSONText) -> (line: JSONText, command: String)? {
        guard line["type"]?.text == "command", let command = line["command"]?.text else { return nil }
        return (line, command)
    }
}
