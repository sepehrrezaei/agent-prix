import Foundation
import RaceConnectors
import RaceCore
import Testing

/// The real hook events recorded on a Mac. See docs/recorded-events.md.
struct Recording {
    struct Event {
        let service: String
        let name: String
        /// Seconds since the first event of the recording.
        let seconds: Double
        /// What the hook got on its standard input.
        let payload: Data
        let environment: [String: String]
    }

    static var folder: URL { Bundle.module.resourceURL!.appending(path: "Recordings") }

    static var names: [String] {
        get throws {
            try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .filter { $0.hasSuffix(".jsonl") }.map { String($0.dropLast(6)) }.sorted()
        }
    }

    static func events(_ name: String) throws -> [Event] {
        let text = try String(contentsOf: folder.appending(path: name + ".jsonl"), encoding: .utf8)
        return try text.split(separator: "\n").map { line in
            let object = try #require(
                try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            return Event(
                service: try #require(object["service"] as? String),
                name: try #require(object["event"] as? String),
                seconds: try #require(object["seconds"] as? Double),
                payload: try JSONSerialization.data(withJSONObject: try #require(object["payload"])),
                environment: object["environment"] as? [String: String] ?? [:])
        }
    }

    /// What the connector of its service makes of a recording that began at `start`.
    static func updates(_ name: String, from start: Date, process: RunningProcess? = nil) throws
        -> [(time: Date, update: ConnectorUpdate)] {
        try events(name).flatMap { event in
            let time = start + event.seconds
            let connector = try #require(RaceConnectors.push.first { $0.service.rawValue == event.service })
            return connector.updates(from: HookInput(
                payload: event.payload, environment: event.environment, process: process, receivedAt: time
            )).map { (time, $0) }
        }
    }
}

@Suite struct RecordingTests {
    @Test func everyRecordingCanBeRead() throws {
        let names = try Recording.names
        #expect(names.count >= 21)
        for name in names { #expect(try !Recording.events(name).isEmpty, "\(name)") }
    }

    /// Real folders, account details, long ids and encrypted text must never get in.
    @Test func noRecordingHoldsPrivateText() throws {
        let privateText = try Regex(#"/Users|/private|/tmp|/var|/home|@|gAAAA|[0-9a-f]{8}-[0-9a-f]{4}|toolu_|call_"#)
        for name in try Recording.names {
            let text = try String(
                contentsOf: Recording.folder.appending(path: name + ".jsonl"), encoding: .utf8)
            #expect(text.firstMatch(of: privateText) == nil, "\(name)")
        }
    }

    /// The app has no hook for this event of Codex, and the race looks the same.
    @Test func codexNeedsNoNewsBeforeATool() throws {
        let connector = try #require(RaceConnectors.push.first { $0.service == .codex })
        func race(_ events: [Recording.Event]) -> [String] {
            var store = RaceStore(), seen: [String] = []
            for event in events {
                let input = HookInput(
                    payload: event.payload, environment: event.environment, process: nil,
                    receivedAt: Date(timeIntervalSince1970: 1_800_000_000) + event.seconds)
                for update in connector.updates(from: input) { store.apply(update) }
                let now = store.snapshot.agents.map { "\($0.state) \($0.helperCount ?? 0)" }.joined(separator: ", ")
                if seen.last != now { seen.append(now) }
            }
            return seen
        }
        let names = try Recording.names.filter { $0.hasPrefix("codex-") }
        #expect(names.count >= 7)
        for name in names {
            let events = try Recording.events(name)
            #expect(race(events.filter { $0.name != "PreToolUse" }) == race(events), "\(name)")
        }
    }

    /// Claude Code and Codex send this even when nobody can be asked, so the
    /// event alone does not prove that an agent waits for a person.
    @Test(arguments: ["claude-code-nobody-asked", "codex-nobody-asked"])
    func aPermissionRequestCanFireWhenNobodyIsAsked(name: String) throws {
        #expect(try Recording.events(name).contains { $0.name == "PermissionRequest" })
    }
}
