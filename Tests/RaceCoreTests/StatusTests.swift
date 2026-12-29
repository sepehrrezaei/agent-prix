import Foundation
import RaceCore
import Testing

@Suite struct StatusReportTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let noon = Date(timeIntervalSince1970: 1_800_014_400) // Friday 2027-01-15 12:00 UTC

    private var report: StatusReport {
        var report = StatusReport()
        report.time = TimeText(calendar: Self.calendar, locale: Locale(identifier: "en_GB"))
        return report
    }

    @Test func printsWhatTheCoreHolds() throws {
        var store = RaceStore(calendar: Self.calendar)
        func send(_ service: ServiceID, _ kind: AgentEvent.Kind, at seconds: TimeInterval, name: String? = nil) {
            store.apply(.agent(AgentEvent(
                agent: AgentID(service: service, session: name ?? "1"), kind: kind, time: noon + seconds,
                projectFolder: "/work/shop", hostApp: HostApp(name: "Terminal"), sessionName: name)))
        }
        func limit(_ name: String, _ window: LimitWindow, _ left: Double?, at refuel: TimeInterval? = nil) -> Limit {
            Limit(
                name: name, window: window,
                level: left.flatMap(FuelLeft.init(fraction:)).map(Limit.Level.left) ?? .unknown,
                refuelsAt: refuel.map { noon + $0 })
        }
        send(.claudeCode, .working, at: 0)
        send(.claudeCode, .helperStarted(id: "h"), at: 1)
        // Long silence would not count as work.
        for minute in stride(from: 0.0, to: 96, by: 8) { send(.codex, .working, at: minute * 60, name: "Fix typos") }
        send(.codex, .needsYou, at: 96 * 60, name: "Fix typos")
        store.apply(.tank(Tank(
            account: AccountID(service: .codex),
            fuel: .reported([
                limit("5-hour", .fiveHour, 0, at: 3 * 3_600), limit("Weekly", .weekly, 0.18, at: 3 * 86_400),
                limit("Monthly", .other, nil), limit("Other", .other, 0.6, at: 20 * 86_400),
            ]),
            extraCredits: .amount(21, unit: nil), updatedAt: noon + 98 * 60)))
        store.apply(.tank(Tank(account: AccountID(service: .claudeCode))))

        #expect(report.text(for: store.snapshot, at: noon + 100 * 60) == """
            AGENTS
              /work/shop
                Claude Code, Working for 1 h 40 min, worked today 1 h 40 min, helpers 1, Terminal
              /work/shop · Fix typos
                Codex, Your turn for 4 min, worked today 1 h 36 min, Terminal

            LIMITS
              Codex, updated 2 min ago
                5-hour: Empty, refuels 15:00
                Weekly: 18% left (low), refuels Mon 12:00
                Monthly: Unknown
                Other: 60% left, refuels 4 Feb
                Extra credits: 21
              Claude Code
                Unknown
            """)
    }

    /// Names come from folders, sessions and services, and can hold anything.
    @Test(arguments: ["\n", "\r\n", "\u{1B}[2J", "\u{9B}2J", "\u{7}", "\u{2028}", "\u{202E}"])
    func aNameCannotLeaveItsLineOrCommandTheTerminal(bad: String) {
        var store = RaceStore(calendar: Self.calendar)
        store.apply(.agent(AgentEvent(
            agent: AgentID(service: .codex, session: "1"), kind: .working, time: noon,
            projectFolder: "/work/a\(bad)b", hostApp: HostApp(name: "App\(bad)c"), sessionName: "Name\(bad)d")))
        var tank = Tank(
            account: AccountID(service: .codex),
            fuel: .limits([Limit(name: "Limit\(bad)e", group: "Group\(bad)f", window: .other, level: .unknown)]),
            extraCredits: .amount(1, unit: "unit\(bad)g"))
        tank.accountName = "Me\(bad)h"
        store.apply(.tank(tank))

        let text = report.text(for: store.snapshot, at: noon)
        #expect(text.split(separator: "\n", omittingEmptySubsequences: false).count == 8)
        let unsafe: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
        for scalar in text.unicodeScalars where scalar != "\n" {
            #expect(!unsafe.contains(scalar.properties.generalCategory))
        }
        #expect(text.contains("/work/a\u{FFFD}"))
    }

    @Test func aNameKeepsItsLettersAndEmoji() {
        var store = RaceStore(calendar: Self.calendar)
        store.apply(.agent(AgentEvent(
            agent: AgentID(service: .codex, session: "1"), kind: .working, time: noon,
            projectFolder: "/work/Müller 👩‍💻 سپهر")))
        #expect(report.text(for: store.snapshot, at: noon).contains("/work/Müller 👩‍💻 سپهر\n"))
    }

    @Test(arguments: [1e30, .infinity, -.infinity, .nan])
    func anImpossibleTimeDoesNotStopTheReport(seconds: TimeInterval) {
        #expect(!TimeText.duration(seconds).isEmpty)
    }

    @Test func saysWhenThereIsNothing() {
        #expect(report.text(for: RaceSnapshot(), at: noon) == "AGENTS\n  None\n\nLIMITS\n  None")
    }
}

@Suite struct StatusArgumentsTests {
    @Test func understandsEveryWayToAsk() {
        #expect(StatusArguments([]) == .report(watches: false))
        #expect(StatusArguments(["--watch"]) == .report(watches: true))
        #expect(StatusArguments(["--help"]) == .help)
        #expect(StatusArguments(["-h"]) == .help)
        #expect(StatusArguments(["--demo"]) == .demo(.race))
        for situation in DemoSituation.allCases {
            #expect(StatusArguments(["--demo", situation.rawValue]) == .demo(situation))
        }
    }

    @Test(arguments: [
        ["--demo", "no-such-name"], ["--demo", "--watch"], ["--watch", "--demo"], ["--demo", "race", "--watch"],
        ["--watch", "--demo", "race"], ["race"], ["--wacth"], [""],
    ])
    func doesNotGuess(words: [String]) {
        #expect(StatusArguments(words) == .notUnderstood)
    }
}

@MainActor
@Suite struct StatusSourceTests {
    private let now = Date(timeIntervalSince1970: 1_800_014_400)

    private nonisolated static func tank(_ percent: Double) -> Tank {
        let level = FuelLeft(fraction: percent / 100).map(Limit.Level.left) ?? .unknown
        return Tank(
            account: AccountID(service: .codex),
            fuel: .limits([Limit(name: "Weekly", window: .weekly, level: level)]))
    }

    /// Answers with 80% the first time, and then with 30%.
    private actor Services {
        private(set) var timesAsked = 0
        func ask() -> [Tank] {
            timesAsked += 1
            return [StatusSourceTests.tank(timesAsked == 1 ? 80 : 30)]
        }
    }

    @Test func asksAgainAfterTheAppAnswered() async {
        let services = Services()
        var answers: [RaceSnapshot?] = [nil, nil, RaceSnapshot(tanks: [Self.tank(40)]), nil]
        let source = StatusSource(
            read: { answers.removeFirst() }, askForLimits: { await services.ask() },
            settings: { Settings() }, now: { [now] in now })
        #expect(await source.report().contains("80% left"))
        #expect(await source.report().contains("80% left"))
        #expect(await services.timesAsked == 1)
        #expect(await source.report().contains("40% left"))
        #expect(await source.report().contains("30% left"))
        #expect(await services.timesAsked == 2)
    }

    @Test func leavesOutHiddenServices() async {
        var settings = Settings()
        settings.hiddenServices = [.codex]
        let source = StatusSource(
            read: { nil }, askForLimits: { [Self.tank(20)] }, settings: { settings }, now: { [now] in now })
        #expect(await source.report().contains("Codex") == false)
        settings.hiddenServices = []
        #expect(await source.report().contains("Codex"))
    }

    @Test(arguments: [true, false])
    func followsTheSavedLowLevel(appAnswers: Bool) async {
        var settings = Settings()
        settings.lowFuelPercent = 15
        let source = StatusSource(
            read: { appAnswers ? RaceSnapshot(tanks: [Self.tank(20)]) : nil },
            askForLimits: { [Self.tank(20)] }, settings: { settings }, now: { [now] in now })
        #expect(await source.report().contains("20% left (low)") == false)
        settings.lowFuelPercent = 25
        #expect(await source.report().contains("20% left (low)"))
    }

    @Test func aMadeUpRaceFollowsTheSavedLowLevelToo() {
        let race = DemoRace(.race, now: now).engine.snapshot
        var settings = Settings()
        settings.lowFuelPercent = 15
        #expect(!StatusSource.text(for: race, settings: settings, at: now).contains("(low)"))
        settings.lowFuelPercent = 25
        #expect(StatusSource.text(for: race, settings: settings, at: now).contains("18% left (low)"))
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1))) struct StatusSocketTests {
    /// The app runs, but something is in the place of its status socket.
    @Test func doesNotSayThatARunningAppIsClosed() async throws {
        let folder = "/tmp/race-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let status = SocketLocation.status(beside: folder + "/events.sock")
        try FileManager.default.createDirectory(atPath: status, withIntermediateDirectories: true)
        let engine = RaceEngine(socketPath: folder + "/events.sock")
        try engine.start(connectors: [])
        defer { engine.stop() }

        let source = StatusSource(
            read: { StatusClient.read(from: status) }, askForLimits: { [] }, settings: { Settings() })
        let report = await source.report()
        #expect(report.contains("does not answer, so its agents cannot be listed"))
        #expect(!report.contains("not running"))
    }

    @Test func theCommandSeesTheRaceOfTheApp() async throws {
        let folder = "/tmp/race-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let events = folder + "/events.sock"
        let status = SocketLocation.status(beside: events)
        #expect(StatusClient.read(from: status) == nil)

        let engine = RaceEngine(socketPath: events)
        try engine.start(connectors: [])
        #expect(StatusClient.read(from: status) == RaceSnapshot())
        for session in 0..<200 {
            engine.apply(.agent(AgentEvent(
                agent: AgentID(service: .codex, session: "\(session)"), kind: .working, time: Date(),
                projectFolder: "/work/\(session)")))
        }
        engine.apply(.tank(Tank(account: AccountID(service: .codex), fuel: .payPerUse, updatedAt: Date())))
        #expect(StatusClient.read(from: status) == engine.snapshot)
        #expect(engine.snapshot.agents.count == 200)

        let mode = try FileManager.default.attributesOfItem(atPath: status)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        engine.stop()
        #expect(StatusClient.read(from: status) == nil)
    }
}
