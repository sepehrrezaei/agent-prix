import Foundation
import Testing

extension EndToEnd {
    @MainActor
    @Suite struct FirstStart {
        @Test func aNewUserConnectsAllAgentsAndSeesTheirCars() async throws {
            let home = try FakeHome(hasSeenWelcome: false)
            try await withApp(home) { app in
                try await app.waitFor("Watch your agents race")
                #expect(home.hookCommands(.codex, "Stop").isEmpty, "Something was changed before the user agreed")
                try await app.press("Connect my agents")
                try await app.connect(FakeService.allCases, of: FakeService.allCases)
                #expect(app.shows("One step left in Codex"))
                try home.approveInCodex()
                try await app.press("Show me the race")
                try await app.wait("the panel opens") { app.panel }

                let agents = try FakeService.allCases.map { try FakeAgent($0, in: home) }
                try agents[0].play("claude-code-basic", to: "PreToolUse")
                try agents[1].play("codex-basic", to: "PreToolUse")
                try agents[2].play("antigravity-basic", to: "PreToolUse")
                for service in FakeService.allCases {
                    try await app.waitFor("sample-project, \(service.name), Working")
                }
            }
            // The first window does not come back.
            try await withApp(home) { app in
                try await app.openPanel()
                #expect(!app.shows("Watch your agents race"))
            }
        }

        /// The panel once said "Looking for your limits…" here and never stopped.
        @Test func nothingConnectedSaysSoAndAsksNobody() async throws {
            let home = try FakeHome()
            let before = home.agentFiles
            try await withApp(home) { app in
                try await app.openPanel()
                try await app.waitFor("No agent is connected yet")
                try await Task.sleep(for: .seconds(10))
                #expect(app.shows("No agent is connected yet"))
                #expect(!app.shows("Looking for your limits"))
                #expect(!home.exists("codex-calls") && !home.exists("agy-calls"))
            }
            #expect(home.agentFiles == before)
        }

        @Test func aMacWithoutAgentsSaysWhatToInstall() async throws {
            try await withApp(try FakeHome([])) { app in
                try await app.openPanel()
                try await app.waitFor("No agent found on this Mac")
            }
        }

        @Test func connectingOneAgentLeavesTheOthersAlone() async throws {
            let home = try FakeHome()
            var others = home.agentFiles
            others[".claude/settings.json"] = nil
            try await withApp(home) { app in
                try await app.openPanel()
                try await app.press("Connect my agents")
                try await app.connect([.claudeCode], of: FakeService.allCases)
                #expect(app.shows("Claude Code is connected"))
                #expect(app.shows("Start an agent, and its car drives in."))
                #expect(app.control("Connect more agents") != nil)

                var now = home.agentFiles
                now[".claude/settings.json"] = nil
                #expect(now == others)
                // Beside the hook that was there already.
                #expect(home.hookCommands(.claudeCode, "Stop").count == 2)

                try await app.press("Show me the race")
                try await app.waitFor("Claude Code, Ready")
                #expect(!app.shows("Codex"))
            }
        }

        @Test func codexWaitsForTheApprovalOfTheUser() async throws {
            let home = try FakeHome([.codex])
            try await withApp(home) { app in
                try await app.openPanel()
                try await app.press("Connect my agents")
                try await app.connect([.codex], of: [.codex])
                #expect(app.shows("One step left in Codex"))
                #expect(app.shows("Connected, waits for your approval"))
                try await app.press("Show me the race")

                // The panel says it too, and leads back to the steps.
                try await app.waitFor("One step left in Codex")
                try await app.press("Show me how")
                try await app.waitFor("In the terminal")
                #expect(home.read(".codex/config.toml") == FakeHome.codexConfig, "The app approved for the user")

                try home.approveInCodex()
                try await app.openPanel()
                try await app.waitFor("The track is quiet")
                try await app.waitFor("Codex, Ready")
            }
        }

        @Test func showsTheChangesBeforeMakingThem() async throws {
            let home = try FakeHome([.claudeCode])
            let before = home.agentFiles
            try await withApp(home) { app in
                try await app.openPanel()
                try await app.press("Connect my agents")
                try await app.press("See changes for Claude Code")
                try await app.waitFor("Changes for Claude Code")
                try await app.waitFor("\(TestCopy.slug)-helper")
                try await app.press("Close")
                try await app.waitUntilGone("Changes for Claude Code")
            }
            #expect(home.agentFiles == before)
        }

        /// Follows the steps on screen: a file with exactly the text that is shown.
        @Test func someoneCanAddTheLinesThemselves() async throws {
            let home = try FakeHome([.antigravity])
            let file = FakeHome.hooksFile(.antigravity)
            try await withApp(home) { app in
                try await app.openPanel()
                try await app.press("Connect my agents")
                try await app.press("Add the lines myself")
                try await app.press("Check Antigravity")
                try await app.waitFor("is not there yet")
                #expect(!home.exists(file), "The app wrote the file itself")

                let text = try await app.wait("the text to copy is shown") {
                    app.windows.flatMap(\.all).flatMap(\.texts).first { $0.hasPrefix("{") && $0.contains("Stop") }
                }
                try home.write(file, String(text.dropLast(3)))
                try await app.press("Check Antigravity")
                try await app.waitFor("has a mistake")
                try home.write(file, text)
                try await app.press("Check Antigravity")
                try await app.waitFor("Antigravity is connected")
            }
            #expect(!home.hookCommands(.antigravity, "Stop").isEmpty)
        }
    }
}
