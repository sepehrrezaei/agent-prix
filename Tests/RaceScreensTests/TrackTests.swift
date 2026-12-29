import AppKit
import Foundation
import RaceCore
import SwiftUI
import Testing
@testable import RaceScreens

@MainActor
@Suite struct TrackTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func agent(
        _ session: String, _ state: AgentState = .working, service: ServiceID = .codex,
        folder: String? = "/x/app", name: String? = nil, number: Int = 1, helpers: Int? = nil
    ) -> Agent {
        Agent(
            id: AgentID(service: service, session: session), account: AccountID(service: service),
            projectFolder: folder, sessionName: name, numberInFolder: number, helperCount: helpers,
            state: state, stateSince: now)
    }

    private func order(_ order: LaneOrder) -> String { order.agents.map(\.id.session).joined() }

    // MARK: Order

    @Test func waitingCarsStartAtTheTop() {
        #expect(order(LaneOrder([agent("a"), agent("b", .needsYou), agent("c"), agent("d", .needsYou)])) == "bdac")
    }

    @Test func onlyACarThatStartsToWaitMoves() {
        var lanes = LaneOrder([agent("a"), agent("b"), agent("c")])
        lanes.update(with: [agent("a"), agent("b"), agent("c", .needsYou)])
        #expect(order(lanes) == "cab")
        lanes.update(with: [agent("a", .needsYou), agent("b"), agent("c", .needsYou)])
        #expect(order(lanes) == "cab")
        lanes.update(with: [agent("a", .finished), agent("b"), agent("c")])
        #expect(order(lanes) == "cab")
        lanes.update(with: [agent("d"), agent("a", .parked), agent("b"), agent("c")])
        #expect(order(lanes) == "cabd")
        lanes.update(with: [agent("d"), agent("a"), agent("b", .needsYou), agent("c")])
        #expect(order(lanes) == "bcad")
    }

    /// Seven agents wait, and six get their answer. The last one must not stay
    /// hidden below the six lanes that show.
    @Test func aCarThatStillWaitsComesToTheTop() {
        let names = ["a", "b", "c", "d", "e", "f", "g"]
        let after = names.map { agent($0, $0 == "g" ? .needsYou : .working) }
        var lanes = LaneOrder(names.map { agent($0, .needsYou) })
        lanes.update(with: after, keepsPlaces: true)
        #expect(order(lanes) == "abcdefg", "not under the pointer")
        lanes.update(with: after.dropLast(2) + [agent("f", .needsYou), agent("g", .needsYou)], keepsPlaces: true)
        #expect(lanes.agents.first?.id.session == "f", "a new question still moves at once")
        lanes.update(with: after)
        #expect(order(lanes) == "gfabcde")
    }

    @Test func aCarThatLeftKeepsItsLaneUnderThePointer() {
        var lanes = LaneOrder([agent("a"), agent("b")])
        lanes.update(with: [agent("b")], keepsPlaces: true)
        #expect(order(lanes) == "ab")
        #expect(lanes.agents[0].state == .parked)
        lanes.update(with: [agent("b")])
        #expect(order(lanes) == "b")
    }

    // MARK: Lanes

    @Test func sixLanesShowAndTheRestWaits() {
        let nine = (1...9).map { agent("\($0)") }
        #expect(TrackView.shown(nine, showsAll: false).map(\.id.session) == ["1", "2", "3", "4", "5", "6"])
        #expect(TrackView.shown(nine, showsAll: true).count == 9)
        #expect(TrackView.shown(Array(nine.prefix(2)), showsAll: false).count == 2)
    }

    @Test func moreWorkIsFurtherAhead() {
        let places = [0, 0.3, 0.6, 1].map {
            LaneLayout.carStart(progress: $0, width: 360, sizes: Look.calm.sizes)
        }
        #expect(places == places.sorted())
        #expect(Set(places).count == 4)
    }

    // MARK: Words

    @Test func tellsAgentsInOneFolderApart() {
        func details(_ agents: [Agent]) -> [String?] { agents.map { LaneWords($0, among: agents).detail } }
        #expect(details([agent("a", name: "Fix typos")]) == [nil])
        #expect(details([agent("a", name: "Fix typos"), agent("b", name: "Search", number: 2)])
            == ["Fix typos", "Search"])
        #expect(details([agent("a"), agent("b", number: 2)]) == [nil, "#2"])
        #expect(details([agent("a", name: "Same"), agent("b", name: "Same", number: 2)]) == ["Same", "Same #2"])
        #expect(details([agent("a"), agent("b", service: .claudeCode)]) == [nil, nil])
        #expect(details([agent("a"), agent("b", folder: "/y/app")]) == [nil, nil])
    }

    @Test func saysTheState() {
        func words(_ agent: Agent) -> LaneWords { LaneWords(agent, among: [agent]) }
        #expect(words(agent("a")).label == nil)
        #expect(words(agent("a")).spoken == "app, Codex, Working")
        #expect(words(agent("a")).stillLabel == "Working")
        #expect(words(agent("a", helpers: 2)).stillLabel == "Working, 2 helpers")
        #expect(words(agent("a", .finished)).stillLabel == "Finished")
        #expect(words(agent("a", helpers: 0)).label == nil)
        #expect(words(agent("a", helpers: 1)).label == "1 helper")
        #expect(words(agent("a", helpers: 2)).spoken == "app, Codex, Working, 2 helpers")
        #expect(words(agent("a", .needsYou, helpers: 2)).label == "Your turn")
        #expect(words(agent("a", .outOfFuel)).label == "Out of fuel")
        #expect(words(agent("a", folder: nil, name: "llama")).project == "llama")
    }

    /// The part that differs shows even when the folder name does not fit.
    @Test func aLongFolderNameLeavesRoomForWhatDiffers() throws {
        let folder = "/x/a-landing-page-with-a-very-long-name-that-never-ends"
        for state in [AgentState.working, .needsYou] {
            for names in [[nil, nil], ["Fix typos", "Add search"], ["Fix the typos in every page of the shop", "Add a search field to every page"],
                          ["The same long name for both of the sessions", "The same long name for both of the sessions"]] {
                let agents = [agent("a", state, folder: folder, name: names[0]),
                              agent("b", state, folder: folder, name: names[1], number: 2)]
                let lanes = agents.map {
                    LaneView(agent: $0, words: LaneWords($0, among: agents), progress: 0.5)
                        .frame(width: 360).background(.white)
                }
                let pictures = try lanes.map { try #require(ImageRenderer(content: $0).nsImage?.tiffRepresentation) }
                #expect(pictures[0] != pictures[1])
                try savePicture(
                    of: VStack(spacing: 0) { lanes[0]; lanes[1] }, named: "lanes-long-\(state)-\(names[0]?.count ?? 0)")
            }
        }
    }

    // MARK: Pictures

    /// In black and white too, so colour is never the only sign.
    @Test func everyStateLooksDifferent() throws {
        let pictures = try AgentState.allCases.map { state in
            let agent = agent("a", state)
            let lane = LaneView(agent: agent, words: LaneWords(agent, among: [agent]), progress: 0.5)
                .frame(width: 360).grayscale(1)
            return try #require(ImageRenderer(content: lane).nsImage?.tiffRepresentation)
        }
        #expect(Set(pictures).count == AgentState.allCases.count)
    }

    private func panel(_ situation: DemoSituation, height: CGFloat = .infinity) -> some View {
        PanelView(
            engine: DemoRace(situation).engine,
            settings: SettingsStore(file: SavedFile(url: URL(filePath: "/tmp/race-no-such-file.json"))),
            maxHeight: height)
    }

    /// On screen, Core Animation shows the driving cars. In pictures we draw them
    /// in another way. Before anything moves, both must look the same.
    @Test(arguments: [ColorScheme.light, .dark], [Look.calm, .colourful])
    func drivingCarsOnScreenMatchThePictures(scheme: ColorScheme, look: Look) throws {
        let cars = [ServiceID.claudeCode, .codex, .antigravity, .localModel].enumerated().map {
            DrivingCars.Car(
                service: $1, top: CGFloat($0) * look.sizes.laneHeight,
                start: LaneLayout.carStart(progress: Double($0) / 3, width: 360, sizes: look.sizes),
                helpers: look.scenery == nil ? nil : "+\($0)")
        }
        let size = CGSize(width: 360, height: 4 * look.sizes.laneHeight)
        let view = NSHostingView(rootView: DrivingCars(cars: cars).environment(\.look, look)
            .frame(width: size.width, height: size.height))
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        // The layers join the window a moment later.
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        func pixels(_ draw: (CGContext) -> Void) throws -> [UInt8] {
            let context = try #require(CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(gray: look.scenery == nil ? 1 : 0.3, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
            draw(context)
            return Array(UnsafeRawBufferPointer(start: context.data, count: context.bytesPerRow * context.height))
        }
        let layer = try #require(view.layer)
        let onScreen = try pixels { context in
            if view.isFlipped {
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
            }
            layer.render(in: context)
        }
        let still = DrivingCars(cars: cars).environment(\.isStill, true).environment(\.look, look)
            .environment(\.colorScheme, scheme).frame(width: size.width, height: size.height)
        let image = try #require(ImageRenderer(content: still).cgImage)
        let drawn = try pixels { $0.draw(image, in: CGRect(origin: .zero, size: size)) }

        #expect(Set(drawn).count > 10)
        let different = zip(onScreen, drawn).filter { abs(Int($0) - Int($1)) > 60 }.count
        // Edges are smoothed in slightly different ways.
        #expect(Double(different) / Double(drawn.count) < 0.005, "\(different) of \(drawn.count)")
    }

    @Test func aSmallScreenLimitsTheHeight() throws {
        func height(_ limit: CGFloat) throws -> CGFloat {
            try #require(ImageRenderer(content: panel(.nineAgents, height: limit)).nsImage).size.height
        }
        #expect(try height(600) <= 600)
        #expect(try height(600) < height(.infinity))
    }

    @Test(arguments: [DemoSituation.race, .nineAgents, .everyState, .noAgents], [ColorScheme.light, .dark])
    func drawsThePanel(situation: DemoSituation, scheme: ColorScheme) throws {
        try savePicture(
            of: panel(situation).environment(\.colorScheme, scheme),
            named: "panel-\(situation.rawValue)-\(scheme == .dark ? "dark" : "light")")
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsThePanelWithoutMotion(scheme: ColorScheme) throws {
        try savePicture(
            of: panel(.race).environment(\._accessibilityReduceMotion, true).environment(\.colorScheme, scheme),
            named: "panel-reduce-motion-\(scheme == .dark ? "dark" : "light")")
    }

    @Test func aBubbleNeverCoversTheWords() throws {
        for (index, folder) in ["/x/a", "/x/checkout-app", "/x/a-landing-page-with-a-very-long-name-that-never-ends"].enumerated() {
            for progress in [0.0, 1.0] {
                let agent = agent("a", .needsYou, service: .claudeCode, folder: folder)
                try savePicture(
                    of: LaneView(agent: agent, words: LaneWords(agent, among: [agent]), progress: progress)
                        .frame(width: 360).background(.white),
                    named: "bubble-\(index)-\(Int(progress))")
            }
        }
    }
}
