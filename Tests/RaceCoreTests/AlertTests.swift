import Foundation
import Testing
@testable import RaceCore

@MainActor
@Suite struct AlertTests {
    private let now = Date(timeIntervalSince1970: 1_800_014_400)
    private let agent = AgentID(service: .claudeCode, session: "a")

    /// An engine that keeps what it tells.
    private final class Told { var alerts: [RaceAlert] = [] }

    private func engine(_ change: (inout Settings) -> Void = { _ in }, file: SavedFile<AlertLog>? = nil)
        -> (RaceEngine, Told) {
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock", alertLogFile: file)
        var settings = Settings()
        change(&settings)
        engine.use(settings)
        let told = Told()
        engine.onAlert = { told.alerts.append($0) }
        return (engine, told)
    }

    private func send(_ kind: AgentEvent.Kind, helper: String? = nil, after seconds: TimeInterval, to engine: RaceEngine) {
        engine.apply(
            .agent(AgentEvent(agent: agent, kind: kind, time: now + seconds, helper: helper)), at: now + seconds)
    }

    private func limit(_ percent: Double?, _ name: String = "5-hour", refuelsIn: TimeInterval? = 3_600) -> Limit {
        let level = percent.flatMap { FuelLeft(fraction: $0 / 100) }.map(Limit.Level.left) ?? .unknown
        return Limit(
            name: name, window: name == "Weekly" ? .weekly : .fiveHour, level: level,
            refuelsAt: refuelsIn.map { now + $0 })
    }

    private func report(_ limits: Limit..., after seconds: TimeInterval = 0, to engine: RaceEngine) {
        let tank = Tank(account: AccountID(service: .claudeCode), fuel: .reported(limits), updatedAt: now + seconds)
        engine.apply(.tank(tank), at: now + seconds)
    }

    private func names(_ told: Told) -> [String] {
        told.alerts.map {
            switch $0 {
            case .waiting: "waiting"
            case .finished: "finished"
            case .low(_, let limit): "low \(limit.name)"
            case .empty(_, let limit): "empty \(limit.name)"
            case .refuelled(_, let limit): "refuelled \(limit.name)"
            }
        }
    }

    // MARK: Agents

    @Test func oneQuestionNotifiesOnce() {
        let (engine, told) = engine()
        send(.working, after: 0, to: engine)
        send(.needsYou, after: 1, to: engine)
        // Some services report one question in two ways.
        send(.needsYou, after: 2, to: engine)
        #expect(told.alerts.isEmpty)
        engine.advance(to: now + 5)
        engine.advance(to: now + 10)
        #expect(names(told) == ["waiting"])

        send(.working, after: 10, to: engine)
        send(.needsYou, after: 20, to: engine)
        engine.advance(to: now + 25)
        #expect(names(told) == ["waiting", "waiting"])
    }

    /// `codex exec` asks, and refuses by itself, although nobody is there.
    @Test func aQuestionThatAnswersItselfSendsNothing() {
        let (engine, told) = engine()
        send(.needsYou, after: 0, to: engine)
        send(.working, after: 2.2, to: engine)
        engine.advance(to: now + 5)
        #expect(told.alerts.isEmpty)
    }

    @Test func aFinishingHelperSendsNothing() {
        let (engine, told) = engine { $0.alertsWhenFinished = true }
        send(.working, after: 0, to: engine)
        send(.helperStarted(id: "h"), after: 1, to: engine)
        send(.finished, helper: "h", after: 2, to: engine)
        send(.helperFinished(id: "h"), after: 3, to: engine)
        #expect(told.alerts.isEmpty)
        send(.finished, after: 4, to: engine)
        send(.finished, after: 5, to: engine)
        #expect(names(told) == ["finished"])
    }

    @Test func finishedIsOffUntilAskedFor() {
        let (engine, told) = engine()
        send(.working, after: 0, to: engine)
        send(.finished, after: 1, to: engine)
        #expect(told.alerts.isEmpty)
    }

    @Test func hiddenServicesAreQuietAlsoWhenTheyComeBack() {
        let (engine, told) = engine { $0.hiddenServices = [.claudeCode] }
        send(.needsYou, after: 0, to: engine)
        report(limit(0), to: engine)
        engine.advance(to: now + 5)
        engine.use(Settings())
        engine.advance(to: now + 10)
        #expect(told.alerts.isEmpty)
    }

    @Test func limitsOfAnAgentThatIsNotConnectedAreQuiet() {
        let (engine, told) = engine()
        engine.use(connected: [.codex])
        report(limit(0), to: engine)
        #expect(told.alerts.isEmpty && engine.snapshot.tanks.isEmpty)
        engine.use(connected: [.claudeCode, .codex])
        #expect(engine.snapshot.tanks.count == 1)
    }

    // MARK: Limits

    @Test func tellsEachLimitOnceUntilItRefuels() {
        let (engine, told) = engine()
        report(limit(40), limit(60, "Weekly", refuelsIn: 90_000), to: engine)
        #expect(told.alerts.isEmpty)
        // Reports go up and down a little.
        for percent in [24, 26, 23, 25, 10] { report(limit(Double(percent)), after: 60, to: engine) }
        #expect(names(told) == ["low 5-hour"])
        report(limit(10), limit(20, "Weekly", refuelsIn: 90_000), after: 70, to: engine)
        #expect(names(told) == ["low 5-hour", "low Weekly"])

        // The next 5 hours.
        engine.advance(to: now + 3_601)
        report(limit(90, refuelsIn: 21_600), after: 3_700, to: engine)
        report(limit(20, refuelsIn: 21_600), after: 9_000, to: engine)
        #expect(names(told) == ["low 5-hour", "low Weekly", "low 5-hour"])
    }

    @Test func tellsEmptyAndThenRefuelledWhenTheTimeComes() {
        let (engine, told) = engine()
        report(limit(0), to: engine)
        report(limit(0), after: 60, to: engine)
        engine.advance(to: now + 3_599)
        #expect(names(told) == ["empty 5-hour"])
        engine.advance(to: now + 3_600)
        engine.advance(to: now + 3_605)
        report(limit(100, refuelsIn: 21_600), after: 3_660, to: engine)
        #expect(names(told) == ["empty 5-hour", "refuelled 5-hour"])
    }

    @Test func noticesFuelThatComesEarly() {
        let (engine, told) = engine()
        report(limit(0, refuelsIn: nil), to: engine)
        report(limit(nil, refuelsIn: nil), after: 60, to: engine)
        #expect(names(told) == ["empty 5-hour"])
        report(limit(15, refuelsIn: nil), after: 120, to: engine)
        // It is low as well, but one notification is enough.
        #expect(names(told) == ["empty 5-hour", "refuelled 5-hour"])
    }

    @Test func tellsLowWhenNobodyAskedForRefuelled() {
        let (engine, told) = engine { $0.alertsWhenEmpty = false }
        report(limit(0, refuelsIn: nil), to: engine)
        for seconds in [120.0, 180] { report(limit(15, refuelsIn: nil), after: seconds, to: engine) }
        #expect(names(told) == ["low 5-hour"])
    }

    @Test func holdsAlertsUntilTheMacCanShowThem() {
        let (engine, told) = engine()
        engine.holdsAlerts = true
        for seconds in [0.0, 60] {
            report(limit(20), limit(10, "Weekly", refuelsIn: 90_000), after: seconds, to: engine)
        }
        send(.needsYou, after: 60, to: engine)
        engine.advance(to: now + 70)
        #expect(told.alerts.isEmpty)
        // Meanwhile one of them is fine again.
        report(limit(90), limit(10, "Weekly", refuelsIn: 90_000), after: 80, to: engine)
        engine.holdsAlerts = false
        engine.advance(to: now + 85)
        engine.advance(to: now + 90)
        #expect(names(told).sorted() == ["low Weekly", "waiting"])
    }

    @Test func isNotRefuelledWhileAnotherLimitIsEmpty() {
        let (engine, told) = engine()
        report(limit(0), limit(0, "Weekly", refuelsIn: 90_000), to: engine)
        engine.advance(to: now + 3_600)
        #expect(names(told) == ["empty 5-hour", "empty Weekly"])
        engine.advance(to: now + 90_000)
        #expect(names(told).last == "refuelled Weekly")
    }

    @Test func aNewLowLevelIsNoNews() {
        let (engine, told) = engine()
        report(limit(40), to: engine)
        var settings = Settings()
        settings.lowFuelPercent = 50
        engine.use(settings)
        engine.use(Settings())
        #expect(told.alerts.isEmpty)
        report(limit(20), after: 60, to: engine)
        #expect(names(told) == ["low 5-hour"])
    }

    @Test func aNewLowLevelIsNoNewsAfterARestartEither() {
        let file = SavedFile<AlertLog>(url: FileManager.default.temporaryDirectory
            .appending(path: "race-\(UUID().uuidString).json"))
        defer { try? FileManager.default.removeItem(at: file.url) }
        // `use` looks at the clock of the Mac, so this limit has no time.
        let (first, toldFirst) = engine(file: file)
        report(limit(40, refuelsIn: nil), to: first)
        var settings = Settings()
        settings.lowFuelPercent = 50
        first.use(settings)
        #expect(toldFirst.alerts.isEmpty)

        let (second, told) = engine({ $0.lowFuelPercent = 50 }, file: file)
        report(limit(40, refuelsIn: nil), after: 60, to: second)
        #expect(told.alerts.isEmpty)
    }

    @Test func aRestartTellsNothingTwice() throws {
        let file = SavedFile<AlertLog>(url: FileManager.default.temporaryDirectory
            .appending(path: "race-\(UUID().uuidString).json"))
        defer { try? FileManager.default.removeItem(at: file.url) }
        let (first, toldFirst) = engine(file: file)
        report(limit(0), to: first)
        #expect(names(toldFirst) == ["empty 5-hour"])

        let (second, told) = engine(file: file)
        report(limit(0), after: 60, to: second)
        #expect(told.alerts.isEmpty)
        engine(file: file).0.stop()
        second.advance(to: now + 3_600)
        #expect(names(told) == ["refuelled 5-hour"])
    }
}
