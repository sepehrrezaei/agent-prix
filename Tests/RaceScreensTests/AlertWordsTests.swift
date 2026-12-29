import Foundation
import RaceCore
import Testing
import UserNotifications
@testable import RaceScreens

@MainActor
@Suite struct AlertWordsTests {
    private let now = Date(timeIntervalSince1970: 1_800_014_400)
    private let time: TimeText = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return TimeText(calendar: calendar, locale: Locale(identifier: "en_GB"))
    }()

    private func agent(folder: String?, app: HostApp?, number: Int = 1) -> Agent {
        Agent(
            id: AgentID(service: .codex, session: "s"), account: AccountID(service: .codex), projectFolder: folder,
            hostApp: app, sessionName: "Why does my secret plan fail?", numberInFolder: number, state: .needsYou,
            stateSince: now)
    }

    private func words(_ alert: RaceAlert) -> [String] {
        let words = AlertWords(alert, now: now, time: time)
        return [words.title, words.text]
    }

    @Test func namesTheProjectAndTheAppOnly() {
        let terminal = HostApp(name: "Terminal", bundleIdentifier: "com.apple.Terminal")
        #expect(words(.waiting(agent(folder: "/Users/me/checkout-app", app: terminal)))
            == ["checkout-app: your turn", "Codex is waiting in Terminal"])
        #expect(words(.finished(agent(folder: "/Users/me/checkout-app", app: nil, number: 2)))
            == ["checkout-app #2: finished", "Codex is done"])
        // Without a folder the lane shows the session name. A notification does not.
        #expect(words(.waiting(agent(folder: nil, app: nil))) == ["Codex: your turn", "Codex is waiting"])
    }

    @Test func saysWhichLimit() throws {
        let tank = Tank(account: AccountID(service: .antigravity))
        let fuel = try #require(FuelLeft(fraction: 0.18))
        var limit = Limit(name: "5-hour", window: .fiveHour, level: .left(fuel), refuelsAt: now + 3_600)
        let at = time.moment(now + 3_600, now: now)
        #expect(words(.low(tank, limit)) == ["Antigravity fuel is low", "5-hour limit: 18% left. Refuels \(at)"])
        limit.refuelsAt = nil
        #expect(words(.empty(tank, limit)) == ["Antigravity tank is empty", "5-hour limit: nothing left"])
        limit = Limit(name: "Weekly", group: "Gemini", window: .weekly, level: .unknown)
        #expect(words(.refuelled(tank, limit)) == ["Antigravity is refuelled", "Gemini, weekly limit has reset"])
    }

    @Test func opensTheAppOnlyWhenItIsKnown() {
        let known = HostApp(name: "Terminal", bundleIdentifier: "com.apple.Terminal")
        let withApp = Notifier.request(for: .waiting(agent(folder: "/a", app: known)), withSound: true, now: now)
        #expect(withApp.content.userInfo.values.first as? String == "com.apple.Terminal")
        #expect(!withApp.content.categoryIdentifier.isEmpty)
        #expect(withApp.content.sound != nil)
        #expect(withApp.content.attachments.count == 1)

        let without = Notifier.request(
            for: .waiting(agent(folder: "/a", app: HostApp(name: "Other"))), withSound: false, now: now)
        #expect(without.content.userInfo.isEmpty && without.content.categoryIdentifier.isEmpty)
        #expect(without.content.sound == nil)
        // The newer news about one agent takes the place of the older.
        #expect(without.identifier == withApp.identifier)
    }
}
