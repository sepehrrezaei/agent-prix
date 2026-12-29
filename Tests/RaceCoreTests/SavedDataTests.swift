import Foundation
import RaceCore
import Testing

/// A folder that is removed after the test.
private final class Folder {
    let url = FileManager.default.temporaryDirectory.appending(path: "race-saved-\(UUID().uuidString)")
    var settings: SavedFile<Settings> { SavedFile(url: url.appending(path: "in/settings.json")) }
    var workLog: SavedFile<WorkLog> { SavedFile(url: url.appending(path: "in/worked-today.json")) }

    func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

@MainActor
@Suite struct SettingsTests {
    private let folder = Folder()

    @Test func aChangeSurvivesARestart() throws {
        let store = SettingsStore(file: folder.settings)
        #expect(store.settings == Settings())
        var told: [Settings] = []
        store.onChange = { told.append($0) }
        store.settings.lowFuelPercent = 40
        store.settings.showsInMenuBar = false
        store.settings.hiddenServices = [.codex, .antigravity]
        store.settings.look = .colourful
        store.settings.track = .night
        store.settings.teamColors = [.codex: .pink]
        #expect(told.count == 6)
        #expect(SettingsStore(file: folder.settings).settings == store.settings)
        #expect(store.settings != Settings())

        let path = folder.settings.url.path(percentEncoded: false)
        #expect(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int == 0o600)
    }

    @Test(arguments: ["", "{", "[]", "null", #"{"lowFuelPercent":"#])
    func aDamagedFileGivesTheDefaults(text: String) throws {
        try folder.write(text, to: folder.settings.url)
        let store = SettingsStore(file: folder.settings)
        #expect(store.settings == Settings())
        store.settings.parkedCarMinutes = 5
        #expect(SettingsStore(file: folder.settings).settings.parkedCarMinutes == 5)
    }

    @Test(arguments: [
        "localhost:9000", " http://localhost:9000 ", "http://127.0.0.1:9000/v1", "http://[::1]:9000", "0.0.0.0:9000",
    ])
    func takesAddressesOnThisMac(address: String) {
        #expect(LocalServer(address: address)?.port == 9000)
    }

    @Test(arguments: [
        "", "9000", "http://192.168.1.4:9000", "http://example.com:9000", "https://localhost:9000",
        "http://localhost.example.com", "http://localhost:80@example.com", "http://me:secret@localhost:9000",
        "localhost:99999", "ftp://localhost",
    ])
    func refusesOtherAddresses(address: String) {
        #expect(LocalServer(address: address) == nil)
    }

    /// A demo must not find what an earlier one left.
    @Test func unsavedSettingsAreForgotten() {
        var (fresh, seen) = (Settings(), [Settings]())
        fresh.look = .colourful
        let first = SettingsStore(unsaved: fresh)
        first.onChange = { seen.append($0) }
        first.settings.hiddenServices = [.codex]
        #expect(seen.map(\.hiddenServices) == [[.codex]])
        #expect(SettingsStore(unsaved: fresh).settings == fresh)
    }

    @Test func keepsTheServersThatWereAdded() throws {
        var settings = Settings()
        settings.localServers = [.ollama, try #require(LocalServer(address: "localhost:9000"))]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(Settings.self, from: data) == settings)
        #expect(Settings().localServers.isEmpty)
    }

    @Test func aHiddenServiceComesBackAsItWas() {
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        let now = Date(timeIntervalSince1970: 1_800_014_400)
        for service in [ServiceID.codex, .claudeCode] {
            engine.apply(.agent(AgentEvent(agent: AgentID(service: service, session: "a"), kind: .working, time: now)))
            engine.apply(.tank(Tank(account: AccountID(service: service))))
        }
        let all = engine.snapshot
        var settings = Settings()
        settings.hiddenServices = [.codex]
        engine.use(settings)
        #expect(engine.snapshot.agents.map(\.service) == [.claudeCode])
        #expect(engine.snapshot.tanks.map(\.account.service) == [.claudeCode])
        engine.use(Settings())
        #expect(engine.snapshot == all)
    }

    @Test func oneBadSettingDoesNotResetTheOthers() throws {
        try folder.write(#"{"lowFuelPercent":900,"parkedCarMinutes":60,"later":true}"#, to: folder.settings.url)
        let settings = SettingsStore(file: folder.settings).settings
        #expect(settings.lowFuelPercent == 25)
        #expect(settings.parkedCarMinutes == 60)
        #expect(settings.showsInMenuBar)
    }

    @Test(arguments: [Int.max, Int.min, 0, 1_441])
    func anImpossibleTimeForParkedCarsIsIgnored(minutes: Int) throws {
        try folder.write(#"{"parkedCarMinutes":\#(minutes),"showsInMenuBar":false}"#, to: folder.settings.url)
        let settings = SettingsStore(file: folder.settings).settings
        #expect(settings.parkedCarMinutes == 15)
        #expect(!settings.showsInMenuBar)

        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        engine.use(settings)
        let start = Date(timeIntervalSince1970: 1_800_014_400)
        engine.apply(.agent(AgentEvent(agent: AgentID(service: .codex, session: "a"), kind: .appeared, time: start)))
        engine.advance(to: start + 15 * 60 - 1)
        #expect(engine.snapshot.agents.count == 1)
        engine.advance(to: start + 15 * 60)
        #expect(engine.snapshot.agents.isEmpty)
    }
}

@MainActor
@Suite struct WorkLogTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let noon = Date(timeIntervalSince1970: 1_800_014_400) // 2027-01-15 12:00 UTC
    private let folder = Folder()

    private func event(_ kind: AgentEvent.Kind, _ session: String, at seconds: TimeInterval) -> ConnectorUpdate {
        .agent(AgentEvent(
            agent: AgentID(service: .codex, session: session), kind: kind, time: noon + seconds,
            projectFolder: "/work/secret-project", sessionName: "A private name"))
    }

    /// `a` works 100 seconds and stops, and `b` still works.
    private func store() -> RaceStore {
        var store = RaceStore(calendar: Self.calendar)
        store.apply(event(.working, "a", at: 0))
        store.apply(event(.interrupted, "a", at: 100))
        store.apply(event(.working, "b", at: 50))
        store.apply(event(.appeared, "idle", at: 50))
        return store
    }

    @Test func holdsTheTimeOfEveryAgentAndNothingElse() throws {
        let log = store().workLog(at: noon + 200)
        #expect(log.day == "2027-01-15")
        #expect(log.entries.map(\.agent.session) == ["a", "b"])
        #expect(log.entries.map(\.seconds) == [100, 150])
        let text = String(decoding: try JSONEncoder().encode(log), as: UTF8.self)
        #expect(!text.contains("secret") && !text.contains("private"))
    }

    @Test func timeGoesOnAfterARestart() throws {
        let log = store().workLog(at: noon + 200)
        var restarted = RaceStore(calendar: Self.calendar)
        restarted.restore(log, at: noon + 1_000)
        // Kept for agents that have not come back yet.
        #expect(restarted.workLog(at: noon + 1_000) == log)
        #expect(restarted.snapshot.agents.isEmpty)

        restarted.apply(event(.working, "a", at: 1_000))
        #expect(restarted.snapshot.agents.first?.workedToday.total(at: noon + 1_010) == 110)
        #expect(restarted.workLog(at: noon + 1_010).entries.map(\.seconds) == [110, 150])
    }

    /// Written by the first version, which did not save `countedUntil`.
    @Test func readsTheFirstVersionOfTheFile() throws {
        let old = #"""
            {"day": "2027-01-15", "entries": [
              {"agent": {"service": "codex", "session": "a"}, "seconds": 100}]}
            """#
        try folder.write(old, to: folder.workLog.url)
        let log = try #require(folder.workLog.load())
        #expect(log.entries.map(\.seconds) == [100])
        try folder.workLog.save(log)
        #expect(folder.workLog.load()?.entries.map(\.seconds) == [100])

        // New work counts on top.
        var store = RaceStore(calendar: Self.calendar)
        store.restore(log, at: noon + 200)
        store.apply(event(.working, "a", at: 200))
        #expect(store.workLog(at: noon + 210).entries.map(\.seconds) == [110])
    }

    @Test func newsThatArrivesAgainDoesNotCountTwice() {
        var first = RaceStore(calendar: Self.calendar)
        first.apply(event(.working, "a", at: 0))
        var second = RaceStore(calendar: Self.calendar)
        second.restore(first.workLog(at: noon + 60), at: noon + 90)
        second.apply(event(.working, "a", at: 0))
        #expect(second.snapshot.agents.first?.workedToday.total(at: noon + 100) == 100)

        // Another restart, and now the end of the work comes again too.
        var third = RaceStore(calendar: Self.calendar)
        third.restore(second.workLog(at: noon + 100), at: noon + 110)
        third.apply(event(.working, "a", at: 0))
        third.apply(event(.finished, "a", at: 50))
        #expect(third.workLog(at: noon + 200).entries.map(\.seconds) == [100])
        third.apply(event(.working, "a", at: 200))
        #expect(third.workLog(at: noon + 210).entries.map(\.seconds) == [110])
    }

    @Test func everyDayStartsAtZero() {
        let log = store().workLog(at: noon + 200)
        let tomorrow = noon + 24 * 3_600
        var restarted = RaceStore(calendar: Self.calendar)
        restarted.restore(log, at: tomorrow)
        #expect(restarted.workLog(at: tomorrow) == WorkLog(day: "2027-01-16", entries: []))

        // The same when the app stays open: `b` has worked since midnight.
        let midnight: TimeInterval = 12 * 3_600
        var open = store()
        open.apply(event(.working, "b", at: midnight - 60))
        let next = open.workLog(at: noon + midnight + 30)
        #expect(next.entries.map(\.agent.session) == ["b"])
        #expect(next.entries.map(\.seconds) == [30])
    }

    @Test func sleepIsNotSavedAsWork() {
        let log = store().workLog(at: noon + 28_800)
        #expect(log.entries.map(\.seconds) == [100, 600])
        var restarted = RaceStore(calendar: Self.calendar)
        restarted.restore(log, at: noon + 28_810)
        restarted.apply(event(.working, "b", at: 28_810))
        #expect(restarted.workLog(at: noon + 28_820).entries.map(\.seconds) == [100, 610])
    }

    /// A damaged file can hold any number, also one that no clock can show.
    @Test(arguments: [1e30, 12 * 3_600 + 1_001, -5] as [TimeInterval])
    func aTimeLongerThanTheDayIsIgnored(seconds: TimeInterval) {
        var log = store().workLog(at: noon + 200)
        log.entries[0].seconds = seconds
        var restarted = RaceStore(calendar: Self.calendar)
        restarted.restore(log, at: noon + 1_000)
        #expect(restarted.workLog(at: noon + 1_000).entries.map(\.seconds) == [150])
        restarted.apply(event(.working, "a", at: 1_000))
        #expect(restarted.snapshot.agents.first?.workedToday.total(at: noon + 1_010) == 10)
    }

    @Test func theEngineSavesAndLoads() throws {
        func engine() -> RaceEngine {
            RaceEngine(
                store: RaceStore(calendar: Self.calendar), socketPath: "/tmp/race-not-used.sock",
                workLogFile: folder.workLog, now: noon)
        }
        let first = engine()
        first.apply(event(.working, "a", at: 0))
        first.advance(to: noon + 60)
        #expect(folder.workLog.load()?.entries.map(\.seconds) == [60])

        let second = engine()
        second.apply(event(.working, "a", at: 90))
        #expect(second.snapshot.agents.first?.workedToday.completed == 60)

        try folder.write("damaged", to: folder.workLog.url)
        let third = engine()
        third.apply(event(.working, "a", at: 90))
        #expect(third.snapshot.agents.first?.workedToday.completed == 0)
    }
}
