import Foundation
import Testing

extension EndToEnd {
    /// With the real windows of the Mac for files, and real encrypted disk images.
    @MainActor
    @Suite struct Backup {
        private static let password = "made-up-password"

        /// Opens the backup page and saves a backup of the only agent, or of the only
        /// one that is not in `others`.
        private func connectWithBackup(
            _ app: TestApp, as name: String, replacing: Bool = false, without others: [FakeService] = []
        ) async throws {
            try await openBackupPage(app, without: others)
            try await typePasswords(app)
            try await app.press("Save backup and connect")
            try await app.save(as: name, replacing: replacing)
            try await app.waitFor("Your backup is at", seconds: 90)
        }

        private func openBackupPage(_ app: TestApp, without others: [FakeService] = []) async throws {
            try await app.openPanel()
            try await app.press("Connect my agents")
            for other in others { try await app.waitForSwitch("Connect \(other.name)").press() }
            try await app.press("Connect 1 agent")
            try await app.waitFor("First, a backup that only you can open")
        }

        private func typePasswords(_ app: TestApp, again: String = Self.password) async throws {
            try await app.type(Self.password, into: app.field("Password"))
            try await app.type(again, into: app.field("Password again"))
        }

        /// What someone finds who opens the backup without this app. Nil if the
        /// password does not open it.
        private func content(
            of backup: String, in home: FakeHome, password: String = Self.password
        ) throws -> [String: Data]? {
            let volume = home.url("volume").path(percentEncoded: false)
            let opened = try run("/usr/bin/hdiutil", [
                "attach", home.url(backup).path(percentEncoded: false), "-stdinpass", "-readonly", "-nobrowse",
                "-noautoopen", "-mountpoint", volume,
            ], input: password)
            guard opened.code == 0 else { return nil }
            defer { _ = try? run("/usr/bin/hdiutil", ["detach", volume, "-force"]) }
            var files: [String: Data] = [:]
            for path in try FileManager.default.subpathsOfDirectory(atPath: volume) {
                files[path] = try? Data(contentsOf: home.url("volume/\(path)"))
            }
            return files
        }

        private func expectNothingLeftOpen(_ home: FakeHome) throws {
            let left = try FileManager.default.contentsOfDirectory(atPath: home.url("tmp").path(percentEncoded: false))
            #expect(!left.contains { $0.contains("-backup-") })
            #expect(try !run("/usr/bin/hdiutil", ["info"]).output.contains(home.folder.lastPathComponent))
        }

        private func openRestore(_ app: TestApp, _ backup: URL) async throws {
            try await app.openSettings("Teams")
            try await app.press("Restore…")
            try await app.press("Choose backup…")
            try await app.choose(backup)
            try await app.waitFor(backup.lastPathComponent)
        }

        /// The name once had no ".dmg", and Finder then could not open the file.
        @Test func aBackupOpensWithItsPasswordAndNoOther() async throws {
            let home = try FakeHome([.claudeCode])
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup 28.12")
                #expect(app.shows("Your backup is at ~/Documents/Agent Prix Test backup 28.12.dmg"))
            }
            let backup = "Documents/Agent Prix Test backup 28.12.dmg"
            #expect(try content(of: backup, in: home, password: "another-password") == nil)
            let files = try #require(try content(of: backup, in: home))
            #expect(files.values.contains(Data(FakeHome.claudeSettings.utf8)))
            #expect(files["Read me.txt"] != nil)
            try expectNothingLeftOpen(home)
        }

        @Test func twoDifferentPasswordsAreRefused() async throws {
            let home = try FakeHome([.claudeCode])
            let before = home.agentFiles
            try await withApp(home) { app in
                try await openBackupPage(app)
                try await typePasswords(app, again: "made-up-passwort")
                try await app.waitFor("The two passwords are not the same")
                #expect(app.control("Save backup and connect")?.isEnabled == false)
            }
            #expect(home.agentFiles == before)
        }

        @Test func cancellingTheSaveWindowChangesNothing() async throws {
            let home = try FakeHome([.claudeCode])
            let before = home.agentFiles
            try await withApp(home) { app in
                try await openBackupPage(app)
                try await typePasswords(app)
                try await app.press("Save backup and connect")
                _ = try await app.field("saveAsNameTextField")
                try await app.pressInFileWindow("CancelButton")
                #expect(app.shows("First, a backup that only you can open"))
            }
            #expect(home.agentFiles == before)
        }

        /// The app once refused this after the user had chosen Replace, and froze.
        @Test func anOldBackupCanBeReplaced() async throws {
            let home = try FakeHome([.claudeCode])
            try home.write("Documents/Agent Prix Test backup.dmg", "An older file")
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup", replacing: true)
                try await app.press("Show me the race")
                try await app.waitFor("Claude Code, Ready")
            }
            let files = try #require(try content(of: "Documents/Agent Prix Test backup.dmg", in: home))
            #expect(files.values.contains(Data(FakeHome.claudeSettings.utf8)))
            try expectNothingLeftOpen(home)
        }

        /// Another program can delete the settings while the page is open.
        @Test func anEmptyBackupNeverReplacesAnOldOne() async throws {
            let home = try FakeHome([.claudeCode])
            try home.write("Documents/Agent Prix Test backup.dmg", "An older file")
            try await withApp(home) { app in
                try await openBackupPage(app)
                try FileManager.default.removeItem(at: home.url(".claude/settings.json"))
                try await typePasswords(app)
                try await app.press("Save backup and connect")
                try await app.save(as: "Agent Prix Test backup", replacing: true)
                try await app.waitFor("there is no settings file to save")
            }
            #expect(home.read("Documents/Agent Prix Test backup.dmg") == "An older file")
            #expect(!home.exists(".claude/settings.json"))
        }

        /// There is nothing to save first, so the page asks for no new password.
        @Test func aDeletedFileComesBackFromTheBackup() async throws {
            let home = try FakeHome([.claudeCode])
            let settings = ".claude/settings.json"
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup")
                try await app.press("Show me the race")
                try FileManager.default.removeItem(at: home.url(settings))
                try await openRestore(app, home.url("Documents/Agent Prix Test backup.dmg"))
                try await app.type(Self.password, into: app.field("Password of the backup"))
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                #expect(app.shows("There is no such file today"))
                try await app.waitForControl(containing: "Claude Code: ~/\(settings)").press()
                try await app.waitFor("Quit first")
                #expect(!app.shows("A new backup of today’s files"))
                try await app.press("Restore")
                try await app.waitFor("The connections now")
            }
            #expect(home.read(settings) == FakeHome.claudeSettings)
            try expectNothingLeftOpen(home)
        }

        @Test func aDamagedFileComesBackFromTheBackup() async throws {
            let home = try FakeHome([.claudeCode])
            let settings = ".claude/settings.json"
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup")
                try await app.press("Show me the race")
                try home.write(settings, "{ damaged")

                try await openRestore(app, home.url("Documents/Agent Prix Test backup.dmg"))
                let field = try await app.field("Password of the backup")
                try await app.type("another-password", into: field)
                try await app.press("Open")
                try await app.waitFor("The backup could not be opened", seconds: 90)
                #expect(home.read(settings) == "{ damaged")

                try await app.type(Self.password, into: field)
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                #expect(app.control("Restore without a backup") == nil, "A file was chosen before the user did")
                try await app.waitForControl(containing: "Claude Code: ~/\(settings)").press()
                try await app.press("Restore without a backup")
                try await app.waitFor("The connections now")
                #expect(home.read(settings) == FakeHome.claudeSettings)
                // The file is from before connecting.
                try await app.waitFor("Claude Code: Not connected")
                try await app.press("Done")
                try await app.waitUntilGone("The connections now")
            }
            try expectNothingLeftOpen(home)
        }

        /// The agent was once "Not connected" after this, without a reason.
        /// - Parameter isOpen: The window that connects agents is still there.
        @Test(arguments: [false, true])
        func aRestoreFromBeforeConnectingOffersToConnectAgain(isOpen: Bool) async throws {
            let home = try FakeHome([.claudeCode, .codex])
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup", without: [.codex])
                if !isOpen { try await app.press("Show me the race") }
                try await openRestore(app, home.url("Documents/Agent Prix Test backup.dmg"))
                try await app.type(Self.password, into: app.field("Password of the backup"))
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                #expect(app.shows("This copy is from before you connected Claude Code"))
                try await app.waitForControl(containing: "Claude Code: ~/.claude/settings.json").press()
                try await app.press("Restore without a backup")
                try await app.waitFor(
                    "Claude Code: Not connected, because the backup is from before you connected it")
                #expect(home.read(".claude/settings.json") == FakeHome.claudeSettings)

                try await app.press("Connect again…")
                try await app.waitUntilGone("The connections now")
                try await app.waitForChoice([.claudeCode], of: [.claudeCode, .codex])
                #expect(home.read(".claude/settings.json") == FakeHome.claudeSettings)
                try await app.connect([.claudeCode], of: [.claudeCode])
                #expect(app.shows("Claude Code is connected"))
                try await app.press("Show me the race")
                try await app.waitFor("Claude Code, Ready")
            }
            // Beside the hook that was there already.
            #expect(home.hookCommands(.claudeCode, "Stop").count == 2)
            #expect(home.hookCommands(.codex, "Stop").isEmpty)
            try expectNothingLeftOpen(home)
        }

        /// Codex had no file for hooks before. Its row could once not be chosen.
        @Test func aRestoreAlsoTakesBackAFileThatWasNotThere() async throws {
            let home = try FakeHome([.codex])
            let before = home.agentFiles
            #expect(!home.exists(".codex/hooks.json"))
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup")
                try home.approveInCodex()
                #expect(!home.hookCommands(.codex, "Stop").isEmpty)
                try await openRestore(app, home.url("Documents/Agent Prix Test backup.dmg"))
                try await app.type(Self.password, into: app.field("Password of the backup"))
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                for file in ["hooks.json", "config.toml"] {
                    try await app.waitForControl(containing: "Codex: ~/.codex/\(file)").press()
                }
                try await app.press("Restore without a backup")
                try await app.waitFor("The connections now")
                try await app.waitFor("Codex: Not connected")
            }
            #expect(!home.exists(".codex/hooks.json"))
            #expect(home.agentFiles == before)
            try expectNothingLeftOpen(home)
        }

        /// This page once had its top cut off, and the app froze on it.
        @Test func theRestorePageIsWholeAndStaysAwake() async throws {
            let home = try FakeHome([.codex])
            let hooks = "{\"hooks\": {}}\n"
            try home.write(".codex/hooks.json", hooks)
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup")
                try await app.press("Show me the race")
                try await openRestore(app, home.url("Documents/Agent Prix Test backup.dmg"))
                try await app.type(Self.password, into: app.field("Password of the backup"))
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                try await app.waitForControl(containing: "Codex: ~/.codex/hooks.json").press()
                try await app.waitFor("A new backup of today’s files")
                let sheet = try #require(app.sheet?.frame)
                for text in ["Choose what to restore", "Cancel"] {
                    let place = try #require(app.element(text)?.frame)
                    #expect(sheet.contains(place), "“\(text)” is cut off")
                }

                try await typePasswords(app)
                for _ in 1...5 {
                    try await app.openPanel()
                    try await app.closePanel()
                }
                #expect(app.sheet?.frame == sheet)
                // What was typed is still there, and the app still follows.
                #expect(app.control("Save backup and restore")?.isEnabled == true)
                try await app.type("another-password", into: app.field("Password again"))
                try await app.waitFor("The two passwords are not the same")
                try await app.press("Restore without a backup")
                try await app.waitFor("The connections now")
            }
            #expect(home.read(".codex/hooks.json") == hooks)
            try expectNothingLeftOpen(home)
        }

        /// It can hold files that were not chosen, and would then be lost.
        @Test func theBackupInUseIsNeverReplaced() async throws {
            let home = try FakeHome([.claudeCode])
            let place = "Documents/Agent Prix Test backup.dmg"
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup")
                try await app.press("Show me the race")
                let backup = try Data(contentsOf: home.url(place)), before = home.agentFiles
                try await openRestore(app, home.url(place))
                try await app.type(Self.password, into: app.field("Password of the backup"))
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                try await app.waitForControl(containing: "Claude Code: ~/.claude/settings.json").press()
                try await typePasswords(app)
                try await app.press("Save backup and restore")
                try await app.save(as: "Agent Prix Test backup", replacing: true)
                try await app.waitFor("This is the backup that you are restoring from")
                #expect(try Data(contentsOf: home.url(place)) == backup)
                #expect(home.agentFiles == before)
            }
        }

        @Test func aRestoreCanSaveTodaysFilesFirst() async throws {
            let home = try FakeHome([.claudeCode])
            let settings = ".claude/settings.json", today = "{\"model\": \"today\"}\n"
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup")
                try await app.press("Show me the race")
                try home.write(settings, today)
                try await openRestore(app, home.url("Documents/Agent Prix Test backup.dmg"))
                try await app.type(Self.password, into: app.field("Password of the backup"))
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                try await app.waitForControl(containing: "Claude Code: ~/\(settings)").press()
                try await typePasswords(app)
                try await app.press("Save backup and restore")
                try await app.save(as: "Agent Prix Test backup before the restore")
                try await app.waitFor("The connections now", seconds: 90)
            }
            #expect(home.read(settings) == FakeHome.claudeSettings)
            let place = "Documents/Agent Prix Test backup before the restore.dmg"
            let saved = try #require(try content(of: place, in: home))
            #expect(saved.values.contains(Data(today.utf8)))
            try expectNothingLeftOpen(home)
        }

        @Test func sayingNoToARestoreChangesNothing() async throws {
            let home = try FakeHome([.claudeCode])
            try await withApp(home) { app in
                try await connectWithBackup(app, as: "Agent Prix Test backup")
                try await app.press("Show me the race")
                let before = home.agentFiles
                try await openRestore(app, home.url("Documents/Agent Prix Test backup.dmg"))
                try await app.type(Self.password, into: app.field("Password of the backup"))
                try await app.press("Open")
                try await app.waitFor("Choose what to restore", seconds: 90)
                try await app.press("Cancel")
                try await app.waitUntilGone("Choose what to restore")
                #expect(home.agentFiles == before)
            }
            try expectNothingLeftOpen(home)
        }
    }
}
