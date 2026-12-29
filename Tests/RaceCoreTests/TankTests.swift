import Foundation
import RaceCore
import Testing

@Suite struct TankTests {
    @Test func unknownIsNotEmpty() throws {
        let empty = try #require(FuelLeft(percentUsed: 100))
        #expect(empty.isEmpty)
        #expect(Limit.Level.unknown != .left(empty))
        #expect(Tank.Fuel.reported([]) == .unknown)
        #expect(Tank(account: AccountID(service: .codex)).fuel == .unknown)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func aValueThatIsNoNumberGivesNoFuel(value: Double) {
        #expect(FuelLeft(fraction: value) == nil)
        #expect(FuelLeft(percentUsed: value) == nil)
    }

    @Test func valuesOutsideTheRangeAreCutOff() {
        #expect(FuelLeft(percentUsed: 104)?.fraction == 0)
        #expect(FuelLeft(percentUsed: -3)?.fraction == 1)
    }

    @Test(arguments: [(0.0, 0), (0.001, 1), (0.184, 18), (0.999, 99), (1.0, 100)])
    func percentNeverRoundsToEmptyOrFull(fraction: Double, percent: Int) {
        #expect(FuelLeft(fraction: fraction)?.percent == percent)
    }

    @Test func holdsTwoModelGroupsWithTwoLimitsEach() throws {
        let refuel = Date(timeIntervalSince1970: 1_000)
        func limit(_ group: String, _ window: LimitWindow, _ left: Double) throws -> Limit {
            Limit(name: window == .fiveHour ? "5-hour" : "weekly", group: group, window: window,
                  level: .left(try #require(FuelLeft(fraction: left))), refuelsAt: refuel)
        }
        let limits = [
            try limit("Gemini", .fiveHour, 0.18), try limit("Gemini", .weekly, 0.52),
            try limit("Claude/GPT", .fiveHour, 0.71), try limit("Claude/GPT", .weekly, 0.80),
        ]
        let tank = Tank(account: AccountID(service: .antigravity), fuel: .reported(limits), updatedAt: refuel)

        let copy = try JSONDecoder().decode(Tank.self, from: JSONEncoder().encode(tank))
        #expect(copy == tank)
        #expect(copy.fuel == .limits(limits))
    }

    @Test func windowsAreRecognisedByLength() {
        #expect(LimitWindow(minutes: 300) == .fiveHour)
        #expect(LimitWindow(minutes: 10_080) == .weekly)
        #expect(LimitWindow(minutes: 1_440) == .other)
    }
}
