import Foundation
import RaceCore
import Testing

@Suite struct WorkTimeTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func countsTheRunningStretch() {
        let time = WorkTime(completed: 60, runningSince: start)
        #expect(time.current(at: start + 30) == 30)
        #expect(time.total(at: start + 30) == 90)
    }

    @Test func standsStillWhenNotWorking() {
        #expect(WorkTime(completed: 60).total(at: start) == 60)
    }

    @Test func neverRunsBackwards() {
        #expect(WorkTime(completed: 60, runningSince: start).total(at: start - 30) == 60)
    }
}
