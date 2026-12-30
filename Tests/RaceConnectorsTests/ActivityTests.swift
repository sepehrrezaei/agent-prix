import Foundation
import RaceCore
import Testing
@testable import RaceConnectors

/// Plays the recordings of real agents through the connectors and the race rules.
@Suite struct ActivityTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func connector(for service: String) throws -> any PushConnector {
        try #require(RaceConnectors.push.first { $0.service.rawValue == service })
    }

    private func updates(_ name: String) throws -> [ConnectorUpdate] {
        try Recording.updates(name, from: start).map(\.update)
    }

    /// The states the car shows one after the other. "left" when it is gone.
    private func states(_ name: String) throws -> [String] {
        var store = RaceStore()
        var states: [String] = []
        for update in try updates(name) {
            store.apply(update)
            #expect(store.snapshot.agents.count <= 1, "a helper got its own car")
            let state = store.snapshot.agents.first.map { "\($0.state)" } ?? "left"
            if state != states.last { states.append(state) }
        }
        return states
    }

    @Test(arguments: [
        ("claude-code-basic", ["parked", "working", "finished", "left"]),
        ("claude-code-nobody-asked", ["parked", "working", "finished", "left"]),
        ("claude-code-helper", ["parked", "working", "finished", "left"]),
        ("claude-code-cancelled", ["parked", "working", "left"]),
        ("claude-code-crash", ["parked", "working"]),
        ("codex-basic", ["parked", "working", "finished", "left"]),
        ("codex-helper", ["parked", "working", "finished", "left"]),
        ("codex-cancelled", ["parked", "working", "parked", "left"]),
        ("codex-escape", ["parked", "working", "parked", "left"]),
        ("codex-crash", ["parked", "working"]),
        ("codex-question-yes", ["parked", "working", "needsYou", "working", "finished", "left"]),
        ("codex-question-no", ["parked", "working", "needsYou", "parked", "left"]),
        ("codex-nobody-asked", ["parked", "working", "needsYou", "finished", "left"]),
        ("antigravity-basic", ["parked", "working", "finished"]),
        ("antigravity-helper", ["parked", "working", "finished"]),
        ("antigravity-auto-approved", ["parked", "working", "finished"]),
        ("antigravity-question-yes", ["parked", "working", "finished"]),
        ("antigravity-question-open", ["parked", "working"]),
        ("antigravity-cancelled", ["parked", "working"]),
        ("antigravity-asks", ["parked", "working", "needsYou", "working", "finished"]),
        ("antigravity-background", ["parked", "working", "finished"]),
    ])
    func showsTheRightStates(recording: String, expected: [String]) throws {
        #expect(try states(recording) == expected)
    }

    @Test(arguments: ["claude-code-helper", "codex-helper", "antigravity-helper", "antigravity-helper-last"])
    func countsHelpers(recording: String) throws {
        var store = RaceStore()
        var most = 0
        for update in try updates(recording) {
            store.apply(update)
            most = max(most, store.snapshot.agents.first?.helperCount ?? 0)
        }
        #expect(most == 1)
        #expect((store.snapshot.agents.first?.helperCount ?? 0) == 0)
    }

    @Test func antigravityEventsNameTheLimitGroup() throws {
        for case .agent(let event) in try updates("antigravity-basic") {
            #expect(event.limitGroup == "Gemini Models")
        }
    }

    @Test func anUnrecognizedModelClearsOnlyItsOwnGroup() throws {
        var store = RaceStore()
        func send(_ fields: String, at second: Double, conversation: String = "a") throws {
            let json = #"{"conversationId":"\#(conversation)","hookEventName":"PreInvocation"\#(fields)}"#
            let input = HookInput(payload: Data(json.utf8), environment: [:], receivedAt: start + second)
            let update = try #require(AntigravityActivity().updates(from: input).first)
            let data = try JSONEncoder().encode(update)
            store.apply(try JSONDecoder().decode(ConnectorUpdate.self, from: data))
        }
        try send(#","modelName":"gemini-pro""#, at: 0)
        try send("", at: 1)
        #expect(store.snapshot.agents.first?.limitGroup == "Gemini Models")
        try send(#","rootConversationId":"a","modelName":"new-model""#, at: 2, conversation: "h")
        #expect(store.snapshot.agents.first?.limitGroup == "Gemini Models")
        try send(#","modelName":"new-model""#, at: 3)
        let agent = try #require(store.snapshot.agents.first)
        #expect(agent.limitGroup == nil)
    }

    private func kinds(_ service: String, _ json: String, _ environment: [String: String] = [:]) throws
        -> [AgentEvent.Kind] {
        try connector(for: service).updates(from: HookInput(
            payload: Data(json.utf8), environment: environment, receivedAt: start
        )).compactMap { if case .agent(let event) = $0 { event.kind } else { nil } }
    }

    @Test(arguments: [("/work/shop", "/work/shop"), ("", "/work/shop/tests"), (nil, "/work/shop/tests")])
    func aClaudeCodeCarKeepsTheNameOfItsProject(project: String?, expected: String) throws {
        let updates = try connector(for: "claude-code").updates(from: HookInput(
            payload: Data(#"{"session_id":"a","hook_event_name":"PreToolUse","cwd":"/work/shop/tests"}"#.utf8),
            environment: project.map { ["CLAUDE_PROJECT_DIR": $0] } ?? [:], receivedAt: start))
        guard case .agent(let event) = try #require(updates.first) else { return }
        #expect(event.projectFolder == expected)
    }

    // The cases below come from the documentation. They are not recorded yet.

    @Test(arguments: [
        ("permission_prompt", [AgentEvent.Kind.needsYou]), ("agent_needs_input", [.needsYou]),
        ("elicitation_dialog", [.needsYou]), ("idle_prompt", []), ("auth_success", []),
    ])
    func onlySomeNotificationsAsk(type: String, expected: [AgentEvent.Kind]) throws {
        #expect(try kinds("claude-code", """
            {"session_id":"a","hook_event_name":"Notification","notification_type":"\(type)"}
            """) == expected)
    }

    @Test(arguments: [
        #""PermissionRequest""#, #""Elicitation""#, #""Notification","notification_type":"permission_prompt""#,
        #""Notification","notification_type":"elicitation_dialog""#,
        #""Notification","notification_type":"agent_needs_input""#,
    ])
    func claudeCodeAsksOnlyWhenAPersonIsThere(event: String) throws {
        let json = #"{"session_id":"a","hook_event_name":\#(event)}"#
        #expect(try kinds("claude-code", json, ["CLAUDE_CODE_ENTRYPOINT": "cli"]) == [.needsYou])
        #expect(try kinds("claude-code", json) == [.needsYou])
        #expect(try kinds("claude-code", json, ["CLAUDE_CODE_ENTRYPOINT": "sdk-cli"]) == [.working])
    }

    /// From a raw recording through the cleaner and the connector.
    @Test(arguments: [("permission_prompt", [AgentEvent.Kind.needsYou]), ("idle_prompt", [])])
    func aCleanedNotificationMeansTheSame(type: String, expected: [AgentEvent.Kind]) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "race-clean-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = folder.appending(path: "raw/claude-code")
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        try Data(#"""
            {"service": "claude-code", "event": "Notification", "time": 1, "environment": {}, "processes": [], "payload":
             {"session_id": "a", "hook_event_name": "Notification", "notification_type": "\#(type)", "message": "SECRET"}}
            """#.utf8).write(to: raw.appending(path: "1.json"))

        let script = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../scripts/recording/clean-recordings.py").standardizedFileURL
        let cleaner = try Process.run(URL(filePath: "/usr/bin/python3"), arguments: [
            "-I", script.path, folder.appending(path: "raw").path, folder.appending(path: "clean").path,
        ])
        cleaner.waitUntilExit()
        let line = try Data(contentsOf: folder.appending(path: "clean/claude-code-basic.jsonl"))
        #expect(!String(decoding: line, as: UTF8.self).contains("SECRET"))
        let event = try #require(try JSONSerialization.jsonObject(with: line) as? [String: Any])
        let payload = try JSONSerialization.data(withJSONObject: try #require(event["payload"]))
        #expect(try kinds("claude-code", String(decoding: payload, as: UTF8.self)) == expected)
    }

    @Test func aServerLeftRunningDoesNotKeepClaudeCodeWorking() throws {
        #expect(try kinds("claude-code", """
            {"session_id":"a","hook_event_name":"Stop","background_tasks":[{"type":"shell","status":"running"}]}
            """) == [.finished])
    }

    @Test(arguments: ["PostInvocation", "PreInvocation", "PreToolUse", "PostToolUse"])
    func parentActivityAfterHelperStop(hook: String) {
        var store = RaceStore()
        func send(_ name: String, at time: Double, helper: Bool = false) {
            let session = helper ? "h" : "a"
            let json = """
            {"conversationId":"\(session)","rootConversationId":"a","hookEventName":"\(name)","fullyIdle":\(helper)}
            """
            let input = HookInput(payload: Data(json.utf8), environment: [:], receivedAt: start + time)
            for update in AntigravityActivity().updates(from: input) { store.apply(update) }
        }
        send("PreInvocation", at: 0)
        send("SessionStart", at: 1, helper: true)
        send("Stop", at: 15.30, helper: true)
        send(hook, at: 15.34)
        send("Stop", at: 15.56)
        store.advance(to: start + 21) { _ in true }
        #expect(store.snapshot.agents.first?.state == (hook == "PostInvocation" ? .finished : .working))
    }

    @Test func antigravityKeepsWorkingInTheBackground() throws {
        func stop(_ fields: String) throws -> [AgentEvent.Kind] {
            try kinds("antigravity", #"{"conversationId":"a","hookEventName":"Stop",\#(fields)}"#)
        }
        #expect(try stop(#""fullyIdle":false"#) == [.finishedExceptHelpers])
        #expect(try stop(#""fullyIdle":false,"rootConversationId":"b""#) == [.working], "a helper")
        #expect(try stop(#""fullyIdle":true"#) == [.finished])
        #expect(try stop(#""fullyIdle":true,"terminationReason":"USER_CANCELED""#) == [.interrupted])
    }

    @Test(arguments: ["claude-code", "codex", "antigravity"])
    func skipsWhatItDoesNotKnow(service: String) throws {
        for json in ["", "[]", "{}", #"{"session_id":"a","conversationId":"a"}"#,
                     #"{"session_id":"a","conversationId":"a","hook_event_name":"New","hookEventName":"New"}"#,
                     #"{"hook_event_name":"Stop","hookEventName":"Stop"}"#] {
            #expect(try kinds(service, json).isEmpty)
        }
    }

    /// Only names and times may leave the helper.
    @Test(arguments: ["claude-code", "codex", "antigravity"])
    func neverPassesOnConversationText(service: String) throws {
        let json = #"""
            {"session_id":"a","conversationId":"a","hook_event_name":"PreToolUse","hookEventName":"PreToolUse",
             "prompt":"SECRET","lastUserInput":"SECRET","last_assistant_message":"SECRET",
             "tool_input":{"command":"SECRET"},"toolCall":{"args":{"x":"SECRET"}},"transcript_path":"SECRET"}
            """#
        let updates = try connector(for: service).updates(from: HookInput(
            payload: Data(json.utf8), environment: ["TOKEN": "SECRET"], receivedAt: start))
        #expect(updates.count == 1)
        #expect(!String(decoding: try JSONEncoder().encode(updates), as: UTF8.self).contains("SECRET"))
    }

    @Test func answersWithoutADecision() throws {
        func answer(_ service: String, _ event: String) throws -> String? {
            try connector(for: service).answer(to: HookInput(payload: Data(
                #"{"hook_event_name":"\#(event)","hookEventName":"\#(event)"}"#.utf8), receivedAt: start))
        }
        #expect(try answer("claude-code", "Stop") == nil)
        #expect(try answer("codex", "PermissionRequest") == nil)
        #expect(try answer("codex", "Stop") == "{}")
        #expect(try answer("antigravity", "PreToolUse") == "{}")
        #expect(try answer("antigravity", "Stop") == #"{"decision":"allow"}"#)
    }

    @Test func aSharedProcessDoesNotNameTheHostApp() throws {
        for isShared in [true, false] {
            let updates = try connector(for: "codex").updates(from: HookInput(
                payload: Data(#"{"session_id":"a","hook_event_name":"Stop"}"#.utf8),
                environment: ["__CFBundleIdentifier": "com.apple.Terminal"], isShared: isShared, receivedAt: start))
            guard case .agent(let event) = try #require(updates.first) else { return }
            #expect(event.hostApp?.name == (isShared ? nil : "Terminal"))
        }
    }

    @Test func namesTheHostApp() {
        #expect(HostApp(environment: ["__CFBundleIdentifier": "com.googlecode.iterm2"])?.name == "iTerm")
        #expect(HostApp(environment: ["__CFBundleIdentifier": "com.example.other"]) == nil)
        #expect(HostApp(environment: [:]) == nil)
    }
}
