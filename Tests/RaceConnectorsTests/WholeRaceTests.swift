import Foundation
import RaceConnectors
import RaceCore
import Testing

/// Plays the recordings of real agents through the whole app, up to what the
/// screens and notifications get.
@MainActor
@Suite struct WholeRaceTests {
    private let start = Date(timeIntervalSince1970: 1_800_014_400)

    private struct Seen {
        var states: [ServiceID: [AgentState]] = [:]
        var alerts: [String] = []
    }

    /// Time moves on every second, a little faster than in the app.
    private func play(_ recordings: [String]) throws -> Seen {
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        var settings = Settings()
        settings.alertsWhenFinished = true
        engine.use(settings)

        final class Box { var seen = Seen() }
        let box = Box()
        engine.onAlert = { alert in
            switch alert {
            case .waiting(let agent): box.seen.alerts.append("\(agent.service.rawValue) waits")
            case .finished(let agent): box.seen.alerts.append("\(agent.service.rawValue) finished")
            case .low, .empty, .refuelled: box.seen.alerts.append("fuel")
            }
        }
        func look() {
            for agent in engine.snapshot.agents where box.seen.states[agent.service]?.last != agent.state {
                box.seen.states[agent.service, default: []].append(agent.state)
            }
        }

        var news = try recordings.flatMap { try Recording.updates($0, from: start) }
        news.sort { $0.time < $1.time }
        var clock = start
        for (time, update) in news {
            while clock + 1 < time {
                clock += 1
                engine.advance(to: clock)
                look()
            }
            engine.apply(update, at: time)
            look()
        }
        for _ in 1...10 {
            clock += 1
            engine.advance(to: clock)
            look()
        }
        return box.seen
    }

    @Test func agentsAtTheSameTimeDoNotDisturbEachOther() throws {
        let recordings = ["claude-code-helper", "codex-question-yes", "antigravity-basic"]
        let together = try play(recordings)
        #expect(together.states.count == 3)
        for recording in recordings {
            for (service, states) in try play([recording]).states { #expect(together.states[service] == states) }
        }
        #expect(together.states[.codex] == [.parked, .working, .needsYou, .working, .finished])
    }

    /// Without a person, an agent refuses its own question. Nobody has to come.
    @Test(arguments: [
        ("codex-question-yes", ["codex waits", "codex finished"]), ("codex-question-no", ["codex waits"]),
        ("codex-nobody-asked", ["codex finished"]), ("claude-code-nobody-asked", ["claude-code finished"]),
        ("claude-code-helper", ["claude-code finished"]), ("codex-helper", ["codex finished"]),
        ("codex-cancelled", []), ("claude-code-crash", []), ("antigravity-question-open", []),
        ("antigravity-helper", ["antigravity finished"]), ("antigravity-helper-last", ["antigravity finished"]),
        ("antigravity-asks", ["antigravity waits", "antigravity finished"]),
        ("antigravity-background", ["antigravity finished"]),
    ] as [(String, [String])])
    func notifiesOnlyWhenItMatters(recording: String, expected: [String]) throws {
        #expect(try play([recording]).alerts == expected)
    }

    /// No agent says that it was killed. Its process tells.
    @Test(arguments: ["claude-code-crash", "codex-crash", "antigravity-crash"])
    func aKilledAgentLosesItsSignalParksAndLeaves(recording: String) throws {
        var store = RaceStore()
        let news = try Recording.updates(recording, from: start, process: RunningProcess(id: 1))
        for (_, update) in news { store.apply(update) }
        let end = try #require(news.last?.time)
        store.advance(to: end + 5, isRunning: { _ in true })
        #expect(store.snapshot.agents.map(\.state) == [.working])
        store.advance(to: end + 10, isRunning: { _ in false })
        #expect(store.snapshot.agents.map(\.state) == [.noSignal])
        store.advance(to: end + 75, isRunning: { _ in false })
        #expect(store.snapshot.agents.map(\.state) == [.parked])
        store.advance(to: end + 75 + 15 * 60, isRunning: { _ in false })
        #expect(store.snapshot.agents.isEmpty)
    }
}
