import Foundation
import RaceCore
import Testing
@testable import RaceConnectors

/// Reads plain folders, as if they were the opened image.
@Suite final class BackupListTests {
    private let files = FileManager.default
    private let volume = URL.temporaryDirectory.appending(
        path: "race-list-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws {
        try files.createDirectory(at: volume.appending(path: "Codex"), withIntermediateDirectories: true)
        try Data("own".utf8).write(to: volume.appending(path: "Codex/hooks.json"))
    }

    deinit { try? FileManager.default.removeItem(at: volume) }

    private func write(home: String = "/Users/a", mac: String = "mac", copy: String = "Codex/hooks.json") throws {
        let item = BackupItem(
            service: .codex, file: URL(filePath: "/Users/a/.codex/hooks.json"), data: Data("own".utf8))
        var list = BackupList(
            RestoreGuide([item], kind: .beforeChange), kind: .beforeChange, date: .now, home: URL(filePath: home),
            mac: mac)
        list.files[0].copy = copy
        try list.encoded().write(to: volume.appending(path: BackupList.name))
    }

    @Test func saysWhenABackupIsFromElsewhere() throws {
        try write()
        let own = try BackupList.content(of: volume, home: URL(filePath: "/Users/a"), mac: "mac")
        #expect(own.isFromHere && own.items.first?.data == Data("own".utf8))
        #expect(try !BackupList.content(of: volume, home: URL(filePath: "/Users/a"), mac: "other").isFromHere)
        #expect(try !BackupList.content(of: volume, home: URL(filePath: "/Users/a"), mac: nil).isFromHere)
        let other = try BackupList.content(of: volume, home: URL(filePath: "/Users/b"), mac: "mac")
        #expect(!other.isFromHere)
        // The same place in the folder of this user.
        #expect(other.items.first?.file.path(percentEncoded: false) == "/Users/b/.codex/hooks.json")
    }

    @Test func aBackupCannotLeadOutOfItself() throws {
        let secret = URL.temporaryDirectory.appending(path: "race-secret-\(UUID().uuidString)")
        try Data("secret".utf8).write(to: secret)
        defer { try? files.removeItem(at: secret) }
        try files.createSymbolicLink(at: volume.appending(path: "Codex/link.json"), withDestinationURL: secret)
        try files.createSymbolicLink(
            at: volume.appending(path: "Folder"), withDestinationURL: secret.deletingLastPathComponent())
        let name = secret.lastPathComponent
        for copy in ["../\(name)", "Codex/link.json", "Folder/\(name)", "Codex", "/etc/hosts", "Codex/../x", ""] {
            try write(copy: copy)
            #expect(throws: DiskImageBackup.Problem.notReadable, "\(copy)") {
                try BackupList.content(of: self.volume)
            }
        }
        try files.removeItem(at: volume.appending(path: BackupList.name))
        #expect(throws: DiskImageBackup.Problem.notReadable) { try BackupList.content(of: self.volume) }
    }
}
