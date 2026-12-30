import Foundation
import os
import Testing

@testable import RaceConnectors

@Suite struct CommandTests {
    private func command(_ tool: FakeTool, timeLimit: Duration = .seconds(20)) -> Command {
        Command(
            executable: tool.path, arguments: ["one", "two words"], environment: tool.finder.environment,
            folder: tool.folder, timeLimit: timeLimit)
    }

    @Test func finderUsesOnlyMissingSettingsFolders() async throws {
        let shell = try FakeTool("""
            echo 'startup noise'
            export CODEX_HOME='/tmp/codex settings' CLAUDE_CONFIG_DIR='/tmp/claude' OTHER='/tmp/unrelated'
            /bin/sh -c "$4"
            """)
        var environment = shell.finder.environment
        environment["SHELL"] = shell.path
        let folders = await LoginShell.settingsFolders(environment: environment)
        #expect(folders == ["CODEX_HOME": "/tmp/codex settings", "CLAUDE_CONFIG_DIR": "/tmp/claude"])
        environment["CODEX_HOME"] = "/explicit"
        #expect(await LoginShell.settingsFolders(environment: environment) == ["CLAUDE_CONFIG_DIR": "/tmp/claude"])
        environment["SHELL"] = "/does/not/exist"
        #expect(await LoginShell.settingsFolders(environment: environment) == nil)
        environment["SHELL"] = "/usr/bin/true"
        #expect(await LoginShell.settingsFolders(environment: environment) == nil)
        let empty = try FakeTool("unset CLAUDE_CONFIG_DIR\n/bin/sh -c \"$4\"")
        environment["SHELL"] = empty.path
        #expect(await LoginShell.settingsFolders(environment: environment) == [:])
    }

    @Test func givesTheOutput() async throws {
        let tool = try FakeTool(#"printf '%s|' "$@"; echo private >&2; read -r line || echo no input"#)
        let output = try #require(await command(tool).output())
        #expect(String(decoding: output, as: UTF8.self) == "one|two words|no input\n")
    }

    @Test func aFailedOrMissingCommandGivesNothing() async throws {
        #expect(await command(try FakeTool("echo half; exit 3")).output() == nil)
        var missing = command(try FakeTool(""))
        missing.executable = "/does/not/exist"
        #expect(await missing.output() == nil)
        #expect(await missing.talk(first: "hello") { _ in .finish(1) } == nil)
    }

    /// Ignores the polite request to stop, and so does the process it started.
    private static let stubborn = """
        trap '' TERM
        (trap '' TERM; while :; do sleep 0.1; done) &
        echo $! > "$HOME/child"
        echo $$ > "$HOME/parent"
        while :; do sleep 0.1; done
        """

    @Test func aSlowCommandLeavesNothingBehind() async throws {
        let tool = try FakeTool(Self.stubborn)
        let start = ContinuousClock.now
        #expect(await command(tool, timeLimit: .seconds(1)).output() == nil)
        #expect(ContinuousClock.now - start < .seconds(10))
        #expect(try await tool.ends("parent"))
        #expect(try await tool.ends("child"))
    }

    @Test func stopsWhenItsTaskIsCancelled() async throws {
        let tool = try FakeTool(Self.stubborn)
        let task = Task { await command(tool, timeLimit: .seconds(60)).output() }
        while tool.note("parent")?.hasSuffix("\n") != true { try await Task.sleep(for: .milliseconds(20)) }
        let start = ContinuousClock.now
        task.cancel()
        #expect(await task.value == nil)
        #expect(ContinuousClock.now - start < .seconds(10))
        #expect(try await tool.ends("child"))
    }

    @Test func aProcessLeftBehindDoesNotHoldUpTheAnswer() async throws {
        let tool = try FakeTool(#"sleep 60 & echo $! > "$HOME/child"; echo done"#)
        let output = try #require(await command(tool).output())
        #expect(String(decoding: output, as: UTF8.self) == "done\n")
        #expect(try await tool.ends("child"))
    }

    /// Otherwise the Mac stops an interactive shell that has no Terminal to itself.
    @Test func aCommandHasASessionOfItsOwn() async throws {
        let tool = try FakeTool(#"echo $$ > "$HOME/parent"; while :; do sleep 0.1; done"#)
        let task = Task { await command(tool, timeLimit: .seconds(60)).output() }
        while tool.note("parent")?.hasSuffix("\n") != true { try await Task.sleep(for: .milliseconds(20)) }
        let id = try #require(tool.note("parent").flatMap { pid_t($0.dropLast()) })
        #expect(getsid(id) == id)
        task.cancel()
        _ = await task.value
        #expect(try await tool.ends("parent"))
    }

    // MARK: Finding a tool

    @Test func asksTheShellAgainAfterItFailed() async {
        let timesAsked = OSAllocatedUnfairLock(initialState: 0)
        let shell = LoginShell {
            timesAsked.withLock { $0 += 1; return $0 } == 1 ? [] : ["/from/the/shell"]
        }
        #expect(await shell.folders() == [])
        for _ in 0..<3 { #expect(await shell.folders() == ["/from/the/shell"]) }
        #expect(timesAsked.withLock { $0 } == 2)
    }

    @Test func findsAToolOutsideThePath() async throws {
        let tool = try FakeTool("")
        let bin = tool.folder.appending(path: ".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let installed = bin.appending(path: "my-tool").path(percentEncoded: false)
        try FileManager.default.copyItem(atPath: tool.path, toPath: installed)

        #expect(await tool.finder.find("my-tool") == installed)
        #expect(await tool.finder.find("another-tool") == nil)
        #expect(await tool.finder.find("another-tool", apps: [tool.path]) == tool.path)
        // Its own folder comes first, for the programs it needs.
        let path = await tool.finder.environment(for: installed)["PATH"]
        #expect(path?.hasPrefix(bin.path(percentEncoded: false)) == true)
    }

    /// Such as `codex` from npm, with `node` from a version manager.
    @Test func aScriptFindsItsInterpreterInAFolderOfTheShell() async throws {
        let home = try FakeTool("")
        func install(_ name: String, in folder: String, _ text: String) throws -> String {
            let folder = home.folder.appending(path: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: name).path(percentEncoded: false)
            try text.write(toFile: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file)
            return folder.path(percentEncoded: false)
        }
        let tools = try install("my-script", in: "npm", "#!/usr/bin/env my-interpreter\n")
        // An older copy beside the script, as with two versions of Node.
        _ = try install("my-interpreter", in: "npm", "#!/bin/sh\necho the wrong one ran\n")
        let interpreters = try install("my-interpreter", in: "versions", "#!/bin/sh\necho it ran\n")
        var finder = home.finder
        finder.shellFolders = { [interpreters, tools] }

        let script = try #require(await finder.find("my-script"))
        let output = await Command(
            executable: script, arguments: [], environment: await finder.environment(for: script),
            folder: home.folder, timeLimit: .seconds(20)
        ).output()
        #expect(output == Data("it ran\n".utf8))
        // A program that is not a script does not need the shell.
        #expect(await finder.environment(for: "/bin/ls")["PATH"]?.contains(interpreters) == false)
    }

    @Test func asksTheShellLast() async throws {
        let tool = try FakeTool("")
        var finder = tool.finder
        finder.shellFolders = { [tool.folder.path(percentEncoded: false)] }
        let found = try #require(await finder.find("tool"))
        #expect(FileManager.default.contentsEqual(atPath: found, andPath: tool.path))
    }
}
