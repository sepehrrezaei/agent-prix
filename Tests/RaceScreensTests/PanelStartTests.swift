import Foundation
import RaceCore
import SwiftUI
import Testing

@testable import RaceScreens

/// What a new user sees before there are cars and limits.
@MainActor
@Suite struct PanelStartTests {
    private let unknown = Tank(account: AccountID(service: .codex))
    private let known = Tank(account: AccountID(service: .antigravity), fuel: .payPerUse)

    private func makeStart(_ statuses: SetupStatus..., wait: Duration = .zero) -> PanelStart {
        let services = ServiceID.agentServices
        let setups = zip(services, statuses).map { FakeSetup($0, $1) }
        return PanelStart(setups: setups, wait: wait)
    }

    private func content(
        _ start: PanelStart?, tanks: [Tank] = [], agents: [Agent] = [], hidden: Set<ServiceID> = []
    ) -> PanelContent {
        PanelContent(RaceSnapshot(agents: agents, tanks: tanks), start: start, hidden: hidden)
    }

    @Test func detectsOnlyVisibleAgentsReadyForEvents() async {
        let start = makeStart(.connected, .connected, .needsApproval)
        await start.look()
        let found = Set(ServiceID.agentServices)
        let panel = PanelContent(RaceSnapshot(), start: start, hidden: [.claudeCode], awaitingEvents: found)
        #expect(panel.detected == [.codex])
        #expect(PanelContent(RaceSnapshot(), start: nil, hidden: [], awaitingEvents: found).detected.isEmpty)
        let disconnected = makeStart(.notConnected)
        await disconnected.look()
        #expect(PanelContent(RaceSnapshot(), start: disconnected, hidden: [], awaitingEvents: found).detected.isEmpty)
    }

    @Test func saysWhenNothingIsConnected() async {
        let installed = makeStart(.notFound, .notConnected, .notFound)
        await installed.look()
        let shown = content(installed, tanks: [unknown, known])
        #expect(shown.title == "No agent is connected yet")
        #expect(shown.offersStart)
        // Limits can be read without a connection, so those stay.
        #expect(shown.tanks == [known])
        #expect(shown.limitsText == nil)

        let missing = makeStart(.notFound, .notFound, .notFound)
        await missing.look()
        #expect(content(missing).title == "No agent settings found")
        #expect(content(missing).text.hasPrefix("Install Claude Code, Codex or Antigravity"))
        #expect(content(missing).offersStart)

        // A car is proof enough.
        let id = AgentID(service: .codex, session: "a")
        let agent = Agent(id: id, account: unknown.account, state: .working, stateSince: Date())
        let driving = content(installed, tanks: [unknown], agents: [agent])
        #expect(!driving.offersStart)
        #expect(driving.tanks == [unknown])
    }

    @Test func lookingAlwaysEnds() async {
        let start = makeStart(.connected)
        #expect(content(start).limitsText == "Looking for your limits…")
        await start.look()
        #expect(content(start).limitsText == nil)
        #expect(content(start, hidden: [.claudeCode]).limitsText?.contains("hidden in Settings") == true)
        // A car of an agent that was connected in a way we do not know.
        let agent = Agent(
            id: AgentID(service: .codex, session: "a"), account: unknown.account, state: .working, stateSince: Date())
        let other = makeStart(.notConnected)
        await other.look()
        let shown = content(other, agents: [agent]).limitsText
        #expect(shown?.hasPrefix("No limits yet. This can take a minute") == true)
        let all = Set(ServiceID.agentServices)
        #expect(content(start, hidden: all).limitsText == "Every service is hidden in Settings.")
        // A demo never looks.
        #expect(content(nil).limitsText?.hasPrefix("No limits yet") == true)
    }

    /// The panel may be closed before the wait is over.
    @Test func closingThePanelDoesNotEndTheWait() async {
        let start = makeStart(.connected, wait: .seconds(600))
        let look = Task { await start.look() }
        while start.connections == nil { await Task.yield() }
        look.cancel()
        await look.value
        #expect(!start.isWaitOver)
    }

    /// No car can come before that, whatever the user starts.
    @Test func thePanelSaysWhenCodexWaitsForApproval() async {
        let waiting = makeStart(.notConnected, .needsApproval)
        await waiting.look()
        let shown = content(waiting, tanks: [unknown])
        #expect(shown.title == "One step left in Codex")
        #expect(!shown.offersStart && shown.offersStep)
        #expect(shown.tanks == [unknown] && shown.states == [.codex: .stepLeft])
        // Another agent can race already.
        let ready = makeStart(.connected, .needsApproval)
        await ready.look()
        let mixed = content(ready)
        #expect(mixed.title == "The track is quiet" && !mixed.offersStep)
        #expect(mixed.states == [.claudeCode: .ready, .codex: .stepLeft])
    }

    /// Someone who has just connected an agent looks for it here.
    @Test func aConnectedAgentIsNeverMissing() async {
        let start = makeStart(.connected, .needsApproval, .notConnected)
        await start.look()
        let shown = content(start, tanks: [known])
        #expect(shown.tanks.map(\.account.service) == [.antigravity, .claudeCode, .codex])
        #expect(content(start, hidden: [.codex]).tanks.map(\.account.service) == [.claudeCode])

        let words = TankWords(now: Date())
        #expect(words.row(unknown, .unknown, .stepLeft) == "Codex, One step left, Limits not known yet")
        #expect(words.row(unknown, .unknown, .ready) == "Codex, Ready, Limits not known yet")
        #expect(words.row(unknown, .unknown) == "Codex, fuel unknown")

        // Its car says more than that.
        let id = AgentID(service: .codex, session: "a")
        let agent = Agent(id: id, account: unknown.account, state: .working, stateSince: Date())
        #expect(content(start, agents: [agent]).states[.codex] == .racing)
    }

    @Test func anIdlePanelLooksFinished() async {
        let start = makeStart(.notFound, .connected)
        await start.look()
        let shown = content(start, tanks: [unknown])
        #expect(shown.title == "The track is quiet")
        #expect(!shown.offersStart)
        #expect(shown.tanks == [unknown])
        #expect(shown.limitsText == nil)
    }

    @Test func aBlockedSocketNamesTheItemToMove() {
        let start = makeStart(.connected)
        let path = "/tmp/example/events.sock"
        start.cannotListen(SocketError.pathOccupied(path))
        let shown = content(start)
        #expect(shown.text.contains(path))
        #expect(shown.text.contains("move the item"))
        #expect(!shown.offersStart)
    }

    @Test func aSecondCopySaysSo() async {
        let start = makeStart(.connected)
        start.cannotListen(SocketError.alreadyRunning)
        #expect(content(start).title == "Agent Prix is already open")
        #expect(content(start).limitsText == nil)
        start.cannotListen(SocketError.unsafeFolder)
        #expect(content(start).title == "Your agents cannot reach this app")
    }

    @Test(arguments: LookChoice.allCases, [ColorScheme.light, .dark])
    func drawsTheFirstPanel(look: LookChoice, scheme: ColorScheme) async throws {
        var chosen = RaceCore.Settings()
        chosen.look = look
        let settings = SettingsStore(unsaved: chosen)
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        let name = "\(look.rawValue)-\(scheme == .dark ? "dark" : "light")"

        let nothing = makeStart(.notConnected)
        let missing = makeStart(.notFound)
        let waited = makeStart(.connected)
        let approve = makeStart(.notConnected, .needsApproval)
        let mixed = makeStart(.connected, .needsApproval)
        let starts = [
            (nothing, "not-connected"), (missing, "not-found"), (waited, "ready"), (approve, "approve"),
            (mixed, "mixed"),
        ]
        for (start, state) in starts {
            await start.look()
            let view = PanelView(engine: engine, settings: settings, start: start)
            try savePicture(of: view.environment(\.colorScheme, scheme), named: "first-panel-\(state)-\(name)")
        }
        let detected = makeStart(.connected, .connected, .connected)
        await detected.look()
        let processes = Dictionary(uniqueKeysWithValues: ServiceID.agentServices.enumerated().map {
            (RunningProcess(id: Int32($0.offset + 10), startedAt: .distantPast), $0.element)
        })
        let launch = PanelView(engine: RaceEngine(startupProcesses: processes), settings: settings, start: detected)
        try savePicture(of: launch.environment(\.colorScheme, scheme), named: "first-panel-detected-\(name)")
        let demo = PanelView(engine: DemoRace(.race).engine, settings: settings, isDemo: true)
        try savePicture(of: demo.environment(\.colorScheme, scheme), named: "first-panel-demo-\(name)")
    }
}
