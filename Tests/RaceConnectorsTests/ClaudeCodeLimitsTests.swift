import Foundation
import RaceCore
import Testing
@testable import RaceConnectors

/// The original has no tests for the status line, so all of these are new.
@Suite struct ClaudeCodeLimitsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func updates(_ json: String, folder: String? = nil) -> [ConnectorUpdate] {
        var environment = ["HOME": "/Users/x"]
        environment["CLAUDE_CONFIG_DIR"] = folder
        return ClaudeCodeActivity().updates(from: HookInput(
            payload: Data(json.utf8), environment: environment, receivedAt: now))
    }

    private func tank(_ limits: String, folder: String? = nil) throws -> Tank {
        let updates = updates(#"{"session_id":"s","model":{"id":"m"},"rate_limits":\#(limits)}"#, folder: folder)
        guard case .heard(let tank)? = updates.first, updates.count == 1 else {
            throw CocoaError(.coderReadCorrupt)
        }
        return tank
    }

    private func left(_ percent: Double) -> Limit.Level { .left(FuelLeft(percentUsed: 100 - percent)!) }

    // MARK: Reading

    @Test func readsBothLimits() throws {
        let tank = try tank("""
            {"five_hour": {"used_percentage": 23.5, "resets_at": 1800003600},
             "seven_day": {"used_percentage": 41, "resets_at": 1800400000}}
            """)
        #expect(tank == Tank(account: AccountID(service: .claudeCode), fuel: .limits([
            Limit(name: "5-hour", window: .fiveHour, level: left(76.5), refuelsAt: now + 3600),
            Limit(name: "Weekly", window: .weekly, level: left(59), refuelsAt: now + 400_000),
        ]), updatedAt: now))
    }

    @Test func aLimitLeftOutIsUnknown() throws {
        let fuel = try tank(#"{"seven_day": {"used_percentage": 100}}"#).fuel
        #expect(fuel == .limits([
            Limit(name: "5-hour", window: .fiveHour, level: .unknown),
            Limit(name: "Weekly", window: .weekly, level: left(0)),
        ]))
    }

    @Test func readsASpendingLimitThatIsPassed() throws {
        let fuel = try tank(#"{"spend_limit": {"used_percentage": 112.5, "resets_at": 1800003600}}"#).fuel
        #expect(fuel == .limits([
            Limit(name: "Spending", window: .other, level: left(0), refuelsAt: now + 3600),
        ]))
    }

    /// Before the first answer, and without a subscription.
    @Test(arguments: [
        "null", "{}", "[]", #"{"five_hour": null}"#, #"{"five_hour": {"used_percentage": "x"}}"#,
        #"{"five_hour": {"used_percentage": true}}"#, #"{"five_hour": {"resets_at": 1800003600}}"#,
    ])
    func noNumberIsUnknown(limits: String) throws {
        #expect(try tank(limits) == Tank(account: AccountID(service: .claudeCode)))
    }

    @Test func otherDataIsNoStatusLine() {
        #expect(updates("{}").isEmpty)
        #expect(updates(#"{"rate_limits": {}}"#).isEmpty)
        #expect(updates(#"{"session_id": "s", "hook_event_name": "New"}"#).isEmpty)
    }

    // MARK: Accounts

    @Test func twoAccountsGiveTwoTanks() throws {
        var store = RaceStore()
        store.apply(.heard(try tank(#"{"five_hour": {"used_percentage": 10}}"#)))
        store.apply(.heard(try tank(#"{"five_hour": {"used_percentage": 90}}"#, folder: "/Users/x/.claude-work/")))
        #expect(store.snapshot.tanks.map(\.accountName) == [nil, "work"])
        #expect(store.snapshot.tanks.map(\.account.key) == ["default", "/Users/x/.claude-work"])

        // Agents use the tank of their own account.
        for update in updates(
            #"{"session_id": "s", "hook_event_name": "UserPromptSubmit"}"#, folder: "/Users/x/.claude-work") {
            store.apply(update)
        }
        #expect(store.snapshot.agents.map(\.account) == [store.snapshot.tanks[1].account])
    }

    /// An agent on a local model races, and an empty Claude tank does not stop it.
    @Test func aLocalModelLeavesTheClaudeTankAlone() throws {
        func send(_ session: String, _ json: String, _ address: String?) -> [ConnectorUpdate] {
            var environment = ["HOME": "/Users/x"]
            environment["ANTHROPIC_BASE_URL"] = address
            return ClaudeCodeActivity().updates(from: HookInput(
                payload: Data(#"{"session_id": "\#(session)", \#(json)}"#.utf8), environment: environment,
                receivedAt: now))
        }
        var store = RaceStore()
        let empty = #""rate_limits": {"five_hour": {"used_percentage": 100, "resets_at": 1800003600}}"#
        let updates = send("normal", empty, nil) + send("local", empty, "http://localhost:11434")
            + send("normal", #""hook_event_name": "SessionStart""#, nil)
            + send("local", #""hook_event_name": "SessionStart""#, "http://localhost:11434")
        updates.forEach { store.apply($0) }
        store.advance(to: now + 5) { _ in true }
        #expect(store.snapshot.tanks.map(\.account) == [AccountID(service: .claudeCode)])
        let agents = Dictionary(uniqueKeysWithValues: store.snapshot.agents.map { ($0.id.session, $0) })
        #expect(agents["normal"]?.state == .outOfFuel)
        #expect(agents["local"]?.state == .parked)
        #expect(agents["local"]?.service == .claudeCode)
    }

    @Test(arguments: [
        ("http://localhost:11434", "ollama"), ("http://127.0.0.1:11434/", "ollama"), ("http://[::1]:11434", "ollama"),
        ("https://ollama.com", "ollama"), ("http://LOCALHOST:1234", "lm-studio"), ("", "default"), ("no address", "default"),
        ("https://api.anthropic.com", "default"), ("http://localhost:4000", "default"),
        ("https://gateway.example.com:11434", "default"), ("https://ollama.com.example.com", "default"),
    ])
    func onlyKnownAddressesAreLocalModels(address: String, key: String) {
        let account = ClaudeCodeAccount(environment: ["HOME": "/Users/x", "ANTHROPIC_BASE_URL": address])
        #expect(account.id == AccountID(service: key == "default" ? .claudeCode : .localModel, key: key))
    }

    @Test func theUsualFolderIsTheDefaultAccount() {
        for folder in ["", "/Users/x/.claude", "/Users/x/.claude/", "/Users/x/a/../.claude"] {
            #expect(ClaudeCodeAccount(folder: folder, home: "/Users/x/")
                == ClaudeCodeAccount(environment: ["HOME": "/Users/x"]))
        }
        #expect(ClaudeCodeAccount(folder: "/data/team", home: "/Users/x").name == "team")
    }

    @Test func eachSettingsFolderHasAnUnknownTankFromTheStart() async throws {
        let home = URL.temporaryDirectory.appending(path: "race-claude-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let limits = ClaudeCodeLimits(home: home, environment: [:])
        #expect(await limits.poll(now: now).isEmpty)
        for folder in [".claude", ".claude-work/projects"] {
            try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        let work = home.appending(path: ".claude-work").path(percentEncoded: false)
        let account = ClaudeCodeAccount(environment: [
            "HOME": home.path(percentEncoded: false), "CLAUDE_CONFIG_DIR": work,
        ])
        #expect(await limits.poll(now: now) == [
            .heard(Tank(account: AccountID(service: .claudeCode))),
            .heard(Tank(account: account.id, accountName: "work")),
        ])
    }
}

@Suite struct StatusLineTests {
    private let ours = "'/x/agent-prix-helper' --service claude-code 2>/dev/null || true"

    private func settings(_ text: String) throws -> JSONText { try #require(JSONText(Data(text.utf8))) }

    private func line(_ command: String) -> JSONText {
        .object([.init(key: "\"statusLine\"", value: .object([
            .init(key: "\"type\"", value: .string("command")), .init(key: "\"command\"", value: .string(command)),
            .init(key: "\"padding\"", value: .scalar("2")),
        ]))])
    }

    @Test func aZshStatusLineIsNotRejectedBySh() {
        let command = StatusLine.wrapped("repeat 2 do echo hello; done", command: ours)
        #expect(StatusLine.isReadable(line(command)))
        #expect(!StatusLine.isReadable(line(command + "\n}")))
    }

    /// Runs a command as Claude Code does, in both shells of the Mac.
    private func run(_ command: String, input: String, shell: String) throws -> (output: String, code: Int32) {
        let process = Process(), output = Pipe(), stdin = Pipe()
        process.executableURL = URL(filePath: shell)
        process.arguments = ["-c", command]
        process.standardOutput = output
        process.standardError = output
        process.standardInput = stdin
        try process.run()
        try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        let text = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return (String(decoding: text, as: UTF8.self), process.terminationStatus)
    }

    private static let commands = [
        "cat", "echo \"it's $((1 + 1))\" # note", "read -r x; printf '%s' \"$x\"; exit 3",
        "cat | tr a-z A-Z &&\n  echo done", "echo one; echo two >&2; false", "exit 0",
    ]

    @Test(arguments: commands, ["/bin/sh", "/bin/zsh"])
    func aWrappedStatusLineWorksAsBefore(command: String, shell: String) throws {
        // The wrapper always ends the data with a new line, for scripts that read lines.
        let input = #"{"a": "it's \\n $HOME %s"}"# + "\n"
        let folder = URL.temporaryDirectory.appending(path: "race-line-\(UUID().uuidString)")
        let link = HelperLink(folder: folder), helper = link.link.path(percentEncoded: false)
        try FileManager.default.createDirectory(
            at: link.link.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appending(path: "copy").path(percentEncoded: false)
        // Prints, fails and is slow: none of it may be noticed.
        let script = "cat > '\(copy)-new'; mv '\(copy)-new' '\(copy)'; echo noise; echo noise >&2; sleep 3; false"
        try Data("#!/bin/sh\n\(script)".utf8).write(to: link.link)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper)
        let wrapped = StatusLine.wrapped(command, command: link.command(for: .claudeCode))

        let start = Date()
        let (before, after) = (try run(command, input: input, shell: shell), try run(wrapped, input: input, shell: shell))
        #expect(after == before)
        #expect(Date().timeIntervalSince(start) < 2.5)
        #expect(StatusLine.unwrapped(wrapped) == command)
        for _ in 0..<500 where !FileManager.default.fileExists(atPath: copy) { usleep(20_000) }
        #expect(try String(contentsOfFile: copy, encoding: .utf8) == input)
    }

    @Test func addsASilentOneWhereThereIsNone() throws {
        let empty = try settings("{}")
        let added = StatusLine.adding(command: ours, to: empty)
        #expect(added["statusLine"]?["command"]?.text == ours)
        #expect(StatusLine.adding(command: ours, to: added) == added)
        #expect(StatusLine.removing(from: added) == empty)
    }

    @Test(arguments: commands)
    func wrapsOnceAndGivesItBack(command: String) {
        let original = line(command)
        let added = StatusLine.adding(command: ours, to: original)
        #expect(added != original && added["statusLine"]?["padding"] == .scalar("2"))
        #expect(StatusLine.adding(command: ours, to: added) == added)
        // The helper moved: still wrapped only once.
        let moved = StatusLine.adding(command: ours.replacingOccurrences(of: "/x/", with: "/y/"), to: added)
        #expect(moved != added)
        #expect(StatusLine.removing(from: moved) == original)
    }

    @Test func leavesAloneWhatItCannotWrap() throws {
        for command in [
            "", "  ", "echo a \\", "cat <<EOF\nx\nEOF", "# temporarily disabled", "\n  # one\n\n\t# two\n",
        ] {
            #expect(StatusLine.adding(command: ours, to: line(command)) == line(command))
        }
        #expect(StatusLine.canWrap("# what it does\necho a # and why"))
        for text in [
            #"{"statusLine": null}"#, #"{"statusLine": "x"}"#, #"{"statusLine": {"type": "new", "command": "x"}}"#,
            #"{"statusLine": {"type": "command"}}"#,
        ] {
            let settings = try settings(text)
            #expect(StatusLine.adding(command: ours, to: settings) == settings)
            #expect(StatusLine.removing(from: settings) == settings)
        }
    }

    /// The user may add to a status line that was only ours.
    @Test func neverTakesAwayWhatTheUserAdded() {
        for command in [
            ours + " ; echo custom", ours + "\necho custom", "'/x/their tool' " + ours, "'/x/a' && " + ours,
            StatusLine.wrapped("date", command: ours).replacingOccurrences(of: "|| true", with: "&& log || true"),
        ] {
            #expect(StatusLine.adding(command: ours, to: line(command)) == line(command))
            #expect(StatusLine.removing(from: line(command)) == line(command))
            #expect(StatusLine.callsHelper(line(command)))
        }
        // Our own is known at any place, also with a quote in its path.
        for path in ["/y", "/it'\\''s here"] {
            let command = ours.replacingOccurrences(of: "/x", with: path)
            #expect(StatusLine.removing(from: line(command))["statusLine"] == nil)
        }
    }

    /// Another tool may put its own command around ours. Taking that apart could
    /// break it, and our part is silent without the app.
    @Test func leavesAloneWhatAnotherToolWrapped() {
        let theirs = line("their_in=$(cat); { their thing; }; {\n\(ours)\n}")
        #expect(StatusLine.adding(command: ours, to: theirs) == theirs)
        #expect(StatusLine.removing(from: theirs) == theirs)
    }
}
