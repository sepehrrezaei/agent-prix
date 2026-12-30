// Adapted from AgentPet (SessionStoreTests.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation
import RaceCore
import Testing

/// A store with a clock that starts at noon.
private struct Race {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    static let noon = Date(timeIntervalSince1970: 1_800_014_400) // 2027-01-15 12:00 UTC

    var store = RaceStore(calendar: calendar)

    /// `at` is in seconds after noon.
    mutating func send(_ kind: AgentEvent.Kind, _ session: String = "a", at seconds: TimeInterval = 0,
                       helper: String? = nil, folder: String? = "/work/shop", service: ServiceID = .claudeCode,
                       process: RunningProcess? = nil) {
        store.apply(.agent(AgentEvent(
            agent: AgentID(service: service, session: session), kind: kind,
            time: Self.noon + seconds, helper: helper, projectFolder: folder, process: process)))
    }

    static let process = RunningProcess(id: 42, startedAt: noon)

    mutating func wait(until seconds: TimeInterval, running: Bool = true) {
        store.advance(to: Self.noon + seconds) { _ in running }
    }

    func car(_ session: String = "a") -> Agent? {
        store.snapshot.agents.first { $0.id.session == session }
    }

    func worked(_ session: String = "a", at seconds: TimeInterval) -> TimeInterval? {
        car(session)?.workedToday.total(at: Self.noon + seconds)
    }
}

@Suite struct RaceStoreTests {
    // MARK: States

    @Test(arguments: [
        (AgentEvent.Kind.appeared, AgentState.parked), (.working, .working), (.needsYou, .needsYou),
        (.finished, .finished), (.interrupted, .parked), (.loaded, .loaded),
    ])
    func firstEventSetsTheState(kind: AgentEvent.Kind, state: AgentState) {
        var race = Race()
        race.send(kind)
        #expect(race.car()?.state == state)
        #expect(race.car()?.stateSince == Race.noon)
    }

    @Test(arguments: [AgentEvent.Kind.working, .needsYou, .finished, .interrupted, .loaded], [
        (AgentEvent.Kind.working, AgentState.working), (.needsYou, .needsYou),
        (.finished, .finished), (.interrupted, .parked), (.loaded, .loaded),
    ])
    func everyStateCanFollowEveryOther(from: AgentEvent.Kind, to: (kind: AgentEvent.Kind, state: AgentState)) {
        var race = Race()
        race.send(from)
        race.send(to.kind, at: 10)
        #expect(race.car()?.state == to.state)
    }

    @Test func leavesNeedsYouAfterAnAnswer() {
        var race = Race()
        race.send(.working)
        race.send(.needsYou, at: 10)
        race.send(.needsYou, at: 15)
        #expect(race.car()?.stateSince == Race.noon + 10, "waiting time counts from the first question")
        race.send(.working, at: 20)
        #expect(race.car()?.state == .working)
        #expect(race.car()?.stateSince == Race.noon + 20)
    }

    @Test func startingAgainInTheMiddleOfWorkChangesNothing() {
        var race = Race()
        race.send(.working)
        race.send(.appeared, at: 5)
        #expect(race.car()?.state == .working)
    }

    // MARK: Time on the track

    @Test func finishedParksAfterOneMinuteAndLeavesAfterFifteen() {
        var race = Race()
        race.send(.finished)
        race.wait(until: 59)
        #expect(race.car()?.state == .finished)
        race.wait(until: 65)
        #expect(race.car()?.state == .parked)
        #expect(race.car()?.stateSince == Race.noon + 60)
        race.wait(until: 60 + 15 * 60 - 1)
        #expect(race.car() != nil)
        race.wait(until: 60 + 15 * 60)
        #expect(race.car() == nil)
    }

    @Test func timeOnTheTrackCanBeChanged() {
        var race = Race()
        race.store.leaveAfter = 5 * 60
        race.send(.interrupted)
        race.wait(until: 5 * 60)
        #expect(race.car() == nil)
    }

    @Test func aCarReturnsWithItsTimeAtTheNextEvent() {
        var race = Race()
        race.send(.working)
        race.send(.finished, at: 100)
        race.wait(until: 3_600)
        #expect(race.car() == nil)
        race.send(.working, at: 4_000)
        #expect(race.car()?.state == .working)
        #expect(race.car()?.projectFolder == "/work/shop")
        #expect(race.worked(at: 4_010) == 110)
    }

    @Test(arguments: [AgentEvent.Kind.needsYou, .loaded])
    func aQuietCarStays(kind: AgentEvent.Kind) {
        for process in [Race.process, nil] {
            var race = Race()
            race.send(kind, process: process)
            let before = race.car()
            race.wait(until: 2 * 3_600)
            #expect(race.car() == before)
        }
    }

    // MARK: Agents that stopped without a word

    @Test(arguments: [AgentEvent.Kind.working, .needsYou])
    func aCrashedAgentShowsNoSignalAndThenParks(kind: AgentEvent.Kind) {
        var race = Race()
        race.send(kind, process: Race.process)
        race.wait(until: 5, running: false)
        #expect(race.car()?.state == .noSignal)
        race.wait(until: 64, running: false)
        #expect(race.car()?.state == .noSignal)
        race.wait(until: 65, running: false)
        #expect(race.car()?.state == .parked)
        race.wait(until: 100, running: false)
        #expect(race.car()?.state == .parked, "it parks like any other car")
        race.wait(until: 65 + 15 * 60, running: false)
        #expect(race.car() == nil)
    }

    @Test(arguments: [AgentEvent.Kind.finished, .appeared])
    func aCarLeavesWhenItsAppIsClosedAfterTheWork(kind: AgentEvent.Kind) {
        var race = Race()
        race.send(kind, service: .antigravity, process: Race.process)
        race.wait(until: 5, running: false)
        #expect(race.car() == nil)
    }

    @Test func aSilentAgentThatStillRunsIsNotParked() {
        var race = Race()
        race.send(.working, process: Race.process)
        race.wait(until: 599)
        #expect(race.car()?.state == .working)
        race.wait(until: 600)
        #expect(race.car()?.state == .noSignal)
        race.wait(until: 7_200)
        #expect(race.car()?.state == .noSignal)
        race.send(.working, at: 7_201)
        #expect(race.car()?.state == .working)
    }

    @Test func aSilentAgentWithoutAKnownProcessParks() {
        var race = Race()
        race.send(.working)
        race.wait(until: 600)
        #expect(race.car()?.state == .noSignal)
        race.wait(until: 660)
        #expect(race.car()?.state == .parked)
    }

    @Test func newsFromAHelperCountsAsNews() {
        var race = Race()
        race.send(.working)
        race.send(.working, at: 500, helper: "h1")
        race.wait(until: 700)
        #expect(race.car()?.state == .working)
    }

    @Test func leavesAtOnceWhenTheSessionEnds() {
        var race = Race()
        race.send(.working)
        race.send(.left, at: 10)
        #expect(race.car() == nil)
        race.send(.left, "never seen")
        #expect(race.store.snapshot.agents.isEmpty)
    }

    @Test func aCarWithoutASignalComesBackWithAnyNews() {
        for (kind, helper, state) in [
            (AgentEvent.Kind.working, String?.none, AgentState.working), (.working, "h1", .working),
            (.needsYou, "h1", .needsYou), (.appeared, nil, .parked),
        ] {
            var race = Race()
            race.send(.working, process: Race.process)
            race.wait(until: 600)
            #expect(race.car()?.state == .noSignal)
            race.send(kind, at: 700, helper: helper)
            #expect(race.car()?.state == state)
        }
    }

    // MARK: Late news

    @Test func lateNewsDoesNotBringBackAnOlderState() {
        var race = Race()
        race.send(.working)
        race.send(.finished, at: 80)
        race.send(.working, at: 10)
        race.send(.needsYou, at: 79)
        #expect(race.car()?.state == .finished)
        #expect(race.car()?.stateSince == Race.noon + 80)
        #expect(race.worked(at: 90) == 80)
    }

    @Test func lateNewsDoesNotBringBackACarThatLeft() {
        var race = Race()
        race.send(.working)
        race.send(.left, at: 80)
        race.send(.finished, at: 79)
        #expect(race.car() == nil)
        race.send(.appeared, at: 81)
        #expect(race.car()?.state == .parked)
    }

    /// A helper works at the same time as its parent, so each has its own order.
    @Test func newsFromAHelperIsOnlyLateAfterItsOwnNews() {
        var race = Race()
        race.send(.working)
        race.send(.working, at: 80)
        race.send(.needsYou, at: 50, helper: "h1")
        #expect(race.car()?.state == .needsYou)
        #expect(race.car()?.stateSince == Race.noon + 80, "time never goes back")
        #expect(race.worked(at: 100) == 80)
        race.send(.working, at: 60, helper: "h1")
        race.send(.needsYou, at: 55, helper: "h1")
        #expect(race.car()?.state == .working)

        race.send(.helperFinished(id: "h1"), at: 90)
        race.send(.helperStarted(id: "h1"), at: 40)
        #expect(race.car()?.helperCount == 0)
    }

    @Test func lateNewsFromAHelperChangesNothingAfterACancel() {
        var race = Race()
        race.send(.working)
        race.send(.interrupted, at: 80)
        race.send(.helperStarted(id: "h1"), at: 70)
        race.send(.needsYou, at: 75, helper: "h1")
        #expect(race.car()?.state == .parked)
        #expect(race.car()?.helperCount == nil)
    }

    @Test func newsCountsAgainAfterTheClockWasSetBack() {
        var race = Race()
        race.send(.working, at: 3_600)
        race.wait(until: 10)
        race.send(.finished, at: 20)
        #expect(race.car()?.state == .finished)
    }

    @Test func aLoadedHelperOnlyAnswersItsOwnQuestion() {
        var race = Race()
        race.send(.needsYou)
        race.send(.needsYou, at: 1, helper: "h")
        race.send(.loaded, at: 2, helper: "h")
        #expect(race.car()?.state == .needsYou)
        race.send(.working, at: 3)
        #expect(race.car()?.state == .working)
    }

    @Test func lastHelperCanStopJustBeforeTheParent() {
        var race = Race()
        race.send(.working)
        race.send(.helperStarted(id: "h"), at: 1)
        race.send(.helperFinished(id: "h"), at: 10)
        race.send(.finishedExceptHelpers, at: 11)
        race.wait(until: 15)
        #expect(race.car()?.state == .working)
        race.wait(until: 16)
        #expect(race.car()?.state == .finished)
        #expect(race.worked(at: 20) == 11)
    }

    @Test(arguments: [true, false])
    func previousHelperDoesNotFinishBackgroundWork(woke: Bool) {
        var race = Race()
        race.send(.working)
        race.send(.helperStarted(id: "h"), at: 1)
        race.send(.helperFinished(id: "h"), at: 10)
        if woke { race.send(.working, at: 11) }
        race.send(.finishedExceptHelpers, at: woke ? 12 : 20)
        race.wait(until: 30)
        #expect(race.car()?.state == .working)
    }

    // MARK: Helpers

    @Test func countsHelpersInsideTheirParent() {
        var race = Race()
        race.send(.working)
        #expect(race.car()?.helperCount == nil, "not reported is not the same as none")
        race.send(.helperStarted(id: "h1"), at: 1)
        race.send(.helperStarted(id: "h1"), at: 2)
        race.send(.helperStarted(id: "h2"), at: 3)
        race.send(.working, at: 4, helper: "h2", folder: "/somewhere/else")
        #expect(race.store.snapshot.agents.count == 1)
        #expect(race.car()?.helperCount == 2)
        #expect(race.car()?.projectFolder == "/work/shop")
        race.send(.helperFinished(id: "h1"), at: 5)
        race.send(.helperFinished(id: "h2"), at: 6)
        #expect(race.car()?.helperCount == 0)
        #expect(race.car()?.state == .working)
    }

    @Test(arguments: [true, false])
    func anAgentThatWaitedForItsHelpersFinishesWithTheLastOne(running: Bool) {
        var race = Race()
        race.send(.working, process: Race.process)
        race.send(.helperStarted(id: "h1"), at: 1)
        race.send(.helperStarted(id: "h2"), at: 2)
        race.send(.finishedExceptHelpers, at: 10)
        race.send(.helperFinished(id: "h1"), at: 20)
        race.wait(until: 60)
        #expect(race.car()?.state == .working)
        race.send(.helperFinished(id: "h2"), at: 61)
        // It may be closed already. The flag shows all the same.
        race.wait(until: running ? 66 : 62, running: running)
        #expect(race.car()?.state == .finished)
        #expect(race.car()?.stateSince == Race.noon + 61)
        #expect(race.worked(at: 100) == 61)
        race.wait(until: 70, running: running)
        #expect(race.car()?.state == (running ? .finished : nil))
    }

    @Test func aHelpersAnswerCanWakeItsParent() {
        var race = Race()
        race.send(.working)
        race.send(.helperStarted(id: "h1"), at: 1)
        race.send(.finishedExceptHelpers, at: 2)
        race.send(.helperFinished(id: "h1"), at: 10)
        race.wait(until: 14)
        #expect(race.car()?.state == .working)
        race.send(.working, at: 14)
        race.wait(until: 60)
        #expect(race.car()?.state == .working)
        race.send(.finishedExceptHelpers, at: 61)
        race.wait(until: 120)
        #expect(race.car()?.state == .working, "a command of its own still runs, as no helper does")
        race.send(.finished, at: 121)
        #expect(race.car()?.state == .finished)
    }

    @Test func aHelperNeverGetsItsOwnCar() {
        var race = Race()
        race.send(.working, helper: "h1")
        race.send(.helperStarted(id: "h1"))
        race.send(.helperFinished(id: "h1"))
        #expect(race.store.snapshot.agents.isEmpty)
    }

    @Test func lateNewsFromAHelperDoesNotBringACarBack() {
        var race = Race()
        race.send(.working)
        race.send(.helperStarted(id: "h1"), at: 1)
        race.send(.left, at: 2)
        race.send(.helperFinished(id: "h1"), at: 3)
        #expect(race.car() == nil)
        race.send(.appeared, at: 4)
        #expect(race.car()?.helperCount == nil)
    }

    @Test func aWorkingHelperDoesNotAnswerItsParentsQuestion() {
        var race = Race()
        race.send(.working)
        race.send(.needsYou, at: 1)
        race.send(.working, at: 2, helper: "h1")
        #expect(race.car()?.state == .needsYou)
        race.send(.working, at: 3)
        #expect(race.car()?.state == .working)
    }

    @Test(arguments: [AgentEvent.Kind.working, .helperFinished(id: "h1")])
    func aHelpersQuestionShowsOnTheCarUntilAnswered(answer: AgentEvent.Kind) {
        var race = Race()
        race.send(.finished)
        race.send(.needsYou, at: 1, helper: "h1")
        #expect(race.car()?.state == .needsYou)
        race.wait(until: 7_200)
        #expect(race.car()?.state == .needsYou)
        race.send(answer, at: 7_201, helper: answer == .working ? "h1" : nil)
        #expect(race.car()?.state == .finished)
    }

    @Test func aFinishedHelperDoesNotFinishTheCar() {
        var race = Race()
        race.send(.working)
        race.send(.finished, at: 1, helper: "h1")
        #expect(race.car()?.state == .working)
    }

    @Test func aHelperThatLeavesDoesNotTakeItsParentAlong() {
        var race = Race()
        race.send(.working)
        race.send(.helperStarted(id: "h1"), at: 1)
        race.send(.helperStarted(id: "h2"), at: 2)
        race.send(.needsYou, at: 10, helper: "h1")
        race.send(.left, at: 20, helper: "h1")
        #expect(race.car()?.state == .working)
        #expect(race.car()?.helperCount == 1)
        #expect(race.worked(at: 30) == 20)
    }

    @Test func aHelpersProcessIsNotThatOfItsParent() {
        let helper = RunningProcess(id: 43, startedAt: Race.noon)
        var race = Race()
        race.send(.working, process: Race.process)
        race.send(.working, at: 1, helper: "h1", process: helper)
        race.store.advance(to: Race.noon + 5) { $0 == Race.process }
        #expect(race.car()?.state == .working, "the helper has stopped, not the agent")
        race.store.advance(to: Race.noon + 10) { $0 == helper }
        #expect(race.car()?.state == .noSignal)
    }

    @Test func aCancelledAgentHasNoHelpersLeft() {
        var race = Race()
        race.send(.working)
        race.send(.helperStarted(id: "h1"), at: 1)
        race.send(.needsYou, at: 2, helper: "h1")
        race.send(.interrupted, at: 3)
        #expect(race.car()?.state == .parked)
        #expect(race.car()?.helperCount == 0)
    }

    // MARK: Several agents

    @Test func twoAgentsInOneFolderStaySeparate() {
        var race = Race()
        race.send(.working, "a")
        race.send(.needsYou, "b", at: 1)
        race.send(.working, "c", at: 2, service: .codex)
        race.send(.working, "d", at: 3, folder: "/work/docs")
        #expect(race.store.snapshot.agents.map(\.id.session) == ["a", "b", "c", "d"])
        #expect(race.store.snapshot.agents.map(\.numberInFolder) == [1, 2, 1, 1])
        #expect(race.car("a")?.state == .working)
        #expect(race.car("b")?.state == .needsYou)
    }

    @Test func aNumberStaysWhileTheCarIsOnTheTrack() {
        var race = Race()
        race.send(.working, "a")
        race.send(.working, "b")
        race.send(.left, "a", at: 1)
        #expect(race.car("b")?.numberInFolder == 2)
        race.send(.working, "c", at: 2)
        #expect(race.car("c")?.numberInFolder == 1)
    }

    @Test func keepsWhatALaterEventLeavesOut() {
        var race = Race()
        let id = AgentID(service: .codex, session: "a")
        let account = AccountID(service: .codex, key: "work")
        race.store.apply(.agent(AgentEvent(
            agent: id, kind: .working, time: Race.noon, account: account, projectFolder: "/p",
            hostApp: HostApp(name: "Terminal"), sessionName: "Fix typos", limitGroup: "Gemini")))
        race.store.apply(.agent(AgentEvent(agent: id, kind: .finished, time: Race.noon + 1)))
        let car = race.car()
        #expect(car?.account == account)
        #expect(car?.projectFolder == "/p")
        #expect(car?.hostApp?.name == "Terminal")
        #expect(car?.sessionName == "Fix typos")
        #expect(car?.limitGroup == "Gemini")
    }

    // MARK: Time worked

    @Test func waitingForTheUserIsNotWork() {
        var race = Race()
        race.send(.working)
        race.send(.needsYou, at: 100)
        #expect(race.worked(at: 1_000) == 100)
        race.send(.working, at: 1_000)
        race.send(.working, at: 1_010)
        #expect(race.worked(at: 1_050) == 150)
        race.send(.finished, at: 1_100)
        #expect(race.worked(at: 9_999) == 200)
    }

    /// The Mac sleeps, or the agent does nothing for hours.
    @Test func silenceCountsAsWorkOnlyUntilTheSignalIsLost() {
        var looked = Race()
        looked.send(.working, process: Race.process)
        looked.wait(until: 28_800)
        #expect(looked.car()?.state == .noSignal)
        #expect(looked.worked(at: 28_800) == 600)
        looked.send(.working, at: 28_900)
        #expect(looked.worked(at: 28_910) == 610)

        // The first news comes before anyone looked.
        var told = Race()
        told.send(.working)
        told.send(.working, at: 28_800)
        #expect(told.car()?.state == .working)
        #expect(told.worked(at: 28_800) == 600)
        #expect(told.worked(at: 28_810) == 610)

        for kind in [AgentEvent.Kind.finished, .needsYou, .left] {
            var ended = Race()
            ended.send(.working)
            ended.send(kind, at: 28_800)
            if kind == .left { ended.send(.appeared, at: 28_801) }
            #expect(ended.worked(at: 30_000) == 600)
        }
    }

    @Test func sleepBeforeAnEmptyLimitIsNotWork() throws {
        var race = Race()
        race.send(.working)
        try report(0, to: &race, at: 10)
        race.wait(until: 28_800)
        #expect(race.car()?.state == .outOfFuel)
        #expect(race.worked(at: 28_800) == 600)
    }

    @Test func timeStartsAgainEachDay() {
        let midnight: TimeInterval = 12 * 3_600
        var race = Race()
        race.send(.working, "working")
        race.send(.working, "waiting")
        race.send(.needsYou, "waiting", at: 60)
        race.send(.working, "gone")
        race.send(.left, "gone", at: 60)

        race.send(.working, "working", at: midnight - 60)
        race.wait(until: midnight + 30)
        #expect(race.worked("working", at: midnight + 30) == 30)
        #expect(race.worked("waiting", at: midnight + 30) == 0)
        race.send(.working, "gone", at: midnight + 40)
        #expect(race.worked("gone", at: midnight + 50) == 10)
    }

    @Test func aNewDayAlsoStartsWithAnEvent() {
        let midnight: TimeInterval = 12 * 3_600
        var race = Race()
        race.send(.working, at: midnight - 60)
        race.send(.finished, at: midnight + 20)
        #expect(race.worked(at: midnight + 99) == 20)
    }

    @Test func workCountsAfterCorrectingTheDay() {
        var race = Race()
        race.wait(until: 86_400)
        race.wait(until: 0)
        race.send(.working, at: 1)
        #expect(race.worked(at: 11) == 10)
        #expect(race.store.workLog(at: Race.noon + 11).entries.first?.seconds == 10)
    }

    @Test func firstNewsFromYesterdayCountsOnlyToday() {
        var race = Race()
        let midnight: TimeInterval = 43_200
        race.wait(until: midnight + 1)
        race.send(.working, at: midnight - 10)
        #expect(race.worked(at: midnight + 2) == 2)
        race.send(.finished, at: midnight + 3)
        #expect(race.store.workLog(at: Race.noon + midnight + 5).entries.first?.seconds == 3)
    }

    // MARK: Out of fuel

    /// Reports a Claude Code tank with one limit. `left` is from 0 to 1.
    private func report(_ left: Double, to race: inout Race, at seconds: TimeInterval) throws {
        let fuel = try #require(FuelLeft(fraction: left))
        race.store.apply(.tank(Tank(
            account: AccountID(service: .claudeCode),
            fuel: .reported([Limit(name: "5-hour", window: .fiveHour, level: .left(fuel))]),
            updatedAt: Race.noon + seconds)))
    }

    @Test func aStoppedAgentWithAnEmptyLimitIsOutOfFuel() throws {
        var race = Race()
        race.send(.working)
        race.send(.interrupted, at: 100)
        try report(0, to: &race, at: 110)
        race.wait(until: 115)
        #expect(race.car()?.state == .outOfFuel)
        #expect(race.car()?.stateSince == Race.noon + 115)
        #expect(race.worked(at: 500) == 100)

        try report(1, to: &race, at: 200)
        race.wait(until: 205)
        #expect(race.car()?.state == .parked)
        race.wait(until: 100 + 15 * 60)
        #expect(race.car() == nil, "refuelling does not give it more time on the track")
    }

    @Test func anEmptyParkedCarLeavesLikeAnyOther() throws {
        var race = Race()
        try report(0, to: &race, at: 0)
        race.send(.interrupted, at: 10)
        #expect(race.car()?.state == .outOfFuel)
        race.wait(until: 10 + 15 * 60)
        #expect(race.car() == nil)
    }

    @Test(arguments: [AgentEvent.Kind.appeared, .helperStarted(id: "h"), .helperFinished(id: "h")])
    func appearingDoesNotExtendAnEmptyParkedCarsStay(news: AgentEvent.Kind) throws {
        var race = Race()
        try report(0, to: &race, at: 0)
        race.send(.appeared, at: 10)
        race.send(news, at: 800)
        race.wait(until: 910)
        #expect(race.car() == nil)
    }

    @Test func emptyCarWithoutAProcessLeavesAfterTheConfiguredDelay() throws {
        var race = Race()
        race.store.leaveAfter = 120
        race.send(.working)
        try report(0, to: &race, at: 10)
        race.wait(until: 60)
        race.wait(until: 179)
        #expect(race.car()?.state == .outOfFuel)
        race.wait(until: 180)
        #expect(race.car() == nil)
        race.send(.working, at: 181)
        #expect(race.worked(at: 182) == 61)
    }

    @Test func aWorkingAgentIsOutOfFuelOnlyOnceItGoesQuiet() throws {
        var race = Race()
        race.send(.working, process: Race.process)
        try report(0, to: &race, at: 10)
        race.wait(until: 59)
        #expect(race.car()?.state == .working)
        race.wait(until: 60)
        #expect(race.car()?.state == .outOfFuel)
        race.wait(until: 3_600)
        #expect(race.car()?.state == .outOfFuel, "it waits for fuel, so it is not lost")
        race.send(.working, at: 3_601)
        #expect(race.car()?.state == .working)
        race.wait(until: 3_700)
        #expect(race.car()?.state == .working, "the report is older than its news")
    }

    @Test func aQuestionAndAFlagGoBeforeOutOfFuel() throws {
        for (kind, state) in [(AgentEvent.Kind.needsYou, AgentState.needsYou), (.finished, .finished)] {
            var race = Race()
            race.send(kind)
            try report(0, to: &race, at: 5)
            race.wait(until: 30)
            #expect(race.car()?.state == state)
        }
    }

    @Test func anotherAccountOrAnUnknownNumberIsNotEmpty() throws {
        var race = Race()
        race.send(.interrupted, "codex", service: .codex)
        try report(0, to: &race, at: 5)
        race.send(.interrupted, "claude")
        #expect(race.car("claude")?.state == .outOfFuel)
        #expect(race.car("codex")?.state == .parked)
        race.store.apply(.tank(Tank(account: AccountID(service: .claudeCode))))
        race.wait(until: 10)
        #expect(race.car("claude")?.state == .parked)
    }

    @Test func anEmptyAgentThatCrashesShowsNoSignal() throws {
        var race = Race()
        race.send(.working, process: Race.process)
        try report(0, to: &race, at: 10)
        race.wait(until: 60)
        #expect(race.car()?.state == .outOfFuel)
        race.wait(until: 65, running: false)
        #expect(race.car()?.state == .noSignal)
    }

    /// The order of the checks must not matter, nor when the report comes.
    @Test(arguments: [[590, 595, 600], [590, 600], [605, 600, 610]])
    func aSilentAgentWithAnEmptyLimitIsOutOfFuel(times: [TimeInterval]) throws {
        var race = Race()
        race.send(.working, process: Race.process)
        if times[0] > times[1] {
            race.wait(until: times[1])
            #expect(race.car()?.state == .noSignal)
        }
        try report(0, to: &race, at: times[0])
        for time in times.dropFirst() where time > times[0] { race.wait(until: time) }
        #expect(race.car()?.state == .outOfFuel)

        // With fuel again it is still silent.
        try report(1, to: &race, at: 700)
        race.wait(until: 705)
        #expect(race.car()?.state == .noSignal)
        #expect(race.worked(at: 9_000) == (times.contains(595) ? 595 : 600))
    }

    @Test func aCrashGoesBeforeAnEmptyLimit() throws {
        var race = Race()
        race.send(.working, process: Race.process)
        try report(0, to: &race, at: 10)
        race.wait(until: 600, running: false)
        #expect(race.car()?.state == .noSignal)
        race.wait(until: 605, running: false)
        #expect(race.car()?.state == .noSignal)
    }

    // MARK: Tanks

    @Test func aNewReportReplacesTheTankOfThatAccount() {
        var race = Race()
        let work = AccountID(service: .codex, key: "work"), home = AccountID(service: .codex, key: "home")
        race.store.apply(.tank(Tank(account: work)))
        race.store.apply(.tank(Tank(account: home)))
        race.store.apply(.tank(Tank(account: work, fuel: .payPerUse)))
        #expect(race.store.snapshot.tanks == [Tank(account: work, fuel: .payPerUse), Tank(account: home)])
    }

    /// What a session heard: percent left, and when the limit refuels. Nil for a
    /// limit that was left out.
    private func heard(_ fiveHour: (Double, TimeInterval)?, weekly: Double? = nil, at seconds: TimeInterval) -> Tank {
        func limit(_ name: String, _ window: LimitWindow, _ left: Double?, _ refuels: TimeInterval) -> Limit {
            Limit(
                name: name, window: window, level: left.flatMap { FuelLeft(fraction: $0 / 100) }.map { .left($0) } ?? .unknown,
                refuelsAt: left.map { _ in Race.noon + refuels })
        }
        return Tank(account: AccountID(service: .claudeCode), fuel: .limits([
            limit("5-hour", .fiveHour, fiveHour?.0, fiveHour?.1 ?? 0), limit("Weekly", .weekly, weekly, 500_000),
        ]), updatedAt: Race.noon + seconds)
    }

    private func percents(_ race: Race) -> [Int?] {
        guard case .limits(let limits)? = race.store.snapshot.tanks.first?.fuel else { return [] }
        return limits.map { if case .left(let fuel) = $0.level { fuel.percent } else { nil } }
    }

    @Test func anIdleSessionDoesNotBringBackOldNumbers() {
        var race = Race()
        race.store.apply(.heard(heard((60, 9000), weekly: 80, at: 0)))
        race.store.apply(.heard(heard((40, 9001), weekly: 78, at: 10)))
        race.store.apply(.heard(heard((60, 9000), weekly: 80, at: 20)))
        #expect(percents(race) == [40, 78])
        // From before the last refuelling.
        race.store.apply(.heard(heard((5, -9000), weekly: 78, at: 30)))
        #expect(percents(race) == [40, 78])
        // The limit refuelled.
        race.store.apply(.heard(heard((99, 27_000), weekly: 77, at: 9100)))
        #expect(percents(race) == [99, 77])
    }

    /// One number of a report can be old while another is new.
    @Test func eachLimitKeepsItsNewestNumber() {
        var race = Race()
        race.store.apply(.heard(heard((40, 9000), weekly: 78, at: 0)))
        race.store.apply(.heard(heard((60, 9000), weekly: 75, at: 10)))
        #expect(percents(race) == [40, 75])
        // Such reports do not keep the old number for ever.
        race.store.apply(.heard(heard((60, 9000), weekly: 74, at: 1000)))
        #expect(percents(race) == [40, 74])
        race.store.apply(.heard(heard((60, 9000), weekly: 73, at: 1900)))
        #expect(percents(race) == [60, 73])
    }

    @Test func moreFuelIsBelievedAfterAWhile() {
        var race = Race()
        race.store.apply(.heard(heard((10, 9000), weekly: 50, at: 0)))
        race.store.apply(.heard(heard((80, 9000), weekly: 90, at: 1700)))
        #expect(percents(race) == [10, 50])
        race.store.apply(.heard(heard((80, 9000), weekly: 90, at: 1900)))
        #expect(percents(race) == [80, 90])
    }

    @Test func aLimitLeftOutKeepsItsLastNumber() {
        var race = Race()
        race.store.apply(.heard(heard((40, 9000), weekly: 78, at: 0)))
        race.store.apply(.heard(heard(nil, weekly: 77, at: 10)))
        #expect(percents(race) == [40, 77])
    }

    @Test func aSessionWithoutLimitsOnlyAddsItsAccount() {
        var race = Race()
        let empty = Tank(account: AccountID(service: .claudeCode))
        race.store.apply(.heard(empty))
        #expect(race.store.snapshot.tanks == [empty])
        let full = heard((40, 9000), weekly: 78, at: 0)
        race.store.apply(.heard(full))
        race.store.apply(.heard(empty))
        #expect(race.store.snapshot.tanks == [full])
    }
}
