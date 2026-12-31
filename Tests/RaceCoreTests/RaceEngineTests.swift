import Foundation
import RaceCore
import Testing

@MainActor
@Suite(.timeLimit(.minutes(1))) struct RaceEngineTests {
    @Test func startupProcessesNeverInventSessions() throws {
        let live = try #require(RunningProcess(id: getpid()))
        let reused = RunningProcess(id: live.id, startedAt: live.startedAt - 60)
        let gone = RunningProcess(id: live.id, startedAt: live.startedAt - 120)
        let engine = RaceEngine(startupProcesses: [live: .codex, reused: .codex, gone: .claudeCode])
        #expect(engine.awaitingEvents == [.codex, .claudeCode])
        engine.advance(to: Date())
        #expect(engine.awaitingEvents == [.codex])
        #expect(engine.snapshot == RaceSnapshot())
        let id = AgentID(service: .codex, session: "one")
        engine.apply(.agent(AgentEvent(agent: id, kind: .working, time: Date())))
        #expect(engine.awaitingEvents.isEmpty)
        #expect(engine.snapshot.agents.count == 1)
        engine.apply(.agent(AgentEvent(agent: id, kind: .left, time: Date())))
        engine.advance(to: Date())
        #expect(engine.awaitingEvents.isEmpty && engine.snapshot.agents.isEmpty)
    }

    @Test func ignoredEventsKeepTheStartupHint() throws {
        let live = try #require(RunningProcess(id: getpid()))
        let id = AgentID(service: .claudeCode, session: "one")
        for event in [AgentEvent(agent: id, kind: .working, time: Date(), helper: "child"),
                      AgentEvent(agent: id, kind: .left, time: Date())] {
            let engine = RaceEngine(startupProcesses: [live: .claudeCode])
            engine.apply(.agent(event))
            #expect(engine.snapshot.agents.isEmpty)
            #expect(engine.awaitingEvents == [.claudeCode])
        }
    }

    private struct Asked: PollConnector {
        let service = ServiceID.codex
        let pollInterval = Duration.seconds(60)
        func poll(now: Date) async -> [ConnectorUpdate] {
            [.tank(Tank(account: AccountID(service: service), fuel: .payPerUse))]
        }
    }

    private actor Counter {
        var times = 0
        func add() { times += 1 }
    }

    private struct Counted: PollConnector {
        let service: ServiceID
        let counter: Counter
        let pollInterval = Duration.seconds(60)
        func poll(now: Date) async -> [ConnectorUpdate] {
            await counter.add()
            return [.tank(Tank(account: AccountID(service: service), fuel: .payPerUse))]
        }
    }

    @Test func asksOnlyTheAgentsThatAreConnected() async throws {
        let folder = "/tmp/race-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let engine = RaceEngine(socketPath: folder + "/events.sock")
        let codex = Counter(), local = Counter()
        engine.use(connected: [])
        try engine.start(connectors: [
            Counted(service: .codex, counter: codex), Counted(service: .localModel, counter: local),
        ])
        defer { engine.stop() }
        // Local models need no connection.
        while engine.snapshot.tanks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(engine.snapshot.tanks.map(\.account.service) == [.localModel])
        #expect(await codex.times == 0)

        // At once, and not at the next time that is due.
        engine.use(connected: [.codex])
        while engine.snapshot.tanks.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await codex.times == 1)

        engine.use(connected: [])
        #expect(engine.snapshot.tanks.map(\.account.service) == [.localModel])
        // It sends news all the same, so its limits belong to its car.
        let id = AgentID(service: .codex, session: "a")
        engine.apply(.agent(AgentEvent(agent: id, kind: .working, time: Date())))
        #expect(engine.snapshot.tanks.count == 2)
        #expect(await codex.times == 1)
        #expect(await local.times == 1)
    }

    @Test func showsWhatTheHelperSendsAndWhatItAsksFor() async throws {
        let folder = "/tmp/race-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let engine = RaceEngine(socketPath: folder + "/events.sock")
        try engine.start(connectors: [])
        defer { engine.stop() }

        let id = AgentID(service: .claudeCode, session: "a")
        #expect(UpdateSender.send([.agent(AgentEvent(agent: id, kind: .working, time: Date()))],
                                  to: folder + "/events.sock"))
        while engine.snapshot.agents.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        engine.addLimitReaders([Asked()])
        while engine.snapshot.tanks.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(engine.snapshot.agents.map(\.id) == [id])
        #expect(engine.snapshot.tanks.map(\.fuel) == [.payPerUse])
    }
}
