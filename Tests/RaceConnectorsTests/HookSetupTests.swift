// Adapted from AgentPet (HookInstallerTests.swift, HookPreservationTests.swift,
// MultiAgentHookTests.swift, CodexHookConfigTests.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation
import RaceCore
import Testing
@testable import RaceConnectors

/// Works only in a folder of its own, never in the real home folder.
@Suite final class HookSetupTests {
    private let home: URL
    private let files = FileManager.default
    private let helper = URL(filePath: "/usr/bin/true")

    init() throws {
        home = URL.temporaryDirectory.appending(path: "race-hooks-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: home, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    private func setup(_ service: ServiceID, environment: [String: String] = [:]) throws -> HookSetup {
        let plan = try #require(HookPlan.plan(for: service))
        return HookSetup(
            plan: plan, files: plan.files(home: home, environment: environment),
            link: HelperLink(folder: home.appending(path: ".agent-prix")),
            notes: home.appending(path: "notes"), backups: home.appending(path: "backups"))
    }

    private func write(_ text: String, _ path: String) throws {
        let file = home.appending(path: path)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func text(_ path: String) -> String? {
        try? String(contentsOf: home.appending(path: path), encoding: .utf8)
    }

    private func json(_ path: String) throws -> JSONText {
        try #require(JSONText(Data(contentsOf: home.appending(path: path))))
    }

    /// Odd spacing, key order and number spelling on purpose, and another tool's hook.
    private static let settings = """
        { "model":"x",  "hooks" : {"Stop":[{"hooks":[{"type":"command","command":"other hook"}]}],
          "Zebra": [ ] }, "env": {"b": 1.0, "a": 1e3, "url": "https:\\/\\/a.b\\u00e9"} }
        """

    private static let places: [(ServiceID, String)] = [
        (.claudeCode, ".claude/settings.json"), (.codex, ".codex/hooks.json"),
        (.antigravity, ".gemini/config/hooks.json"),
    ]

    private func makeUsed() throws {
        for folder in [".claude", ".codex", ".gemini/antigravity"] {
            try files.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
    }

    @Test(arguments: places)
    func removalGivesBackTheSameBytes(service: ServiceID, path: String) throws {
        try makeUsed()
        for original in [
            Self.settings, "{}", "", #"{"hooks": {}, "agent-prix": {}}"#,
            #"{"statusLine": {"type":"command", "command": "\/bin\/date # \u00e9", "padding": 2}}"#,
        ] {
            try write(original, path)
            let setup = try setup(service)
            #expect(setup.status == .notConnected)
            try setup.connect(helper: helper)
            #expect(text(path) != original)
            #expect(setup.status == (service == .codex ? .needsApproval : .connected))
            try setup.connect(helper: helper)
            try setup.remove()
            #expect(text(path) == original)
            #expect(setup.status == .notConnected)
        }
        #expect(try files.contentsOfDirectory(atPath: home.appending(path: "notes").path()).isEmpty)
    }

    @Test func previewKeepsTheOriginalStatusCommandPrivate() throws {
        let path = ".claude/settings.json"
        let original = #"{"statusLine":{"type":"command","command":"echo private-value"}}"#
        try write(original, path)
        let claude = try setup(.claudeCode)
        let shown = try claude.changes().flatMap(\.addedLines).joined(separator: "\n")
        #expect(!shown.contains("private-value"))
        #expect(shown.contains("--service") && shown.contains("existing command"))
        #expect(text(path) == original)
        try claude.connect(helper: helper)
        #expect(text(path)?.contains("private-value") == true)
        try claude.remove()
        #expect(text(path) == original)
    }

    /// What people see first is what happens then, and never their own settings.
    @Test(arguments: places)
    func showsExactlyTheLinesItAdds(service: ServiceID, path: String) throws {
        try makeUsed()
        let own = #"{"env": {"KEY": "secret"}, "hooks": {"Stop": [{"hooks": [{"command": "other"}]}]}, "z": "last"}"#
        try write(own, path)
        let before = try json(path)
        let change = try #require(try setup(service).changes().first)
        #expect(text(path) == own)
        #expect(!change.isNew)
        let shown = change.addedLines.joined(separator: "\n")
        #expect(!shown.contains("secret") && !shown.contains("other") && !shown.contains("last"))

        try setup(service).connect(helper: helper)
        func lines(_ data: Data) -> [String] {
            String(decoding: data, as: UTF8.self).split(separator: "\n").map {
                $0.hasSuffix(",") ? String($0.dropLast()) : String($0)
            }
        }
        let after = lines(try json(path).data)
        #expect(change.addedLines.count == after.count - lines(before.data).count)
        #expect(shown.components(separatedBy: "agent-prix-helper").count - 1
            == after.count { $0.contains("agent-prix-helper") })

        let again = try #require(try setup(service).changes().first)
        #expect(again.addedLines.isEmpty)
    }

    /// One hook of ours is left, one is for an event we no longer use, and the
    /// user has text of their own beside them.
    private func leaveSomeHooks(_ path: String) throws -> String {
        let command = "'/x/agent-prix-helper' --service codex 2>/dev/null || true"
        let ours = #"{"type": "command", "command": "\#(command)"}"#
        let text = """
            {"hooks": {"OldEvent": [{"hooks": [\(ours)]}],
              "Stop": [{"hooks": [\(ours), {"type": "command", "command": "KEY=secret other"}]}]}}
            """
        try write(text, path)
        return text
    }

    /// The note of the first connection still leads back to the first file.
    @Test func aRepairStillLeadsBackToTheFirstFile() throws {
        try makeUsed()
        let path = ".codex/hooks.json"
        try write(Self.settings, path)
        try setup(.codex).connect(helper: helper)
        let connected = try #require(text(path))
        // Another version of the app named one event in another way.
        try write(connected.replacingOccurrences(of: #""Interrupt""#, with: #""OldEvent""#), path)
        #expect(try setup(.codex).status == .notConnected)
        try setup(.codex).connect(helper: helper)
        #expect(try json(path)["hooks"]?["OldEvent"] == nil)
        try setup(.codex).remove()
        #expect(try json(path) == JSONText(Data(Self.settings.utf8)))

        // Hooks that no note knows of go too, and nothing else.
        _ = try leaveSomeHooks(path)
        try setup(.codex).connect(helper: helper)
        try setup(.codex).remove()
        #expect(text(path)?.contains("agent-prix-helper") == false)
        #expect(text(path)?.contains("KEY=secret other") == true)
    }

    /// Connects as an older version of the app did: with a copy, in its own layout.
    /// Returns the path of the copy.
    private func connectAsBefore(_ setup: HookSetup, _ path: String, original: String?) throws -> String {
        if let original { try write(original, path) }
        try setup.connect(helper: helper)
        let notes = home.appending(path: "notes")
        let name = try #require(try files.contentsOfDirectory(atPath: notes.path()).first)
        try files.removeItem(at: notes)
        try write(String(decoding: json(path).data, as: UTF8.self), path)
        let copy = HookSetup.Backup(
            file: home.appending(path: path).path(percentEncoded: false), content: original.map { Data($0.utf8) })
        try write(String(decoding: JSONEncoder().encode(copy), as: UTF8.self), "backups/\(name)")
        return "backups/\(name)"
    }

    @Test func removalStillUsesTheCopyOfAnOlderVersion() throws {
        try makeUsed()
        let path = ".codex/hooks.json"
        for repairs in [false, true] {
            for original in [Self.settings, nil] {
                try? files.removeItem(at: home.appending(path: path))
                let copy = try connectAsBefore(setup(.codex), path, original: original)
                if repairs {
                    let old = try #require(text(path))
                    try write(old.replacingOccurrences(of: #""Interrupt""#, with: #""OldEvent""#), path)
                    try setup(.codex).connect(helper: helper)
                }
                try setup(.codex).remove()
                #expect(text(path) == original)
                #expect(text(copy) == nil)
            }
        }
    }

    /// The copy was all that led to a folder that the app does not find now.
    @Test func removalNeedsNoOldCopy() throws {
        for original in ["{}", nil] {
            let path = "own/hooks.json"
            try files.createDirectory(at: home.appending(path: "own"), withIntermediateDirectories: true)
            let folder = home.appending(path: "own").path()
            _ = try connectAsBefore(setup(.codex, environment: ["CODEX_HOME": folder]), path, original: original)
            let setup = try setup(.codex)
            #expect(setup.hasOldCopies == (original != nil) && setup.oldCopies.count == (original == nil ? 0 : 1))
            try setup.deleteOldCopies(alsoUnreadable: false)
            #expect(!setup.hasOldCopies && setup.canRemove)
            try setup.remove()
            // The layout of the older version stays, so only the values are the same.
            #expect(try (text(path) == nil ? nil : json(path)) == (original == nil ? nil : JSONText.object([])))
            try? files.removeItem(at: home.appending(path: "own"))
        }
    }

    @Test func aCopyThatCannotBeReadIsNotDeletedSilently() throws {
        try write("broken", "backups/codex-1.json")
        let setup = try setup(.codex)
        #expect(setup.hasOldCopies && setup.oldCopies.isEmpty)
        try setup.deleteOldCopies(alsoUnreadable: false)
        #expect(setup.hasOldCopies)
        try setup.deleteOldCopies(alsoUnreadable: true)
        #expect(!setup.hasOldCopies)
    }

    // MARK: By hand

    /// Does what the steps say, as a person would.
    private func follow(_ steps: [HandStep], in original: String) throws -> String {
        var file = original
        func put(_ text: String, before end: String.Index) throws {
            let last = try #require(file[..<end].last(where: { !$0.isWhitespace }))
            file.insert(contentsOf: ("{[".contains(last) ? "\n" : ",\n") + text + "\n", at: end)
        }
        for step in steps {
            let text = try #require(step.text)
            if step.place.hasPrefix("Make") || step.place.hasPrefix("Put") {
                file = text
            } else if step.place.hasPrefix("At the end of the file") {
                try put(text, before: try #require(file.lastIndex(of: "}")))
            } else if step.place.hasPrefix("At the end inside") {
                // The originals below end with the place for the hooks.
                let outer = try #require(file.lastIndex(of: "}"))
                try put(text, before: try #require(file[..<outer].lastIndex(of: "}")))
            } else if step.place.contains("list of “Stop”") {
                let start = try #require(file.range(of: #""Stop": ["#))
                try put(text, before: try #require(file[start.upperBound...].firstIndex(of: "]")))
            } else if step.place.contains("right behind its first quote") {
                file.replace("mine", with: text + "mine")
            } else {
                #expect(step.place.contains("right before its last quote"))
                file.replace("mine", with: "mine" + text)
            }
        }
        return file
    }

    @Test(arguments: places)
    func theStepsByHandConnect(service: ServiceID, path: String) throws {
        try makeUsed()
        let root = service == .antigravity ? "agent-prix" : "hooks"
        for original in [
            nil, "", "{}", #"{"env": {"KEY": "secret"}}"#,
            #"{"statusLine": {"type": "command", "command": "mine"}}"#,
            #"{"KEY": "secret", "\#(root)": {"Stop": []}}"#, #"{"\#(root)": {"Stop": [{"a": "secret"}]}}"#,
        ] as [String?] {
            try? files.removeItem(at: home.appending(path: path))
            if let original { try write(original, path) }
            let setup = try setup(service)
            let steps = try setup.stepsByHand().steps
            #expect(text(path) == original)
            #expect(!steps.contains { $0.text?.contains("secret") == true || $0.text?.contains("mine") == true })
            #expect(try !setup.checkByHand(nil, helper: helper).isEmpty)

            try write(follow(steps, in: original ?? ""), path)
            #expect(try setup.checkByHand(nil, helper: helper) == [], "\(original ?? "none")")
            #expect(setup.status == (service == .codex ? .needsApproval : .connected))
            #expect(try setup.stepsByHand().steps.isEmpty)
            try setup.remove()
            let after = try json(path)
            let start = original ?? ""
            let before = try #require(JSONText(Data((start.isEmpty ? "{}" : start).utf8)))
            #expect(after["env"] == before["env"] && after["statusLine"] == before["statusLine"])
            #expect(!(text(path) ?? "").contains("agent-prix-helper"))
        }
    }

    /// Every other way to paste the two texts gives the shell something that it
    /// cannot run, or that we could not take out again.
    @Test func theCheckSeesABrokenStatusLine() throws {
        let path = ".claude/settings.json"
        let original = #"{"statusLine": {"type": "command", "command": "mine"}}"#
        try write(original, path)
        let setup = try setup(.claudeCode)
        let guide = try setup.stepsByHand()
        let good = try follow(guide.steps, in: original)
        let (before, after) = StatusLine.around(setup.command)
        func use(_ command: String) throws {
            var settings = try #require(JSONText(Data(good.utf8)))
            var line = try #require(settings["statusLine"])
            line["command"] = .string(command)
            settings["statusLine"] = line
            try write(String(decoding: settings.data, as: UTF8.self), path)
        }
        let broken: [[String]] = [
            ["mine"], [before, "mine"], ["mine", after], [after, "mine", before], [before, "mine", before],
            [before, before, "mine", after], [before, "mine", after, after], [" ", before, "mine", after],
            [before, "mine", after, " "], [before, "other", after],
        ]
        for command in broken.map({ $0.joined() }) {
            try use(command)
            #expect(try !setup.checkByHand(guide, helper: helper).isEmpty, "\(command)")
        }
        // Also without the steps, except where we cannot know.
        for command in [broken[1], broken[5], broken[6], broken[8]].map({ $0.joined() }) {
            try use(command)
            #expect(try !setup.checkByHand(nil, helper: helper).isEmpty, "\(command)")
        }
        // The steps now take the first end for a part of the user's command.
        try use(broken[6].joined())
        #expect(try !setup.checkByHand(setup.stepsByHand(), helper: helper).isEmpty)
        #expect(setup.remark?.text.contains("status line") == true)
        try use(before + "mine" + after)
        #expect(setup.remark == nil)
        #expect(try setup.checkByHand(guide, helper: helper) == [])

        // Only the end is missing: one step is left, and removing works too.
        try use(before + "mine")
        #expect(setup.status == .notConnected)
        #expect(try setup.stepsByHand().steps.map(\.text) == [guide.steps.last?.text])
        #expect(try setup.stepsByHand().ownCommands[setup.files[0]] == "mine")
        #expect(setup.remark != nil)
        try setup.connect(helper: helper)
        #expect(setup.status == .connected && setup.remark == nil)
        try use(before + "mine")
        try setup.remove()
        #expect(try json(path)["statusLine"] == JSONText(Data(original.utf8))?["statusLine"])
    }

    /// Without the link to the helper, the hooks would call an empty place.
    @Test func allLinesWithoutTheHelperAreNotConnected() throws {
        let path = ".claude/settings.json"
        try write("{}", path)
        for byHand in [true, false] {
            let setup = try setup(.claudeCode)
            let steps = try setup.stepsByHand().steps
            if !steps.isEmpty { try write(follow(steps, in: "{}"), path) }
            let done = text(path)
            #expect(setup.status == .notConnected)
            if byHand {
                #expect(try setup.checkByHand(nil, helper: helper) == [])
            } else {
                try setup.connect(helper: helper)
            }
            #expect(setup.status == .connected && text(path) == done)
            try files.removeItem(at: home.appending(path: ".agent-prix"))
        }
    }

    @Test func removesWhatWasAddedByHandElsewhere() throws {
        let path = "own/settings.json"
        try write("{}", path)
        let folder = home.appending(path: "own").path()
        let setup = try setup(.claudeCode, environment: ["CLAUDE_CONFIG_DIR": folder])
        let guide = try setup.stepsByHand()
        try write(follow(guide.steps, in: "{}"), path)
        #expect(try setup.checkByHand(guide, helper: helper) == [])
        let later = try self.setup(.claudeCode)
        #expect(later.files.isEmpty && later.canRemove)
        try later.remove()
        #expect(try json(path) == .object([]))
    }

    @Test func saysWhenClaudeCodeRunsNoHooks() throws {
        try write(#"{"disableAllHooks": false}"#, ".claude/settings.json")
        #expect(try setup(.claudeCode).remark == nil)
        try write(#"{"disableAllHooks": true}"#, ".claude/settings.json")
        #expect(try setup(.claudeCode).remark?.text.contains("disableAllHooks") == true)
        #expect(try setup(.claudeCode).remark?.stopsNews == true)
    }

    @Test func theCheckSaysWhatIsWrong() throws {
        let path = ".claude/settings.json"
        try write("{}", path)
        let setup = try setup(.claudeCode)
        func problem() throws -> String { try #require(try setup.checkByHand(nil, helper: helper).first) }
        #expect(try problem().contains("no line yet for"))
        let broken = "{\n  \"a\": 1\n  \"b\": 2\n}\n"
        try write(broken, path)
        #expect(try problem().contains("has a mistake"))
        // The Mac may name either side of the missing comma.
        let line = try #require(HookSetup.brokenLine(in: Data(broken.utf8)))
        #expect((2...3).contains(line))

        try write("{}", path)
        let whole = try follow(try setup.stepsByHand().steps, in: "{}")
        try write(whole.replacingOccurrences(of: #""timeout": 3"#, with: #""timeout": 9"#), path)
        #expect(try problem().contains("differ"))
        #expect(try setup.stepsByHand().steps.map(\.text) == [nil])
        var noLine = try #require(JSONText(Data(whole.utf8)))
        noLine["statusLine"] = nil
        try write(String(decoding: noLine.data, as: UTF8.self), path)
        #expect(try problem().contains("status line"))
        #expect(!files.fileExists(atPath: home.appending(path: ".agent-prix").path()))
        try write(String(whole.dropLast(2)) + #", "hooks": {}}"#, path)
        #expect(try problem().contains("“hooks” twice"))
    }

    /// Whatever is in the file, only our text comes in between.
    @Test(arguments: places)
    func connectingKeepsEveryByte(service: ServiceID, path: String) throws {
        try makeUsed()
        let windows = Self.settings.replacingOccurrences(of: "\n", with: "\r\n")
        for original in [
            Self.settings, windows, "{ }", "{\n}\n", "\n{\"a\": 1}\n\n", "{\n\t\"a\": [\n\n\t]\n}",
            #"{"hooks": { }, "agent-prix": {"Stop": [ ]}}"#, #"{"hooks": {"Stop": [], "Other": []}}"#,
            #"{"statusLine": {"type":"command", "command": "cat"}}"#,
        ] {
            try write(original, path)
            try setup(service).connect(helper: helper)
            let connected = try #require(text(path))
            var rest = connected.utf8[...]
            for byte in original.utf8 {
                let place = try #require(rest.firstIndex(of: byte))
                rest = rest[rest.index(after: place)...]
            }
            // After a change of the user, their empty places and spelling stay.
            var changed = try json(path)
            changed["new"] = .string("mine")
            let edit = try #require(JSONEdit(Data(connected.utf8), to: changed))
            try edit.data.write(to: home.appending(path: path))
            try setup(service).remove()
            var expected = try #require(JSONText(Data(original.utf8)))
            expected["new"] = .string("mine")
            #expect(try json(path) == expected, "\(original)")
        }
    }

    @Test func showsWhichOldHooksARepairTakesOut() throws {
        try makeUsed()
        _ = try leaveSomeHooks(".codex/hooks.json")
        let change = try #require(try setup(.codex).changes().first)
        #expect(change.replacedHooks == ["OldEvent", "Stop"])
        #expect(!change.addedLines.joined().contains("secret"))
        #expect(change.addedLines.count { $0.contains("agent-prix-helper") } == HookPlan.codex.events.count)

        try setup(.codex).connect(helper: helper)
        let hooks = try #require(try json(".codex/hooks.json")["hooks"])
        #expect(hooks["OldEvent"] == nil)
        #expect(try #require(try setup(.codex).changes().first).replacedHooks.isEmpty)
    }

    @Test func saysWhenAFileIsNewOrCannotBeRead() throws {
        try makeUsed()
        let change = try #require(try setup(.codex).changes().first)
        #expect(change.isNew && change.addedLines.first == "{")
        #expect(text(".codex/hooks.json") == nil)
        try write("broken", ".codex/hooks.json")
        #expect(throws: HookSetup.Problem.self) { try self.setup(.codex).changes() }
    }

    @Test(arguments: places)
    func removalDeletesAFileThatWasNotThere(service: ServiceID, path: String) throws {
        try makeUsed()
        try setup(service).connect(helper: helper)
        #expect(text(path) != nil)
        try setup(service).remove()
        #expect(text(path) == nil)
    }

    @Test(arguments: places)
    func laterChangesOfTheUserStay(service: ServiceID, path: String) throws {
        try makeUsed()
        try write(Self.settings, path)
        try setup(service).connect(helper: helper)
        let connected = try #require(text(path))
        try write(connected.replacingOccurrences(of: #""model":"x""#, with: #""model":"new""#), path)
        try setup(service).remove()
        let after = try json(path)
        var expected = try #require(JSONText(Data(Self.settings.utf8)))
        expected["model"] = .string("new")
        #expect(after == expected)
    }

    @Test func removalKeepsTheStatusLineOfTheUser() throws {
        let path = ".claude/settings.json"
        let line = #"{"type": "command", "command": "my-line --short", "padding": 1}"#
        try write(#"{"model": "x", "statusLine": \#(line)}"#, path)
        try setup(.claudeCode).connect(helper: helper)
        #expect(try json(path)["statusLine"]?["command"]?.text != "my-line --short")
        // A change after connecting, so the copy cannot be used.
        var changed = try json(path)
        changed["model"] = .string("new")
        try write(String(decoding: changed.data, as: UTF8.self), path)
        try setup(.claudeCode).remove()
        let expected = try #require(JSONText(Data(#"{"model": "new", "statusLine": \#(line)}"#.utf8)))
        #expect(try json(path) == expected)
    }

    /// The app was opened from the Terminal once, with a folder that Finder does
    /// not pass on.
    @Test func removesFromAFileItNoLongerFinds() throws {
        for (service, name, path) in [
            (ServiceID.claudeCode, "CLAUDE_CONFIG_DIR", "own/settings.json"),
            (.codex, "CODEX_HOME", "codex-own/hooks.json"),
        ] {
            try write("{}", path)
            let folder = home.appending(path: path).deletingLastPathComponent().path()
            try setup(service, environment: [name: folder]).connect(helper: helper)
            #expect(text(path) != "{}")
            let later = try setup(service)
            #expect(later.status == .notFound && later.canRemove)
            try later.remove()
            #expect(text(path) == "{}")
            #expect(try !setup(service).canRemove)
        }
    }

    @Test func saysWhenAChangedStatusLineHasToBeCleanedByHand() throws {
        let path = ".claude/settings.json"
        try write(#"{"model": "x"}"#, path)
        let setup = try setup(.claudeCode)
        try setup.connect(helper: helper)
        var changed = try json(path)
        var line = try #require(changed["statusLine"])
        line["command"] = .string(try #require(line["command"]?.text) + " ; echo custom")
        changed["statusLine"] = line
        try write(String(decoding: changed.data, as: UTF8.self), path)

        #expect(throws: HookSetup.Problem.changedStatusLine(setup.files[0])) { try setup.remove() }
        let after = try json(path)
        #expect(after["hooks"] == nil)
        #expect(after["statusLine"] == line)
    }

    /// A second folder can appear while a window with the first one is open.
    @Test func aNewSetupRemovesWhatAnotherOneConnected() throws {
        try write("{}", ".claude/settings.json")
        let old = try setup(.claudeCode)
        try write(#"{"model": "x"}"#, ".claude-work/settings.json")
        try setup(.claudeCode).connect(helper: helper)
        #expect(old.files.count == 1)
        try setup(.claudeCode).remove()
        #expect(text(".claude/settings.json") == "{}")
        #expect(text(".claude-work/settings.json") == #"{"model": "x"}"#)
    }

    @Test func otherHooksKeepTheirPlaceAndOrder() throws {
        try write(Self.settings, ".claude/settings.json")
        try setup(.claudeCode).connect(helper: helper)
        let settings = try json(".claude/settings.json")
        guard case .object(let members) = settings else { Issue.record("not an object"); return }
        #expect(members.map(\.key) == [#""model""#, #""hooks""#, #""env""#, #""statusLine""#])
        let stop = try #require(settings["hooks"]?["Stop"]?.items)
        #expect(stop.count == 2)
        #expect(stop[0]["hooks"]?.items?[0]["command"]?.text == "other hook")
        #expect(settings["env"]?["a"] == .scalar("1e3"))
    }

    /// AgentPet uses the same places. Its hooks are not ours.
    @Test func neverTouchesHooksThatOnlyLookLikeOurs() throws {
        let foreign = [
            "'/x/agentpet' hook --agent claude", "agent-prix-helper --service codex",
            "echo agent-prix", "'/x/other-agent-prix-helper-2' --service codex",
            "'/opt/tools/agent-prix-helper' --service codex && log-result",
            "'/opt/tools/agent-prix-helper' --service codex",
            "log '/x/agent-prix-helper' --service codex 2>/dev/null || true",
            "'log' '/x/agent-prix-helper' --service codex 2>/dev/null || true",
            "'/x/agent-prix-helper' --service claude-code 2>/dev/null || true",
        ]
        for command in foreign {
            #expect(!HookPlan.codex.isOurs(.object([.init(key: #""command""#, value: .string(command))])), "\(command)")
        }
        let link = HelperLink(folder: home.appending(path: "it's 'here'"))
        for plan in [HookPlan.claudeCode, .codex, .antigravity] {
            let ours = JSONText.string(link.command(for: plan.service))
            #expect(plan.isOurs(.object([.init(key: #""command""#, value: ours)])))
        }
    }

    @Test(arguments: places)
    func aCommandAroundOurHelperStays(service: ServiceID, path: String) throws {
        try makeUsed()
        let own = "'/opt/tools/agent-prix-helper' --service \(service.rawValue) && log-result"
        let place = service == .antigravity ? "agent-prix" : "hooks"
        let original = #"{"\#(place)": {"Stop": [{"hooks": [{"type": "command", "command": "\#(own)"}]}]}}"#
        try write(original, path)
        try setup(service).connect(helper: helper)
        #expect(try json(path)[place]?["Stop"]?.items?.first?["hooks"]?.items?.first?["command"]?.text == own)
        try setup(service).remove()
        #expect(text(path) == original)
    }

    @Test func twoProfilesCanShareOneSettingsFile() throws {
        try write(Self.settings, "dotfiles/claude.json")
        let links = [".claude", ".claude-work"].map { home.appending(path: "\($0)/settings.json").path() }
        for link in links {
            try files.createDirectory(
                atPath: (link as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try files.createSymbolicLink(atPath: link, withDestinationPath: "../dotfiles/claude.json")
        }
        #expect(try setup(.claudeCode).files.count == 1)
        try setup(.claudeCode).connect(helper: helper)
        #expect(try setup(.claudeCode).status == .connected)
        try setup(.claudeCode).remove()
        #expect(text("dotfiles/claude.json") == Self.settings)
        for link in links {
            #expect(try files.destinationOfSymbolicLink(atPath: link) == "../dotfiles/claude.json")
        }
    }

    /// A formatter may sort the keys and spell the text in another way.
    @Test(arguments: places)
    func aFileWrittenAgainIsStillConnected(service: ServiceID, path: String) throws {
        try makeUsed()
        try setup(service).connect(helper: helper)
        let file = home.appending(path: path)
        var written = try JSONSerialization.data(
            withJSONObject: JSONSerialization.jsonObject(with: Data(contentsOf: file)), options: .sortedKeys)
        #expect(String(decoding: written, as: UTF8.self).contains(#"\/agent-prix-helper"#))
        // Another tool adds its hook after ours.
        if service == .codex {
            var settings = try #require(JSONText(written))
            var hooks = try #require(settings["hooks"])
            hooks["Stop"] = .array(try #require(hooks["Stop"]?.items) + [.object([])])
            settings["hooks"] = hooks
            written = settings.data
        }
        try written.write(to: file)
        #expect(try setup(service).status == (service == .codex ? .needsApproval : .connected))
        try setup(service).connect(helper: helper)
        #expect(try Data(contentsOf: file) == written)
    }

    /// As when the app was started with `swift run`.
    @Test func anAppWithoutItsHelperConnectsNothing() throws {
        #expect(try HelperLink.bundledIfThere(helper) == helper)
        #expect(throws: HookSetup.Problem.helperIsMissing) {
            try HelperLink.bundledIfThere(self.home.appending(path: "Contents/Helpers/agent-prix-helper"))
        }
        // The tests have no helper beside them either.
        try write(Self.settings, ".claude/settings.json")
        let setup = try setup(.claudeCode)
        #expect(throws: HookSetup.Problem.helperIsMissing) { try setup.connect() }
        #expect(throws: HookSetup.Problem.helperIsMissing) { try setup.checkByHand(nil) }
        #expect(text(".claude/settings.json") == Self.settings)
        #expect(!files.fileExists(atPath: home.appending(path: ".agent-prix").path()))
    }

    /// The tests have no helper beside them, like an app started with `swift run`.
    @Test func aRestoreWithoutOurHelperLeavesTheLinkAlone() throws {
        let path = ".claude/settings.json"
        try write(Self.settings, path)
        let setup = try setup(.claudeCode), file = setup.files[0]
        try setup.connect(helper: helper)
        let connected = try Data(contentsOf: file)
        try setup.remove()
        try setup.restore(connected, to: file, replacing: Data(Self.settings.utf8))
        #expect(try Data(contentsOf: file) == connected)
        let link = HelperLink(folder: home.appending(path: ".agent-prix")).link.path()
        #expect(try files.destinationOfSymbolicLink(atPath: link) == helper.path())
        #expect(setup.status == .connected)
    }

    @Test func aProgramInThePlaceOfOurHelperStays() throws {
        try write("sentinel", ".agent-prix/bin/agent-prix-helper")
        try write(Self.settings, ".claude/settings.json")
        let setup = try setup(.claudeCode)
        let place = HelperLink(folder: home.appending(path: ".agent-prix")).link
        #expect(throws: HookSetup.Problem.placeIsTaken(place)) { try setup.connect(helper: helper) }
        #expect(text(".agent-prix/bin/agent-prix-helper") == "sentinel")
        #expect(text(".claude/settings.json") == Self.settings)
        #expect(!files.fileExists(atPath: home.appending(path: "notes").path()))
    }

    @Test(arguments: ["not json", "[]", "// note\n{}", #"{"hooks": []}"#, #"{"hooks": {"Stop": "x"}}"#])
    func aFileItCannotReadStaysAsItIs(original: String) throws {
        try write(original, ".claude/settings.json")
        #expect(throws: HookSetup.Problem.self) { try self.setup(.claudeCode).connect(helper: helper) }
        #expect(text(".claude/settings.json") == original)
        #expect(try setup(.claudeCode).status == .notConnected)
    }

    @Test func namesTheFileInALockedFolder() throws {
        try makeUsed()
        let folder = home.appending(path: ".gemini/config")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path())
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path()) }
        let setup = try setup(.antigravity)
        let problem = HookSetup.Problem.cannotWrite(setup.files[0])
        #expect(throws: problem) { try setup.connect(helper: helper) }
        #expect(problem.localizedDescription.contains(".gemini/config/hooks.json"))
        #expect(text(".gemini/config/hooks.json") == nil)
    }

    @Test func oneUnreadableFileStopsAllChanges() throws {
        try write("{}", ".claude/settings.json")
        try write("broken", ".claude-work/settings.json")
        #expect(throws: HookSetup.Problem.self) { try self.setup(.claudeCode).connect(helper: helper) }
        #expect(text(".claude/settings.json") == "{}")
    }

    @Test func keepsALinkAndThePermissions() throws {
        try write(Self.settings, "dotfiles/claude.json")
        let real = home.appending(path: "dotfiles/claude.json").path()
        try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real)
        try files.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        let link = home.appending(path: ".claude/settings.json").path()
        try files.createSymbolicLink(atPath: link, withDestinationPath: "../dotfiles/claude.json")

        try setup(.claudeCode).connect(helper: helper)
        #expect(try files.destinationOfSymbolicLink(atPath: link) == "../dotfiles/claude.json")
        #expect(text("dotfiles/claude.json")?.contains("agent-prix-helper") == true)
        #expect(try files.attributesOfItem(atPath: real)[.posixPermissions] as? Int == 0o640)
        try setup(.claudeCode).remove()
        #expect(text("dotfiles/claude.json") == Self.settings)
        #expect(try files.contentsOfDirectory(atPath: home.appending(path: "dotfiles").path()) == ["claude.json"])
    }

    @Test func theNoteIsPrivateAndHoldsNothingOfTheUser() throws {
        try write(#"{"env": {"KEY": "secret"}, "statusLine": {"type": "command", "command": "mine"}}"#,
                  ".claude/settings.json")
        try setup(.claudeCode).connect(helper: helper)
        #expect(!files.fileExists(atPath: home.appending(path: "backups").path()))
        let name = try #require(try files.contentsOfDirectory(atPath: home.appending(path: "notes").path()).first)
        let mode = try files.attributesOfItem(
            atPath: home.appending(path: "notes/\(name)").path())[.posixPermissions]
        #expect(mode as? Int == 0o600)
        let note = try #require(text("notes/\(name)"))
        #expect(!note.contains("secret") && !note.contains("KEY") && !note.contains("mine"))
    }

    @Test func findsTheSettingsFolders() throws {
        #expect(try setup(.claudeCode).status == .notFound)
        #expect(try setup(.codex).status == .notFound)
        #expect(try setup(.antigravity).status == .notFound)

        for folder in [".claude", ".claude-work/projects", ".claude-other-tool", "own", "codex-own"] {
            try files.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        try files.createSymbolicLink(
            atPath: home.appending(path: ".claude-same").path(), withDestinationPath: ".claude-work")
        let claude = try setup(.claudeCode, environment: ["CLAUDE_CONFIG_DIR": home.appending(path: "own").path()])
        #expect(claude.files.map { $0.deletingLastPathComponent().lastPathComponent }.sorted()
            == [".claude", ".claude-same", "own"])
        let codex = try setup(.codex, environment: ["CODEX_HOME": home.appending(path: "codex-own").path()])
        #expect(codex.files.map { $0.deletingLastPathComponent().lastPathComponent } == ["codex-own"])
    }

    // MARK: The command

    @Test func theCommandIsSilentWhenTheAppIsGone() throws {
        let link = HelperLink(folder: home.appending(path: "it's gone"))
        for service in Self.places.map(\.0) {
            let process = Process(), output = Pipe()
            process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", link.command(for: service)]
            process.standardOutput = output
            process.standardError = output
            process.standardInput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            #expect(try output.fileHandleForReading.readToEnd()?.isEmpty ?? true)
        }
    }

    @Test func onlyAConnectedAppIsRefreshed() throws {
        let link = HelperLink(folder: home.appending(path: ".agent-prix"))
        let path = link.link.path(percentEncoded: false)
        link.refresh(to: helper)
        #expect(!files.fileExists(atPath: path))
        try write("{}", ".claude/settings.json")
        try setup(.claudeCode).connect(helper: helper)
        #expect(try files.destinationOfSymbolicLink(atPath: path) == "/usr/bin/true")
        link.refresh(to: URL(filePath: "/missing"))
        #expect(try files.destinationOfSymbolicLink(atPath: path) == "/usr/bin/true")
        link.refresh(to: URL(filePath: "/usr/bin/false"))
        #expect(try files.destinationOfSymbolicLink(atPath: path) == "/usr/bin/false")
    }

    @Test func theCommandStaysTheSameWhenTheAppMoves() throws {
        let link = HelperLink(folder: home.appending(path: "it's here"))
        let before = link.command(for: .codex)
        for text in ["one", "two"] {
            let helper = home.appending(path: "helper-\(text)")
            try Data("#!/bin/sh\necho \(text) $2".utf8).write(to: helper)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path())
            try link.update(to: helper)
            #expect(link.command(for: .codex) == before)
            let process = Process(), output = Pipe()
            process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", before]
            process.standardOutput = output
            try process.run()
            process.waitUntilExit()
            let printed = try output.fileHandleForReading.readToEnd() ?? Data()
            #expect(String(decoding: printed, as: UTF8.self) == "\(text) codex\n")
        }
    }

    // MARK: Codex approval

    @Test func codexIsConnectedOnlyWhenEveryHookIsApproved() throws {
        try write(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"other"}]}]}}"#, ".codex/hooks.json")
        let setup = try setup(.codex)
        try setup.connect(helper: helper)
        #expect(setup.status == .needsApproval)

        let hooks = try json(".codex/hooks.json")
        let path = home.appending(path: ".codex/hooks.json").path(percentEncoded: false)
        func config(skipping skipped: String? = nil, extra: String = "") throws -> String {
            try HookPlan.codex.events.filter { $0 != skipped }.map { event in
                let index = event == "Stop" ? 1 : 0
                let name = CodexHookApproval.snakeCase(event)
                let group = try #require(hooks["hooks"]?[event]?.items?[index])
                let handler = try #require(group["hooks"]?.items?[0])
                let hash = try #require(CodexHookApproval.hash(event: name, group: group, handler: handler))
                return "[hooks.state.\"\(path):\(name):\(index):0\"]\ntrusted_hash = \"\(hash)\"\n\(extra)"
            }.joined(separator: "\n")
        }
        try write(config(), ".codex/config.toml")
        #expect(setup.status == .connected)
        try write(config(skipping: "Stop"), ".codex/config.toml")
        #expect(setup.status == .needsApproval)
        try write(config(extra: "enabled = false\n"), ".codex/config.toml")
        #expect(setup.status == .needsApproval)
        try write(config().replacingOccurrences(of: "sha256:", with: "sha256:0"), ".codex/config.toml")
        #expect(setup.status == .needsApproval)
    }

    /// Codex's table for a hook, as the file of the user has it.
    private func approval(_ event: String, at index: Int = 0, _ hash: String, more: String = "") -> String {
        let path = home.appending(path: ".codex/hooks.json").path(percentEncoded: false)
        return "[hooks.state.\"\(path):\(event):\(index):0\"]\ntrusted_hash = \"\(hash)\"\n\(more)"
    }

    private func ourHashes() throws -> [String: String] {
        let command = try setup(.codex).command
        return CodexHookApproval.hashes(of: .codex, command: command, and: .object([])).compactMapValues(\.first)
    }

    @Test func knowsWhenARestoreTakesTheApproval() throws {
        try write("{}", ".codex/hooks.json")
        let setup = try setup(.codex)
        try setup.connect(helper: helper)
        let config = CodexHookApproval.config(for: setup.files[0])
        let own = Data("model = 1\n".utf8)
        // Not approved yet, so there is nothing to lose.
        #expect(setup.effect(ofRestoring: own, to: config, replacing: Data("a = 1\n".utf8)) == nil)
        let tables = try ourHashes().map { approval($0.key, $0.value) }.joined(separator: "\n")
        try write(tables, ".codex/config.toml")
        #expect(setup.status == .connected)
        let approved = Data(tables.utf8)
        #expect(setup.effect(ofRestoring: own, to: config, replacing: approved) == .takesApproval)
        #expect(setup.effect(ofRestoring: approved + own, to: config, replacing: approved) == nil)
    }

    @Test func removalTakesOutOnlyOurApprovals() throws {
        let own = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"other","timeout":5}]}]}}"#
        try write(own, ".codex/hooks.json")
        try setup(.codex).connect(helper: helper)
        let ours = try ourHashes()
        #expect(ours.count == HookPlan.codex.events.count + HookPlan.codex.formerEvents.count)
        let stop = try #require(ours["stop"])
        let others = "model = \"x\"  # mine\n\n" + approval("stop", "sha256:other")
        let tables = ours.sorted { $0.key < $1.key }.map { event, hash in
            approval(event, at: event == "stop" ? 1 : 0, hash, more: event == "stop" ? "enabled = false\n" : "")
        }
        try write(others + "\n" + tables.joined(separator: "\n"), ".codex/config.toml")
        try setup(.codex).remove()
        #expect(text(".codex/hooks.json") == own)
        #expect(text(".codex/config.toml") == others)

        // Also what an older version left when it took only the hooks out.
        try write(others + "\n" + approval("stop", at: 1, stop), ".codex/config.toml")
        try setup(.codex).remove()
        #expect(text(".codex/config.toml") == others)
    }

    /// Older versions had a hook before each tool too.
    @Test func theHookThatCodexNoLongerNeedsGoesToo() throws {
        let own = "model = 1\n"
        try write(own, ".codex/config.toml")
        let now = try setup(.codex), file = now.files[0]
        var oldPlan = HookPlan.codex
        oldPlan.events.insert("PreToolUse", at: 2)
        let before = HookSetup(
            plan: oldPlan, files: now.files, link: now.link,
            notes: home.appending(path: "notes"), backups: home.appending(path: "backups"))
        let hashes = CodexHookApproval.hashes(of: oldPlan, command: now.command, and: .object([]))
        #expect(hashes.count == HookPlan.codex.events.count + 1)
        let approvals = hashes.compactMapValues(\.first).map { approval($0.key, $0.value) }.joined(separator: "\n")
        for way in ["remove", "restore", "only the approvals are left"] {
            try before.connect(helper: helper)
            try write(own + "\n" + approvals, ".codex/config.toml")
            #expect(try json(".codex/hooks.json")["hooks"]?["PreToolUse"] != nil)
            // It works as before, so nobody has to connect again.
            #expect(now.status == .connected)
            #expect(try now.createdSince(file, Data(contentsOf: file)) == .onlyOurs)
            switch way {
            case "remove": try now.remove()
            case "restore": try now.takeOut(of: file)
            default:
                try files.removeItem(at: file)
                try now.remove()
            }
            #expect(text(".codex/hooks.json") == nil && text(".codex/config.toml") == own, "\(way)")
            #expect(!now.canRemove, "\(way)")
        }
    }

    /// Whatever is not surely ours stays, to the byte.
    @Test func theApprovalsKeepEveryOtherByte() throws {
        let stop = try #require(try ourHashes()["stop"])
        let ours = approval("stop", stop)
        let path = home.appending(path: ".codex/hooks.json").path(percentEncoded: false)
        func cleaned(_ config: String) throws -> String {
            CodexHookApproval.removing(["stop": [stop]], hooksPaths: [path], from: config)
        }
        for config in [
            "", "\n\n", "a = 1", approval("stop", "sha256:0"), approval("session_start", stop),
            ours.replacingOccurrences(of: path, with: "/other/hooks.json"),
            approval("stop", stop, more: "note = \"mine\"\n"),
            ours.replacingOccurrences(of: ":0\"]", with: ":0\"] # mine"),
            ours.replacingOccurrences(of: "trusted_hash", with: "# mine\ntrusted_hash"),
            "text = \"\"\"\n\(ours)\"\"\"\n", "text = '''\n\(ours)'''\n",
        ] {
            #expect(try cleaned(config) == config, "\(config)")
        }
        let quotes = String(repeating: "\"", count: 3)
        let embedded = "note = \(quotes)\n\\\(quotes)\n\(ours)[example]\n\(quotes)\n"
        #expect(try cleaned(embedded) == embedded)
        #expect(CodexHookApproval.approvedHashes(in: embedded).isEmpty)
        let comment = "title = \"mine\" # \(quotes)\n"
        #expect(try cleaned(comment + ours) == comment)
        #expect(try cleaned(ours) == "")
        #expect(try cleaned(ours + "\n[b]\n") == "[b]\n")
        #expect(try cleaned("a = 1\n\n\(ours)[b]\n") == "a = 1\n\n[b]\n")
        #expect(try cleaned("a = 1\n\n\(ours)\n# mine\n[b]\n") == "a = 1\n\n# mine\n[b]\n")
        // As Codex adds them: a header of its own first, and an empty line before each.
        let header = "\n[hooks.state]\n"
        for own in ["a = 1\n", "a = 1\n\n[b]\nc = 2\n", ""] {
            #expect(try cleaned("\(own)\(header)\n\(ours)\n\(ours)") == own)
        }
        // The header stays when we took nothing out, or something still needs it.
        let other = approval("stop", "sha256:0")
        #expect(try cleaned("a = 1\n\(header)") == "a = 1\n\(header)")
        #expect(try cleaned("a = 1\n\(header)\n\(other)\n\(ours)") == "a = 1\n\(header)\n\(other)")
        #expect(try cleaned("a = 1\n\(header)# mine\n\n\(ours)") == "a = 1\n\(header)# mine\n")
        let windows = "a = 1\n\n\(ours)\n[b]\n".replacingOccurrences(of: "\n", with: "\r\n")
        #expect(try Array(cleaned(windows).utf8) == Array("a = 1\r\n\r\n[b]\r\n".utf8))
        // A single "\r" at the end would make the whole file invalid.
        for start in ["a = 1\n\n", "a = 1\n", "a = 1\n\(header)\n"] {
            let noEnd = "\(start)\(ours.dropLast())".replacingOccurrences(of: "\n", with: "\r\n")
            #expect(try Array(cleaned(noEnd).utf8) == Array("a = 1".utf8))
        }
    }

    /// The copy can be all that leads to a folder, so it stays until all is done.
    @Test func aRemovalThatFailedCanBeTriedAgain() throws {
        try write("{}", "own/hooks.json")
        let folder = home.appending(path: "own").path()
        try setup(.codex, environment: ["CODEX_HOME": folder]).connect(helper: helper)
        let hash = try #require(try ourHashes()["stop"])
        try write(
            approval("stop", hash).replacingOccurrences(of: "/.codex/", with: "/own/"), "locked/config.toml")
        try files.createSymbolicLink(
            atPath: home.appending(path: "own/config.toml").path(), withDestinationPath: "../locked/config.toml")
        let locked = home.appending(path: "locked").path()
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked) }

        #expect(throws: (any Error).self) { try self.setup(.codex).remove() }
        #expect(text("own/hooks.json") == "{}")
        #expect(try setup(.codex).canRemove)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked)
        try setup(.codex).remove()
        #expect(text("locked/config.toml") == "")
        #expect(try !setup(.codex).canRemove)
    }

    @Test(arguments: places)
    func aRestoredFileIsAsItWas(service: ServiceID, path: String) throws {
        try makeUsed()
        try write(Self.settings, path)
        let setup = try setup(service)
        let saved = try #require(try setup.backupItems().first)
        try setup.connect(helper: helper)
        let current = try Data(contentsOf: saved.file)
        try setup.restore(try #require(saved.data), to: saved.file, replacing: current)
        #expect(text(path) == Self.settings)
        #expect(setup.status == .notConnected)
        // Connecting and removing work as before.
        try setup.connect(helper: helper)
        try setup.remove()
        #expect(text(path) == Self.settings)
    }

    /// The backup says that there was no file.
    @Test(arguments: places)
    func takesBackAFileThatWasNotThere(service: ServiceID, path: String) throws {
        try makeUsed()
        let setup = try setup(service), file = setup.files[0]
        #expect(try setup.backupItems().first?.data == nil)
        try setup.connect(helper: helper)
        let connected = try Data(contentsOf: file)
        #expect(setup.createdSince(file, connected) == .onlyOurs)
        #expect(setup.effect(ofRestoring: nil, to: file, replacing: connected) == .isFromBeforeConnecting)
        try setup.takeOut(of: file)
        #expect(text(path) == nil && setup.status == .notConnected && !setup.canRemove)

        // Also when nothing is known about the file, as after connecting by hand.
        try connected.write(to: file)
        try? files.removeItem(at: home.appending(path: "notes"))
        #expect(setup.createdSince(file, connected) == .onlyOurs)
        try setup.takeOut(of: file)
        #expect(text(path) == nil)
    }

    @Test(arguments: places)
    func whatOthersAddedToANewFileStays(service: ServiceID, path: String) throws {
        try makeUsed()
        let setup = try setup(service), file = setup.files[0]
        try setup.connect(helper: helper)
        var settings = try json(path)
        settings["mine"] = .string("stays")
        try settings.data.write(to: file)
        #expect(setup.createdSince(file, settings.data) == .alsoOthers)
        try setup.takeOut(of: file)
        var mine = JSONText.object([])
        mine["mine"] = .string("stays")
        #expect(try json(path) == mine)

        // Now nothing in it is ours, and one that is damaged stays as it is.
        let rest = try Data(contentsOf: file)
        #expect(setup.createdSince(file, rest) == .nothingOurs)
        try write("{ broken", path)
        #expect(setup.createdSince(file, Data("{ broken".utf8)) == .cannotBeRead)
        #expect(throws: HookSetup.Problem.unreadable(file)) { try setup.takeOut(of: file) }
        #expect(text(path) == "{ broken")
    }

    /// Both fail after a first part is out, and the page then has to say so.
    @Test func aPartCanBeOutBeforeItFails() throws {
        let path = ".claude/settings.json"
        try makeUsed()
        let claude = try setup(.claudeCode)
        try claude.connect(helper: helper)
        var changed = try json(path)
        var line = try #require(changed["statusLine"])
        line["command"] = .string(try #require(line["command"]?.text) + " ; echo custom")
        changed["statusLine"] = line
        try changed.data.write(to: claude.files[0])
        var before = try claude.backupItems()
        #expect(claude.createdSince(claude.files[0], changed.data) == .alsoOthers)
        #expect(throws: HookSetup.Problem.changedStatusLine(claude.files[0])) {
            try claude.takeOut(of: claude.files[0])
        }
        #expect(try claude.backupItems() != before && json(path)["hooks"] == nil && json(path)["statusLine"] == line)

        let codex = try setup(.codex), hooks = codex.files[0]
        try codex.connect(helper: helper)
        try write(try ourHashes().map { approval($0.key, $0.value) }.joined(separator: "\n"), "locked/config.toml")
        try files.createSymbolicLink(
            atPath: home.appending(path: ".codex/config.toml").path(), withDestinationPath: "../locked/config.toml")
        let locked = home.appending(path: "locked").path()
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked) }
        before = try codex.backupItems()
        #expect(codex.alsoChanged(byTakingOutOf: hooks) == CodexHookApproval.config(for: hooks))
        #expect(throws: (any Error).self) { try codex.takeOut(of: hooks) }
        #expect(try codex.backupItems() != before && text(".codex/hooks.json") == nil)
    }

    /// Codex had settings, but no hooks. Both files go back, in this order.
    @Test func codexGoesBackToHowItWas() throws {
        let own = "model = 1\n"
        try write(own, ".codex/config.toml")
        let setup = try setup(.codex), file = setup.files[0], config = CodexHookApproval.config(for: setup.files[0])
        try setup.connect(helper: helper)
        let hooks = try #require(text(".codex/hooks.json"))
        let approvals = try ourHashes().map { approval($0.key, $0.value) }.joined(separator: "\n")
        for alsoConfig in [true, false] {
            try write(hooks, ".codex/hooks.json")
            try write(own + "\n" + approvals, ".codex/config.toml")
            #expect(setup.status == .connected)
            if alsoConfig {
                try setup.restore(Data(own.utf8), to: config, replacing: Data((own + "\n" + approvals).utf8))
            }
            try setup.takeOut(of: file)
            #expect(text(".codex/hooks.json") == nil && text(".codex/config.toml") == own)
            #expect(!setup.canRemove)
        }
        // The settings can be the new ones too. They are of the user, so they stay.
        try write(hooks, ".codex/hooks.json")
        let current = Data((own + "\n" + approvals).utf8)
        try current.write(to: config)
        #expect(setup.createdSince(config, current) == .alsoOthers)
        #expect(setup.effect(ofRestoring: nil, to: config, replacing: current) == .takesApproval)
        try setup.takeOut(of: config)
        #expect(text(".codex/config.toml") == own && text(".codex/hooks.json") == hooks)
        #expect(setup.createdSince(config, Data(own.utf8)) == .nothingOurs)
        #expect(setup.alsoChanged(byTakingOutOf: file) == nil)
        // Then nobody can tell whether an approval is ours.
        #expect(setup.createdSince(config, Data([0xFF, 0xFE])) == .cannotBeRead)
        try write("{ broken", ".codex/hooks.json")
        #expect(setup.createdSince(config, Data(own.utf8)) == .cannotBeRead)
        let other = home.appending(path: "other.json")
        #expect(throws: HookSetup.Problem.cannotWrite(other)) { try setup.takeOut(of: other) }
    }

    @Test(arguments: places)
    func knowsWhatARestoreDoesToTheConnection(service: ServiceID, path: String) throws {
        try makeUsed()
        try write(Self.settings, path)
        let setup = try setup(service), file = setup.files[0]
        let before = Data(Self.settings.utf8)
        // Nothing is connected yet.
        #expect(setup.effect(ofRestoring: before, to: file, replacing: before) == nil)
        try setup.connect(helper: helper)
        let connected = try Data(contentsOf: file)
        #expect(setup.effect(ofRestoring: before, to: file, replacing: connected) == .isFromBeforeConnecting)
        #expect(setup.effect(ofRestoring: connected, to: file, replacing: connected) == nil)
        let damaged = Data("{ broken".utf8)
        #expect(setup.effect(ofRestoring: damaged, to: file, replacing: connected) == .cannotBeRead)
        // Only some of our lines, as from an older version.
        let text = String(decoding: connected, as: UTF8.self)
        let partly = Data(text.replacingOccurrences(of: "\"Stop\"", with: "\"Other\"").utf8)
        #expect(partly != connected)
        #expect(setup.effect(ofRestoring: partly, to: file, replacing: connected) == .breaksConnection)
        #expect(try Data(contentsOf: file) == connected)
    }

    @Test func offersToRemoveOnlyWhatIsThere() throws {
        for (service, path) in Self.places {
            try makeUsed()
            #expect(try !self.setup(service).canRemove)
            try write(Self.settings, path)
            let setup = try self.setup(service)
            #expect(!setup.canRemove)
            try setup.connect(helper: helper)
            #expect(setup.canRemove)
            try setup.remove()
            #expect(!setup.canRemove)
            // Our lines could be in it.
            try write("{ broken", path)
            #expect(setup.canRemove)
        }
    }

    @Test func restoresOnlyToPlacesItKnows() throws {
        try write("{}", ".codex/hooks.json")
        try write("mine", "other.json")
        let setup = try setup(.codex), other = home.appending(path: "other.json")
        #expect(throws: HookSetup.Problem.cannotWrite(other)) {
            try setup.restore(Data("new".utf8), to: other, replacing: Data("mine".utf8))
        }
        #expect(text("other.json") == "mine")
        // An agent wrote to it since the user chose.
        let file = setup.files[0]
        #expect(throws: HookSetup.Problem.changedMeanwhile(file)) {
            try setup.restore(Data("new".utf8), to: file, replacing: Data("older".utf8))
        }
        #expect(text(".codex/hooks.json") == "{}")
    }

    @Test func theBackupHasEveryFileThatRemovingChanges() throws {
        try makeUsed()
        #expect(try setup(.codex).backupItems().map(\.data) == [nil, nil])
        // Many people have no file for hooks yet.
        try write("model = 1\n", ".codex/config.toml")
        #expect(try setup(.codex).backupItems().map(\.data) == [nil, Data("model = 1\n".utf8)])
        try write("{}", ".codex/hooks.json")
        #expect(try setup(.codex).backupItems().map { $0.file.lastPathComponent } == ["hooks.json", "config.toml"])
        try write("{}", ".claude/settings.json")
        #expect(try setup(.claudeCode).backupItems().count == 1)
    }

    @Test func theSettingsOfCodexKeepTheirLinkAndPermissions() throws {
        try write("{}", ".codex/hooks.json")
        let hash = try #require(try ourHashes()["stop"])
        try write("a = 1\n\n" + approval("stop", hash), "dotfiles/codex.toml")
        let real = home.appending(path: "dotfiles/codex.toml").path()
        try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real)
        let link = home.appending(path: ".codex/config.toml").path()
        try files.createSymbolicLink(atPath: link, withDestinationPath: "../dotfiles/codex.toml")
        try setup(.codex).remove()
        #expect(text("dotfiles/codex.toml") == "a = 1\n")
        #expect(try files.destinationOfSymbolicLink(atPath: link) == "../dotfiles/codex.toml")
        #expect(try files.attributesOfItem(atPath: real)[.posixPermissions] as? Int == 0o640)
    }

    @Test func writesEventNamesAsCodexDoes() {
        #expect(CodexHookApproval.snakeCase("UserPromptSubmit") == "user_prompt_submit")
        #expect(CodexHookApproval.snakeCase("Stop") == "stop")
    }

    // MARK: JSON

    @Test func jsonCanMeanTheSame() throws {
        func same(_ one: String, _ two: String) throws -> Bool {
            try #require(JSONText(Data(one.utf8))).meansTheSame(as: try #require(JSONText(Data(two.utf8))))
        }
        #expect(try same(#"{"a": "/é", "b": [3, null]}"#, #"{"b":[3.0,null],"\u0061":"\/\u00e9"}"#))
        for other in [#"{"a": "3"}"#, #"{"a": 3, "b": 1}"#, "{}", #"{"a": [3]}"#, #"{"a": true}"#, #"{"b": 3}"#] {
            #expect(try !same(#"{"a": 3}"#, other), "\(other)")
        }
    }

    @Test func jsonKeepsOrderAndSpelling() throws {
        let text = "{\n  \"b\": [\n    1.0,\n    \"\\u00e9\\\"}\",\n    {},\n    []\n  ],\n  \"a\": null\n}\n"
        #expect(try #require(JSONText(Data(text.utf8))).data == Data(text.utf8))
        for broken in ["", "{", #"{"a":1,}"#, "{} x", "{'a': 1}"] { #expect(JSONText(Data(broken.utf8)) == nil) }
    }
}
