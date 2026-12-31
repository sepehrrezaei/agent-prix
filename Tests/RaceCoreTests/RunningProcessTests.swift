import Foundation
import RaceCore
import Testing

@Suite struct RunningProcessTests {
    @Test(arguments: ["claude", "codex", "agy", "codex-helper", "claude/versions/2.1.352", "other/versions/2.1.352"])
    func findsOnlyAgentProgramNames(name: String) throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let program = directory.appending(path: name)
        try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(filePath: "/bin/cat"), to: program)
        let child = Process()
        if name.contains("/") {
            let link = directory.appending(path: "bin/claude")
            try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: program)
            child.executableURL = link
        } else {
            child.executableURL = program
        }
        child.standardInput = Pipe()
        try child.run()
        defer { child.terminate(); child.waitUntilExit() }
        let process = try #require(RunningProcess(id: child.processIdentifier))
        let expected: [String: ServiceID] = ["claude/versions/2.1.352": .claudeCode, "claude": .claudeCode, "codex": .codex, "agy": .antigravity]
        #expect(RunningProcess.agentsAtLaunch()[process] == expected[name])
    }

    @Test func knowsWhenAProcessEnds() throws {
        let child = Process()
        child.executableURL = URL(filePath: "/bin/cat")
        child.standardInput = Pipe()
        try child.run()
        let process = try #require(RunningProcess(id: child.processIdentifier))
        #expect(process.isRunning)
        #expect(!RunningProcess(id: process.id, startedAt: process.startedAt - 60).isRunning,
                "the same number, but another process")
        child.terminate()
        child.waitUntilExit()
        #expect(!process.isRunning)
        #expect(RunningProcess(id: process.id) != process)
    }

    @Test func knowsAProcessInTheBackground() throws {
        // The shell ends at once and leaves the command behind.
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", "/bin/sleep 30 > /dev/null & echo $!"]
        let output = Pipe()
        shell.standardOutput = output
        try shell.run()
        shell.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        let id = try #require(Int32(text.trimmingCharacters(in: .newlines)))
        defer { kill(id, SIGKILL) }
        #expect(try #require(RunningProcess(id: id)).isOnItsOwn)
        #expect(try !#require(RunningProcess(id: getpid())).isOnItsOwn)
    }

    @Test func findsTheAgentBehindTheShellOfAHook() throws {
        // This test plays the agent: it starts a shell, which starts a command.
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", "/bin/cat; true"]
        let input = Pipe()
        shell.standardInput = input
        try shell.run()
        defer {
            try? input.fileHandleForWriting.close()
            shell.waitUntilExit()
        }
        let me = try #require(RunningProcess(id: getpid()))
        #expect(RunningProcess.agent(above: shell.processIdentifier) == me)
        #expect(RunningProcess.agent(above: getpid()) == me)
        #expect(RunningProcess.agent(above: 1) == nil)
    }
}
