import AppKit
import Foundation
import RaceCore
import SwiftUI
import Testing

@testable import RaceScreens

extension PanelsOneAtATime {
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct MenuBarTests {
    private func race(_ states: AgentState...) -> RaceSnapshot {
        RaceSnapshot(agents: states.enumerated().map { index, state in
            let id = AgentID(service: .codex, session: "\(index)")
            return Agent(id: id, account: AccountID(service: .codex), state: state, stateSince: Date())
        })
    }

    @Test func theIconFollowsTheAgents() {
        #expect(MenuBarIcon(for: race()) == .idle)
        #expect(MenuBarIcon(for: race(.parked, .finished, .outOfFuel, .noSignal, .loaded)) == .idle)
        #expect(MenuBarIcon(for: race(.parked, .working)) == .working)
        #expect(MenuBarIcon(for: race(.working, .needsYou)) == .yourTurn)
    }

    /// How much ink each pixel has, from 0 to 255.
    private func ink(_ icon: MenuBarIcon) throws -> [UInt8] {
        let (width, height) = (68, 34)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            icon.image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
    }

    @Test func theVersionsDifferWithoutColour() throws {
        for icon in MenuBarIcon.allCases { #expect(icon.image.isTemplate) }
        let (idle, working, yourTurn) = (try ink(.idle), try ink(.working), try ink(.yourTurn))
        func amount(_ ink: [UInt8]) -> Int { ink.count { $0 > 127 } }
        #expect(amount(idle) > 0)
        #expect(amount(working) > amount(idle) * 5 / 4)
        #expect(zip(working, yourTurn).count { abs(Int($0) - Int($1)) > 127 } > 50)
    }

    @MainActor private struct Setup {
        let engine = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        let file = FileManager.default.temporaryDirectory.appending(path: "race-\(UUID().uuidString).json")
        let settings: SettingsStore
        let item: MenuBarItem

        init() {
            _ = NSApplication.shared
            settings = SettingsStore(file: SavedFile(url: file))
            item = MenuBarItem(engine: engine, settings: settings) {}
        }
    }

    private func eventually(_ condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aClickOpensAndClosesThePanel() {
        let setup = Setup()
        #expect(!setup.item.isPanelOpen)
        setup.item.togglePanel()
        #expect(setup.item.isPanelOpen)
        setup.item.togglePanel()
        #expect(!setup.item.isPanelOpen)
        setup.item.togglePanel()
        #expect(setup.item.isPanelOpen)
        setup.item.togglePanel()
    }

    private final class ClickCounter: NSView {
        var clicks = 0
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { clicks += 1 }
    }

    private func click(in window: NSWindow, at point: CGPoint) throws {
        NSApp.sendEvent(try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }

    @Test func aClickInAnotherWindowOfTheAppClosesThePanel() throws {
        let setup = Setup()
        let view = ClickCounter(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        // It stands in for Settings.
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFront(nil)
        defer { window.close() }

        setup.item.togglePanel()
        let panel = setup.item.panel
        try click(in: panel, at: CGPoint(x: 2, y: 2))
        #expect(setup.item.isPanelOpen)
        #expect(!panel.isElsewhere(panel.iconWindow))

        var timesClosed = 0
        panel.onClose = { timesClosed += 1 }
        try click(in: window, at: CGPoint(x: 50, y: 50))
        #expect(!setup.item.isPanelOpen)
        #expect(view.clicks == 1)

        // Closed for good: nothing listens to clicks any more.
        try click(in: window, at: CGPoint(x: 50, y: 50))
        #expect(timesClosed == 1)
        #expect(view.clicks == 2)
    }

    /// As macOS 27 sends it: first as a click in another app, then to the icon.
    @Test func aClickOnTheIconClosesThePanelForGood() async throws {
        let setup = Setup()
        let panel = setup.item.panel
        setup.item.togglePanel()
        let icon = try #require(panel.iconWindow).frame
        panel.clickedInAnotherApp(at: CGPoint(x: icon.midX, y: icon.midY))
        #expect(setup.item.isPanelOpen)
        setup.item.iconClicked()
        #expect(!setup.item.isPanelOpen)
        // The next click opens it at once.
        setup.item.iconClicked()
        #expect(setup.item.isPanelOpen)

        // The icon counts a click that we took for one beside it.
        panel.clickedInAnotherApp(at: CGPoint(x: icon.midX, y: icon.minY - 300))
        #expect(!setup.item.isPanelOpen)
        setup.item.iconClicked()
        #expect(!setup.item.isPanelOpen)
        try await eventually { !panel.wasJustClosedByAClick }
        setup.item.iconClicked()
        #expect(setup.item.isPanelOpen)
        // Its menu may never come, so the panel does not wait for it.
        panel.clickedInAnotherApp(at: CGPoint(x: icon.midX, y: icon.midY), isRight: true)
        #expect(!setup.item.isPanelOpen)
    }

    @Test func theIconReachesUpToTheEdgeOfTheScreen() {
        let icon = CGRect(x: 700, y: 876, width: 34, height: 22)
        func isOnIcon(_ x: CGFloat, _ y: CGFloat) -> Bool {
            MenuBarPanel.isOnIcon(CGPoint(x: x, y: y), icon: icon, screenTop: 900)
        }
        #expect(isOnIcon(717, 887) && isOnIcon(717, 900) && isOnIcon(700, 876))
        #expect(!isOnIcon(699, 887) && !isOnIcon(735, 887) && !isOnIcon(717, 875) && !isOnIcon(717, 901))
    }

    @Test func iconClicksUseTheSecondDisplaysCoordinates() {
        let icon = CGRect(x: -520, y: 1120, width: 34, height: 22)
        #expect(MenuBarPanel.isOnIcon(CGPoint(x: -500, y: 1144), icon: icon, screenTop: 1144))
        #expect(!MenuBarPanel.isOnIcon(CGPoint(x: 940, y: 900), icon: icon, screenTop: 1144))
        #expect(!MenuBarPanel.isOnIcon(CGPoint(x: -500, y: 1119), icon: icon, screenTop: 1144))
    }

    @Test func theDotStaysUntilTheUserAnswers() async throws {
        let setup = Setup()
        func send(_ kind: AgentEvent.Kind) {
            setup.engine.apply(.agent(AgentEvent(
                agent: AgentID(service: .codex, session: "a"), kind: kind, time: Date())))
        }
        #expect(setup.item.icon == .idle)
        send(.needsYou)
        try await eventually { setup.item.icon == .yourTurn }
        setup.engine.advance(to: Date() + 3_600)
        #expect(setup.item.icon == .yourTurn)
        send(.working)
        try await eventually { setup.item.icon == .working }
    }

    /// From the real race to the demo, and back when the panel closes.
    @Test func theDemoEndsWhenThePanelCloses() async throws {
        let setup = Setup()
        let tank = Tank(account: AccountID(service: .codex), fuel: .payPerUse)
        setup.engine.apply(.tank(tank))
        let before = setup.engine.snapshot
        let demo = RaceEngine(socketPath: "/tmp/race-not-used.sock")
        demo.apply(.agent(AgentEvent(
            agent: AgentID(service: .codex, session: "a"), kind: .needsYou, time: Date())))
        var timesEnded = 0
        setup.item.togglePanel()
        setup.item.showDemo(demo) { timesEnded += 1 }
        #expect(setup.item.isPanelOpen)
        #expect(setup.item.engine === demo)
        try await eventually { setup.item.icon == .yourTurn }

        // Starting it again ends the first one.
        setup.item.showDemo(demo) { timesEnded += 1 }
        #expect(timesEnded == 1)
        #expect(setup.item.engine === demo)

        setup.item.panel.close()
        #expect(timesEnded == 2)
        #expect(setup.item.engine === setup.engine)
        #expect(setup.engine.snapshot == before)
        try await eventually { setup.item.icon == .idle }
        setup.item.togglePanel()
        #expect(setup.item.engine === setup.engine)
        setup.item.togglePanel()
        #expect(timesEnded == 2)
    }

    @Test func aNotificationLeadsToTheRealRace() {
        let setup = Setup()
        var timesEnded = 0
        setup.item.showDemo(RaceEngine(socketPath: "/tmp/race-not-used.sock")) { timesEnded += 1 }
        setup.item.showRace()
        #expect(timesEnded == 1)
        #expect(setup.item.isPanelOpen)
        #expect(setup.item.engine === setup.engine)
        // An open panel stays as it is.
        setup.item.showRace()
        #expect(setup.item.isPanelOpen)
        setup.item.togglePanel()
    }

    @Test func thePanelIsCentredAndStaysOnItsScreen() {
        func left(_ iconMiddle: CGFloat, on screen: CGRect) -> CGFloat {
            let icon = CGRect(x: iconMiddle - 17, y: screen.maxY, width: 34, height: 24)
            let point = MenuBarPanel.topLeft(below: icon, width: 380, on: screen)
            #expect(point.y == icon.minY - 4)
            return point.x
        }
        let main = CGRect(x: 0, y: 0, width: 1_440, height: 875)
        #expect(left(700, on: main) == 510)
        #expect(left(1_430, on: main) == 1_052)
        #expect(left(20, on: main) == 8)
        // Screens to the left of the main one, and to its right.
        let before = CGRect(x: -1_920, y: 200, width: 1_920, height: 1_055)
        #expect(left(-900, on: before) == -1_090)
        #expect(left(-10, on: before) == -388)
        let after = CGRect(x: 1_440, y: -100, width: 1_920, height: 1_055)
        #expect(left(1_450, on: after) == 1_448)
    }

    @Test func setupCanShowTheRaceWithTheIconHidden() async throws {
        let setup = Setup()
        defer { try? FileManager.default.removeItem(at: setup.file) }
        setup.settings.settings.showsInMenuBar = false
        try await eventually { !setup.item.isVisible }
        setup.item.showRace()
        try await eventually { setup.item.isPanelOpen || !setup.item.isVisible }
        try #require(setup.item.isPanelOpen && setup.item.isVisible)
        #expect(!setup.settings.settings.showsInMenuBar)
        try await Task.sleep(for: .seconds(1))
        let panel = setup.item.panel
        let icon = try #require(panel.iconFrame)
        let screen = try #require(panel.iconWindow?.screen)
        let expected = MenuBarPanel.topLeft(below: icon, width: panel.frame.width, on: screen.visibleFrame)
        #expect(abs(panel.frame.minX - expected.x) <= 1)
        #expect(abs(panel.frame.maxY - expected.y) <= 1)
        setup.item.togglePanel()
        #expect(!setup.item.isPanelOpen && !setup.item.isVisible)
    }

    @Test func theIconCanBeHiddenAndShownAgain() async throws {
        let setup = Setup()
        defer { try? FileManager.default.removeItem(at: setup.file) }
        #expect(setup.item.isVisible)
        setup.item.togglePanel()
        setup.settings.settings.showsInMenuBar = false
        try await eventually { !setup.item.isVisible }
        #expect(!setup.item.isPanelOpen)
        setup.settings.settings.showsInMenuBar = true
        try await eventually { setup.item.isVisible }
        #expect(setup.settings.settings.showsInMenuBar)
    }

    /// Hiding the icon ourselves must not look like the user dragged it away.
    @Test func theIconComesBackWhenItIsShownAgainAtOnce() async throws {
        let setup = Setup()
        defer { try? FileManager.default.removeItem(at: setup.file) }
        for _ in 0..<20 {
            setup.settings.settings.showsInMenuBar = false
            while setup.item.isVisible { await Task.yield() }
            setup.settings.settings.showsInMenuBar = true
            try await Task.sleep(for: .milliseconds(20))
            #expect(setup.settings.settings.showsInMenuBar)
            setup.settings.settings.showsInMenuBar = true
            try await eventually { setup.item.isVisible }
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheIcons(scheme: ColorScheme) throws {
        let row = HStack(spacing: 20) {
            ForEach(MenuBarIcon.allCases, id: \.self) { Image(nsImage: $0.image).renderingMode(.template) }
        }
        .foregroundStyle(scheme == .dark ? Color.white : .black)
        .padding(12)
        .background(scheme == .dark ? Color(white: 0.15) : Color(white: 0.93))
        try savePicture(of: row, named: scheme == .dark ? "menu-bar-dark" : "menu-bar-light")
    }
}
}
