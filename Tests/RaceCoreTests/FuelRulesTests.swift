import Foundation
import RaceCore
import Testing

@Suite struct FuelRulesTests {
    private let rules = FuelRules()
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private var soon: Date { now.addingTimeInterval(3_600) }
    private var later: Date { now.addingTimeInterval(7_200) }

    /// `percent` nil is a limit that the service names without a number.
    private func limit(
        _ window: LimitWindow, _ percent: Double?, group: String? = nil, refuelsAt: Date? = nil
    ) -> Limit {
        let level = percent.flatMap { FuelLeft(fraction: $0 / 100) }.map(Limit.Level.left) ?? .unknown
        return Limit(name: "limit", group: group, window: window, level: level, refuelsAt: refuelsAt)
    }

    private func tank(_ limits: [Limit], credits: ExtraCredits? = nil) -> Tank {
        Tank(account: AccountID(service: .codex), fuel: .reported(limits), extraCredits: credits)
    }

    private func row(_ limits: [Limit]) throws -> (fiveHour: LimitReading?, weekly: LimitReading?) {
        guard case .limits(let fiveHour, let weekly) = rules.reading(of: tank(limits), at: now) else {
            throw NotLimits()
        }
        return (fiveHour, weekly)
    }
    private struct NotLimits: Error {}

    private func percent(_ reading: LimitReading?) -> Int? {
        guard case .left(let fuel) = reading?.level else { return nil }
        return fuel.percent
    }

    // MARK: The first view

    @Test func showsTheFiveHourAndTheWeeklyLimitOnly() throws {
        let row = try row([limit(.other, 3), limit(.weekly, 74), limit(.fiveHour, 62, refuelsAt: soon)])
        #expect(percent(row.fiveHour) == 62)
        #expect(row.fiveHour?.refuelsAt == soon)
        #expect(percent(row.weekly) == 74)
        #expect(row.weekly?.refuelsAt == nil)
    }

    @Test func aLimitThatIsNotReportedLeavesItsPlaceEmpty() throws {
        let onlyWeekly = try row([limit(.weekly, 37)])
        #expect(onlyWeekly.fiveHour == nil)
        #expect(percent(onlyWeekly.weekly) == 37)

        let onlyFiveHour = try row([limit(.fiveHour, 37)])
        #expect(percent(onlyFiveHour.fiveHour) == 37)
        #expect(onlyFiveHour.weekly == nil)
    }

    @Test func aLimitWithoutANumberIsUnknownAndNotEmpty() throws {
        let row = try row([limit(.fiveHour, nil), limit(.weekly, 0)])
        #expect(row.fiveHour?.status == .unknown)
        #expect(row.weekly?.status == .empty)
    }

    @Test func accountsWithoutLimitsKeepTheirKind() {
        let account = AccountID(service: .codex)
        #expect(rules.reading(of: Tank(account: account), at: now) == .unknown)
        #expect(rules.reading(of: Tank(account: account, fuel: .payPerUse), at: now) == .payPerUse)
        #expect(rules.reading(of: Tank(account: account, fuel: .noLimit), at: now) == .noLimit)
    }

    @Test func twoAccountsOfOneServiceStayApart() {
        let work = Tank(account: AccountID(service: .claudeCode, key: "work"), fuel: .limits([limit(.weekly, 0)]))
        let home = Tank(account: AccountID(service: .claudeCode, key: "home"), fuel: .limits([limit(.weekly, 80)]))
        #expect(work.id != home.id)
        #expect(rules.isOutOfFuel(work, limitGroup: nil, at: now))
        #expect(!rules.isOutOfFuel(home, limitGroup: nil, at: now))
    }

    @Test func aNumberFromBeforeTheRefuelIsUnknown() throws {
        let old = [limit(.fiveHour, 0, refuelsAt: now), limit(.weekly, 52, refuelsAt: later)]
        let row = try row(old)
        #expect(row.fiveHour == LimitReading(level: .unknown, status: .unknown))
        #expect(percent(row.weekly) == 52)
        #expect(!rules.isOutOfFuel(tank(old), limitGroup: nil, at: now))
    }

    // MARK: Low

    @Test(arguments: [
        (0.0, LimitReading.Status.empty), (0.1, .low), (24, .low), (24.6, .fine), (25, .fine), (100, .fine),
    ])
    func lowStartsBelow25Percent(left: Double, status: LimitReading.Status) {
        #expect(rules.reading(of: limit(.weekly, left), at: now).status == status)
    }

    @Test func theLowLevelCanBeChanged() {
        #expect(FuelRules(lowPercent: 50).reading(of: limit(.weekly, 40), at: now).status == .low)
        #expect(FuelRules(lowPercent: 10).reading(of: limit(.weekly, 18), at: now).status == .fine)
        #expect(FuelRules(lowPercent: 0).reading(of: limit(.weekly, 0), at: now).status == .empty)
    }

    @Test func lowIsJudgedForEachLimit() throws {
        let row = try row([limit(.fiveHour, 18), limit(.weekly, 52)])
        #expect(row.fiveHour?.status == .low)
        #expect(row.weekly?.status == .fine)
    }

    // MARK: Model groups

    @Test func showsTheLowestGroupThatStillHasFuel() throws {
        let row = try row([
            limit(.fiveHour, 71, group: "Claude/GPT"), limit(.weekly, 0, group: "Claude/GPT"),
            limit(.fiveHour, 18, group: "Gemini", refuelsAt: soon), limit(.weekly, 52, group: "Gemini"),
        ])
        #expect(percent(row.fiveHour) == 18)
        #expect(row.fiveHour?.refuelsAt == soon)
        #expect(percent(row.weekly) == 52)
    }

    @Test func isEmptyOnlyWhenEveryGroupIsEmpty() throws {
        let row = try row([
            limit(.fiveHour, 0, group: "Gemini", refuelsAt: later),
            limit(.fiveHour, 0, group: "Claude/GPT", refuelsAt: soon),
            limit(.weekly, 0, group: "Gemini"), limit(.weekly, nil, group: "Claude/GPT"),
        ])
        #expect(row.fiveHour?.status == .empty)
        #expect(row.fiveHour?.refuelsAt == soon)
        #expect(row.weekly?.status == .unknown)
    }

    @Test func oneEmptyLimitStopsAGroupWithSeveral() throws {
        let row = try row([
            limit(.weekly, 40), limit(.weekly, 0, refuelsAt: soon), limit(.weekly, 0, refuelsAt: later),
        ])
        #expect(row.weekly?.status == .empty)
        #expect(row.weekly?.refuelsAt == later)
    }

    @Test func aLimitForTheWholeAccountComesBeforeGroups() throws {
        let row = try row([limit(.weekly, 5, group: "One model"), limit(.weekly, 60)])
        #expect(percent(row.weekly) == 60)
    }

    // MARK: Out of fuel

    @Test func outOfFuelNeedsALimitThatIsKnownToBeEmpty() {
        #expect(rules.isOutOfFuel(tank([limit(.fiveHour, 0), limit(.weekly, 37)]), limitGroup: nil, at: now))
        #expect(!rules.isOutOfFuel(tank([limit(.fiveHour, 0.1)]), limitGroup: nil, at: now))
        #expect(!rules.isOutOfFuel(tank([limit(.fiveHour, nil)]), limitGroup: nil, at: now))
        for fuel in [Tank.Fuel.unknown, .payPerUse, .noLimit] {
            let tank = Tank(account: AccountID(service: .codex), fuel: fuel)
            #expect(!rules.isOutOfFuel(tank, limitGroup: nil, at: now))
        }
    }

    @Test func anEmptyListOfLimitsIsUnknownAndNotOutOfFuel() throws {
        let sent = Tank(account: AccountID(service: .codex), fuel: .limits([]))
        let tank = try JSONDecoder().decode(Tank.self, from: JSONEncoder().encode(sent))
        #expect(tank.fuel == .limits([]))
        #expect(!rules.isOutOfFuel(tank, limitGroup: nil, at: now))
        #expect(!rules.isOutOfFuel(tank, limitGroup: "Gemini", at: now))
        #expect(rules.reading(of: tank, at: now) == .unknown)
    }

    @Test func outOfFuelFollowsTheGroupTheAgentUses() {
        let oneEmpty = tank([limit(.fiveHour, 0, group: "Gemini"), limit(.fiveHour, 71, group: "Claude/GPT")])
        #expect(rules.isOutOfFuel(oneEmpty, limitGroup: "Gemini", at: now))
        #expect(!rules.isOutOfFuel(oneEmpty, limitGroup: "Claude/GPT", at: now))
        #expect(!rules.isOutOfFuel(oneEmpty, limitGroup: nil, at: now))
        #expect(!rules.isOutOfFuel(oneEmpty, limitGroup: "A new group", at: now))

        let allEmpty = tank([limit(.fiveHour, 0, group: "Gemini"), limit(.weekly, 0, group: "Claude/GPT")])
        #expect(rules.isOutOfFuel(allEmpty, limitGroup: nil, at: now))
    }

    @Test func anEmptyLimitForOneModelDoesNotStopOtherAgents() {
        let oneModel = tank([limit(.weekly, 60), limit(.weekly, 0, group: "One model")])
        #expect(!rules.isOutOfFuel(oneModel, limitGroup: nil, at: now))
        #expect(rules.isOutOfFuel(oneModel, limitGroup: "One model", at: now))
    }

    @Test func creditsKeepACarRunning() {
        let empty = [limit(.weekly, 0)]
        #expect(!rules.isOutOfFuel(tank(empty, credits: .amount(5, unit: "USD")), limitGroup: nil, at: now))
        #expect(!rules.isOutOfFuel(tank(empty, credits: .unlimited), limitGroup: nil, at: now))
        #expect(rules.isOutOfFuel(tank(empty, credits: .amount(0, unit: "USD")), limitGroup: nil, at: now))
    }
}
