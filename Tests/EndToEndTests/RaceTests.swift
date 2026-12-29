import Foundation
import Testing

extension EndToEnd {
    /// Real recorded events go through the hooks that the app itself wrote, the
    /// helper and the socket, up to the panel.
    @MainActor
    @Suite struct Race {
        @Test func aCarFollowsACodexAgentFromQuestionToFinish() async throws {
            let home = try FakeHome([.codex])
            try await withApp(home) { app in
                try await app.connectFromPanel([.codex], of: [.codex])
                try home.approveInCodex()
                let agent = try FakeAgent(.codex, in: home)
                let recording = "codex-question-yes"
                try agent.play(recording, to: "PreToolUse")
                try await app.waitFor("sample-project, Codex, Working")
                try agent.play(recording, from: "PermissionRequest", to: "PermissionRequest")
                try await app.waitFor("sample-project, Codex, Your turn")
                try agent.play(recording, from: "PostToolUse", to: "PostToolUse")
                try await app.waitFor("sample-project, Codex, Working")
                try agent.play(recording, from: "Stop", to: "Stop")
                try await app.waitFor("sample-project, Codex, Finished")
                try agent.play(recording, from: "SessionEnd")
                try await app.waitUntilGone("sample-project, Codex")
            }
        }

        @Test func aCarFollowsAnAntigravityAgent() async throws {
            let home = try FakeHome([.antigravity])
            try await withApp(home) { app in
                try await app.connectFromPanel([.antigravity], of: [.antigravity])
                let agent = try FakeAgent(.antigravity, in: home)
                try agent.play("antigravity-basic", to: "PreToolUse")
                try await app.waitFor("sample-project, Antigravity, Working")
                try agent.play("antigravity-basic", from: "PostToolUse")
                try await app.waitFor("sample-project, Antigravity, Finished")
            }
        }

        @Test func twoClaudeCodeAgentsInOneFolderStayApart() async throws {
            let home = try FakeHome([.claudeCode])
            try await withApp(home) { app in
                try await app.connectFromPanel([.claudeCode], of: [.claudeCode])
                let one = try FakeAgent(.claudeCode, in: home), two = try FakeAgent(.claudeCode, in: home)
                try one.play("claude-code-basic", to: "PreToolUse")
                try two.play("claude-code-basic", to: "PreToolUse")
                try await app.waitFor("sample-project, #2, Claude Code, Working")
                try one.play("claude-code-basic", from: "Stop", to: "Stop")
                try await app.waitFor("sample-project, Claude Code, Finished")
                #expect(app.shows("sample-project, #2, Claude Code, Working"))
            }
        }

        @Test func aKilledAgentLosesItsSignal() async throws {
            let home = try FakeHome([.claudeCode])
            try await withApp(home) { app in
                try await app.connectFromPanel([.claudeCode], of: [.claudeCode])
                let agent = try FakeAgent(.claudeCode, in: home)
                try agent.play("claude-code-basic", to: "PreToolUse")
                try await app.waitFor("sample-project, Claude Code, Working")
                agent.kill()
                try await app.waitFor("sample-project, Claude Code, No signal", seconds: 25)
            }
        }

        @Test func showsWhatIsLeftForEveryAgent() async throws {
            let home = try FakeHome()
            try home.setCodexLimits(usedFiveHour: 19, usedWeekly: 88)
            try await withApp(home) { app in
                try await app.connectFromPanel(FakeService.allCases)
                // Codex and Antigravity are asked, and Claude Code tells its status line.
                try await app.waitFor("5-hour limit 81% left, weekly limit low, 12% left")
                try await app.waitFor("5-hour limit 93% left, weekly limit 64% left")
                let agent = try FakeAgent(.claudeCode, in: home)
                let printed = try agent.showStatusLine(usedFiveHour: 40, usedWeekly: 70)
                #expect(printed == "mine\n", "The status line of the user no longer works")
                #expect(home.read("my-status-line")?.contains("rate_limits") == true)
                try await app.waitFor("5-hour limit 60% left, weekly limit 30% left")

                try await app.waitForControl(containing: "Antigravity, Ready").press()
                try await app.waitFor("Gemini Models, 5-hour, 93% left")
                let status = try app.status()
                for text in ["60% left", "81% left", "12% left (low)", "93% left"] { #expect(status.contains(text)) }
            }
        }

        @Test func keepsNothingOfTheConversation() async throws {
            let home = try FakeHome()
            try await withApp(home) { app in
                try await app.connectFromPanel(FakeService.allCases)
                let recordings: [(FakeService, String)] = [
                    (.claudeCode, "claude-code-basic"), (.codex, "codex-basic"), (.antigravity, "antigravity-basic"),
                ]
                // Kept until the end, because a car leaves with its agent.
                var agents: [FakeAgent] = []
                for (service, recording) in recordings {
                    let hasText = try RecordedEvent.all(recording).contains { event in
                        event.payload.values.contains { $0 as? String == "removed" }
                    }
                    #expect(hasText, "\(recording) has no place for text, so it proves nothing")
                    let agent = try FakeAgent(service, in: home)
                    agents.append(agent)
                    try agent.play(recording, to: "Stop")
                    try await app.waitFor("sample-project, \(service.name), Finished")
                }
                #expect(!app.shows(FakeAgent.privateText))
                #expect(try !app.status().contains(FakeAgent.privateText))
                #expect(!home.appKept(FakeAgent.privateText))
            }
            #expect(!home.appKept(FakeAgent.privateText))
        }
    }
}
