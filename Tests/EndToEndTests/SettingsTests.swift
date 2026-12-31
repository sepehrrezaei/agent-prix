import Foundation
import Testing

extension EndToEnd {
    @MainActor
    @Suite struct SettingsWindow {
        @Test func aSwitchWorksOnlyForAConnectedAgent() async throws {
            let home = try FakeHome([.codex, .antigravity])
            try await withApp(home) { app in
                try await app.openSettings("Teams")
                for name in ["Codex", "Antigravity"] {
                    let own = try await app.waitForControl("Show \(name)")
                    #expect(!own.isEnabled && !own.isOn)
                }
                let remove = try await app.waitForControl("Remove…")
                #expect(!remove.isEnabled)

                try await app.press("Connect Antigravity")
                try await app.waitForChoice([.antigravity], of: [.codex, .antigravity])
                try await app.connect([.antigravity], of: [.antigravity])
                try await app.press("Show me the race")
                try await app.waitFor("Antigravity, Ready, 5-hour limit 93% left")
                try await app.openSettings("Teams")
                try await app.wait("its switch goes on by itself") {
                    app.control("Show Antigravity").flatMap { $0.isEnabled && $0.isOn ? true : nil }
                }
                #expect(app.control("Show Codex")?.isEnabled == false)
                try await app.press("Show Antigravity")
                try await app.openPanel()
                try await app.waitUntilGone("Antigravity, Ready")
            }
            // What the user switched off stays off.
            try await withApp(home) { app in
                try await app.openSettings("Teams")
                try await app.wait("the switch is off and can be used") {
                    app.control("Show Antigravity").flatMap { $0.isEnabled && !$0.isOn ? true : nil }
                }
            }
        }

        /// The window once offered every agent, whichever button was pressed.
        @Test func connectBesideAnAgentIsAboutThatAgent() async throws {
            let home = try FakeHome([.codex, .antigravity])
            try await withApp(home) { app in
                try await app.openSettings("Teams")
                try await app.pressButton("Connect Codex")
                try await app.waitForChoice([.codex], of: [.codex, .antigravity])
                try await app.pressButton("Back")
                try await app.waitUntilGone("Connect your agents")
                #expect(!app.shows("Watch your agents race"))
                try await app.pressButton("Connect Antigravity")
                try await app.waitForChoice([.antigravity], of: [.codex, .antigravity])
                // Now the window is open already.
                try await app.pressButton("Connect Codex")
                try await app.waitForChoice([.codex], of: [.codex, .antigravity])
                #expect(home.hookCommands(.codex, "Stop").isEmpty, "Something was changed before the user agreed")
                try await app.connect([.codex], of: [.codex])
                #expect(app.shows("One step left in Codex"))
            }
            #expect(!home.hookCommands(.codex, "Stop").isEmpty)
            #expect(home.hookCommands(.antigravity, "Stop").isEmpty)
        }

        @Test func removingGivesBackExactlyTheOldFiles() async throws {
            let home = try FakeHome()
            let before = home.agentFiles
            try await withApp(home) { app in
                try await app.connectFromPanel(FakeService.allCases)
                try home.approveInCodex()
                #expect(home.agentFiles != before)
                try await app.openSettings("Teams")
                try await app.press("Remove…")
                try await app.waitFor("Remove all connections?")
                try await app.press("Cancel")
                try await app.waitUntilGone("Remove all connections?")
                #expect(!home.hookCommands(.codex, "Stop").isEmpty)

                try await app.press("Remove…")
                try await app.press("Remove")
                try await app.waitFor("Removed")
                #expect(home.agentFiles == before)
                #expect(app.control("Remove…")?.isEnabled == false)
                #expect(app.control("Show Codex")?.isEnabled == false)
                try await app.openPanel()
                try await app.waitFor("No agent is connected yet")
            }
        }

        @Test func theLookStaysAfterARestart() async throws {
            let home = try FakeHome()
            try await withApp(home) { app in
                let panel = try await app.openPanel()
                let calm = try #require(panel.frame)
                try await app.openSettings()
                try await app.press("Colourful look. A painted track in team colours")
                try await app.press("Night")
                try await app.openPanel()
                try await app.wait("the panel has its new width") {
                    app.panel?.frame.flatMap { $0.width != calm.width ? true : nil }
                }
            }
            let saved = home.read(home.settingsFile) ?? ""
            #expect(saved.contains("\"colourful\"") && saved.contains("\"night\""))
            try await withApp(home) { app in
                // This look has an icon in place of the words.
                let buttons = try await app.openPanel().all.filter { $0.role == "AXButton" }
                #expect(buttons.contains { $0.texts.contains("Settings") })
            }
        }

        @Test func withoutItsIconTheAppOpensSettings() async throws {
            let home = try FakeHome()
            try await withApp(home) { app in
                try await app.openSettings()
                try await app.press("Show in menu bar")
                try await app.waitUntil("the icon is gone") { app.icon == nil }
            }
            try await withApp(home) { app in
                try await app.waitFor("Show in menu bar")
                try await app.press("Show in menu bar")
                try await app.openPanel()
            }
        }

        @Test func aLocalModelServerCanBeAdded() async throws {
            let home = try FakeHome([])
            // Answers like Ollama, at an address of its own.
            try home.write("server.py", """
                import http.server
                class Ollama(http.server.BaseHTTPRequestHandler):
                    def do_GET(self):
                        body = b'{"models":[{"name":"made-up-model"}]}'
                        self.send_response(200 if self.path == "/api/ps" else 404)
                        self.send_header("Content-Length", str(len(body)))
                        self.end_headers()
                        self.wfile.write(body)
                    def log_message(self, *all): pass
                server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Ollama)
                print(server.server_port, flush=True)
                server.serve_forever()
                """)
            let server = Process(), output = Pipe()
            server.executableURL = URL(filePath: "/usr/bin/python3")
            server.arguments = ["-I", home.url("server.py").path(percentEncoded: false)]
            server.standardOutput = output
            try server.run()
            defer { server.terminate() }
            let port = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            try #require(Int(port) != nil)

            try await withApp(home) { app in
                try await app.openSettings("Local models")
                let address = try await app.field("http://localhost:9000")
                try await app.type("http://example.com:9000", into: address)
                try await app.press("Add")
                try await app.waitFor("Use an address on this Mac")
                try await app.type("http://localhost:\(port)", into: address)
                try await app.press("Add")
                try await app.waitFor("Shows “Loaded”")
                try await app.openPanel()
                try await app.waitFor("made-up-model")
                #expect(app.shows("No limit"))
                try await app.openSettings("Local models")
                try await app.press("Remove localhost:\(port)")
                try await app.openPanel()
                try await app.waitUntilGone("made-up-model")
            }
        }
    }
}
