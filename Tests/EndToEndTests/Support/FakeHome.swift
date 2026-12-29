import CryptoKit
import Foundation

/// Set by scripts/e2e.sh. Without it, all of these tests are skipped.
enum TestCopy {
    static let app = ProcessInfo.processInfo.environment["E2E_APP"]
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
    /// Where a failed test writes what was on screen.
    static let failures = ProcessInfo.processInfo.environment["E2E_FAILURES"].map { URL(filePath: $0) }
    static let slug = "agent-prix-test"
    static let name = "Agent Prix Test"
    /// Where the app and its helper meet. This is in the real home folder, as the
    /// app does not let anyone move it, but under the name of the test copy.
    static let ownFolder = realHome.appending(path: ".\(slug)", directoryHint: .isDirectory)
    static let realHome = URL(
        filePath: getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } } ?? NSHomeDirectory(),
        directoryHint: .isDirectory)

    /// The rules of the Mac for all that a test starts. The app already gets a
    /// made-up home folder. If a change ever makes it look in the real one, or if
    /// the Mac's window for files stands there, nothing can be written, and the
    /// settings of the real agents cannot even be read. The last rule that fits counts.
    static let rules: String = {
        let home = realHome.resolvingSymlinksInPath().path(percentEncoded: false).trimmingSuffix("/")
        let escaped = home.replacing(/[^A-Za-z0-9\/]/) { "\\\($0.output)" }
        return """
            (version 1)
            (allow default)
            (deny file-write* (subpath "\(home)"))
            (allow file-write* (subpath "\(home)/.\(slug)"))
            (deny file-read* (regex #"^\(escaped)/\\.(claude|codex|gemini)"))
            (deny file-read* (regex #"^\(escaped)/\\.agent-prix(/|$)"))
            (deny file-read* (regex #"^\(escaped)/Library/Application Support/agent-prix(/|$)"))
            """
    }()
}

enum FakeService: String, CaseIterable, Sendable {
    case claudeCode = "claude-code", codex, antigravity

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }
}

/// A home folder with made-up settings, and made-up `claude`, `codex` and `agy`
/// commands. The app under test sees this one and never the real one.
final class FakeHome: Sendable {
    /// Not in a temporary folder: those are behind a link, and have two names.
    let folder = URL(
        filePath: "/Users/Shared/\(TestCopy.slug)-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)

    static let claudeSettings = """
        {
            "model":   "opus",
          "permissions": { "allow": ["Bash(ls:*)"] },

          "hooks": {
            "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ]
          },
          "statusLine": { "type": "command", "command": "cat > \\"$HOME/my-status-line\\"; echo mine" }
        }

        """
    static let codexConfig = "model = \"made-up\"\n\n[features]\nmine = true\n"

    /// - Parameter services: The agents that were used on this made-up Mac.
    init(_ services: [FakeService] = FakeService.allCases, hasSeenWelcome: Bool = true) throws {
        try? FileManager.default.removeItem(at: TestCopy.ownFolder)
        for path in ["bin", "tmp", "Documents", "Library/Preferences", "project"] {
            try FileManager.default.createDirectory(
                at: folder.appending(path: path), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
        // Without alerts, the Mac does not ask whether to allow notifications.
        try write(settingsFile, """
            {"alertsWhenWaiting": false, "alertsWhenFinished": false, "alertsWhenLow": false,
             "alertsWhenEmpty": false, "hasSeenWelcome": \(hasSeenWelcome)}
            """)
        for service in services {
            switch service {
            case .claudeCode: try write(".claude/settings.json", Self.claudeSettings)
            case .codex: try write(".codex/config.toml", Self.codexConfig)
            case .antigravity: try write(".gemini/antigravity-cli/used", "")
            }
        }
        try addCommands()
        try write(rulesFile, TestCopy.rules)
    }

    private let rulesFile = "only-made-up-settings.sb"

    /// The arguments for `sandbox-exec` to start this under the rules above.
    func underRules(_ command: [String]) -> [String] {
        ["-f", url(rulesFile).path(percentEncoded: false)] + command
    }
    static let sandbox = "/usr/bin/sandbox-exec"

    deinit {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: TestCopy.ownFolder)
    }

    let settingsFile = "Library/Application Support/\(TestCopy.slug)/settings.json"

    static func hooksFile(_ service: FakeService) -> String {
        switch service {
        case .claudeCode: ".claude/settings.json"
        case .codex: ".codex/hooks.json"
        case .antigravity: ".gemini/config/hooks.json"
        }
    }

    var environment: [String: String] {
        let home = folder.path(percentEncoded: false).trimmingSuffix("/")
        return [
            "HOME": home, "CFFIXED_USER_HOME": home, "TMPDIR": "\(home)/tmp/",
            // Before every other place, so the real commands are never asked.
            "PATH": "\(home)/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "SHELL": "/bin/sh", "LANG": "en_US.UTF-8", "USER": NSUserName(), "LOGNAME": NSUserName(),
        ]
    }

    // MARK: Files

    func url(_ path: String) -> URL { folder.appending(path: path) }

    func write(_ path: String, _ text: String) throws {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    func read(_ path: String) -> String? { try? String(contentsOf: url(path), encoding: .utf8) }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url(path).path(percentEncoded: false)) }

    /// Every settings file of the made-up agents, to see whether one changed.
    var agentFiles: [String: Data] {
        var files: [String: Data] = [:]
        for name in [".claude", ".codex", ".gemini"] {
            let root = url(name).path(percentEncoded: false)
            for path in (try? FileManager.default.subpathsOfDirectory(atPath: root)) ?? [] {
                files["\(name)/\(path)"] = try? Data(contentsOf: url("\(name)/\(path)"))
            }
        }
        return files
    }

    /// Whether any file that the app itself wrote holds this text.
    func appKept(_ text: String) -> Bool {
        [url("Library"), url("tmp"), TestCopy.ownFolder].contains { place in
            let root = place.path(percentEncoded: false)
            return ((try? FileManager.default.subpathsOfDirectory(atPath: root)) ?? []).contains { path in
                // Only plain files: reading a socket would wait.
                let file = place.appending(path: path)
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                      let data = try? Data(contentsOf: file) else { return false }
                return data.range(of: Data(text.utf8)) != nil
            }
        }
    }

    // MARK: Commands

    private func addCommands() throws {
        // Counts how often it was asked, then answers like the real app server.
        try addCommand("codex", """
            echo asked >> "$HOME/codex-calls"
            while read -r line; do
              case "$line" in
                *'"initialize"'*) echo '{"id":1,"result":{}}' ;;
                *'account/rateLimits/read'*) cat "$HOME/codex-limits.json" ;;
              esac
            done
            """)
        try addCommand("agy", """
            echo asked >> "$HOME/agy-calls"
            case "$1" in
              --version) echo 1.6.4 ;;
              usage) cat "$HOME/agy-limits.json" ;;
            esac
            """)
        try addCommand("claude", "exit 0")
        try setCodexLimits(usedFiveHour: 19, usedWeekly: 12)
        try write("agy-limits.json", """
            {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[
            {"id":"w","window":"weekly","remaining_fraction":0.64},{"id":"h","window":"5h","remaining_fraction":0.93}]}]}}}
            """)
    }

    func addCommand(_ name: String, _ script: String) throws {
        try write("bin/\(name)", "#!/bin/sh\n\(script)\n")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700], ofItemAtPath: url("bin/\(name)").path(percentEncoded: false))
    }

    func setCodexLimits(usedFiveHour: Int, usedWeekly: Int) throws {
        let soon = Int(Date().timeIntervalSince1970) + 7200
        // One line, as the app server writes it.
        try write("codex-limits.json", #"{"id":2,"result":{"rateLimits":{"limitId":"codex","#
            + #""primary":{"usedPercent":\#(usedFiveHour),"windowDurationMins":300,"resetsAt":\#(soon)},"#
            + #""secondary":{"usedPercent":\#(usedWeekly),"windowDurationMins":10080,"resetsAt":\#(soon + 86400)}}}}"# + "\n")
    }

    /// The commands that an agent would run for this event, from its settings file.
    func hookCommands(_ service: FakeService, _ event: String) -> [String] {
        guard let data = try? Data(contentsOf: url(Self.hooksFile(service))),
              let settings = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let events = settings[service == .antigravity ? TestCopy.slug : "hooks"] as? [String: Any],
              let entries = events[event] as? [[String: Any]] else { return [] }
        return entries.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [$0] }.compactMap { $0["command"] as? String }
    }

    /// The command of Claude Code's status line.
    var statusLine: String? {
        guard let data = try? Data(contentsOf: url(".claude/settings.json")),
              let settings = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (settings["statusLine"] as? [String: Any])?["command"] as? String
    }

    /// Writes what Codex writes when someone chooses "Trust all and continue".
    /// This is worked out here on its own, so it also checks the app's idea of it.
    func approveInCodex() throws {
        let file = url(Self.hooksFile(.codex))
        let settings = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        guard let events = settings?["hooks"] as? [String: [[String: Any]]] else { throw Problem("Codex has no hooks") }
        var text = read(".codex/config.toml") ?? ""
        for (event, groups) in events.sorted(by: { $0.key < $1.key }) {
            let name = event.replacing(/[A-Z]/) { "_" + $0.output.lowercased() }.dropFirst()
            for (group, entry) in groups.enumerated() {
                for (index, hook) in (entry["hooks"] as? [[String: Any]] ?? []).enumerated() {
                    let identity: [String: Any] = [
                        "event_name": String(name),
                        "hooks": [[
                            "async": false, "command": hook["command"] ?? "", "timeout": hook["timeout"] ?? 0,
                            "type": "command",
                        ] as [String: Any]],
                    ]
                    let data = try JSONSerialization.data(
                        withJSONObject: identity, options: [.sortedKeys, .withoutEscapingSlashes])
                    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    text += "\n[hooks.state.\"\(file.path(percentEncoded: false)):\(name):\(group):\(index)\"]\n"
                    text += "trusted_hash = \"sha256:\(hash)\"\n"
                }
            }
        }
        try write(".codex/config.toml", text)
    }
}

struct Problem: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

extension String {
    func trimmingSuffix(_ end: String) -> String { hasSuffix(end) ? String(dropLast(end.count)) : self }
}

/// Runs a command to its end.
func run(
    _ path: String, _ arguments: [String], input: String = "", environment: [String: String]? = nil
) throws -> (code: Int32, output: String) {
    let process = Process(), stdin = Pipe(), output = Pipe()
    process.executableURL = URL(filePath: path)
    process.arguments = arguments
    if let environment { process.environment = environment }
    process.standardInput = stdin
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
    try? stdin.fileHandleForWriting.close()
    let text = try output.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: text, as: UTF8.self))
}
