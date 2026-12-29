import ApplicationServices
import Testing

/// Starts the real app and uses it like a person: with the pointer, the keyboard
/// and what VoiceOver reads. Only made-up agents and settings take part.
///
/// Run these with `scripts/e2e.sh`. See docs/end-to-end-tests.md.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(4)), .enabled(if: TestCopy.app != nil, "Run scripts/e2e.sh"))
struct EndToEnd {
    /// scripts/e2e.sh asks this first, so that a missing permission is told once.
    @Test func mayUseOtherApps() {
        #expect(AXIsProcessTrusted(), """
            Allow your terminal in System Settings, Privacy & Security, Accessibility. \
            Then open the terminal again.
            """)
    }

    /// Asked first too: without this, a mistake could change a file of a person.
    @Test func mayNotWriteInTheRealHomeFolder() throws {
        let home = try FakeHome([])
        // A new name each time, so this cannot touch a file that is there already.
        let name = "\(TestCopy.slug)-\(UUID().uuidString)"
        func canWrite(in folder: URL) throws -> Bool {
            let file = folder.appending(path: name)
            defer { try? FileManager.default.removeItem(at: file) }
            let command = home.underRules(["/usr/bin/touch", file.path(percentEncoded: false)])
            _ = try run(FakeHome.sandbox, command, environment: home.environment)
            return FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
        }
        try FileManager.default.createDirectory(at: TestCopy.ownFolder, withIntermediateDirectories: true)
        #expect(try canWrite(in: home.folder), "The rules refuse everything, so this proves nothing")
        #expect(try canWrite(in: TestCopy.ownFolder))
        #expect(try !canWrite(in: TestCopy.realHome))
        #expect(try !canWrite(in: TestCopy.realHome.appending(path: "Library")))
    }
}

/// Steps that many tests share.
extension TestApp {
    /// From the open connect page to the page that says how it went.
    func connect(_ services: [FakeService], of found: [FakeService]) async throws {
        for service in found where !services.contains(service) {
            try await waitForSwitch("Connect \(service.name)").press()
        }
        try await press(services.count == 1 ? "Connect 1 agent" : "Connect \(services.count) agents")
        // Asked only when there is a file to save.
        try await wait("the next page opens") {
            self.shows("Show me the race") || self.shows("Connect without a backup") ? true : nil
        }
        if shows("Connect without a backup") { try await press("Connect without a backup") }
        try await waitFor("Show me the race")
    }

    /// The connect page offers exactly these, and no other agent that was found.
    func waitForChoice(_ services: [FakeService], of found: [FakeService]) async throws {
        for service in found {
            let isWanted = services.contains(service)
            try await wait("the switch of \(service.name) is \(isWanted ? "on" : "off")") {
                self.switchControl("Connect \(service.name)")?.isOn == isWanted ? true : nil
            }
        }
    }

    func connectFromPanel(_ services: [FakeService], of found: [FakeService] = FakeService.allCases) async throws {
        try await openPanel()
        try await press("Connect my agents")
        try await connect(services, of: found)
        try await press("Show me the race")
        try await wait("the panel opens") { self.panel }
    }
}
