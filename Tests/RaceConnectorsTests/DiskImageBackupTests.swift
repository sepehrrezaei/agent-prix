import Foundation
import RaceCore
import Testing
@testable import RaceConnectors

/// Makes real disk images, in a folder of its own.
@Suite(.serialized) final class DiskImageBackupTests {
    private let folder: URL
    private let files = FileManager.default
    private var place: URL { folder.appending(path: "my backup.dmg") }

    init() throws {
        folder = URL.temporaryDirectory.appending(path: "race-image-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: folder.appending(path: "work"), withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func item(_ text: String) -> BackupItem {
        BackupItem(service: .codex, file: URL(filePath: "/a/b.json"), data: Data(text.utf8))
    }

    private func save(_ items: [BackupItem], password: String, replacing: Bool = false) throws {
        var backup = DiskImageBackup()
        backup.workFolder = folder.appending(path: "work")
        try backup.save(items, kind: .beforeChange, password: password, to: place, replacing: replacing)
    }

    /// Runs the command as a person could, without our code. Returns its exit code.
    private func hdiutil(_ arguments: [String], typing password: String = "") throws -> Int32 {
        try run("/usr/bin/hdiutil", arguments, typing: password)
    }

    private func run(_ tool: String, _ arguments: [String], typing password: String) throws -> Int32 {
        let process = Process(), input = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(password.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        return process.terminationStatus
    }

    @Test func onlyThePasswordOpensTheBackup() throws {
        let secret = "sk-very-secret-value"
        let items = [".claude", ".claude-work"].map {
            BackupItem(
                service: .claudeCode, file: URL.homeDirectory.appending(path: "\($0)/settings.json"),
                data: Data("\($0) \(secret)".utf8))
        }
        try save(items, password: "pässword \"1\"")
        #expect(try files.contentsOfDirectory(atPath: folder.appending(path: "work").path()).isEmpty)
        #expect(try Data(contentsOf: place).range(of: Data(secret.utf8)) == nil)
        let image = place.path(percentEncoded: false)
        #expect(try files.attributesOfItem(atPath: image)[.posixPermissions] as? Int == 0o400)

        let volume = folder.appending(path: "volume", directoryHint: .isDirectory)
        try files.createDirectory(at: volume, withIntermediateDirectories: true)
        let path = volume.path(percentEncoded: false)
        let attach = ["attach", image, "-stdinpass", "-nobrowse", "-noautoopen", "-mountpoint", path]
        #expect(try hdiutil(attach, typing: "wrong password") != 0)
        #expect(try hdiutil(attach, typing: "pässword \"1\"") == 0)
        defer { _ = try? hdiutil(["detach", path, "-force"]) }
        for (name, item) in zip(["Claude Code/settings.json", "Claude Code 2/settings.json"], items) {
            #expect(try Data(contentsOf: volume.appending(path: name)) == item.data)
        }
        let note = try String(contentsOf: volume.appending(path: "Read me.txt"), encoding: .utf8)
        #expect(note.contains("just before"))
        #expect(note.contains("~/.claude-work\n") && !note.contains(secret))
        let copy = volume.appending(path: "Claude Code/settings.json").path(percentEncoded: false)
        #expect(try files.attributesOfItem(atPath: copy)[.posixPermissions] as? Int == 0o600)
    }

    @Test func opensItsOwnBackupAndLeavesNothing() throws {
        let file = URL.homeDirectory.appending(path: ".claude-test/settings.json")
        let missing = BackupItem(service: .codex, file: URL(filePath: "/a/none.json"), data: nil)
        let items = [BackupItem(service: .claudeCode, file: file, data: Data("own".utf8)), item("codex"), missing]
        try save(items, password: "password")
        let before = try Data(contentsOf: place)
        var backup = DiskImageBackup()
        backup.workFolder = folder.appending(path: "work")
        #expect(throws: DiskImageBackup.Problem.cannotOpen) { try backup.open(self.place, password: "Password") }
        let content = try backup.open(place, password: "password")
        #expect(content.items == items && content.isFromHere)
        #expect(abs(content.date.timeIntervalSinceNow) < 120)
        #expect(try Data(contentsOf: place) == before)
        #expect(try files.contentsOfDirectory(atPath: folder.appending(path: "work").path()).isEmpty)
    }

    @Test func restoresAnOlderBackup() throws {
        var old = DiskImageBackup()
        old.workFolder = folder.appending(path: "work")
        old.usesDiskImages = false
        old.usesEject = false
        let items = [item("older")]
        try old.save(items, kind: .beforeChange, password: "older password", to: place, replacing: false)
        var current = DiskImageBackup()
        current.workFolder = old.workFolder
        #expect(try current.open(place, password: "older password").items == items)
    }

    @Test func refusesABackupWithoutAPassword() throws {
        let image = place.path(percentEncoded: false)
        #expect(try hdiutil(["create", "-size", "10m", "-fs", "HFS+", "-volname", "Agent Prix backup", image]) == 0)
        var backup = DiskImageBackup()
        backup.workFolder = folder.appending(path: "work")
        #expect(throws: DiskImageBackup.Problem.notProtected) { try backup.open(self.place, password: "password") }
        #expect(try files.contentsOfDirectory(atPath: folder.appending(path: "work").path()).isEmpty)
    }

    /// The app can be ended while the image is open.
    @Test func theNextStartCleansUp() throws {
        try save([item("own")], password: "password")
        let ended = Process()
        ended.executableURL = URL(filePath: "/usr/bin/true")
        try ended.run()
        ended.waitUntilExit()
        let work = folder.appending(path: "work")
        let left = work.appending(path: "\(DiskImageBackup.folderStart)\(ended.processIdentifier)-a")
        let running = work.appending(path: "\(DiskImageBackup.folderStart)1-b")
        let own = work.appending(path: "\(DiskImageBackup.folderStart)\(getpid())-c")
        let volume = left.appending(path: "volume", directoryHint: .isDirectory)
        for folder in [volume, running, own] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let image = left.appending(path: "backup.dmg").path(percentEncoded: false)
        try files.copyItem(atPath: place.path(percentEncoded: false), toPath: image)
        let path = volume.path(percentEncoded: false)
        #expect(try hdiutil(
            ["attach", image, "-stdinpass", "-nobrowse", "-noautoopen", "-mountpoint", path], typing: "password") == 0)
        #expect(try !files.contentsOfDirectory(atPath: path).isEmpty)

        var backup = DiskImageBackup()
        backup.workFolder = work
        backup.cleanUp()
        #expect(try files.contentsOfDirectory(atPath: work.path()) == [running.lastPathComponent])
        #expect(try hdiutil(["detach", path]) != 0)
    }

    @Test func saysWhatFailedInItsOwnWords() throws {
        let locked = folder.appending(path: "locked")
        try files.createDirectory(at: locked, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
        var backup = DiskImageBackup()
        backup.workFolder = folder.appending(path: "work")
        #expect(throws: DiskImageBackup.Problem.failed) {
            try backup.save(
                [item("")], kind: .beforeChange,
                password: "password", to: locked.appending(path: "mine.dmg"), replacing: false)
        }
        #expect(try files.contentsOfDirectory(atPath: folder.appending(path: "work").path()).isEmpty)
        #expect(!files.fileExists(atPath: locked.appending(path: "mine.dmg").path()))
    }

    @Test func modernImagesWithLegacyDetach() throws {
        var backup = DiskImageBackup()
        guard backup.usesDiskImages else { return }
        backup.usesEject = false
        backup.workFolder = folder.appending(path: "work")
        let items = [item("mixed")]
        try backup.save(items, kind: .beforeChange, password: "password", to: place, replacing: false)
        #expect(try backup.open(place, password: "password").items == items)
        #expect(try files.contentsOfDirectory(atPath: backup.workFolder.path()).isEmpty)
    }

    @Test(arguments: [false, true])
    func replacesAnOldBackupOnlyWhenTheUserAgreed(modern: Bool) throws {
        if modern && !DiskImageBackup().usesDiskImages { return }
        try save([item("old")], password: "password")
        let old = try Data(contentsOf: place)
        #expect(throws: DiskImageBackup.Problem.placeIsTaken) {
            try self.save([self.item("new")], password: "password")
        }
        #expect(try Data(contentsOf: place) == old)

        // Simulate an image already mounted outside the app.
        let volume = folder.appending(path: "volume", directoryHint: .isDirectory).path(percentEncoded: false)
        try files.createDirectory(atPath: volume, withIntermediateDirectories: true)
        let image = place.path(percentEncoded: false)
        let status = try modern
            ? run("/usr/sbin/diskutil", ["image", "attach", "--stdinpassphrase", "--nobrowse",
                                         "--mountPoint", volume, image], typing: "password")
            : hdiutil(["attach", image, "-stdinpass", "-nobrowse", "-noautoopen", "-mountpoint", volume],
                      typing: "password")
        try #require(status == 0)
        #expect(throws: DiskImageBackup.Problem.oldOneIsOpen) {
            try self.save([self.item("new")], password: "password", replacing: true)
        }
        #expect(try hdiutil(["detach", volume, "-force"]) == 0)
        #expect(try Data(contentsOf: place) == old)

        try save([item("new")], password: "other password", replacing: true)
        var backup = DiskImageBackup()
        backup.workFolder = folder.appending(path: "work")
        #expect(try backup.open(place, password: "other password").items == [item("new")])
        #expect(try files.contentsOfDirectory(atPath: folder.appending(path: "work").path()).isEmpty)
    }

    @Test func anEmptyBackupNeverReplacesAFullOne() throws {
        try Data("old".utf8).write(to: place)
        let missing = BackupItem(service: .codex, file: URL(filePath: "/tmp/none/hooks.json"), data: nil)
        for items in [[], [missing]] {
            #expect(throws: DiskImageBackup.Problem.nothingToSave) {
                try self.save(items, password: "password", replacing: true)
            }
        }
        #expect(try Data(contentsOf: place) == Data("old".utf8))
        try files.removeItem(at: place)
        #expect(throws: DiskImageBackup.Problem.nothingToSave) { try self.save([], password: "password") }
        #expect(!files.fileExists(atPath: place.path()))
    }

    /// A folder that is locked stands for all that can go wrong at the end.
    @Test func theOldBackupStaysIfTheNewOneFails() throws {
        let locked = folder.appending(path: "locked", directoryHint: .isDirectory)
        try files.createDirectory(at: locked, withIntermediateDirectories: true)
        let old = locked.appending(path: "old.dmg")
        try Data("old".utf8).write(to: old)
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path())
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path()) }
        var backup = DiskImageBackup()
        backup.workFolder = folder.appending(path: "work")
        #expect(throws: DiskImageBackup.Problem.failed) {
            try backup.save(
                [self.item("new")], kind: .beforeChange, password: "password", to: old, replacing: true)
        }
        #expect(try Data(contentsOf: old) == Data("old".utf8))
        #expect(try files.contentsOfDirectory(atPath: locked.path()) == ["old.dmg"])
    }

    @Test func neverWritesOverAFile() throws {
        try Data("mine".utf8).write(to: place)
        #expect(throws: DiskImageBackup.Problem.placeIsTaken) {
            try self.save([self.item("")], password: "password")
        }
        #expect(try Data(contentsOf: place) == Data("mine".utf8))
    }
}
