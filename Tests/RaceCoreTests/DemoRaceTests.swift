import Foundation
@testable import RaceCore
import Testing

@MainActor
@Suite struct DemoRaceTests {
    private nonisolated static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// Noon, and just after midnight, when there is no yesterday to count from.
    private nonisolated static let starts = [1_800_014_400, 1_799_971_205].map { Date(timeIntervalSince1970: $0) }

    @Test(arguments: starts)
    func coversEveryStateAndKeepsIt(start: Date) {
        let demo = DemoRace(.everyState, now: start, calendar: Self.calendar)
        let expected: [String: AgentState] = [
            "working": .working, "your-turn": .needsYou, "finished": .finished, "parked": .parked,
            "out-of-fuel": .outOfFuel, "no-signal": .noSignal, "loaded": .loaded,
        ]
        #expect(Set(expected.values) == Set(AgentState.allCases))
        for second in [0, 29, 61, 1_200, 7_200] {
            demo.advance(to: start + TimeInterval(second))
            let states = demo.engine.snapshot.agents.map {
                (($0.projectFolder! as NSString).lastPathComponent, $0.state)
            }
            #expect(Dictionary(uniqueKeysWithValues: states) == expected, "after \(second) seconds")
        }
    }

    @Test func coversEveryKindOfTank() {
        let tanks = DemoRace(.everyTank).engine.snapshot.tanks
        let readings = tanks.map { FuelRules().reading(of: $0, at: Date()) }
        #expect(readings.contains(.unknown))
        #expect(readings.contains(.payPerUse))
        #expect(readings.contains(.noLimit))
        let limits = readings.compactMap { reading -> (LimitReading?, LimitReading?)? in
            guard case .limits(let fiveHour, let weekly) = reading else { return nil }
            return (fiveHour, weekly)
        }
        #expect(limits.contains { $0.0 == nil && $0.1?.status == .low })
        #expect(limits.contains { $0.0?.status == .empty && $0.1?.status == .fine })
        #expect(tanks.contains { $0.extraCredits != nil })
        #expect(Set(tanks.map(\.account.service)).count < tanks.count, "one service with two accounts")
    }

    @Test(arguments: starts)
    func nineAgentsWithTheirTimeOfToday(start: Date) throws {
        let agents = DemoRace(.nineAgents, now: start, calendar: Self.calendar).engine.snapshot.agents
        #expect(agents.count == 9)
        #expect(agents.max { $0.workedToday.total(at: start) < $1.workedToday.total(at: start) }?.helperCount == 2)
        #expect(Set(agents.map(\.numberInFolder)) == [1, 2])
    }

    @Test func theStoryRepeats() {
        let start = Self.starts[0]
        let demo = DemoRace(.race, now: start, calendar: Self.calendar)
        func states(_ second: Int) -> [AgentState] {
            demo.advance(to: start + TimeInterval(second))
            return demo.engine.snapshot.agents.map(\.state)
        }
        for minute in 0..<30 {
            let time = minute * 60
            #expect(states(time + 5) == [.needsYou, .working, .working, .working])
            #expect(states(time + 15) == [.working, .working, .working, .working])
            #expect(states(time + 30) == [.working, .working, .finished, .working])
        }
        // The Mac slept for a while.
        #expect(states(100_000 * 60 + 15).count == 4)
    }

    @Test(.timeLimit(.minutes(1))) func standsStillAfterStop() async throws {
        let start = Self.starts[0]
        let demo = DemoRace(.race, now: start, calendar: Self.calendar)
        let before = demo.engine.snapshot
        // News is due as soon as the sleep ends.
        demo.run(every: .seconds(3_600)) { start + 15 }
        let task = try #require(demo.task)
        try await Task.sleep(for: .milliseconds(50))
        demo.stop()
        await task.value
        #expect(demo.engine.snapshot == before)

        demo.run(every: .milliseconds(1)) { start + 15 }
        while demo.engine.snapshot == before { try await Task.sleep(for: .milliseconds(5)) }
        demo.stop()
    }

    @Test(.timeLimit(.minutes(1))) func endsWhenNobodyHoldsIt() async throws {
        var demo: DemoRace? = DemoRace(.race)
        demo?.run(every: .milliseconds(10)) { Date() }
        let task = try #require(demo?.task)
        demo = nil
        // Would wait for ever if the task went on.
        await task.value
    }

    @Test(arguments: DemoSituation.allCases)
    func neverUsesRealPlaces(situation: DemoSituation) {
        let agents = DemoRace(situation).engine.snapshot.agents
        #expect(agents.allSatisfy { $0.id.session.hasPrefix("demo-") })
    }

    @Test(arguments: DemoSituation.allCases)
    func everyCarHasATank(situation: DemoSituation) {
        let race = DemoRace(situation).engine.snapshot
        let accounts = Set(race.tanks.map(\.account))
        #expect(race.agents.allSatisfy { accounts.contains($0.account) })
    }

    @Test func isPickedByName() {
        #expect(DemoSituation(arguments: ["app"]) == nil)
        #expect(DemoSituation(arguments: ["app", "--demo"]) == .race)
        #expect(DemoSituation(arguments: ["app", "--demo", "nine-agents"]) == .nineAgents)
        #expect(DemoSituation(arguments: ["app", "--demo", "no-such-name"]) == .race)
    }
}
