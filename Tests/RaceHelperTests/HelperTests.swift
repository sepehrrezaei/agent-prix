import Foundation
import Testing

/// Runs the built helper the way a hook does.
@Suite(.timeLimit(.minutes(1))) struct HelperTests {
    private final class Marker {}

    /// Starts the helper and returns its exit code, output and duration.
    /// `closeInput: false` leaves standard input open, like an agent that hangs.
    private func run(_ arguments: [String], input: String = "{}", closeInput: Bool = true) throws
        -> (code: Int32, output: String, seconds: TimeInterval) {
        let process = Process()
        process.executableURL = Bundle(for: Marker.self).bundleURL
            .deletingLastPathComponent().appending(path: "RaceHelper")
        process.arguments = arguments
        let (stdin, output) = (Pipe(), Pipe())
        process.standardInput = stdin
        process.standardOutput = output
        process.standardError = output
        let start = Date()
        try process.run()
        try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        if closeInput { try stdin.fileHandleForWriting.close() }
        process.waitUntilExit()
        let seconds = Date().timeIntervalSince(start)
        let text = try output.fileHandleForReading.readToEnd() ?? Data()
        return (process.terminationStatus, String(decoding: text, as: UTF8.self), seconds)
    }

    @Test(arguments: [
        [], ["--service"], ["--service", "unknown"],
        ["--service", "codex", "--socket", "/tmp/race-closed.sock"],
        ["--service", "claude-code", "--socket", "/tmp/race-closed.sock", "--new-option", "x"],
    ])
    func endsQuietlyWhateverTheCall(arguments: [String]) throws {
        for input in ["{}", "", "not json", #"{"session_id":"a","rate_limits":{}}"#] {
            let result = try run(arguments, input: input)
            #expect(result.code == 0)
            #expect(result.output.isEmpty)
        }
    }

    @Test func givesTheNeutralAnswerWhenTheAppIsClosed() throws {
        let result = try run(
            ["--service", "codex", "--socket", "/tmp/race-closed.sock"],
            input: #"{"session_id":"a","hook_event_name":"Stop"}"#)
        #expect(result.code == 0)
        #expect(result.output == "{}\n")
    }

    @Test func endsByItselfWhenInputNeverCloses() throws {
        let result = try run(["--service", "codex"], closeInput: false)
        #expect(result.code == 0)
        #expect(result.seconds < 5)
    }
}
