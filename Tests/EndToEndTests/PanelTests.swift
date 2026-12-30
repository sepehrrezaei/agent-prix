import CoreGraphics
import Foundation
import Testing

extension EndToEnd {
    @MainActor
    @Suite struct Panel {
        /// Once it opened beside the icon, and jumped when a car was clicked.
        @Test func thePanelIsBelowTheIconAndStaysThere() async throws {
            try await withApp(try FakeHome(), ["--demo", "race"]) { app in
                let panel = try await app.openPanel()
                let icon = try #require(app.icon?.frame), opened = try #require(panel.frame)
                #expect(opened.minX <= icon.midX && icon.midX <= opened.maxX)
                #expect(opened.minY >= icon.maxY - 1 && opened.minY <= icon.maxY + 12)
                // In the middle, unless the edge of the screen is in the way.
                var count: UInt32 = 0
                try #require(CGGetActiveDisplayList(0, nil, &count) == .success)
                var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
                try #require(CGGetActiveDisplayList(count, &displays, &count) == .success)
                let screens = displays.prefix(Int(count)).map { CGDisplayBounds($0) }
                if ProcessInfo.processInfo.environment["E2E_TWO_DISPLAYS"] == "1" {
                    try #require(screens.contains { $0 != screens.first }, "Connect a second extended display")
                }
                let screen = try #require(screens.first { $0.contains(CGPoint(x: icon.midX, y: icon.midY)) })
                #expect(opened.minX >= screen.minX && opened.maxX <= screen.maxX)
                let isAtEdge = opened.minX <= screen.minX + 10 || opened.maxX >= screen.maxX - 10
                #expect(isAtEdge || abs(opened.midX - icon.midX) < 3)

                try await app.waitForControl(containing: "checkout-app, Codex").press()
                try await app.waitFor("Worked today")
                let grown = try await app.wait("the panel grows") {
                    app.panel?.frame.flatMap { $0.height > opened.height ? $0 : nil }
                }
                #expect(abs(grown.minX - opened.minX) < 1 && abs(grown.minY - opened.minY) < 1)
                #expect(grown.width == opened.width)
            }
        }

        /// The app once froze when the panel closed over a window of its own.
        @Test func thePanelCanCloseOverAnotherWindow() async throws {
            try await withApp(try FakeHome()) { app in
                try await app.openPanel()
                try await app.press("Connect my agents")
                for _ in 1...5 {
                    try await app.openPanel()
                    try await app.closePanel()
                }
                // Only an app that is still awake follows this.
                try await app.waitForSwitch("Connect Codex").press()
                try await app.waitFor("Connect 2 agents")
            }
        }

        @Test func theIconAndEscapeCloseThePanel() async throws {
            try await withApp(try FakeHome()) { app in
                try await app.openPanel()
                try await app.closePanel()
                try await app.openPanel()
                app.press(.escape)
                try await app.waitUntil("Escape closes the panel") { app.panel == nil }
            }
        }

        /// The demo once still ran when the panel was opened again.
        @Test func theDemoEndsWithThePanel() async throws {
            let home = try FakeHome()
            let before = home.agentFiles
            try await withApp(home) { app in
                try await app.openPanel()
                try await app.press("Watch a demo race")
                try await app.waitFor("This is a demo")
                try await app.closePanel()
                try await app.openPanel()
                try await app.waitFor("No agent is connected yet")
                #expect(!app.shows("This is a demo") && !app.shows("checkout-app"))

                try await app.press("Watch a demo race")
                try await app.press("End demo")
                try await app.waitFor("No agent is connected yet")
                #expect(!app.shows("This is a demo"))
            }
            #expect(home.agentFiles == before)
        }

        @Test func moreThanSixCarsAreBehindAButton() async throws {
            try await withApp(try FakeHome(), ["--demo", "nine-agents"]) { app in
                try await app.openPanel()
                try await app.press("Show 3 more")
                try await app.press("Show less")
                _ = try await app.waitForControl("Show 3 more")
            }
        }

        @Test func aRightClickOffersSettingsAndQuit() async throws {
            try await withApp(try FakeHome(), quits: true) { app in
                func choose(_ name: String) async throws {
                    try await app.clickIcon(right: true)
                    try await app.wait("the menu has “\(name)”") {
                        app.icon?.all.first { $0.role == "AXMenuItem" && $0.texts.contains(name) }
                    }.pressWithoutAnswer()
                }
                try await choose("Settings…")
                try await app.waitFor("Show in menu bar")
                try await choose("Quit \(TestCopy.name)")
            }
        }

        @Test func aSecondCopySaysThatOneIsOpen() async throws {
            let home = try FakeHome()
            try await withApp(home) { first in
                try await withApp(home) { second in
                    try await second.openPanel()
                    try await second.waitFor("\(TestCopy.name) is already open")
                }
                #expect(try !first.status().contains("does not answer"))
            }
        }
    }
}
