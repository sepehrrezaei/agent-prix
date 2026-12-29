import Foundation

/// Changes a part of a JSON file and keeps every other byte: the spaces, the line
/// breaks and the spelling of the user's own values.
struct JSONEdit {
    /// The file after the change.
    private(set) var data = Data()
    /// The places in `data` that are new. Without them it is the old file again,
    /// if `keepsAll`.
    private(set) var added: [Range<Int>] = []
    /// Whether every byte of the old file is still there.
    var keepsAll: Bool { kept == bytes.count }

    private let bytes: [UInt8]
    private var kept = 0
    private var newLine = "\n"
    /// One level, as the file has it.
    private var step = "  "

    /// Nil if the file cannot be read, or if the result would not say the same as `new`. New
    /// members and items can only go last, as `HookPlan` adds them.
    init?(_ old: Data, to new: JSONText) {
        bytes = Array(old)
        if bytes.isEmpty {
            add(String(decoding: new.data, as: UTF8.self))
        } else {
            guard let root = JSONText.node(old) else { return nil }
            if bytes.contains(0x0D) { newLine = "\r\n" }
            if let first = root.children.first, let level = Self.indent(text(root.range.lowerBound + 1..<first.start)),
               !level.isEmpty { step = level }
            keep(0..<root.range.lowerBound)
            change(root, to: new, indent: "")
            keep(root.range.upperBound..<bytes.count)
        }
        guard let result = JSONText(data), result.meansTheSame(as: new) else { return nil }
    }

    /// The file without these places.
    static func removing(_ places: [Range<Int>], from data: Data) -> Data? {
        let bytes = Array(data)
        var rest = Data()
        var position = 0
        for place in places {
            guard place.lowerBound >= position, place.upperBound <= bytes.count else { return nil }
            rest += bytes[position..<place.lowerBound]
            position = place.upperBound
        }
        return rest + bytes[position...]
    }

    // MARK: Writing

    private mutating func keep(_ range: Range<Int>) {
        data += bytes[range]
        kept += range.count
    }

    private mutating func add(_ text: String) {
        guard !text.isEmpty else { return }
        let start = data.count
        data += Data(text.utf8)
        if let last = added.last, last.upperBound == start {
            added[added.count - 1] = last.lowerBound..<data.count
        } else {
            added.append(start..<data.count)
        }
    }

    private func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }

    /// What stands before the text on its line. Nil if `space` has no line break.
    private static func indent(_ space: String) -> String? {
        let bytes = Array(space.utf8)
        return bytes.lastIndex(of: 0x0A).map { String(decoding: bytes[($0 + 1)...], as: UTF8.self) }
    }

    // MARK: Changing

    private mutating func change(_ node: JSONText.Node, to new: JSONText, indent: String) {
        if node.value == new { return keep(node.range) }
        switch (node.value, new) {
        case (.object(let members), .object(let wanted)):
            var next = 0
            var stays: [(child: Int, value: JSONText)] = []
            for (index, member) in members.enumerated() where next < wanted.count && wanted[next].key == member.key {
                stays.append((index, wanted[next].value))
                next += 1
            }
            change(node, keeping: stays, indent: indent, adding: wanted[next...].map { ("\($0.key): ", $0.value) })
        case (.array(let items), .array(let wanted)):
            var next = 0
            var stays: [(child: Int, value: JSONText)] = []
            for (index, item) in items.enumerated() where next < wanted.count {
                // One that differs was changed, unless what we want comes later.
                guard item == wanted[next] || !items[(index + 1)...].contains(wanted[next]) else { continue }
                stays.append((index, wanted[next]))
                next += 1
            }
            change(node, keeping: stays, indent: indent, adding: wanted[next...].map { ("", $0) })
        case (.scalar, .scalar(let raw)):
            changeText(node, to: new, raw: raw)
        default:
            add(new.written(indent: indent, step: step, newLine: newLine))
        }
    }

    private mutating func change(
        _ node: JSONText.Node, keeping stays: [(child: Int, value: JSONText)], indent: String,
        adding new: [(key: String, value: JSONText)]
    ) {
        let children = node.children
        let inside = node.range.lowerBound + 1
        let end = node.range.upperBound - 1
        keep(node.range.lowerBound..<inside)
        defer { keep(end..<node.range.upperBound) }
        if stays.isEmpty, new.isEmpty { return }

        let isObject = if case .object = node.value { true } else { false }
        let space = inside..<(children.first?.start ?? end)
        let ownIndent = Self.indent(text(space))
        if children.isEmpty {
            let inner = indent + step
            let lines = new.map { "\(newLine)\(inner)\($0.key)\(written($0.value, indent: inner))" }
                .joined(separator: ",")
            if ownIndent != nil {
                add(lines)
                keep(space)
            } else {
                keep(space)
                add(lines + newLine + indent)
            }
            return
        }

        keep(space)
        for (number, stay) in stays.enumerated() {
            let child = children[stay.child]
            // The comma and the space before it.
            if number > 0 { keep(children[stay.child - 1].node.range.upperBound..<child.start) }
            keep(child.start..<child.node.range.lowerBound)
            change(child.node, to: stay.value, indent: ownIndent ?? indent)
        }
        for (number, member) in new.enumerated() {
            if number > 0 || !stays.isEmpty { add(",") }
            if let ownIndent {
                add("\(newLine)\(ownIndent)\(member.key)\(written(member.value, indent: ownIndent))")
            } else if isObject {
                let inner = indent + step
                add("\(newLine)\(inner)\(member.key)\(written(member.value, indent: inner))")
                if number == new.count - 1 { add(newLine + indent) }
            } else {
                add(" \(member.value.onOneLine)")
            }
        }
        keep(children[children.count - 1].node.range.upperBound..<end)
    }

    private func written(_ value: JSONText, indent: String) -> String {
        value.written(indent: indent, step: step, newLine: newLine)
    }

    /// Keeps the spelling of the part that both texts have.
    private mutating func changeText(_ node: JSONText.Node, to new: JSONText, raw: String) {
        let inside = node.range.lowerBound + 1..<max(node.range.lowerBound + 1, node.range.upperBound - 1)
        if let old = node.value.text, let text = new.text {
            if let (before, after) = Self.around(old, in: text) {
                keep(node.range.lowerBound..<inside.lowerBound)
                add(JSONText.escaped(before))
                keep(inside)
                add(JSONText.escaped(after))
                return keep(inside.upperBound..<node.range.upperBound)
            }
            if let (before, after) = Self.around(text, in: old) {
                let (start, end) = (Array(JSONText.escaped(before).utf8), Array(JSONText.escaped(after).utf8))
                let own = bytes[inside]
                if own.count >= start.count + end.count, own.starts(with: start),
                   own.suffix(end.count).elementsEqual(end) {
                    keep(node.range.lowerBound..<inside.lowerBound)
                    keep(inside.lowerBound + start.count..<inside.upperBound - end.count)
                    return keep(inside.upperBound..<node.range.upperBound)
                }
            }
        }
        add(raw)
    }

    /// What is before and behind the last place of `part`.
    private static func around(_ part: String, in whole: String) -> (String, String)? {
        guard !part.isEmpty, let place = whole.range(of: part, options: [.literal, .backwards]) else { return nil }
        return (String(whole[..<place.lowerBound]), String(whole[place.upperBound...]))
    }
}
