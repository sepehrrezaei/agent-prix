import AppKit
import Foundation
import RaceCore
import SwiftUI
import Testing

@testable import RaceScreens

@MainActor
@Suite struct TankListTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let noon = Date(timeIntervalSince1970: 1_800_014_400) // Friday 2027-01-15 12:00 UTC

    private var words: TankWords {
        TankWords(time: TimeText(calendar: Self.calendar, locale: Locale(identifier: "en_GB")), now: noon)
    }

    private func tank(
        fiveHour: Double?, weekly: Double? = nil, refuelsAfter hours: Double? = nil, name: String? = nil,
        credits: ExtraCredits? = nil
    ) -> Tank {
        func limit(_ window: LimitWindow, _ left: Double) -> Limit {
            Limit(
                name: "", window: window, level: FuelLeft(fraction: left / 100).map(Limit.Level.left) ?? .unknown,
                refuelsAt: hours.map { noon + $0 * 3_600 })
        }
        return Tank(
            account: AccountID(service: .claudeCode), accountName: name,
            fuel: .limits([fiveHour.map { limit(.fiveHour, $0) }, weekly.map { limit(.weekly, $0) }].compactMap { $0 }),
            extraCredits: credits)
    }

    private func spoken(_ tank: Tank) -> String {
        words.row(tank, FuelRules().reading(of: tank, at: noon))
    }

    @Test func saysEveryKindOfAccount() {
        #expect(spoken(tank(fiveHour: 62, weekly: 74, refuelsAfter: 2))
            == "Claude Code, 5-hour limit 62% left, weekly limit 74% left")
        #expect(spoken(tank(fiveHour: 18, weekly: 0, refuelsAfter: 2))
            == "Claude Code, 5-hour limit low, 18% left, refuels 14:00, weekly limit empty, refuels 14:00")
        #expect(spoken(tank(fiveHour: 0, name: "Work")) == "Claude Code, Work, 5-hour limit empty")
        #expect(spoken(tank(fiveHour: .nan, weekly: 50, credits: .amount(21, unit: nil)))
            == "Claude Code, 5-hour limit unknown, weekly limit 50% left, + 21 credits")
        let account = AccountID(service: .codex)
        #expect(spoken(Tank(account: account)) == "Codex, fuel unknown")
        #expect(spoken(Tank(account: account, fuel: .payPerUse)) == "Codex, Pay per use")
        let ollama = AccountID(service: .localModel, key: "ollama")
        #expect(spoken(Tank(account: ollama, accountName: "Ollama", fuel: .noLimit)) == "Ollama, No limit")
    }

    /// The refuel time shows only when it matters, and only when it is known.
    @Test func showsTheRefuelTimeWhenLow() {
        func refuel(_ left: Double, after hours: Double?) -> String? {
            let reading = FuelRules().reading(of: tank(fiveHour: left, refuelsAfter: hours), at: noon)
            guard case .limits(let fiveHour?, _) = reading else { return nil }
            return words.refuel(fiveHour)
        }
        #expect(refuel(25, after: 2) == nil)
        #expect(refuel(24, after: 2) == "till 14:00")
        #expect(refuel(0, after: 72) == "till Mon 12:00")
        #expect(refuel(0, after: nil) == nil)
    }

    private func panel(_ situation: DemoSituation) -> some View {
        PanelView(
            engine: DemoRace(situation).engine,
            settings: SettingsStore(file: SavedFile(url: URL(filePath: "/tmp/race-no-such-file.json"))))
    }

    @Test(arguments: DemoSituation.allCases)
    func thePanelIsAsWideAsTheDesign(situation: DemoSituation) throws {
        let size = try #require(ImageRenderer(content: panel(situation)).nsImage).size
        #expect(size.width == 380)
        #expect(size.height > 100)
    }

    private func panel(accounts: Int, maxHeight: CGFloat) -> NSHostingView<some View> {
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        for number in 0..<accounts {
            engine.apply(.tank(Tank(account: AccountID(service: .codex, key: "\(number)"), fuel: .payPerUse)))
        }
        let settings = SettingsStore(file: SavedFile(url: URL(filePath: "/tmp/race-no-such-file.json")))
        let view = NSHostingView(rootView: PanelView(engine: engine, settings: settings, maxHeight: maxHeight))
        view.setFrameSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        return view
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        view as? NSScrollView ?? view.subviews.lazy.compactMap(scrollView).first
    }

    @Test func aLongListScrollsToItsLastRow() throws {
        let view = panel(accounts: 16, maxHeight: 600)
        #expect(view.frame.width == 380)
        #expect(view.frame.height == 600)
        // Only the window makes the scroll view.
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFront(nil)
        defer { window.close() }
        view.layoutSubtreeIfNeeded()

        let scroll = try #require(scrollView(in: view))
        let rows = try #require(scroll.documentView)
        #expect(rows.frame.height >= 16 * 48)
        rows.scroll(CGPoint(x: 0, y: rows.isFlipped ? rows.frame.height : 0))
        let end = rows.isFlipped ? rows.visibleRect.maxY == rows.bounds.maxY : rows.visibleRect.minY == 0
        #expect(end)
    }

    @Test func aShortListIsAsTallAsItsRows() {
        let height = panel(accounts: 1, maxHeight: 600).frame.height
        // The quiet track, one row and the Settings button.
        #expect(height < 300)
        #expect(height == panel(accounts: 1, maxHeight: .infinity).frame.height)
        #expect(panel(accounts: 16, maxHeight: .infinity).frame.height > 16 * 48)
    }

    /// Two rows with the same numbers look different in black and white.
    @Test func lowEmptyAndUnknownDifferWithoutColour() throws {
        func grey(_ left: Double) throws -> Data {
            let list = TankList(tanks: [tank(fiveHour: left)], rules: FuelRules(), words: words, opened: .constant(nil))
                .frame(width: 360).grayscale(1)
            return try #require(ImageRenderer(content: list).nsImage?.tiffRepresentation)
        }
        #expect(try Set([grey(18), grey(0), grey(.nan), grey(60)]).count == 4)
    }

    @Test(arguments: [DemoSituation.race, .everyTank, .emptyTank], [ColorScheme.light, .dark])
    func drawsTheTanks(situation: DemoSituation, scheme: ColorScheme) throws {
        try savePicture(
            of: panel(situation).environment(\.colorScheme, scheme),
            named: "tanks-\(situation.rawValue)-\(scheme == .dark ? "dark" : "light")")
    }
}
