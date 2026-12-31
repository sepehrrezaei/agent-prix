import AppKit
import RaceCore
import SwiftUI
import Testing
@testable import RaceScreens

/// Only one window has the keyboard, so tests that open the panel take turns.
@Suite(.serialized) struct PanelsOneAtATime {}

extension PanelsOneAtATime {
/// Uses the panel as a person without a mouse does. Real key events go to a real
/// panel, so this also finds a focus that gets lost.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) final class KeyboardTests {
    private enum Key: UInt16 {
        case down = 125, up = 126, tab = 48, space = 49, enter = 36, escape = 53
        var characters: String {
            switch self {
            case .down: "\u{F701}"
            case .up: "\u{F700}"
            case .tab: "\t"
            case .space: " "
            case .enter: "\r"
            case .escape: "\u{1B}"
            }
        }
    }

    private let panel = MenuBarPanel(closesByItself: false)
    private let icon = NSWindow(contentRect: CGRect(x: 600, y: 900, width: 30, height: 20), styleMask: .borderless, backing: .buffered, defer: false)
    private let engine: RaceEngine
    private var openedApps: [String] = []
    private var settingsOpened = 0
    private let settings: SettingsStore
    private let settingsFile = FileManager.default.temporaryDirectory
        .appending(path: "race-keyboard-\(UUID().uuidString).json")

    init() {
        _ = NSApplication.shared
        engine = DemoRace(.race).engine
        settings = SettingsStore(file: SavedFile(url: settingsFile))
        icon.isReleasedWhenClosed = false
    }

    deinit { try? FileManager.default.removeItem(at: settingsFile) }

    private func open(_ other: RaceEngine? = nil, maxHeight: CGFloat = 2000) async throws {
        panel.open(below: icon.contentView!) { _ in
            PanelView(
                engine: other ?? engine,
                settings: settings,
                maxHeight: maxHeight, openApp: { self.openedApps.append($0.name) },
                openSettings: { self.settingsOpened += 1 })
        }
        try await settle()
    }

    /// Until the main thread had nothing left to do, a few times in a row. The
    /// focus moves only when SwiftUI gets its turn. How long that takes says
    /// nothing: on a slow Mac even a short sleep is late.
    private func settle() async throws {
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(15))
            await withCheckedContinuation { continuation in
                // After all others, so also after SwiftUI and Core Animation.
                let observer = CFRunLoopObserverCreateWithHandler(
                    nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) { _, _ in continuation.resume() }
                CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
                CFRunLoopWakeUp(CFRunLoopGetMain())
            }
        }
    }

    private func press(_ keys: Key..., shift: Bool = false) async throws {
        for key in keys {
            let characters = shift && key == .tab ? "\u{19}" : key.characters
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                panel.sendEvent(try #require(NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: shift ? .shift : [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                    keyCode: key.rawValue)))
            }
            try await settle()
        }
    }

    @Test(arguments: LookChoice.allCases)
    func everythingWorksWithTheKeysAlone(look: LookChoice) async throws {
        settings.settings.look = look
        try await open()
        defer { panel.close() }
        let closed = panel.frame.height
        // The first key shows the ring on the first lane, the next one goes on.
        try await press(.up, .up, .enter)
        #expect(settingsOpened == 1)

        try await press(.down, .space)
        let withDetails = panel.frame.height
        #expect(withDetails > closed)
        try await press(.tab, .enter)
        #expect(openedApps.count == 1)
        try await press(.up, .space)
        #expect(panel.frame.height == closed)

        try await press(.tab, shift: true)
        try await press(.space)
        #expect(settingsOpened == 2)
        // The last tank.
        try await press(.up, .enter)
        #expect(panel.frame.height > closed)

        #expect(panel.isVisible)
        try await press(.escape)
        #expect(!panel.isVisible)
    }

    @Test(arguments: LookChoice.allCases)
    func aNewUserCanConnectFromThePanel(look: LookChoice) async throws {
        settings.settings.look = look
        let start = PanelStart(setups: [FakeSetup(.codex, .notConnected)], wait: .zero)
        await start.look()
        var chosen: [String] = []
        panel.open(below: icon.contentView!) { _ in
            PanelView(
                engine: RaceEngine(socketPath: "/tmp/race-not-used.sock"), settings: settings, start: start,
                openSettings: { chosen.append("settings") }, connect: { chosen.append("connect") },
                watchDemo: { chosen.append("demo") })
        }
        defer { panel.close() }
        try await settle()
        // The first key only shows the ring.
        try await press(.down, .enter, .down, .space, .down, .enter)
        #expect(chosen == ["connect", "demo", "settings"])
    }

    /// From the empty track, and from the details of the agent.
    @Test func theStepThatIsLeftIsOneClickAway() async throws {
        let start = PanelStart(setups: [FakeSetup(.codex, .needsApproval)], wait: .zero)
        await start.look()
        var timesShown = 0
        panel.open(below: icon.contentView!) { _ in
            PanelView(
                engine: RaceEngine(socketPath: "/tmp/race-not-used.sock"), settings: settings, start: start,
                showStep: { timesShown += 1 })
        }
        defer { panel.close() }
        try await settle()
        try await press(.down, .enter)
        #expect(timesShown == 1)
        try await press(.down, .space, .down, .enter)
        #expect(timesShown == 2)
    }

    @Test func theDemoCanBeEndedWithTheKeys() async throws {
        var timesEnded = 0
        panel.open(below: icon.contentView!) { _ in
            PanelView(engine: engine, settings: settings, isDemo: true, endDemo: { timesEnded += 1 })
        }
        defer { panel.close() }
        try await settle()
        try await press(.down, .enter)
        #expect(timesEnded == 1)
    }

    /// Only its height changes, whatever comes or opens.
    @Test func thePanelStaysBelowTheIcon() async throws {
        panel.open(below: icon.contentView!) { _ in PanelView(engine: engine, settings: settings) }
        defer { panel.close() }
        // At once, and not only after the first change.
        let opened = panel.frame
        #expect(opened.width == Look.calm.sizes.panelWidth)
        let screen = icon.screen?.visibleFrame
        let place = MenuBarPanel.topLeft(below: icon.frame, width: opened.width, on: screen)
        #expect(abs(opened.minX - place.x) < 1)
        try await settle()
        func isInPlace() -> Bool {
            abs(panel.frame.minX - opened.minX) < 1 && abs(panel.frame.maxY - opened.maxY) < 1
                && panel.frame.width == opened.width
        }
        #expect(isInPlace())

        let closed = panel.frame.height
        try await press(.down, .space)
        #expect(panel.frame.height > closed)
        #expect(isInPlace())
        try await press(.space)
        #expect(isInPlace())

        // Another car comes, while something else moves the icon.
        icon.setFrameOrigin(CGPoint(x: icon.frame.minX - 40, y: icon.frame.minY))
        let before = panel.frame.height
        engine.apply(.agent(AgentEvent(
            agent: AgentID(service: .codex, session: "new"), kind: .working, time: Date())))
        try await settle()
        #expect(panel.frame.height > before)
        #expect(isInPlace())
    }

    @Test func theFocusStaysWhenTheContentStartsToScroll() async throws {
        try await open()
        let height = panel.frame.height
        panel.close()
        try await open(maxHeight: height + 10)
        defer { panel.close() }
        try await press(.down, .space, .tab, .enter)
        #expect(openedApps.count == 1)
    }

    /// The whole app once stood still here: the panel took the focus back again and
    /// again. An endless loop ends this test only by its time limit, or never.
    @Test(arguments: [false, true])
    func theFocusCanGoToAWindowBehind(scrolls: Bool) async throws {
        let behind = NSWindow(contentViewController: NSHostingController(
            rootView: SecureField("Password", text: .constant("")).padding(20).frame(width: 300)))
        behind.isReleasedWhenClosed = false
        defer { behind.close() }
        behind.makeKeyAndOrderFront(nil)
        for closesFirst in [true, false] {
            try await open(maxHeight: scrolls ? 430 : 2000)
            try await press(.down, .space)
            if closesFirst { panel.close() }
            behind.makeKeyAndOrderFront(nil)
            try await settle()
            panel.close()
            try await settle()
            #expect(!panel.isVisible && behind.isVisible)
        }
    }

    @Test(arguments: [430, 2000])
    func showMoreGoesToTheFirstNewLane(maxHeight: CGFloat) async throws {
        let app: NSObject = NSApp
        let attribute = "AXEnhancedUserInterface", set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        app.perform(set, with: true, with: attribute)
        defer { app.perform(set, with: false, with: attribute) }
        let race = DemoRace(.nineAgents).engine
        try await open(race, maxHeight: maxHeight)
        defer { panel.close() }
        func lanes() throws -> [NSObject] {
            elements(try #require(panel.contentView)).filter { spokenText($0).contains("|Details ") }
        }
        func isInSight(_ element: NSObject) throws -> Bool {
            let frame = try #require(element.value(forKey: "accessibilityFrame") as? NSRect)
            return frame.height > 0 && panel.frame.contains(frame)
        }

        // The first key only shows the ring, on the first lane.
        try await press(.down, .down, .down, .down, .down, .down, .down, .enter)
        #expect(try isInSight(lanes()[6]))
        try await press(.space)
        #expect(try lanes().map { spokenText($0).hasSuffix("Details open") }.firstIndex(of: true) == 6)

        // "Show less" keeps the focus, and the next key goes on from there.
        try await press(.space, .down, .down, .down, .enter)
        #expect(try lanes().count == 6 + race.snapshot.tanks.count)
        try await press(.down, .space)
        let opened = try #require(try lanes().firstIndex { spokenText($0).hasSuffix("Details open") })
        #expect(opened == 6)
        #expect(try isInSight(lanes()[opened]))
    }

    /// What VoiceOver finds, in its order. SwiftUI's elements have the methods of
    /// `NSAccessibilityProtocol` without saying so.
    private func elements(_ element: NSObject, depth: Int = 0) -> [NSObject] {
        let children = depth < 40 ? ask(element, "accessibilityChildren") as? [NSObject] ?? [] : []
        return [element] + children.flatMap { elements($0, depth: depth + 1) }
    }

    private func ask(_ element: NSObject, _ name: String) -> Any? {
        element.responds(to: NSSelectorFromString(name)) ? element.value(forKey: name) : nil
    }

    private func spokenText(_ element: NSObject) -> String {
        ["accessibilityRole", "accessibilityLabel", "accessibilityValue"]
            .map { ask(element, $0).map { "\($0)" } ?? "" }.joined(separator: "|")
    }

    private func spoken(_ element: NSObject) -> [String] { elements(element).map(spokenText) }

    @Test(arguments: LookChoice.allCases)
    func voiceOverReadsEverythingAndCanChoose(look: LookChoice) async throws {
        settings.settings.look = look
        // SwiftUI makes its elements only when something like VoiceOver runs.
        let app: NSObject = NSApp
        let attribute = "AXEnhancedUserInterface", set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        app.perform(set, with: true, with: attribute)
        defer { app.perform(set, with: false, with: attribute) }
        try await open()
        defer { panel.close() }
        try await settle()
        let content = try #require(panel.contentView)
        let before = spoken(content).filter { !$0.hasPrefix("AXGroup") && !$0.hasPrefix("AXScrollArea") }
        #expect(before.prefix(4) == [
            "AXButton|checkout-app, Codex, Your turn|Details closed",
            "AXButton|checkout-app, Claude Code, Working, 2 helpers|Details closed",
            "AXButton|docs-site, Claude Code, Working|Details closed",
            "AXButton|weather-widget, Antigravity, Working|Details closed",
        ])
        #expect(before.contains("AXButton|Codex, 5-hour limit 81% left, weekly limit 88% left|Details closed"))
        #expect(before.count == 8 && before.last == (look == .calm ? "AXButton|Settings…|" : "AXButton|Settings|"))

        let lane = try #require(elements(content).first { spokenText($0).hasPrefix("AXButton") })
        _ = lane.perform(NSSelectorFromString("accessibilityPerformPress"))
        try await settle()
        let after = spoken(content)
        #expect(after.contains("AXButton|checkout-app, Codex, Your turn|Details open"))
        #expect(after.contains("AXStaticText||App, Terminal"))
        #expect(after.contains("AXButton|Open Terminal|"))
    }

    // MARK: Reduce Motion

    @Observable final class Motion { var isReduced = false }

    private struct Switched<Content: View>: View {
        var motion: Motion
        var content: Content
        var body: some View { content.environment(\._accessibilityReduceMotion, motion.isReduced) }
    }

    private func movingLayers(_ layer: CALayer?) -> Int {
        guard let layer else { return 0 }
        let own = (layer.animationKeys() ?? []).isEmpty || layer.isPaused ? 0 : 1
        return own + (layer.sublayers ?? []).reduce(0) { $0 + movingLayers($1) }
    }

    @Test(arguments: LookChoice.allCases)
    func reduceMotionTakesEffectAtOnce(look: LookChoice) async throws {
        settings.settings.look = look
        let motion = Motion()
        panel.open(below: icon.contentView!) { _ in
            Switched(motion: motion, content: PanelView(engine: engine, settings: settings))
        }
        defer { panel.close() }
        try await settle()
        // A road, a car and two wheels for each of the three working agents. The
        // colourful look adds the wind behind each car, and the land.
        let count = look == .calm ? 12 : 16
        #expect(movingLayers(panel.contentView?.layer) == count)
        motion.isReduced = true
        try await settle()
        // The land stands still, but keeps its place for later.
        #expect(movingLayers(panel.contentView?.layer) == 0)
        motion.isReduced = false
        try await settle()
        #expect(movingLayers(panel.contentView?.layer) == count)
    }

    /// The Mac keeps this switch, so it would outlive the demo.
    @Test(arguments: [false, true])
    func onlyADemoHidesOpenAtLogin(isDemo: Bool) async throws {
        let app: NSObject = NSApp
        let attribute = "AXEnhancedUserInterface", set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        app.perform(set, with: true, with: attribute)
        defer { app.perform(set, with: false, with: attribute) }
        panel.open(below: icon.contentView!) { _ in
            SettingsView(
                settings: settings, setup: SetupModel(setups: []),
                login: isDemo ? nil : LoginItemModel(LoginItem(status: { .off }, set: { _ in })), connect: { _ in },
                notificationsAreOff: { false },
                localServers: LocalServerInfo(status: { _ in nil }, isInstalled: { _ in false }), page: .general)
        }
        defer { panel.close() }
        try await settle()
        let texts = elements(try #require(panel.contentView)).map { spokenText($0) }
        #expect(texts.contains { $0.contains("Show in menu bar") })
        #expect(texts.contains { $0.contains("Open at login") } != isDemo)
    }

    /// With one local server and no agent that could be connected.
    @Test func localModelsCanGetAColourAndLoseIt() async throws {
        settings.settings.look = .colourful
        let app: NSObject = NSApp
        let attribute = "AXEnhancedUserInterface", set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        app.perform(set, with: true, with: attribute)
        defer { app.perform(set, with: false, with: attribute) }
        panel.open(below: icon.contentView!) { _ in
            SettingsView(
                settings: settings, setup: SetupModel(setups: []),
                login: LoginItemModel(LoginItem(status: { .off }, set: { _ in })), connect: { _ in },
                notificationsAreOff: { false },
                localServers: LocalServerInfo(status: { _ in nil }, isInstalled: { _ in false }), page: .teams)
        }
        defer { panel.close() }
        func button(_ color: String) throws -> NSObject? {
            elements(try #require(panel.contentView)).first { spokenText($0).contains("|\(color) for Local models|") }
        }
        func choose(_ color: String) async throws {
            _ = try #require(try button(color)).perform(NSSelectorFromString("accessibilityPerformPress"))
            try await settle()
        }
        func panelColors() -> ServiceColors {
            Look(SettingsStore(file: SavedFile(url: settingsFile)).settings).palette.colors(for: .localModel)
        }
        try await settle()
        #expect(try button("Pink") == nil)
        settings.settings.localServers = [.ollama]
        try await settle()
        let grey = Look.colourful.palette.colors(for: .localModel)
        #expect(panelColors() == grey)
        try await choose("Pink")
        #expect(panelColors() == Look.colors(.pink))
        try await choose("Grey")
        #expect(panelColors() == grey && settings.settings.teamColors.isEmpty)
    }

    @Test(arguments: [false, true])
    func connectBesideAnAgentIsAboutThatAgent(crowded: Bool) async throws {
        let app: NSObject = NSApp
        let attribute = "AXEnhancedUserInterface", set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        app.perform(set, with: true, with: attribute)
        defer { app.perform(set, with: false, with: attribute) }
        if crowded { settings.settings.look = .colourful }
        let setups = crowded ? [
            FakeSetup(.claudeCode, .notFound, places: [.desktopApp]),
            FakeSetup(.codex, .notConnected, hasOldCopies: true),
            FakeSetup(.antigravity, .notFound, places: [.terminal]),
        ] : [ServiceID.claudeCode, .codex, .antigravity].map { FakeSetup($0, .notConnected) }
        let setup = SetupModel(setups: setups)
        await setup.look()
        var asked: [[ServiceID]] = []
        panel.open(below: icon.contentView!) { _ in
            SettingsView(
                settings: settings, setup: setup,
                login: LoginItemModel(LoginItem(status: { .off }, set: { _ in })), connect: { asked.append($0) },
                notificationsAreOff: { false },
                localServers: LocalServerInfo(status: { _ in nil }, isInstalled: { _ in false }), page: .teams)
        }
        defer { panel.close() }
        try await settle()
        let content = try #require(panel.contentView)
        if crowded {
            #expect(elements(content).contains { spokenText($0).contains("Protect…") })
        }
        let button = try #require(elements(content).first { spokenText($0).hasPrefix("AXButton|Connect Codex|") })
        _ = button.perform(NSSelectorFromString("accessibilityPerformPress"))
        try await settle()
        #expect(asked == [[.codex]])
    }

    @Test func voiceOverCanChooseTheLook() async throws {
        let app: NSObject = NSApp
        let attribute = "AXEnhancedUserInterface", set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        app.perform(set, with: true, with: attribute)
        defer { app.perform(set, with: false, with: attribute) }
        panel.open(below: icon.contentView!) { _ in
            SettingsView(
                settings: settings, setup: SetupModel(setups: []),
                login: LoginItemModel(LoginItem(status: { .off }, set: { _ in })), connect: { _ in },
                notificationsAreOff: { false },
                localServers: LocalServerInfo(status: { _ in nil }, isInstalled: { _ in false }), page: .general)
        }
        defer { panel.close() }
        try await settle()
        let content = try #require(panel.contentView)
        #expect(settings.settings.look == .calm)
        #expect(!spoken(content).contains { $0.contains("Night") })
        let card = try #require(elements(content).first { spokenText($0).hasPrefix("AXButton|Colourful look") })
        _ = card.perform(NSSelectorFromString("accessibilityPerformPress"))
        try await settle()
        #expect(settings.settings.look == .colourful)
        // The choice of the track comes with it.
        #expect(spoken(content).contains { $0.contains("Night") })
    }

    @Test func anotherLookTakesEffectAtOnce() async throws {
        try await open()
        defer { panel.close() }
        #expect(panel.frame.width == Look.calm.sizes.panelWidth)
        settings.settings.look = .colourful
        try await settle()
        #expect(panel.frame.width == Look.colourful.sizes.panelWidth)
        settings.settings.look = .calm
        try await settle()
        #expect(panel.frame.width == Look.calm.sizes.panelWidth)
    }

    private func names(_ situation: DemoSituation, showsAll: Bool = false, opened: Int? = nil) -> [String] {
        let race = DemoRace(situation).engine.snapshot
        let details = opened.map { OpenDetails.agent(race.agents[$0].id) }
        return PanelItem.all(agents: race.agents, showsAllLanes: showsAll, opened: details, tanks: race.tanks).map {
            switch $0 {
            case .details(.agent): "lane"
            case .details(.tank): "tank"
            case .openApp: "app"
            case .moreLanes: "more"
            case .connect: "connect"
            case .watchDemo: "demo"
            case .endDemo: "end"
            case .showStep, .showStepOf: "step"
            case .settings: "settings"
            }
        }
    }

    @Test func theKeysFollowWhatIsOnScreen() {
        func lanes(_ count: Int) -> [String] { Array(repeating: "lane", count: count) }
        let tanks = ["tank", "tank", "tank"]
        #expect(names(.nineAgents) == lanes(6) + ["more"] + tanks + ["settings"])
        #expect(names(.nineAgents, showsAll: true) == lanes(9) + ["more"] + tanks + ["settings"])
        // An agent in Terminal, which every Mac has.
        #expect(names(.race, opened: 2) == ["lane", "lane", "lane", "app", "lane"] + tanks + ["settings"])
        #expect(names(.noAgents) == tanks + ["settings"])
    }
}
}
