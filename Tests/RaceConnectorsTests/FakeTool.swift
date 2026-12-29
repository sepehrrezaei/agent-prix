import Darwin
import Foundation

@testable import RaceConnectors

/// A shell script that stands in for a service's own tool, in a folder of its own.
final class FakeTool: Sendable {
    let folder: URL
    let path: String

    init(_ script: String) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "fake-tool-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        path = folder.appending(path: "tool").path(percentEncoded: false)
        try "#!/bin/sh\n\(script)\n".write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// `HOME` is the folder, so a script can leave notes there.
    var finder: CommandFinder {
        CommandFinder(
            environment: ["PATH": "/usr/bin:/bin", "HOME": folder.path(percentEncoded: false)],
            home: folder.path(percentEncoded: false), shellFolders: { [] })
    }

    func note(_ name: String) -> String? {
        try? String(contentsOf: folder.appending(path: name), encoding: .utf8)
    }

    /// Whether the process whose number is in a note ends soon.
    func ends(_ name: String) async throws -> Bool {
        guard let id = note(name).flatMap({ pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }) else {
            return false
        }
        for _ in 0..<100 {
            if kill(id, 0) == -1 { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }
}
