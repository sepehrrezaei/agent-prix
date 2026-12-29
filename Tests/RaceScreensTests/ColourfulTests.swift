import AppKit
import Foundation
import RaceCore
import SwiftUI
import Testing
@testable import RaceScreens

@MainActor
@Suite struct ColourfulTests {
    private func store(_ change: (inout RaceCore.Settings) -> Void = { _ in }) -> SettingsStore {
        let store = SettingsStore(file: SavedFile(url: FileManager.default.temporaryDirectory
            .appending(path: "race-colourful-\(UUID().uuidString).json")))
        store.settings.look = .colourful
        change(&store.settings)
        return store
    }

    private func panel(_ situation: DemoSituation, _ settings: SettingsStore? = nil, opened: OpenDetails? = nil) -> some View {
        PanelView(engine: DemoRace(situation).engine, settings: settings ?? store(), opened: opened)
    }

    // MARK: Colours

    /// Also with any colour that a user picks, because words never use those.
    @Test func textHasEnoughContrastByDayAndByNight() {
        let palette = Look.colourful.palette
        /// A lane under the pointer gets a little lighter.
        func lit(_ rgb: UInt32) -> UInt32 {
            [16, 8, 0].reduce(0) { $0 | UInt32((Double(rgb >> $1 & 0xFF) * 0.95 + 255 * 0.05).rounded()) << $1 }
        }
        let lanes = [palette.track, palette.waitingLane!].flatMap {
            [$0, LookColor(lit($0.light), dark: lit($0.dark))]
        }
        var pairs = lanes.flatMap { [(palette.trackText, $0), (palette.trackSecondaryText, $0)] }
        pairs += lanes.prefix(2).map { (palette.trackLowFuelText, $0) }
        pairs += [palette.text, palette.secondaryText, palette.lowFuelText]
            .flatMap { [($0, palette.panel), ($0, palette.carDetails), ($0, palette.tankDetails)] }
        pairs += [(palette.buttonText, palette.button), (palette.carHelmet, palette.carWindow)]
        for (text, background) in pairs {
            #expect(contrast(text.light, background.light) >= 4.5, "\(text) on \(background)")
            #expect(contrast(text.dark, background.dark) >= 4.5, "\(text) on \(background)")
        }
    }

    @Test func peopleCanChooseTheColourOfAService() {
        var settings = RaceCore.Settings()
        settings.teamColors = [.codex: .pink]
        #expect(Look(settings) == .calm)
        settings.look = .colourful
        #expect(Look(settings).palette.colors(for: .codex) == Look.colors(.pink))
        #expect(Look(settings).palette.colors(for: .claudeCode) == Look.colourful.palette.colors(for: .claudeCode))
        #expect(Look.teamColor(of: .codex, settings) == .pink)
        #expect(Look.teamColor(of: .claudeCode, settings) == .orange)
        #expect(Look.teamColor(of: .localModel, settings) == nil)
    }

    /// The whole panel follows, whatever the Mac uses.
    @Test func dayAndNightCanBeFixed() throws {
        let engine = DemoRace(.noAgents).engine
        func picture(_ track: TrackChoice, _ mac: ColorScheme) throws -> [UInt8] {
            let view = PanelView(engine: engine, settings: store { $0.track = track })
                .environment(\.colorScheme, mac).environment(\.isStill, true)
            let image = try #require(ImageRenderer(content: view).cgImage)
            let context = try #require(CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return Array(UnsafeRawBufferPointer(start: context.data, count: context.bytesPerRow * context.height))
        }
        /// macOS does not draw a gradient in exactly the same way each time.
        func looksSame(_ a: [UInt8], _ b: [UInt8]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 8 }
        }
        let (day, night) = (try picture(.followMac, .light), try picture(.followMac, .dark))
        #expect(!looksSame(day, night))
        #expect(looksSame(try picture(.day, .dark), day))
        #expect(looksSame(try picture(.night, .light), night))
    }

    @Test func theFontIsThere() {
        #expect(Saira.isReady)
        for name in ["SairaRoman-SemiBold", "SairaRoman-Bold"] { #expect(NSFont(name: name, size: 14) != nil) }
    }

    // MARK: States

    private func lane(_ state: AgentState, folder: String = "/x/app", helpers: Int? = nil, progress: Double = 0.5) -> some View {
        let agent = Agent(
            id: AgentID(service: .localModel, session: "a"), account: AccountID(service: .localModel, key: "ollama"),
            projectFolder: folder, helperCount: helpers, state: state, stateSince: Date())
        return LaneView(agent: agent, words: LaneWords(agent, among: [agent]), progress: progress)
            .frame(width: 400).background(Look.colourful.palette.track).environment(\.look, .colourful)
    }

    @Test func everyStateLooksDifferentWithoutColour() throws {
        let pictures = try AgentState.allCases.map {
            try #require(ImageRenderer(content: lane($0).grayscale(1)).nsImage?.tiffRepresentation)
        }
        #expect(Set(pictures).count == AgentState.allCases.count)
        try savePicture(
            of: VStack(spacing: 0) { ForEach(AgentState.allCases, id: \.self) { lane($0) } }, named: "colourful-states")
    }

    /// The number of helpers is as high as the words, so the car makes room.
    @Test func aCarWithHelpersNeverCoversItsName() throws {
        for (index, folder) in ["/x/a", "/x/checkout-app", "/x/a-landing-page-with-a-very-long-name-that-never-ends"].enumerated() {
            for progress in [0.0, 1] {
                let view = lane(.working, folder: folder, helpers: 12, progress: progress)
                    .overlayPreferenceValue(CarPlaces.self) { places in
                        GeometryReader { lane in
                            DrivingCars(cars: places.values.map {
                                DrivingCars.Car(service: .localModel, top: 0, start: lane[$0].minX, helpers: "+12")
                            })
                        }
                    }
                    .environment(\.look, .colourful)
                try savePicture(of: view, named: "colourful-helpers-\(index)-\(Int(progress))")
            }
        }
    }

    // MARK: Pictures

    @Test(arguments: DemoSituation.allCases, [ColorScheme.light, .dark])
    func drawsThePanel(situation: DemoSituation, scheme: ColorScheme) throws {
        try savePicture(
            of: panel(situation).environment(\.colorScheme, scheme),
            named: "colourful-\(situation.rawValue)-\(scheme == .dark ? "night" : "day")")
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheDetails(scheme: ColorScheme) throws {
        let agents = DemoRace(.race).engine.snapshot.agents
        let pictures: [(String, OpenDetails)] = [
            ("waiting", .agent(try #require(agents.first { $0.state == .needsYou }).id)),
            ("tank", .tank(AccountID(service: .claudeCode))),
            ("groups", .tank(AccountID(service: .antigravity))),
        ]
        for (name, opened) in pictures {
            try savePicture(
                of: panel(.race, opened: opened).environment(\.colorScheme, scheme),
                named: "colourful-details-\(name)-\(scheme == .dark ? "night" : "day")")
        }
    }
}
