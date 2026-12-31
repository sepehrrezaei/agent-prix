import AppKit
import Foundation
import os
import RaceCore
import SwiftUI
import Testing

@testable import RaceScreens

/// Stands in for a service, and counts how often it was changed.
final class FakeSetup: ServiceSetup {
    struct Failed: LocalizedError { var errorDescription: String? { "Cannot read the file." } }

    let service: ServiceID
    private let state: OSAllocatedUnfairLock<(status: SetupStatus, timesConnected: Int)>
    private let found: Set<SetupPlace>
    private let afterwards: SetupStatus
    private let fails: Bool
    private let timesChecked = OSAllocatedUnfairLock(initialState: 0)
    private let isWrongByHand: Bool
    private let copies: OSAllocatedUnfairLock<Bool>
    let files: [URL]
    var filesToBackUp: [URL] { files }
    let usesStatusLine: Bool

    init(
        _ service: ServiceID, _ status: SetupStatus, places: Set<SetupPlace> = [.terminal],
        afterwards: SetupStatus = .connected, fails: Bool = false,
        files: [String] = ["/tmp/settings.json"], hasOldCopies: Bool = false,
        isWrongByHand: Bool = false, remark: SetupRemark? = nil, firstWait: Duration = .zero,
        created: CreatedSince = .onlyOurs, failsLate: Bool = false, clearsRemark: Bool = false
    ) {
        self.failsLate = failsLate
        self.created = created
        self.service = service
        self.initialRemark = remark
        self.clearsRemark = clearsRemark
        wait = OSAllocatedUnfairLock(initialState: firstWait)
        state = OSAllocatedUnfairLock(initialState: (status, 0))
        found = places
        self.afterwards = afterwards
        self.fails = fails
        copies = OSAllocatedUnfairLock(initialState: hasOldCopies)
        self.isWrongByHand = isWrongByHand
        self.files = files.map { URL(filePath: $0) }
        usesStatusLine = service == .claudeCode
    }

    var status: SetupStatus { state.withLock { $0.status } }
    var canRemove: Bool { status == .connected || status == .needsApproval }
    var timesConnected: Int { state.withLock { $0.timesConnected } }
    /// How long the next look takes. Only the first one is slow.
    private let wait: OSAllocatedUnfairLock<Duration>
    var isFirstLook: Bool { wait.withLock { $0 != .zero } }
    func places() async -> Set<SetupPlace> {
        let time = wait.withLock { wait in
            defer { wait = .zero }
            return wait
        }
        if time != .zero { try? await Task.sleep(for: time) }
        return found
    }
    func changes() throws -> [FileChange] {
        [FileChange(
            file: URL(filePath: "/tmp/settings.json"), isNew: false,
            addedLines: ["  \"hooks\": {", "    \"Stop\": []", "  }"])]
    }
    func backupItems() throws -> [BackupItem] {
        files.map { BackupItem(service: service, file: $0, data: takenOut.contains($0) ? nil : Data("own".utf8)) }
    }
    var oldCopies: [BackupItem] {
        let hasThem = copies.withLock { $0 }
        let file = URL(filePath: "/tmp/settings.json")
        return hasThem ? [BackupItem(service: service, file: file, data: Data("old".utf8))] : []
    }
    private let clearsRemark: Bool
    private let initialRemark: SetupRemark?
    var remark: SetupRemark? {
        if clearsRemark, timesConnected > 0 { return nil }
        return initialRemark
    }
    /// At first something is in the way.
    func stepsByHand() throws -> HandGuide {
        let isBlocked = timesChecked.withLock { $0 == 0 }
        return HandGuide(steps: files.map {
            HandStep(file: $0, place: "At the end of the file:", text: isBlocked ? nil : "\"hooks\": {}")
        })
    }
    func problemsByHand(_ guide: HandGuide?) throws -> [String] {
        if isWrongByHand { return ["The status line is broken."] }
        return status == .notConnected ? ["A comma is missing."] : []
    }
    /// The first check finds a mistake.
    func checkByHand(_ guide: HandGuide?) throws -> [String] {
        let isFirst = timesChecked.withLock { times in
            times += 1
            return times == 1
        }
        if isWrongByHand {
            state.withLock { $0.status = afterwards }
            return ["The status line is broken."]
        }
        if isFirst { return ["A comma is missing."] }
        state.withLock { $0.status = afterwards }
        return []
    }
    private let written = OSAllocatedUnfairLock<[URL: Data]>(initialState: [:])
    var restored: [URL: Data] { written.withLock { $0 } }
    /// The state is then that of the file that came back.
    func restore(_ data: Data, to file: URL, replacing current: Data?) throws {
        // Taking our lines out of one file can change the other one, as in Codex.
        if fails || !takenOut.isEmpty { throw Failed() }
        written.withLock { $0[file] = data }
        state.withLock { $0.status = .notConnected }
    }
    private let cleaned = OSAllocatedUnfairLock<[URL]>(initialState: [])
    var takenOut: [URL] { cleaned.withLock { $0 } }
    /// The first part of `takeOut` works, and then it fails.
    private let failsLate: Bool
    func alsoChanged(byTakingOutOf file: URL) -> URL? { file == files.first && files.count > 1 ? files[1] : nil }
    func takeOut(of file: URL) throws {
        if fails { throw Failed() }
        if failsLate {
            cleaned.withLock { $0.append(file) }
            state.withLock { $0.status = .notConnected }
            throw Failed()
        }
        cleaned.withLock { $0.append(file) }
        state.withLock { $0.status = .notConnected }
    }
    let created: CreatedSince
    func createdSince(_ file: URL, _ current: Data) -> CreatedSince { file == files.first ? created : .nothingOurs }
    /// Only its first file holds the connection.
    func effect(ofRestoring data: Data?, to file: URL, replacing current: Data?) -> RestoreEffect? {
        guard status == .connected, file == files.first else { return nil }
        return data == Data("{ broken".utf8) ? .cannotBeRead : .isFromBeforeConnecting
    }
    var hasOldCopies: Bool { !oldCopies.isEmpty }
    func deleteOldCopies(alsoUnreadable: Bool) throws { copies.withLock { $0 = false } }
    func connect() throws {
        if fails { throw Failed() }
        state.withLock { $0 = (afterwards, $0.timesConnected + 1) }
    }
    func remove() throws {
        if fails { throw Failed() }
        state.withLock { if $0.status != .notFound { $0.status = .notConnected } }
    }
}

/// Keeps what it got in memory.
final class FakeBackup: SettingsBackup {
    private let state = OSAllocatedUnfairLock<[BackupItem]>(initialState: [])
    private let fails: Bool
    private let lastPlace = OSAllocatedUnfairLock<URL?>(initialState: nil)
    var items: [BackupItem] { state.withLock { $0 } }
    var place: URL? { lastPlace.withLock { $0 } }

    private let content: BackupContent?

    init(fails: Bool = false, content: BackupContent? = nil) {
        self.fails = fails
        self.content = content
    }

    func open(_ place: URL, password: String) throws -> BackupContent {
        guard password == "password", let content else { throw FakeSetup.Failed() }
        return content
    }

    func save(_ items: [BackupItem], kind: BackupKind, password: String, to place: URL, replacing: Bool) throws {
        if fails { throw FakeSetup.Failed() }
        state.withLock { $0 += items }
        lastPlace.withLock { $0 = place }
    }
}

extension SetupModel {
    convenience init(setups: @autoclosure @escaping @Sendable () -> [any ServiceSetup]) {
        self.init(setups: setups(), backup: FakeBackup())
    }
}

@MainActor
@Suite(.serialized) struct SetupTests {
    private func words(_ model: SetupModel, _ service: ServiceID) -> String? {
        model.rows.first { $0.id == service }?.words
    }

    @Test func nothingChangesBeforeTheUserAgrees() async {
        let claude = FakeSetup(.claudeCode, .notConnected, places: [.terminal, .desktopApp])
        let codex = FakeSetup(.codex, .notConnected, afterwards: .needsApproval)
        let antigravity = FakeSetup(.antigravity, .notFound, places: [])
        let setups = [claude, codex, antigravity]
        let model = SetupModel(setups: setups)
        #expect(words(model, .codex) == "Looking…")
        model.page = .connect
        await model.look()
        #expect(setups.allSatisfy { $0.timesConnected == 0 })
        #expect(words(model, .claudeCode) == "Found in the terminal and the desktop app")
        #expect(words(model, .codex) == "Found in the terminal. Codex will ask you to approve this once")
        #expect(words(model, .antigravity) == "Not found on this Mac")
        #expect(model.connectTitle == "Connect 2 agents")
        #expect(!model.isDone)

        model.choose(.claudeCode, false)
        #expect(model.connectTitle == "Connect 1 agent")
        // Looking again keeps the choice.
        await model.look()
        #expect(model.chosen.map(\.id) == [.codex])

        await model.connect()
        #expect(setups.map(\.timesConnected) == [0, 1, 0])
        #expect(words(model, .codex)?.contains("approve the new hooks") == true)
        #expect(!model.isDone)

        model.choose(.claudeCode, true)
        await model.connect()
        #expect(setups.map(\.timesConnected) == [1, 1, 0])
        #expect(words(model, .claudeCode) == "Connected")
        #expect(model.isDone)
    }

    @Test func saysWhatIsAddedAndWhere() async throws {
        let model = SetupModel(setups: [
            FakeSetup(.claudeCode, .notConnected, files: ["/a/settings.json", "/b/settings.json"]),
            FakeSetup(.codex, .notConnected), FakeSetup(.antigravity, .connected),
        ])
        #expect(model.rows.allSatisfy { $0.additions == nil })
        await model.look()
        let claude = try #require(model.rows[0].additions)
        #expect(claude.contains("/a/settings.json") && claude.contains("/b/settings.json"))
        #expect(claude.contains("status line"))
        #expect(model.rows[1].additions == "We add hooks to /tmp/settings.json.")
        #expect(model.rows[2].additions == nil)
    }

    @Test func nothingIsConnectedWithoutTheBackup() async {
        let place = URL(filePath: "/tmp/backup.dmg")
        let claude = FakeSetup(.claudeCode, .notConnected)
        let broken = SetupModel(setups: [claude], backup: FakeBackup(fails: true))
        await broken.look()
        await broken.prepare()
        #expect(broken.page == .backup && claude.timesConnected == 0)
        await broken.connect(withBackup: "password", at: place)
        #expect(broken.page == .backup && claude.timesConnected == 0)
        #expect(broken.backupProblem == "Cannot read the file.")

        let backup = FakeBackup()
        let model = SetupModel(setups: [claude, FakeSetup(.codex, .notConnected)], backup: backup)
        await model.look()
        model.choose(.codex, false)
        await model.connect(withBackup: "password", at: place)
        #expect(backup.items.count == 1)
        #expect(claude.timesConnected == 1)
        #expect(model.page == .done && model.savedBackup == place)
        #expect(model.outcome.title == "Claude Code is connected" && model.outcome.backup == place)
    }

    @Test func setupPopulatesAfterDiscovery() async {
        let available = OSAllocatedUnfairLock(initialState: [FakeSetup]())
        let model = SetupModel(setups: available.withLock { $0 })
        await model.look()
        #expect(model.rows.isEmpty && model.chosen.isEmpty)
        available.withLock { $0 = [FakeSetup(.codex, .notConnected)] }
        await model.look()
        #expect(model.rows.count == 1 && model.rows.first?.canConnect == true)
    }

    @Test func justReadingTheGuideDoesNotReportAMistake() async {
        let model = SetupModel(setups: [FakeSetup(.codex, .notConnected)])
        await model.look()
        model.startByHand()
        await model.findSteps(.codex)
        await model.leaveByHand()
        await model.look()
        #expect(model.page == .connect && model.handProblems.isEmpty)
        #expect(model.rows.first?.handProblem == nil)
    }

    @Test func backShowsTheFirstManualMistakeAndRepairClearsIt() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let claude = FakeSetup(
            .claudeCode, .notConnected, files: [file.path], remark: SetupRemark("Missing end", stopsNews: false), clearsRemark: true)
        let model = SetupModel(setups: [claude])
        await model.look()
        model.startByHand()
        await model.findSteps(.claudeCode)
        try Data("{".utf8).write(to: file)
        await model.leaveByHand()
        #expect(model.page == .connect)
        #expect(words(model, .claudeCode) == "A comma is missing.")
        await model.connect()
        #expect(model.rows[0].isReady && words(model, .claudeCode) == "Connected")
    }

    @Test func backChecksOnceAndRefreshSeesTheManualRepair() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let claude = FakeSetup(.claudeCode, .notConnected, files: [file.path])
        let model = SetupModel(setups: [claude])
        await model.look()
        model.startByHand()
        await model.findSteps(.claudeCode)
        try Data("{".utf8).write(to: file)
        async let first: Void = model.leaveByHand()
        async let second: Void = model.leaveByHand()
        _ = await (first, second)
        #expect(!model.isLeavingByHand && model.page == .connect)
        #expect(model.rows[0].handProblem != nil)
        _ = try? claude.checkByHand(nil)
        await model.look()
        #expect(model.rows[0].isReady && model.rows[0].handProblem == nil)
    }

    @Test func retryShowsCurrentStateInsteadOfTheOldFailure() async {
        let model = SetupModel(setups: [FakeSetup(.codex, .notConnected, fails: true)])
        await model.look()
        await model.connect()
        await model.look()
        #expect(model.rows[0].problem != nil)
        model.page = .connect
        await model.look()
        #expect(model.rows[0].problem == nil && model.rows[0].canConnect)
    }

    @Test func anExternalRepairClearsAFailedConnection() async {
        let broken = FakeSetup(.codex, .notConnected, fails: true)
        let model = SetupModel(setups: [broken])
        await model.look()
        await model.connect()
        #expect(model.rows[0].problem != nil)
        _ = try? broken.checkByHand(nil)
        _ = try? broken.checkByHand(nil)
        await model.look()
        #expect(model.rows[0].isReady)
    }

    @Test func connectsByHand() async throws {
        let codex = FakeSetup(.codex, .notConnected, afterwards: .needsApproval)
        let model = SetupModel(setups: [FakeSetup(.claudeCode, .connected), codex])
        await model.look()
        model.startByHand()
        #expect(model.page == .byHand && model.byHand == [.codex])
        await model.checkByHand(.codex)
        #expect(model.handProblems[.codex] == ["A comma is missing."])
        #expect(try model.handGuides[.codex]?.get().isBlocked == true)
        await model.checkByHand(.codex)
        #expect(try model.handGuides[.codex]?.get().isBlocked == false)
        #expect(model.handProblems[.codex] == [])
        #expect(model.byHand == [.codex] && codex.timesConnected == 0)
        #expect(words(model, .codex)?.contains("approve the new hooks") == true)
        #expect(model.page == .done && model.outcome.title == "One step left in Codex")
    }

    /// The files look complete, and only the check knows that something is wrong.
    @Test(arguments: [false, true])
    func backNeverCallsABrokenOneConnected(checksFirst: Bool) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let claude = FakeSetup(.claudeCode, .notConnected, files: [file.path], isWrongByHand: true)
        let model = SetupModel(setups: [claude])
        await model.look()
        model.startByHand()
        await model.findSteps(.claudeCode)
        try Data("{".utf8).write(to: file)
        if checksFirst { await model.checkByHand(.claudeCode) }
        await model.leaveByHand()
        #expect(model.page == .connect && model.rows[0].status == .connected)
        #expect(words(model, .claudeCode) == "The status line is broken.")
        #expect(!model.isDone && model.chosen.isEmpty)
        // The way back, with the steps from before the mistake.
        model.startByHand()
        #expect(model.byHand == [.claudeCode] && model.handGuides[.claudeCode] != nil)
    }

    @Test func saysWhatIsConnectedAndWhatIsLeft() async {
        let claude = FakeSetup(.claudeCode, .notConnected)
        let codex = FakeSetup(.codex, .notConnected, afterwards: .needsApproval)
        let broken = FakeSetup(.antigravity, .notConnected, fails: true)
        let model = SetupModel(setups: [claude, codex, broken])
        #expect(model.connectTitle == "Looking…")
        await model.look()
        for service in ServiceID.agentServices { model.choose(service, false) }
        #expect(model.connectTitle == "Choose an agent")

        model.choose(.claudeCode, true)
        await model.connectWithoutBackup()
        #expect(model.page == .done && model.outcome.hasWorked)
        #expect(model.outcome.title == "Claude Code is connected")
        #expect(model.titleToGoOn == "Connect more agents")

        // Only this one, and not what was connected before.
        model.choose(.codex, true)
        await model.connectWithoutBackup()
        #expect(model.outcome.title == "One step left in Codex")
        #expect(model.outcome.text.hasPrefix("Codex runs the new lines only after you approve"))
        #expect(model.outcome.needsApproval)
        #expect(model.outcome.rows.map(\.id) == [.codex])

        model.choose(.antigravity, true)
        await model.connectWithoutBackup()
        #expect(model.outcome.title == "Antigravity is not connected" && !model.outcome.hasWorked)
        #expect(model.outcome.rows.map(model.outcome.words) == ["Not connected. Cannot read the file."])
        #expect(model.titleToGoOn == "Try again")
    }

    @Test func saysBothWhenOnlySomeAreConnected() async {
        func outcome(codex status: SetupStatus) async -> SetupOutcome {
            let setups = [
                FakeSetup(.claudeCode, .notConnected), FakeSetup(.codex, .notConnected, afterwards: status),
                FakeSetup(.antigravity, .notConnected, fails: true),
            ]
            let model = SetupModel(setups: setups)
            await model.look()
            await model.connect()
            return model.outcome
        }
        let connected = await outcome(codex: .connected)
        #expect(connected.title == "Claude Code and Codex are connected, Antigravity is not")
        let waiting = await outcome(codex: .needsApproval)
        #expect(waiting.title == "One step left in Codex")
        #expect(waiting.text.hasSuffix("Claude Code is connected. Antigravity is not connected."))
    }

    @Test func aRemarkIsNeverCalledDone() async {
        func model(_ remark: SetupRemark) async -> SetupModel {
            let setups = [FakeSetup(.claudeCode, .notConnected, remark: remark)]
            let model = SetupModel(setups: setups)
            await model.look()
            await model.connect()
            return model
        }
        let off = await model(SetupRemark("Connected, but all hooks are off.", stopsNews: true))
        #expect(off.outcome.title == "One step left in Claude Code")
        #expect(off.outcome.text.contains("disableAllHooks") && !off.outcome.needsApproval)
        #expect(!off.rows[0].isReady && off.rows[0].hasStepLeft)
        #expect(off.outcome.words(off.rows[0]) == "Connected, but all hooks are off.")

        // Cars come, but it is not all well.
        let broken = await model(SetupRemark("Connected, but the status line cannot run.", stopsNews: false))
        #expect(broken.outcome.title == "Claude Code is connected")
        #expect(!broken.rows[0].isReady && !broken.rows[0].hasStepLeft)
    }

    @Test func afterRemovingThereIsNoReasonToPointAt() async {
        let model = SetupModel(setups: [FakeSetup(.codex, .notConnected)])
        await model.look()
        await model.connect()
        #expect(model.outcome.hasWorked)
        await model.removeAll()
        #expect(model.outcome.title == "Codex is not connected")
        #expect(model.outcome.text == "You can try again, or add the lines yourself.")
    }

    /// "Connect again…" is about the agents that a restore disconnected.
    @Test func connectAgainChoosesOnlyWhatWasLost() async {
        // A new window, which has not looked at the Mac yet.
        let setups = [ServiceID.claudeCode, .codex, .antigravity].map { FakeSetup($0, .notConnected) }
        let new = SetupModel(setups: setups)
        new.choose(only: [.codex])
        await new.look()
        #expect(new.chosen.map(\.id) == [.codex] && new.connectTitle == "Connect 1 agent")
        // The user can still add another one.
        new.choose(.claudeCode, true)
        await new.look()
        #expect(new.chosen.map(\.id) == [.claudeCode, .codex])
    }

    @Test func backFromConnectReturnsToSettingsOnlyWhenOpenedThere() throws {
        _ = NSApplication.shared
        var events: [String] = []
        let window = SetupWindow(
            setups: [], backup: FakeBackup(), watchDemo: {}, onClose: { events.append("close") })
        defer { window.close() }
        window.show()
        let model = try #require(window.model)
        model.page = .connect
        model.backFromConnect()
        #expect(model.page == .welcome && window.isOpen && events.isEmpty)

        window.showConnect(only: [.codex]) { events.append("settings") }
        model.backFromConnect()
        #expect(!window.isOpen)
        #expect(events == ["close", "settings"])
    }

    @Test func connectAgainAlsoWorksInAWindowThatWasOpen() async throws {
        _ = NSApplication.shared
        let claude = FakeSetup(.claudeCode, .notConnected), codex = FakeSetup(.codex, .connected)
        let window = SetupWindow(setups: [claude, codex], backup: FakeBackup(), watchDemo: {}, onClose: {})
        window.showConnect()
        defer { window.close() }
        let model = try #require(window.model)
        await model.look()
        #expect(model.chosen.map(\.id) == [.claudeCode])
        // The restore takes our lines out, and this window does not know it yet.
        try codex.restore(Data("old".utf8), to: codex.files[0], replacing: nil)
        window.showConnect(only: [.codex])
        #expect(window.model === model && model.page == .connect)
        for _ in 0..<50 where model.chosen.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.chosen.map(\.id) == [.codex] && model.connectTitle == "Connect 1 agent")
    }

    @Test func leadsBackToTheStepThatIsLeft() async {
        let setups = [FakeSetup(.claudeCode, .connected), FakeSetup(.codex, .needsApproval)]
        let model = SetupModel(setups: setups)
        await model.showStepsLeft()
        #expect(model.page == .done && model.outcome.rows.map(\.id) == [.codex])
        let done = SetupModel(setups: [FakeSetup(.codex, .connected)])
        await done.showStepsLeft()
        #expect(done.page == .connect)
    }

    @Test func finishingOpensThePanel() {
        _ = NSApplication.shared
        var events: [String] = []
        let window = SetupWindow(
            setups: [], backup: FakeBackup(), watchDemo: {}, openPanel: { events.append("panel") },
            onClose: { events.append("closed") })
        window.showConnect()
        window.finish()
        #expect(!window.isOpen)
        #expect(events == ["closed", "panel"])
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheOutcome(scheme: ColorScheme) async throws {
        let waiting = [FakeSetup(.codex, .notConnected, afterwards: .needsApproval)]
        let mixed = [
            FakeSetup(.claudeCode, .notConnected), FakeSetup(.codex, .notConnected, fails: true),
            FakeSetup(.antigravity, .notConnected),
        ]
        let failed = [FakeSetup(.claudeCode, .notConnected, fails: true)]
        // The highest page.
        let all = [
            FakeSetup(.claudeCode, .notConnected), FakeSetup(.codex, .notConnected, afterwards: .needsApproval),
            FakeSetup(.antigravity, .notConnected),
        ]
        for (setups, name) in [(waiting, "approve"), (mixed, "mixed"), (failed, "failed"), (all, "all")] {
            let model = SetupModel(setups: setups)
            await model.look()
            await model.connect(withBackup: "password", at: URL(filePath: "/tmp/backup.dmg"))
            let brightness = scheme == .dark ? "dark" : "light"
            for page in [SetupModel.Page.done, .connect] {
                model.page = page
                let view = SetupView(model: model, watchDemo: {}, close: {}).environment(\.colorScheme, scheme)
                try await saveWindowPicture(of: view, named: "setup-\(page)-\(name)-\(brightness)")
                // On a small screen, more of it scrolls.
                let small = SetupView(model: model, watchDemo: {}, close: {}, maxHeight: 500)
                let size = try #require(ImageRenderer(content: small).nsImage).size
                #expect(size == CGSize(width: 640, height: 500))
            }
        }
    }

    /// Without that ending, a double click does not open it.
    @Test(arguments: [
        ("backup", "backup.dmg"), ("backup 28.12", "backup 28.12.dmg"), ("mine.dmg", "mine.dmg"), ("a.DMG", "a.DMG"),
    ])
    func theBackupIsAlwaysADiskImage(typed: String, expected: String) async {
        let folder = URL(filePath: "/tmp", directoryHint: .isDirectory)
        let backup = FakeBackup()
        let model = SetupModel(setups: [FakeSetup(.codex, .notConnected)], backup: backup)
        await model.look()
        await model.connect(withBackup: "password", at: folder.appending(path: typed))
        #expect(backup.place?.lastPathComponent == expected)
        #expect(model.outcome.backup?.pathForPeople.hasSuffix("/" + expected) == true)
    }

    @Test func aConnectedAgentIsShownAgain() async {
        let codex = FakeSetup(.codex, .notConnected, afterwards: .needsApproval)
        let broken = FakeSetup(.claudeCode, .notConnected, fails: true)
        let model = SetupModel(setups: [broken, codex])
        var connected: [ServiceID] = []
        model.onConnect = { connected.append($0) }
        await model.look()
        #expect(model.rows.map(\.isConnected) == [false, false])
        await model.connect()
        #expect(connected == [.codex])
        #expect(model.rows.map(\.isConnected) == [false, true])
        await model.look()
        // Only connecting does it, so a later choice of the user stays.
        #expect(connected == [.codex])
        await model.removeAll()
        #expect(model.rows.map(\.isConnected) == [false, false] && !model.canRemove)
    }

    @Test func aNewFileNeedsNoBackup() async {
        let codex = FakeSetup(.codex, .notConnected, files: [])
        let model = SetupModel(setups: [codex])
        await model.look()
        await model.prepare()
        #expect(codex.timesConnected == 1 && model.page == .done)
        #expect(model.outcome.backup == nil && model.titleToGoOn == nil)
    }

    @Test func oldCopiesGoOnlyWhenTheyAreProtected() async {
        let place = URL(filePath: "/tmp/backup.dmg")
        let claude = FakeSetup(.claudeCode, .connected, hasOldCopies: true)
        let broken = SetupModel(setups: [claude], backup: FakeBackup(fails: true))
        await broken.look()
        #expect(await !broken.protectOldCopies(with: "password", at: place))
        #expect(broken.hasOldCopies && !claude.oldCopies.isEmpty)

        let backup = FakeBackup()
        let model = SetupModel(setups: [claude], backup: backup)
        await model.look()
        #expect(await model.protectOldCopies(with: "password", at: place))
        #expect(backup.items.map(\.data) == [Data("old".utf8)])
        #expect(!model.hasOldCopies && claude.oldCopies.isEmpty)
    }

    @Test func aPasswordIsTypedTwice() {
        #expect(BackupPassword.problem("short", again: "short") != nil)
        #expect(BackupPassword.problem("long enough", again: "long enougH") != nil)
        #expect(BackupPassword.problem("long enough", again: "long enough") == nil)
    }

    @Test func oneThatFailsSaysSoAndDoesNotStopTheOthers() async {
        let broken = FakeSetup(.claudeCode, .notConnected, fails: true)
        let codex = FakeSetup(.codex, .notConnected)
        let model = SetupModel(setups: [broken, codex])
        await model.look()
        await model.connect()
        #expect(words(model, .claudeCode) == "Cannot read the file.")
        #expect(codex.timesConnected == 1)
        #expect(!model.isDone)
    }

    @Test func backupListsOnlyChosenServices() async {
        let model = SetupModel(setups: [
            FakeSetup(.codex, .notConnected, files: ["/tmp/hooks.json", "/tmp/config.toml"]),
            FakeSetup(.claudeCode, .notConnected),
        ])
        await model.look()
        model.choose(.claudeCode, false)
        #expect(model.backupFiles.contains("hooks.json") && model.backupFiles.contains("config.toml"))
        #expect(!model.backupFiles.contains("settings.json"))
        #expect(model.backupFiles.contains("hook approvals"))
        model.choose(.codex, false)
        model.choose(.claudeCode, true)
        #expect(!model.backupFiles.contains("config.toml"))
    }

    @Test(arguments: [Set<SetupPlace>([.desktopApp]), [.terminal], [.terminal, .desktopApp]])
    func installedWithoutSettings(places: Set<SetupPlace>) async {
        let model = SetupModel(setups: [FakeSetup(.antigravity, .notFound, places: places)])
        await model.look()
        let expected = places == [.desktopApp]
            ? "Desktop app found. No agent settings yet." : "No settings yet. Start the agent once."
        #expect(words(model, .antigravity) == expected)
        #expect(model.rows[0].connectionWords == words(model, .antigravity))
        #expect(model.chosen.isEmpty)
        #expect(!model.isDone)
    }

    /// Like the real setups, which know only the files from when they were made.
    @Test func lookingAgainFindsWhatCameAndWentMeanwhile() async throws {
        let folder = URL.temporaryDirectory.appending(path: "race-setup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let claude = FakeSetup(.claudeCode, .notConnected)
        @Sendable func setups() -> [any ServiceSetup] {
            let isThere = FileManager.default.fileExists(atPath: folder.path())
            return [claude, FakeSetup(.codex, isThere ? .notConnected : .notFound)]
        }
        let model = SetupModel(setups: setups())
        await model.look()
        #expect(model.chosen.map(\.id) == [.claudeCode])
        model.choose(.claudeCode, false)

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await model.look()
        #expect(model.chosen.map(\.id) == [.codex])
        let codex = try #require(model.chosen.first?.setup as? FakeSetup)

        // Gone again, so nothing may bring it back.
        try FileManager.default.removeItem(at: folder)
        await model.look()
        #expect(model.chosen.isEmpty)
        await model.connect()
        #expect(codex.timesConnected == 0 && claude.timesConnected == 0)
    }

    @Test func closingTheWindowEndsTheFirstStart() {
        _ = NSApplication.shared
        var timesClosed = 0
        let window = SetupWindow(setups: [], backup: FakeBackup(), watchDemo: {}, onClose: { timesClosed += 1 })
        window.show()
        #expect(window.isOpen)
        window.close()
        #expect(!window.isOpen)
        #expect(timesClosed == 1)
    }

    /// Once it grew with its text, and that may have stopped the whole app.
    @Test func theWindowKeepsItsSize() async throws {
        _ = NSApplication.shared
        let setups = [ServiceID.claudeCode, .codex, .antigravity].map { FakeSetup($0, .notConnected) }
        let setupWindow = SetupWindow(setups: setups, backup: FakeBackup(), watchDemo: {}, onClose: {})
        setupWindow.show()
        defer { setupWindow.close() }
        let content = try #require(setupWindow.window?.contentView)
        let size = CGSize(width: 640, height: min(SetupView.height, SetupWindow.roomOnScreen))
        #expect(content.frame.size == size)
        // Another page, and its rows grow once the app has looked for the agents.
        setupWindow.showConnect()
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(50))
            #expect(content.frame.size == size)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsThePages(scheme: ColorScheme) async throws {
        // Made once, because the model asks for them each time it looks.
        let setups = [
            FakeSetup(.claudeCode, .notConnected, places: [.terminal, .desktopApp]),
            FakeSetup(.codex, .notConnected), FakeSetup(.antigravity, .notFound, places: []),
        ]
        let model = SetupModel(setups: setups)
        await model.look()
        let name = scheme == .dark ? "dark" : "light"
        for page in [SetupModel.Page.welcome, .connect, .backup, .byHand] {
            if page == .byHand {
                model.startByHand()
                await model.checkByHand(.claudeCode)
                await model.findSteps(.claudeCode)
            }
            model.page = page
            let view = SetupView(model: model, watchDemo: {}, close: {}).environment(\.colorScheme, scheme)
            let size = try #require(ImageRenderer(content: view).nsImage).size
            #expect(size == CGSize(width: 640, height: SetupView.height))
            try await saveWindowPicture(of: view, named: "setup-\(page)-\(name)")
        }
        var change = try #require(FakeSetup(.codex, .notConnected).changes().first)
        for (kind, replaced) in [("changes", []), ("repair", ["SessionStart", "Stop"])] {
            change.replacedHooks = replaced
            try savePicture(
                of: ChangedFile(change: change).padding().frame(width: 580).background(Look.calm.palette.card)
                    .environment(\.colorScheme, scheme),
                named: "setup-\(kind)-\(name)")
        }
    }
}
