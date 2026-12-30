import AppKit
import ApplicationServices
import Foundation

/// Starts the test copy of the app, runs the test, and ends the app again. A test
/// fails if the app is not awake at its end, unless it quits the app.
@MainActor
func withApp(
    _ home: FakeHome, _ arguments: [String] = [], quits: Bool = false, _ test: @MainActor (TestApp) async throws -> Void
) async throws {
    let app = try await TestApp(home, arguments)
    defer { app.end() }
    do {
        try await test(app)
        try await app.wait(quits ? "the app quits" : "the app still answers at the end") {
            (quits ? app.hasQuit : app.isAwake) ? true : nil
        }
    } catch {
        app.saveOutline()
        throw error
    }
}

/// The built app in a process of its own, used from outside like a person does.
@MainActor
final class TestApp {
    enum Key: CGKeyCode { case enter = 36, escape = 53, a = 0, g = 5 }

    private let dutch = ProcessInfo.processInfo.environment["E2E_LANGUAGE"] == "nl"
    let home: FakeHome
    private let process = Process()
    private let started = ContinuousClock.now
    /// The clicks with the pointer, to find out later why one had no effect.
    private var clicks: [String] = []
    private var root: Element { Element(ref: AXUIElementCreateApplication(process.processIdentifier)) }

    init(_ home: FakeHome, _ arguments: [String] = []) async throws {
        guard ["en", "nl"].contains(ProcessInfo.processInfo.environment["E2E_LANGUAGE"] ?? "en") else {
            throw Problem("E2E_LANGUAGE must be en or nl.")
        }
        guard let app = TestCopy.app else { throw Problem("Run scripts/e2e.sh") }
        guard AXIsProcessTrusted() else {
            throw Problem("The tests may not use the app. Allow your terminal in System Settings, "
                + "Privacy & Security, Accessibility. Then open the terminal again.")
        }
        self.home = home
        process.executableURL = URL(filePath: FakeHome.sandbox)
        process.arguments = home.underRules([
            app.appending(path: "Contents/MacOS/\(TestCopy.slug)").path(percentEncoded: false),
            "-AppleLanguages", dutch ? "(nl,en)" : "(en)",
            "-AppleLocale", dutch ? "nl_NL" : "en_US",
        ] + arguments)
        process.environment = home.environment
        try process.run()
        do {
            try await wait("the app starts") { self.root.children.isEmpty ? nil : true }
        } catch {
            end()
            throw error
        }
        AXUIElementSetMessagingTimeout(root.ref, 3)
        // SwiftUI then tells about all of its elements.
        AXUIElementSetAttributeValue(root.ref, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    func end() {
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }

    /// It ended by itself, and did not crash.
    var hasQuit: Bool {
        !process.isRunning && process.terminationReason == .exit && process.terminationStatus == 0
    }

    /// A crashed or frozen app shows nothing at all, so it looks as if everything
    /// that a test waits for were gone.
    var isAwake: Bool {
        guard process.isRunning else { return false }
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(root.ref, "AXRole" as CFString, &role) == .success
    }

    /// What the status command prints.
    func status() throws -> String {
        guard let app = TestCopy.app else { throw Problem("Run scripts/e2e.sh") }
        let command = app.appending(path: "Contents/Helpers/\(TestCopy.slug)-status").path(percentEncoded: false)
        return try run(FakeHome.sandbox, home.underRules([command]), environment: home.environment).output
    }

    // MARK: Waiting

    /// Looks again and again until there is something.
    @discardableResult
    func wait<Found>(
        _ what: String, seconds: Double = 15, for look: @MainActor () throws -> Found?
    ) async throws -> Found {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if let found = try look() { return found }
            try await Task.sleep(for: .milliseconds(100))
        } while Date() < end
        throw Problem("Waited \(Int(seconds)) seconds, but this did not happen: \(what)")
    }

    /// Only an app that answers can show that something is gone.
    func waitUntil(_ what: String, seconds: Double = 15, isGone: @MainActor () -> Bool) async throws {
        try await wait("\(what), and the app still answers", seconds: seconds) {
            // The second look is right after an answer.
            isGone() && self.isAwake && isGone() ? true : nil
        }
    }

    // MARK: Looking

    var windows: [Element] {
        // The panel has no title bar, and is not always in the list of windows.
        let others = root.children.filter { !["AXMenuBar", "AXWindow"].contains($0.role) }
        return root.elements("AXWindows") + others
    }

    private var everything: [Element] { windows.flatMap(\.all) }

    /// Whether this text is on screen, alone or as a part of a longer one.
    func shows(_ text: String) -> Bool { everything.contains { $0.texts.contains { $0.contains(text) } } }

    /// The first thing on screen with this text.
    func element(_ text: String) -> Element? { everything.first { $0.texts.contains { $0.contains(text) } } }

    /// The page that hangs on a window.
    var sheet: Element? { everything.first { $0.role == "AXSheet" } }

    func waitFor(_ text: String, seconds: Double = 15) async throws {
        try await wait("“\(text)” is on screen", seconds: seconds) { self.shows(text) ? true : nil }
    }

    func waitUntilGone(_ text: String, seconds: Double = 15) async throws {
        try await waitUntil("“\(text)” is gone", seconds: seconds) { !self.shows(text) }
    }

    private static let controls: Set = ["AXButton", "AXCheckBox", "AXSwitch", "AXMenuItem", "AXRadioButton"]

    /// A button, switch or checkbox with exactly this name.
    func control(_ name: String) -> Element? {
        everything.first { Self.controls.contains($0.role) && $0.texts.contains(name) }
    }

    func waitForControl(_ name: String) async throws -> Element {
        try await wait("there is “\(name)”") { self.control(name) }
    }

    /// Not a button with the same name in another window.
    func switchControl(_ name: String) -> Element? {
        everything.first { ["AXCheckBox", "AXSwitch"].contains($0.role) && $0.texts.contains(name) }
    }

    func waitForSwitch(_ name: String) async throws -> Element {
        try await wait("there is a switch “\(name)”") { self.switchControl(name) }
    }

    /// One whose name has this in it, such as a lane or a file.
    func waitForControl(containing text: String) async throws -> Element {
        try await wait("there is something to press with “\(text)”") {
            self.everything.first { element in
                Self.controls.contains(element.role) && element.texts.contains { $0.contains(text) }
            }
        }
    }

    func press(_ name: String) async throws {
        let control = try await wait("“\(name)” can be pressed") {
            self.control(name).flatMap { $0.isEnabled ? $0 : nil }
        }
        try control.press()
    }

    /// Not a switch with the same name in another window.
    func pressButton(_ name: String) async throws {
        try await wait("the button “\(name)” can be pressed") {
            self.everything.first { $0.role == "AXButton" && $0.texts.contains(name) && $0.isEnabled }
        }.press()
    }

    func field(_ name: String) async throws -> Element {
        try await wait("there is a field “\(name)”") {
            self.everything.first { element in
                element.role == "AXTextField" && (element.identifier == name
                    || element.texts.contains(name) || element.attribute("AXPlaceholderValue") as? String == name)
            }
        }
    }

    // MARK: The icon and the panel

    var icon: Element? {
        guard let bar = root.attribute("AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        return Element(ref: bar as! AXUIElement).children.first
    }

    /// With the real pointer, because where the click lands is part of the test. It
    /// never clicks in another app: then the test fails.
    func clickIcon(right: Bool = false) async throws {
        // The menu bar of the Mac loses many clicks on an icon that is only just there.
        if clicks.isEmpty {
            try await wait("the icon is in the menu bar") { self.icon }
            try await Task.sleep(for: .seconds(2))
        }
        // A new icon slides in from below the menu bar. Before it is there, a click
        // would land in the window of another app. The test never clicks again: a
        // click that is lost later is a mistake to find.
        var last: CGRect?
        let frame: CGRect
        do {
            frame = try await wait("the icon stands still in the menu bar") {
                let now = self.icon?.frame
                defer { last = now }
                guard let now, now.width > 0, now == last, self.owner(at: now.center) == self.pid else { return nil }
                return now
            }
        } catch {
            guard let last else { throw error }
            throw Problem("\(error). It is at \(last), and a click there would land in \(nameOfOwner(at: last.center))")
        }
        let point = frame.center
        let button: CGMouseButton = right ? .right : .left
        func post(_ type: CGEventType) async throws {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)?
                .post(tap: .cghidEventTap)
            try await Task.sleep(for: .milliseconds(60))
        }
        try await post(.mouseMoved)
        // Icons can move at any time, for example when another app starts.
        guard icon?.frame == frame, owner(at: point) == pid else {
            throw Problem("The icon moved, so the test did not click. There is now \(nameOfOwner(at: point))")
        }
        clicks.append("\(right ? "Right" : "Left") click at \(point), \(ContinuousClock.now - started) after the start")
        try await post(right ? .rightMouseDown : .leftMouseDown)
        try await post(right ? .rightMouseUp : .leftMouseUp)
    }

    private var pid: pid_t { process.processIdentifier }

    /// The app that a click at this point would reach.
    private func owner(at point: CGPoint) -> pid_t? {
        var found: AXUIElement?, owner: pid_t = 0
        let screen = AXUIElementCreateSystemWide()
        guard AXUIElementCopyElementAtPosition(screen, Float(point.x), Float(point.y), &found) == .success,
              let found, AXUIElementGetPid(found, &owner) == .success else { return nil }
        return owner
    }

    private func nameOfOwner(at point: CGPoint) -> String {
        guard let owner = owner(at: point) else { return "something unknown" }
        return NSRunningApplication(processIdentifier: owner)?.localizedName ?? "process \(owner)"
    }

    /// The panel is the only window with a button for Settings.
    var panel: Element? {
        windows.first { window in
            window.all.contains { element in
                element.role == "AXButton" && element.texts.contains { ["Settings…", "Settings"].contains($0) }
            }
        }
    }

    @discardableResult
    func openPanel() async throws -> Element {
        if let panel { return panel }
        try await clickIcon()
        return try await wait("the panel opens") { self.panel }
    }

    func closePanel() async throws {
        guard panel != nil else { return }
        try await clickIcon()
        try await waitUntil("the panel closes") { self.panel == nil }
        // Once the same click opened it again a moment later.
        try await Task.sleep(for: .milliseconds(400))
        guard panel == nil else { throw Problem("The panel closed, and opened again by itself") }
    }

    func openSettings(_ page: String? = nil) async throws {
        try await openPanel()
        try await press("Settings…")
        // The window can still be open on another page.
        try await press("General")
        try await waitFor("Show in menu bar")
        if let page { try await press(page) }
    }

    // MARK: Typing

    /// Goes to this app and to no other, also when another one is in front.
    func press(_ key: Key) {
        for isDown in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: key.rawValue, keyDown: isDown)?
                .postToPid(process.processIdentifier)
        }
    }

    /// Types like a person, but only while this app is in front. Otherwise the
    /// words would land in whatever else is open.
    private func type(_ key: CGKeyCode, _ flags: CGEventFlags = [], text: String? = nil) async throws {
        try await bringToFront()
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: isDown) else { continue }
            event.flags = flags
            if let text {
                let letters = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: letters.count, unicodeString: letters)
            }
            event.post(tap: .cghidEventTap)
        }
        try await Task.sleep(for: .milliseconds(15))
    }

    func bringToFront() async throws {
        try await wait("the app is in front") {
            if self.root.attribute("AXFrontmost") as? Bool == true { return true }
            AXUIElementSetAttributeValue(self.root.ref, "AXFrontmost" as CFString, kCFBooleanTrue)
            return nil
        }
    }

    /// Replaces what is in the field.
    func type(_ text: String, into field: Element) async throws {
        try await bringToFront()
        field.focus()
        try await wait("the field has the keyboard") { field.attribute("AXFocused") as? Bool == true ? true : nil }
        try await type(Key.a.rawValue, .maskCommand)
        for letter in text { try await type(0, text: String(letter)) }
    }

    // MARK: The windows of the Mac for files

    /// The app opens it in the Documents folder. The buttons have the same
    /// identifiers in every language.
    func save(as name: String, replacing: Bool = false) async throws {
        let field = try await field("saveAsNameTextField")
        try await type(name, into: field)
        if replacing {
            // The Mac asks first, above the same window. Both buttons can answer with an
            // error although they work, because what they are in changes at once. The
            // next step finds a press that did nothing.
            try await wait("the file can be saved") { self.button("OKButton") }.pressWithoutAnswer()
            let button = try await wait("the Mac asks whether to replace the file") {
                (self.control("Replace") ?? self.control("Vervang")).flatMap { $0.isEnabled ? $0 : nil }
            }
            if dutch {
                let label = button.texts.contains("Vervang") ? "Vervang" : "Replace"
                print("Dutch run, macOS replacement button: \(label)")
            }
            button.pressWithoutAnswer()
            try await waitUntil("the file window closes") {
                !self.everything.contains { $0.identifier == "OKButton" }
            }
        } else {
            try await pressInFileWindow("OKButton")
        }
    }

    private func button(_ identifier: String) -> Element? {
        everything.first { $0.identifier == identifier && $0.isEnabled }
    }

    func choose(_ file: URL) async throws {
        try await wait("the window to choose a file opens") {
            self.everything.contains { $0.identifier == "OKButton" } ? true : nil
        }
        try await type(Key.g.rawValue, [.maskCommand, .maskShift])
        let place = try await field("PathTextField")
        try await type(file.path(percentEncoded: false), into: place)
        try await type(Key.enter.rawValue)
        try await pressInFileWindow("OKButton")
    }

    func pressInFileWindow(_ identifier: String) async throws {
        let button = try await wait("the file window has its button \(identifier)") {
            self.button(identifier)
        }
        try button.press()
        try await waitUntil("the file window closes") {
            !self.everything.contains { $0.identifier == identifier }
        }
    }

    // MARK: After a failure

    func saveOutline() {
        guard let folder = TestCopy.failures else { return }
        let text = windows.map { $0.outline() }.joined(separator: "\n")
            + "\nCLICKS\n" + clicks.joined(separator: "\n") + "\nSTATUS\n" + ((try? status()) ?? "No answer")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let time = Date().formatted(.iso8601.timeSeparator(.omitted))
        let file = folder.appending(path: "screen-\(time)-\(UUID().uuidString.prefix(4)).txt")
        try? Data(text.utf8).write(to: file)
        print("What was on screen is in \(file.path(percentEncoded: false))")
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
