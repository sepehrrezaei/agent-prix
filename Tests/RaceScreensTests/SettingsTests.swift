import AppKit
import Foundation
import os
import RaceCore
import SwiftUI
import Testing
@testable import RaceScreens

@MainActor
@Suite struct SettingsScreenTests {
    private let servers = LocalServerInfo(
        status: { $0 == .ollama ? .running(models: 1, busySignal: .none) : nil }, isInstalled: { _ in false })

    private func store() -> SettingsStore {
        SettingsStore(file: SavedFile(url: FileManager.default.temporaryDirectory
            .appending(path: "race-settings-\(UUID().uuidString).json")))
    }

    // MARK: Connections

    /// Connected in another window, while this one stays open behind it. The window is
    /// never shown here: that would take the keyboard away, and make it look by itself.
    @Test func settingsKnowsAtOnceWhatWasConnected() async throws {
        _ = NSApplication.shared
        let codex = FakeSetup(.codex, .notConnected)
        let settingsWindow = SettingsWindow(
            settings: store(), setups: [codex], backup: FakeBackup(), connect: { _ in },
            notificationsAreOff: { false }, localServers: servers)
        let window = settingsWindow.makeWindow()
        let model = try #require(settingsWindow.model)
        await model.look()
        #expect(model.rows.map(\.status) == [.notConnected])
        try codex.connect()
        settingsWindow.look()
        for _ in 0..<50 where model.rows[0].status != .connected { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.rows.map(\.status) == [.connected])
        #expect(!window.isVisible)
    }

    @Test func aSlowLookNeverBringsBackTheOldState() async throws {
        let codex = FakeSetup(.codex, .notConnected, firstWait: .milliseconds(500))
        let model = SetupModel(setups: [codex])
        let slow = Task { await model.look() }
        // It has read the state by then, and still waits for the rest.
        while codex.isFirstLook { try await Task.sleep(for: .milliseconds(5)) }
        try codex.connect()
        await model.look()
        #expect(model.rows.map(\.status) == [.connected])
        await slow.value
        #expect(model.rows.map(\.status) == [.connected])
    }

    /// The state is read before the user acts, and arrives after it.
    @Test(arguments: [false, true])
    func aSlowLookNeverUndoesWhatTheUserDid(removes: Bool) async throws {
        let before: SetupStatus = removes ? .connected : .notConnected
        let after: SetupStatus = removes ? .notConnected : .connected
        let codex = FakeSetup(.codex, before)
        let slowCodex = FakeSetup(.codex, before, firstWait: .milliseconds(500))
        let isSlow = OSAllocatedUnfairLock(initialState: false)
        let model = SetupModel(setups: [isSlow.withLock { $0 } ? slowCodex : codex], backup: FakeBackup())
        await model.look()
        isSlow.withLock { $0 = true }
        let slow = Task { await model.look() }
        while slowCodex.isFirstLook { try await Task.sleep(for: .milliseconds(5)) }
        isSlow.withLock { $0 = false }
        if removes { await model.removeAll() } else { await model.connect() }
        await slow.value
        #expect(model.rows.map(\.status) == [after])
        #expect((model.removal == .done) == removes)
        // One that begins later counts again.
        if removes { try codex.connect() } else { try codex.remove() }
        await model.look()
        #expect(model.rows.map(\.status) == [before])
    }

    // MARK: Keys

    /// It copies nothing, because the clipboard belongs to the person at this Mac.
    @Test func theUsualKeysWorkInATextField() throws {
        let items = AppMenu.make().items.compactMap(\.submenu).flatMap(\.items)
        func action(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) throws -> Selector {
            let item = items.first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }
            return try #require(item?.action)
        }
        let text = NSTextView()
        text.string = "http://localhost:9000"
        for key in ["x", "c", "v", "a"] {
            let selector = try action(key)
            #expect(text.responds(to: selector))
        }
        let selectAll = try action("a")
        #expect(text.tryToPerform(selectAll, with: nil))
        #expect(text.selectedRange().length == 21)
        let others = [try action("z"), try action("z", [.command, .shift]), try action("w"), try action("q")]
        #expect(others.map(NSStringFromSelector) == ["undo:", "redo:", "performClose:", "terminate:"])
    }

    @Test func removesEveryConnection() async throws {
        let claude = FakeSetup(.claudeCode, .connected)
        let codex = FakeSetup(.codex, .needsApproval)
        let model = SetupModel(setups: [claude, codex, FakeSetup(.antigravity, .notFound, places: [])])
        #expect(!model.canRemove)
        await model.look()
        #expect(model.rows.map(\.connectionWords) == [
            "Connected", "Approve the connection once in Codex", "Not found on this Mac",
        ])
        #expect(model.canRemove)
        #expect(model.removal == nil)

        await model.removeAll()
        #expect([claude.status, codex.status] == [.notConnected, .notConnected])
        #expect(model.rows.map(\.connectionWords) == ["Not connected", "Not connected", "Not found on this Mac"])
        #expect(model.removal == .done)
        await model.look()
        #expect(model.removal == .done)
        // In the other window.
        try claude.connect()
        await model.look()
        #expect(model.removal == nil && model.canRemove)
    }

    /// The window that connects can find a file that came after Settings opened.
    @Test func removesWhatWasConnectedMeanwhile() async {
        let (old, new) = (FakeSetup(.claudeCode, .connected), FakeSetup(.claudeCode, .connected))
        let isLater = OSAllocatedUnfairLock(initialState: false)
        @Sendable func setups() -> [any ServiceSetup] { [isLater.withLock { $0 } ? new : old] }
        let model = SetupModel(setups: setups())
        await model.look()
        isLater.withLock { $0 = true }
        await model.removeAll()
        #expect(new.status == .notConnected)
        #expect(model.removal == .done)
    }

    @Test func saysWhichConnectionStays() async {
        let broken = FakeSetup(.claudeCode, .connected, fails: true)
        let codex = FakeSetup(.codex, .connected)
        let model = SetupModel(setups: [broken, codex])
        await model.look()
        await model.removeAll()
        #expect(model.removal == .failed)
        #expect(model.rows[0].connectionWords == "Cannot read the file.")
        #expect(codex.status == .notConnected)
    }

    @Test func thereIsNothingToRemoveWithoutAService() async {
        let model = SetupModel(setups: [FakeSetup(.codex, .notFound, places: [])])
        await model.look()
        #expect(!model.canRemove)
    }

    // MARK: Open at login

    @Test func openAtLoginFollowsTheMac() {
        var status = LoginItem.Status.off
        let model = LoginItemModel(LoginItem(status: { status }, set: { status = $0 ? .needsApproval : .off }))
        #expect(!model.isOn)
        model.isOn = true
        #expect(model.isOn)
        #expect(model.note?.contains("System Settings") == true)
        // Allowed, and later switched off, in System Settings.
        status = .on
        model.look()
        #expect(model.isOn && model.note == nil)
        status = .off
        model.look()
        #expect(!model.isOn)
    }

    @Test func aRefusedChangeSwitchesBack() {
        let model = LoginItemModel(LoginItem(status: { .off }, set: { _ in throw CocoaError(.featureUnsupported) }))
        model.isOn = true
        #expect(!model.isOn)
        #expect(model.note != nil)
    }

    // MARK: Local models

    @Test func saysWhatAServerDoes() {
        #expect(servers.words(for: .ollama, isOn: true).contains("Loaded"))
        #expect(servers.words(for: .lmStudio, isOn: true) == "Looking…")
        #expect(servers.words(for: .lmStudio, isOn: false) == "Not found on this Mac")
    }

    // MARK: Pictures

    @Test(arguments: SettingsPage.allCases.flatMap { page in LookChoice.allCases.map { (page, $0) } }, [ColorScheme.light, .dark])
    func drawsThePages(shown: (SettingsPage, LookChoice), scheme: ColorScheme) async throws {
        let (page, look) = shown
        let setup = SetupModel(setups: [
            FakeSetup(.claudeCode, .connected), FakeSetup(.codex, .needsApproval),
            FakeSetup(.antigravity, .notConnected),
        ])
        await setup.look()
        let settings = store()
        settings.settings.look = look
        settings.settings.localServers = [.ollama, try #require(LocalServer(address: "localhost:9000"))]
        let view = SettingsView(
            settings: settings, setup: setup,
            login: LoginItemModel(LoginItem(status: { .needsApproval }, set: { _ in })), connect: { _ in },
            notificationsAreOff: { true }, localServers: servers, showsNotificationsAreOff: true, page: page)
            .environment(\.colorScheme, scheme)
        #expect(try #require(ImageRenderer(content: view).nsImage).size == SettingsView.size)
        try savePicture(of: view, named: "settings-\(look == .calm ? "" : "colourful-")\(page)-\(scheme == .dark ? "dark" : "light")")
    }
}
