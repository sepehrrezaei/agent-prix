import ApplicationServices
import Foundation

/// Something on screen, as VoiceOver finds it. The tests see and press only what
/// a person who uses VoiceOver can see and press.
@MainActor
struct Element {
    let ref: AXUIElement

    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ref, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func text(_ name: String) -> String? {
        guard let text = attribute(name) as? String, !text.isEmpty else { return nil }
        return text
    }

    var role: String { text("AXRole") ?? "" }
    var identifier: String { text("AXIdentifier") ?? "" }
    var texts: [String] { ["AXTitle", "AXDescription", "AXValue"].compactMap { text($0) } }
    var isEnabled: Bool { attribute("AXEnabled") as? Bool ?? true }
    /// Of a switch or a checkbox.
    var isOn: Bool { (attribute("AXValue") as? NSNumber)?.boolValue ?? false }
    var children: [Element] { elements("AXChildren") }

    func elements(_ name: String) -> [Element] {
        (attribute(name) as? [AXUIElement] ?? []).map { Element(ref: $0) }
    }

    /// From the top left corner of the main screen.
    var frame: CGRect? {
        guard let place = attribute("AXPosition"), let size = attribute("AXSize"),
              CFGetTypeID(place) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(place as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }

    /// This one and all in it, in reading order.
    var all: [Element] {
        var found: [Element] = []
        func add(_ element: Element, depth: Int) {
            guard depth < 60, found.count < 5000 else { return }
            found.append(element)
            for child in element.children { add(child, depth: depth + 1) }
        }
        add(self, depth: 0)
        return found
    }

    func press() throws {
        guard isEnabled else { throw Problem("\(texts) is switched off, so it cannot be pressed") }
        let result = AXUIElementPerformAction(ref, "AXPress" as CFString)
        // An action can take longer than we wait for its answer. Each test looks for
        // what has to come of it, so a frozen app is still found.
        guard result == .success || result == .cannotComplete else {
            throw Problem("\(texts) cannot be pressed (\(result.rawValue))")
        }
    }

    /// For a button that goes away or gets covered when it is pressed. The caller has
    /// to wait for what comes of it.
    func pressWithoutAnswer() { AXUIElementPerformAction(ref, "AXPress" as CFString) }

    func focus() { AXUIElementSetAttributeValue(ref, "AXFocused" as CFString, kCFBooleanTrue) }

    /// All that is on screen, for a person who has to find out why a test failed.
    func outline(depth: Int = 0) -> String {
        guard depth < 60 else { return "" }
        let state = isEnabled ? "" : " (off)"
        let name = identifier.isEmpty ? "" : " #\(identifier)"
        let own = String(repeating: "  ", count: depth) + "\(role)\(name) \(texts)\(state)\n"
        return children.reduce(own) { $0 + $1.outline(depth: depth + 1) }
    }
}
