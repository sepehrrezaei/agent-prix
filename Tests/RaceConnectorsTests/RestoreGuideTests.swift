import Foundation
import RaceCore
import Testing
@testable import RaceConnectors

@Suite struct RestoreGuideTests {
    private func item(_ service: ServiceID, _ path: String, _ text: String? = "own") -> BackupItem {
        BackupItem(
            service: service, file: URL.homeDirectory.appending(path: path), data: text.map { Data($0.utf8) })
    }

    @Test func theGuideHasEveryStepForEachFile() throws {
        let guide = RestoreGuide(
            [item(.codex, "My files/.codex/hooks.json"), item(.codex, "My files/.codex/config.toml")],
            kind: .beforeChange)
        for (name, folder) in [("hooks.json", "Before restoring hooks"), ("config.toml", "Before restoring config")] {
            let start = try #require(guide.text.range(of: "CODEX: \(name)\n"))
            let rest = guide.text[start.upperBound...]
            let end = try #require(rest.range(of: "Start Codex again."))
            let steps = rest[..<end.lowerBound]
            #expect(steps.contains("1. Quit the ChatGPT app"))
            // On a line of its own, without the name of the file, ready to copy.
            #expect(steps.contains("\n~/My files/.codex\n"))
            #expect(steps.contains("type “\(folder)”"))
            #expect(steps.contains("\n6. In the same window, drag \(name) into the new folder."))
            #expect(steps.contains("open the folder “Codex”"))
            #expect(steps.contains("Drag \(name) from the second window") && steps.contains("do step 6 first"))
            #expect(steps.hasSuffix("\n9. "))
        }
        #expect(guide.text.contains("“Remove connections”"))
        // Our lines are only in the first one.
        #expect(guide.text.contains("If your hooks.json is now"))
        let other = RestoreGuide([item(.codex, ".codex/config.toml")], kind: .beforeChange)
        #expect(!other.text.contains("no longer shows"))
        #expect(guide.text.contains("Codex may ask about its hooks again"))
    }

    @Test func theGuideSaysWhatToDoWithANewFile() {
        let guide = RestoreGuide(
            [item(.claudeCode, ".claude/settings.json", nil), item(.antigravity, ".gemini/config/hooks.json")],
            kind: .beforeChange)
        #expect(Set(guide.contents.keys) == ["Read me.txt", "Antigravity/hooks.json"])
        #expect(guide.text.contains("CLAUDE CODE: settings.json\n\nThis file did not exist yet"))
        #expect(!guide.text.contains("open the folder “Claude Code”"))
        #expect(!guide.text.contains("Codex"))
    }

    @Test func theBackupKeepsTheRealNames() {
        let guide = RestoreGuide(
            [
                item(.claudeCode, ".claude/settings.json", "a"), item(.claudeCode, ".claude-work/settings.json", "b"),
                item(.codex, ".codex/hooks.json", "c"), item(.codex, ".codex/config.toml", "d"),
            ], kind: .oldCopies)
        #expect(guide.contents.filter { $0.key != RestoreGuide.name } == [
            "Claude Code/settings.json": Data("a".utf8), "Claude Code 2/settings.json": Data("b".utf8),
            "Codex/hooks.json": Data("c".utf8), "Codex/config.toml": Data("d".utf8),
        ])
        #expect(guide.text.contains("older version"))
    }

    /// Many people keep their settings in another folder, and replacing the link
    /// would cut that off. Finder hides a name that starts with a dot.
    @Test func theGuideLeadsBehindALink() throws {
        let files = FileManager.default
        let home = URL.temporaryDirectory.appending(path: "race-guide-\(UUID().uuidString)")
        defer { try? files.removeItem(at: home) }
        for folder in [".codex", "dotfiles"] {
            try files.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        try Data("{}".utf8).write(to: home.appending(path: "dotfiles/.hooks.json"))
        let link = home.appending(path: ".codex/hooks.json")
        try files.createSymbolicLink(atPath: link.path(), withDestinationPath: "../dotfiles/.hooks.json")
        let item = BackupItem(service: .codex, file: link, data: Data("{}".utf8))
        let guide = RestoreGuide([item], kind: .beforeChange)
        #expect(guide.contents["Codex/hooks.json"] != nil)
        #expect(guide.text.contains("/dotfiles\n\n") && !guide.text.contains("/.codex\n"))
        #expect(guide.text.contains("Drag hooks.json from") && guide.text.contains("It is now called .hooks.json"))
        #expect(guide.text.contains("Command-Shift-Period"))
    }
}
