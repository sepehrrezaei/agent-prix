import Foundation
import RaceCore
import Testing
@testable import RaceScreens

@MainActor
@Suite(.timeLimit(.minutes(1))) struct AlertPermissionTests {
    /// Stands in for the Mac: it drops what comes without permission.
    @MainActor private final class Mac {
        var isAllowed = false
        var shown = 0
        var timesAsked = 0
        private var answer: CheckedContinuation<Void, Never>?

        func ask() async {
            timesAsked += 1
            await withCheckedContinuation { answer = $0 }
        }

        func answer(_ isAllowed: Bool) async {
            while answer == nil { await Task.yield() }
            self.isAllowed = isAllowed
            answer?.resume()
            answer = nil
        }
    }

    @Test(arguments: [true, false])
    func aLowLimitWaitsForTheAnswer(isAllowed: Bool) async {
        let mac = Mac()
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        engine.onAlert = { _ in if mac.isAllowed { mac.shown += 1 } }
        let permission = AlertPermission(engine: engine) { await mac.ask() }
        func report() {
            let limit = Limit(name: "5-hour", window: .fiveHour, level: .left(FuelLeft(fraction: 0.1)!))
            engine.apply(.tank(Tank(account: AccountID(service: .codex), fuel: .reported([limit]))))
        }

        var settings = Settings()
        permission.use(settings)
        report()
        // Nobody is asked before the first window was closed.
        #expect(mac.timesAsked == 0 && engine.holdsAlerts)
        settings.hasSeenWelcome = true
        permission.use(settings)
        permission.use(settings)
        report()
        #expect(mac.shown == 0)

        await mac.answer(isAllowed)
        await permission.asking?.value
        for _ in 0..<3 { report() }
        #expect(mac.shown == (isAllowed ? 1 : 0))
        #expect(mac.timesAsked == 1)
    }

    @Test func nothingIsHeldWhenAllAlertsAreOff() {
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        var settings = Settings()
        (settings.alertsWhenWaiting, settings.alertsWhenFinished) = (false, false)
        (settings.alertsWhenLow, settings.alertsWhenEmpty) = (false, false)
        AlertPermission(engine: engine) {}.use(settings)
        #expect(!engine.holdsAlerts)
    }
}
