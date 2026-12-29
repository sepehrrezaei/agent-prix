import Darwin
import Foundation

/// One event of a real agent, from the recordings.
struct RecordedEvent {
    var name: String
    var payload: [String: Any]

    static func all(_ recording: String) throws -> [RecordedEvent] {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "RaceConnectorsTests/Recordings/\(recording).jsonl")
        return try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map { line in
            guard let event = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let name = event["event"] as? String, let payload = event["payload"] as? [String: Any]
            else { throw Problem("Cannot read \(recording)") }
            return RecordedEvent(name: name, payload: payload)
        }
    }
}

/// A process that calls the hooks in the settings files, as a real agent does.
/// It is a process of its own, so a test can also kill it.
final class FakeAgent {
    /// Stands where a real event has text of the conversation.
    static let privateText = "PRIVATE-WORDS-OF-THE-USER"

    let service: FakeService
    private let home: FakeHome
    private let session = UUID().uuidString
    private let project: String
    private let process = Process()
    private let calls = Pipe(), answers = Pipe()

    /// Not a shell script, because the helper looks past shells for the agent.
    private static let program = """
        import json, subprocess, sys
        for line in sys.stdin:
            call = json.loads(line)
            done = subprocess.run(
                ["/bin/sh", "-c", call["command"]], input=call["input"].encode(), stdout=subprocess.PIPE)
            print(json.dumps({"code": done.returncode, "output": done.stdout.decode()}), flush=True)
        """

    init(_ service: FakeService, in home: FakeHome, project: String = "sample-project") throws {
        self.service = service
        self.home = home
        self.project = project
        process.executableURL = URL(filePath: FakeHome.sandbox)
        process.arguments = home.underRules(["/usr/bin/python3", "-I", "-c", Self.program])
        process.environment = home.environment.merging(["__CFBundleIdentifier": "com.apple.Terminal"]) { $1 }
        process.standardInput = calls
        process.standardOutput = answers
        try process.run()
    }

    deinit { kill() }

    func kill() {
        guard process.isRunning else { return }
        Darwin.kill(process.processIdentifier, SIGKILL)
        process.waitUntilExit()
    }

    /// Sends events of a recording in their order: all of them, or those from the
    /// first one named `first` up to the first one named `last`.
    func play(_ recording: String, from first: String? = nil, to last: String? = nil) throws {
        var events = try RecordedEvent.all(recording)[...]
        if let first {
            guard let start = events.firstIndex(where: { $0.name == first }) else { throw Problem("No \(first)") }
            events = events[start...]
        }
        if let last {
            guard let end = events.firstIndex(where: { $0.name == last }) else { throw Problem("No \(last)") }
            events = events[...end]
        }
        for event in events { try send(event) }
    }

    func send(_ event: RecordedEvent) throws {
        var payload = event.payload.mapValues { value -> Any in
            value as? String == "removed" ? Self.privateText : value
        }
        let folder = home.url(project).path(percentEncoded: false)
        payload["cwd"] = folder
        if service == .antigravity {
            // A helper keeps its own id, and names its parent.
            let isHelper = (payload["conversationId"] as? String) != (payload["rootConversationId"] as? String)
            payload["rootConversationId"] = session
            if !isHelper { payload["conversationId"] = session }
            payload["workspacePaths"] = [folder]
        } else {
            payload["session_id"] = session
        }
        for command in home.hookCommands(service, event.name) {
            let answer = try call(command, payload)
            guard answer.code == 0 else { throw Problem("A hook of \(service.name) failed at \(event.name)") }
        }
    }

    /// Calls the status line, as Claude Code does after each answer, and returns
    /// what it prints.
    func showStatusLine(usedFiveHour: Double, usedWeekly: Double) throws -> String {
        guard let command = home.statusLine else { throw Problem("There is no status line") }
        let soon = Date().timeIntervalSince1970 + 7200
        return try call(command, [
            "session_id": session, "cwd": home.url(project).path(percentEncoded: false),
            "rate_limits": [
                "five_hour": ["used_percentage": usedFiveHour, "resets_at": soon],
                "seven_day": ["used_percentage": usedWeekly, "resets_at": soon + 86_400],
            ],
        ]).output
    }

    private func call(_ command: String, _ payload: [String: Any]) throws -> (code: Int, output: String) {
        let input = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        let line = try JSONSerialization.data(withJSONObject: ["command": command, "input": input])
        try calls.fileHandleForWriting.write(contentsOf: line + Data("\n".utf8))
        var answer = Data()
        while answer.last != 0x0A {
            let more = answers.fileHandleForReading.availableData
            guard !more.isEmpty else { throw Problem("The made-up agent ended by itself") }
            answer += more
        }
        guard let object = try JSONSerialization.jsonObject(with: answer) as? [String: Any],
              let code = object["code"] as? Int, let output = object["output"] as? String
        else { throw Problem("The made-up agent gave no answer") }
        return (code, output)
    }
}
