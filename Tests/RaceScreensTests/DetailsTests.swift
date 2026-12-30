import AppKit
import Foundation
import RaceCore
import SwiftUI
import Testing
@testable import RaceScreens

@MainActor
@Suite struct DetailsTests {
    private let now = Date(timeIntervalSince1970: 1_800_014_400) // Friday 2027-01-15 12:00 UTC

    private func agent(_ state: AgentState, worked: WorkTime = WorkTime(completed: 2_880)) -> Agent {
        Agent(
            id: AgentID(service: .codex, session: "a"), account: AccountID(service: .codex), state: state,
            stateSince: now - 200, workedToday: worked)
    }

    private func facts(_ agent: Agent) -> [String] {
        CarFacts(agent, now: now).facts.map { "\($0.name): \($0.value)" }
    }

    // MARK: Words

    @Test func aCarTellsOnlyWhatIsKnown() {
        #expect(facts(agent(.needsYou)) == ["Waiting: 3 min", "Worked today: 48 min"])
        #expect(facts(agent(.parked)) == ["Worked today: 48 min"])
        #expect(facts(agent(.loaded, worked: WorkTime())) == [])

        var full = agent(.working, worked: WorkTime(completed: 3_600, runningSince: now - 1_500))
        full.hostApp = HostApp(name: "Terminal")
        full.sessionName = "Fix typos"
        full.projectFolder = NSHomeDirectory() + "/docs-site"
        full.helperCount = 0
        #expect(facts(full) == [
            "App: Terminal", "Session: Fix typos", "Folder: ~/docs-site", "Helpers: 0", "Working now: 25 min",
            "Worked today: 1 h 25 min",
        ])
    }

    private var words: TankWords {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return TankWords(time: TimeText(calendar: calendar, locale: Locale(identifier: "en_GB")), now: now)
    }

    @Test func nonstandardLimitsHaveAReadableRow() {
        let limit = Limit(name: "30-day", window: .other, level: .unknown)
        let tank = Tank(account: AccountID(service: .codex), fuel: .reported([limit]))
        let reading = FuelRules().reading(of: tank, at: now)
        #expect(words.row(tank, reading) == "Codex, Other limits, unknown")
    }

    @Test func otherLimitsAnnounceLowAndEmptyFuel() {
        func row(_ fraction: Double) -> String {
            let limit = Limit(name: "30-day", window: .other, level: .left(FuelLeft(fraction: fraction)!),
                              refuelsAt: now + 3600)
            let tank = Tank(account: AccountID(service: .codex), fuel: .reported([limit]))
            return words.row(tank, FuelRules().reading(of: tank, at: now))
        }
        #expect(row(0).contains("empty, refuels 13:00"))
        #expect(row(0.1).contains("low, 10% left, refuels 13:00"))
    }

    @Test func aTankNamesEveryLimit() {
        func spoken(_ name: String, _ group: String?, left: Double?, refuelsAfter hours: Double?) -> String {
            let limit = Limit(
                name: name, group: group, window: .other,
                level: left.flatMap { FuelLeft(fraction: $0) }.map(Limit.Level.left) ?? .unknown,
                refuelsAt: hours.map { now + $0 * 3_600 })
            return words.limit(limit, FuelRules().reading(of: limit, at: now))
        }
        #expect(spoken("5-hour", "Gemini", left: 0.18, refuelsAfter: 6) == "Gemini, 5-hour, 18% left, refuels 18:00")
        #expect(spoken("Weekly", "Gemini", left: 0.52, refuelsAfter: nil) == "Gemini, weekly, 52% left")
        #expect(spoken("Weekly", nil, left: 0, refuelsAfter: 72) == "Weekly, Empty, refuels Mon 12:00")
        #expect(spoken("30-day", nil, left: nil, refuelsAfter: nil) == "30-day, Unknown")
        // The number is from before it refuelled.
        #expect(spoken("5-hour", nil, left: 0.18, refuelsAfter: -1) == "5-hour, Unknown")
        #expect(spoken("Spending", "Spending", left: 0.5, refuelsAfter: nil) == "Spending, 50% left")
        #expect(spoken("Spending", "Fast, spending", left: 0.5, refuelsAfter: nil) == "Fast, spending, 50% left")
    }

    @Test func aTankSaysHowOldItsNumbersAre() {
        func updated(_ seconds: Double?) -> String? {
            words.updated(Tank(account: AccountID(service: .codex), updatedAt: seconds.map { now - $0 }))
        }
        #expect(updated(nil) == nil)
        #expect(updated(20) == "Updated just now")
        #expect(updated(320) == "Updated 5 min ago")
    }

    // MARK: Opening

    @Test func onlyOneIsOpenAndASecondClickClosesIt() {
        var opened: OpenDetails?
        let binding = Binding { opened } set: { opened = $0 }
        let car = OpenDetails.agent(AgentID(service: .codex, session: "a"))
        let tank = OpenDetails.tank(AccountID(service: .codex))
        binding.toggle(car)
        #expect(opened == car)
        binding.toggle(tank)
        #expect(opened == tank)
        binding.toggle(tank)
        #expect(opened == nil)
    }

    @Test(arguments: [("com.apple.Terminal", "Terminal.app"), ("com.apple.TextEdit", "TextEdit.app")])
    func findsTheAppToOpen(identifier: String, file: String) {
        #expect(HostApp(name: "", bundleIdentifier: identifier).location?.lastPathComponent == file)
    }

    @Test func anAppThatIsNotThereIsNotOpened() {
        #expect(HostApp(name: "Terminal").location == nil)
        #expect(HostApp(name: "", bundleIdentifier: "com.example.not-there").location == nil)
        #expect(!HostApp(name: "", bundleIdentifier: "com.example.not-there").bringToFront())
    }

    @Test func offersOnlyAnAppThatIsThere() {
        var agent = agent(.working)
        #expect(!CarDetails.canOpenApp(of: agent))
        for (identifier, canOpen) in [(nil, false), ("com.example.not-there", false), ("com.apple.Terminal", true)] {
            agent.hostApp = HostApp(name: "App", bundleIdentifier: identifier)
            #expect(CarDetails.canOpenApp(of: agent) == canOpen)
        }
    }

    // MARK: Pictures

    private func panel(_ engine: RaceEngine, opened: OpenDetails?) -> some View {
        PanelView(
            engine: engine,
            settings: SettingsStore(file: SavedFile(url: URL(filePath: "/tmp/race-no-such-file.json"))),
            opened: opened)
    }

    /// The driving cars are drawn above all lanes, so they have to follow when
    /// details push the lanes down.
    @Test func theCarsBelowOpenDetailsMoveWithTheirLanes() throws {
        let engine = DemoRace(.sixDriving).engine
        func picture(_ opened: OpenDetails?) throws -> CGImage {
            try #require(ImageRenderer(content: panel(engine, opened: opened).environment(\.isStill, true)).cgImage)
        }
        let closed = try picture(nil)
        let open = try picture(.agent(try #require(engine.snapshot.agents.first).id))
        #expect(open.height > closed.height + 60)

        // Everything below the first lane.
        let height = closed.height - Int(Look.calm.sizes.panelPadding + Look.calm.sizes.laneHeight) - 2
        func pixels(_ image: CGImage) throws -> [UInt8] {
            let context = try #require(CGContext(
                data: nil, width: image.width, height: height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            // From the bottom up, so the part above falls off.
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return Array(UnsafeRawBufferPointer(start: context.data, count: context.bytesPerRow * height))
        }
        let (before, after) = (try pixels(closed), try pixels(open))
        let different = zip(before, after).filter { abs(Int($0) - Int($1)) > 60 }.count
        #expect(Double(different) / Double(before.count) < 0.001, "\(different) of \(before.count)")
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheDetails(scheme: ColorScheme) throws {
        let engine = DemoRace(.race).engine
        let everyTank = DemoRace(.everyTank).engine
        let agents = engine.snapshot.agents
        let waiting = try #require(agents.first { $0.state == .needsYou })
        let working = try #require(agents.first { $0.helperCount == 2 })
        let pictures: [(String, RaceEngine, OpenDetails)] = [
            ("waiting", engine, .agent(waiting.id)),
            ("working", engine, .agent(working.id)),
            ("two-groups", engine, .tank(AccountID(service: .antigravity))),
            ("unknown", everyTank, .tank(AccountID(service: .claudeCode))),
            ("team", everyTank, .tank(AccountID(service: .codex, key: "team"))),
        ]
        for (name, engine, opened) in pictures {
            try savePicture(
                of: panel(engine, opened: opened).environment(\.colorScheme, scheme),
                named: "details-\(name)-\(scheme == .dark ? "dark" : "light")")
        }
    }
}
