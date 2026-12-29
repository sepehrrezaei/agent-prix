import Foundation
import RaceCore
import SwiftUI
import Testing
@testable import RaceScreens

@MainActor
@Suite struct RestoreTests {
    private let hooks = URL(filePath: "/tmp/codex/hooks.json")
    private let config = URL(filePath: "/tmp/codex/config.toml")
    private let place = URL(filePath: "/tmp/backup.dmg")

    private func content(_ items: [BackupItem], isFromHere: Bool = true) -> BackupContent {
        BackupContent(kind: .beforeChange, date: .now, isFromHere: isFromHere, items: items)
    }

    private func item(_ service: ServiceID, _ file: URL, _ text: String?) -> BackupItem {
        BackupItem(service: service, file: file, data: text.map { Data($0.utf8) })
    }

    private func codex(fails: Bool = false) -> FakeSetup {
        FakeSetup(.codex, .connected, fails: fails, files: [hooks.path(), config.path()])
    }

    @Test func aPlaceFromTheBackupIsNotTrusted() {
        let other = URL(filePath: "/tmp/codex/../zshrc")
        let known = [item(.codex, hooks, "own"), item(.codex, config, nil)]
        let items = RestoreItem.items(
            in: content([
                item(.codex, hooks, "old"), item(.codex, hooks, "twice"), item(.codex, config, "old"),
                item(.codex, other, "bad"), item(.claudeCode, hooks, "bad"),
            ]), known: known) { _ in .onlyOurs }
        #expect(items.map(\.state) == [.differs, .missingNow, .unknownPlace])
        #expect(items.map(\.canRestore) == [true, true, false])
        let same = RestoreItem.items(
            in: content([item(.codex, hooks, "own"), item(.codex, config, nil)]), known: known) { _ in .onlyOurs }
        #expect(same.map(\.state) == [.same, .notInBackup] && !same.contains(where: \.canRestore))
    }

    @Test func replacesOnlyWhatTheUserChose() async throws {
        let codex = codex()
        let backup = FakeBackup(content: content([item(.codex, hooks, "old"), item(.codex, config, "old")]))
        let setup = SetupModel(setups: [codex], backup: backup)
        await setup.look()
        let model = setup.makeRestore()
        await model.open(place, password: "wrong")
        #expect(model.step == .open && model.problem != nil)
        await model.open(place, password: "password")
        #expect(model.step == .choose && model.chosen.isEmpty && model.problem == nil)
        #expect(codex.restored.isEmpty)

        model.choose(model.items[0], true)
        #expect(model.canBackUp && model.agents == [.codex])
        await model.restore(withBackup: "password", at: place)
        #expect(codex.restored == [hooks: Data("old".utf8)])
        // The new backup has what was replaced.
        #expect(backup.items == [item(.codex, hooks, "own")])
        #expect(model.step == .done && model.results.map(\.problem) == [nil])
        #expect(model.newBackup == place && model.items.isEmpty)
        // It is the state of the file that came back.
        #expect(setup.rows.first?.connectionWords == "Not connected")
    }

    /// A person could once restore only the other file, and our hooks stayed.
    @Test func aFileThatWasNotThereCanBeTakenBackToo() async throws {
        let codex = codex()
        let backup = FakeBackup(content: content([item(.codex, hooks, nil), item(.codex, config, "old")]))
        let setup = SetupModel(setups: [codex], backup: backup)
        await setup.look()
        let model = setup.makeRestore()
        await model.open(place, password: "password")
        let created = try #require(model.items.first)
        #expect(created.canRestore && created.words.contains("restoring deletes the file"))
        // Its box is empty, so the page has to say it.
        #expect(created.warning == "This also takes your approval of these lines out of /tmp/codex/config.toml. "
            + "After restoring, Codex is not connected. You can then connect it again.")
        model.choose(created, true)
        #expect(!model.replacesFiles && model.canBackUp)
        await model.restore(withBackup: "password", at: place)
        #expect(codex.takenOut == [hooks] && codex.restored.isEmpty)
        // Our approvals go out of the other file, so the new backup has that one too.
        #expect(backup.items == [item(.codex, hooks, "own"), item(.codex, config, "own")])
        #expect(model.results.map(\.problem) == [nil] && model.results.map(\.tookOutOnly) == [true])
        #expect(setup.rows.first.map(model.canConnectAgain) == true)
    }

    @Test func bothFilesOfCodexGoBackInOneStep() async {
        let codex = codex()
        let backup = FakeBackup(content: content([item(.codex, hooks, nil), item(.codex, config, "old")]))
        let model = SetupModel(setups: [codex], backup: backup).makeRestore()
        await model.open(place, password: "password")
        for item in model.items { model.choose(item, true) }
        #expect(model.replacesFiles)
        await model.restoreWithoutBackup()
        #expect(model.results.map(\.problem) == [nil, nil] && model.results.map(\.file) == [hooks, config])
        #expect(codex.restored == [config: Data("old".utf8)] && codex.takenOut == [hooks])
    }

    /// Such as when the user built our status line into a command of their own.
    @Test func aPartThatIsOutIsNeverCalledNothing() async throws {
        for isPartlyOut in [true, false] {
            let claude = FakeSetup(.claudeCode, .connected, fails: !isPartlyOut, failsLate: isPartlyOut)
            let backup = FakeBackup(content: content([item(.claudeCode, claude.files[0], nil)]))
            let setup = SetupModel(setups: [claude], backup: backup)
            await setup.look()
            let model = setup.makeRestore()
            await model.open(place, password: "password")
            model.choose(model.items[0], true)
            await model.restoreWithoutBackup()
            #expect(model.ending == (isPartlyOut ? "Not everything was taken out" : "Nothing was restored"))
            #expect(model.hasChangedFiles == isPartlyOut && !model.hasCopies)
            #expect(model.results.map { $0.words.hasPrefix("Only a part") } == [isPartlyOut])
            #expect(setup.rows.first?.connectionWords == (isPartlyOut ? "Not connected" : "Connected"))
            if isPartlyOut {
                try await saveWindowPicture(of: RestoreSheet(model: model, setup: setup), named: "restore-part")
            }
        }
    }

    @Test func saysWhatHappensToAFileThatWasNotThere() async throws {
        for (created, words, canRestore) in [
            (CreatedSince.alsoOthers, "takes out only what Agent Prix added", true),
            (.nothingOurs, "stays as it is", false), (.cannotBeRead, "cannot tell what it added", false),
        ] {
            let codex = FakeSetup(.codex, .connected, files: [hooks.path(), config.path()], created: created)
            let backup = FakeBackup(content: content([item(.codex, hooks, nil), item(.codex, config, "own")]))
            let model = SetupModel(setups: [codex], backup: backup).makeRestore()
            await model.open(place, password: "password")
            #expect(model.items[0].words.contains(words) && model.items[0].canRestore == canRestore)
            #expect((model.reasonForNothing == nil) == canRestore)
        }
    }

    @Test func saysThatTheRestoreTakesTheConnectionOut() async throws {
        let codex = codex()
        let backup = FakeBackup(content: content([item(.codex, hooks, "old"), item(.codex, config, "old")]))
        let setup = SetupModel(setups: [codex], backup: backup)
        await setup.look()
        let model = setup.makeRestore()
        await model.open(place, password: "password")
        // Before anything is chosen, and only where it is true.
        #expect(model.items[0].warning?.contains("from before you connected Codex") == true)
        #expect(model.items[1].warning == nil)

        model.choose(model.items[0], true)
        await model.restoreWithoutBackup()
        let row = try #require(setup.rows.first)
        #expect(model.connectionWords(row) == "Not connected, because the backup is from before you connected it")
        #expect(model.canConnectAgain(row))
        // The user did it, while the page was still open.
        setup.choose(.codex, true)
        await setup.connect()
        let connected = try #require(setup.rows.first)
        #expect(model.connectionWords(connected) == "Connected" && !model.canConnectAgain(connected))
    }

    /// One file fails, and the other one takes its connection out.
    @Test func aFailedRestoreTakesNoConnectionOut() async throws {
        let claude = FakeSetup(.claudeCode, .connected), broken = codex(fails: true)
        let backup = FakeBackup(content: content(
            [item(.codex, hooks, "old"), item(.claudeCode, claude.files[0], "old")]))
        let setup = SetupModel(setups: [claude, broken], backup: backup)
        await setup.look()
        let model = setup.makeRestore()
        await model.open(place, password: "password")
        for item in model.items { model.choose(item, true) }
        await model.restoreWithoutBackup()
        #expect(model.effects == [.claudeCode: .isFromBeforeConnecting])
        #expect(setup.rows.filter { model.canConnectAgain($0) }.map(\.id) == [.claudeCode])
        try await saveWindowPicture(of: RestoreSheet(model: model, setup: setup), named: "restore-partly")
    }

    /// Connecting would fail, so the page must not offer it.
    @Test func doesNotOfferToConnectAFileThatNobodyCanRead() async throws {
        let codex = codex()
        let backup = FakeBackup(content: content([item(.codex, hooks, "{ broken")]))
        let setup = SetupModel(setups: [codex], backup: backup)
        await setup.look()
        let model = setup.makeRestore()
        await model.open(place, password: "password")
        #expect(model.items[0].warning?.contains("cannot read this copy") == true)
        #expect(!model.items[0].words.contains("cannot read"))
        model.choose(model.items[0], true)
        await model.restoreWithoutBackup()
        let row = try #require(setup.rows.first)
        #expect(model.connectionWords(row).contains("cannot read the restored file") && !model.canConnectAgain(row))
    }

    @Test func saysWhyThereIsNothingToRestore() async throws {
        let codex = codex()
        let other = URL(filePath: "/tmp/other.json")
        for (items, words) in [
            ([item(.codex, hooks, "own"), item(.codex, config, "own")], "already the same"),
            ([item(.codex, hooks, "own"), item(.codex, config, nil)], "nothing that this app added"),
            ([item(.codex, other, "own"), item(.codex, config, "own")], "can’t restore"),
        ] {
            let setup = SetupModel(setups: [codex], backup: FakeBackup(content: content(items)))
            let model = setup.makeRestore()
            await model.open(place, password: "password")
            #expect(model.reasonForNothing?.contains(words) == true)
            if words == "already the same" {
                try await saveWindowPicture(of: RestoreSheet(model: model, setup: setup), named: "restore-nothing")
            }
        }
        let one = content([item(.codex, hooks, "own"), item(.codex, config, "old")])
        let model = SetupModel(setups: [codex], backup: FakeBackup(content: one)).makeRestore()
        await model.open(place, password: "password")
        #expect(model.reasonForNothing == nil)
    }

    @Test func replacesNothingWithoutTheNewBackup() async throws {
        let codex = codex()
        let backup = FakeBackup(fails: true, content: content([item(.codex, hooks, "old")]))
        let model = SetupModel(setups: [codex], backup: backup).makeRestore()
        await model.open(place, password: "password")
        model.choose(model.items[0], true)
        await model.restore(withBackup: "password", at: place)
        #expect(codex.restored.isEmpty && model.step == .choose && model.problem != nil)
        await model.restoreWithoutBackup()
        #expect(codex.restored.count == 1 && model.step == .done && model.newBackup == nil)
    }

    /// Looking at the Mac again can take seconds.
    @Test func theLastPageComesAtOnce() async {
        let codex = codex()
        let backup = FakeBackup(content: content([item(.codex, hooks, "old")]))
        let seen = Seen()
        let model = RestoreModel(setups: { return [codex] }, backup: backup) { _ in
            if let model = seen.model { seen.steps.append(model.step) }
        }
        seen.model = model
        await model.open(place, password: "password")
        model.choose(model.items[0], true)
        await model.restoreWithoutBackup()
        #expect(seen.steps == [.done] && !model.isBusy)
    }

    @MainActor private final class Seen {
        weak var model: RestoreModel?
        var steps: [RestoreModel.Step] = []
    }

    @Test func saysWhenTheSavedFileMayBeDamaged() {
        let known = [item(.codex, hooks, "now"), item(.codex, config, "now")]
        let items = RestoreItem.items(
            in: content([item(.codex, hooks, "{ broken"), item(.codex, config, "a = 1")]), known: known
        ) { _ in .cannotBeRead }
        #expect(items.map(\.looksDamaged) == [true, false] && items.map(\.canRestore) == [true, true])
        let good = RestoreItem.items(in: content([item(.codex, hooks, "{}")]), known: known) { _ in .cannotBeRead }
        #expect(good.map(\.looksDamaged) == [false])
    }

    @Test func neverReplacesTheBackupThatIsOpen() async throws {
        let place = URL.temporaryDirectory.appending(path: "race-open-\(UUID().uuidString).dmg")
        try Data("backup".utf8).write(to: place)
        defer { try? FileManager.default.removeItem(at: place) }
        let codex = codex()
        let backup = FakeBackup(content: content([item(.codex, hooks, "old"), item(.codex, config, "old")]))
        let model = SetupModel(setups: [codex], backup: backup).makeRestore()
        await model.open(place, password: "password")
        model.choose(model.items[0], true)
        await model.restore(withBackup: "password", at: place)
        #expect(backup.items.isEmpty && codex.restored.isEmpty && model.step == .choose)
        #expect(model.problem?.contains("choose another name") == true)
    }

    @Test func aFileIsReplacedOnlyWhenTheMacHasAsked() throws {
        let chosen = URL.temporaryDirectory.appending(path: "race-place-\(UUID().uuidString)")
        #expect(!BackupPlace(chosen: chosen.asDiskImage).isReplacing)
        try Data("other".utf8).write(to: chosen.asDiskImage)
        defer { try? FileManager.default.removeItem(at: chosen.asDiskImage) }
        #expect(BackupPlace(chosen: chosen.asDiskImage).isReplacing)
        // The Mac asked about the name without the ending.
        let other = BackupPlace(chosen: chosen)
        #expect(other.url == chosen.asDiskImage && !other.isReplacing)
    }

    @Test func aNewBackupHasANameOfItsOwn() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let date = Date(timeIntervalSince1970: 1_800_014_400)
        let name = BackupName.suggested(at: date, in: zone)
        #expect(name == "Agent Prix backup 2027-01-15 at 12.00.00.dmg")
        #expect(BackupName.suggested(at: date + 1, in: zone) != name)
    }

    @Test func oneThatCannotBeRestoredIsNamed() async {
        let claude = FakeSetup(.claudeCode, .connected), broken = codex(fails: true)
        let settings = claude.files[0]
        let backup = FakeBackup(content: content([item(.codex, hooks, "old"), item(.claudeCode, settings, "old")]))
        let model = SetupModel(setups: [claude, broken], backup: backup).makeRestore()
        await model.open(place, password: "password")
        for item in model.items { model.choose(item, true) }
        await model.restoreWithoutBackup()
        #expect(model.results.map(\.file) == [hooks, settings])
        #expect(model.results.map(\.problem) == ["Cannot read the file.", nil])
        #expect(claude.restored.count == 1 && broken.restored.isEmpty)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheRestore(scheme: ColorScheme) async throws {
        let codex = codex(), claude = FakeSetup(.claudeCode, .connected)
        let antigravity = FakeSetup(.antigravity, .connected, files: ["/tmp/a/hooks.json"])
        let backup = FakeBackup(content: content(
            [
                item(.claudeCode, claude.files[0], "old"), item(.codex, hooks, "old"), item(.codex, config, nil),
                item(.antigravity, antigravity.files[0], nil),
                item(.claudeCode, URL(filePath: "/tmp/other/settings.json"), "old"),
            ], isFromHere: false))
        let setup = SetupModel(setups: [claude, codex, antigravity], backup: backup)
        await setup.look()
        let model = setup.makeRestore()
        func draw(_ step: String) async throws {
            let view = RestoreSheet(model: model, setup: setup).environment(\.colorScheme, scheme)
            let size = try #require(ImageRenderer(content: view).nsImage).size
            // The same for each step, because a sheet that grows is drawn wrong.
            #expect(size == RestoreSheet.size)
            let small = RestoreSheet(model: model, setup: setup, maxHeight: 500)
            #expect(try #require(ImageRenderer(content: small).nsImage).size.height == 500)
            try await saveWindowPicture(of: view, named: "restore-\(step)-\(scheme == .dark ? "dark" : "light")")
        }
        try await draw("open")
        await model.open(place, password: "password")
        try await draw("choose")
        for item in model.items { model.choose(item, true) }
        #expect(model.agents.count == 3 && model.chosen.count == 3)
        try await draw("chosen")
        await model.restoreWithoutBackup()
        try await draw("done")
    }
}
