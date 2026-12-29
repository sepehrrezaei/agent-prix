import Foundation

/// JSON that keeps the order of its keys and the spelling of every value, so
/// that a settings file looks the same after we change one part of it.
///
/// `JSONSerialization` would sort or shuffle the keys of the user's file.
indirect enum JSONText: Equatable {
    struct Member: Equatable {
        /// As written in the file, with quotes.
        var key: String
        var value: JSONText
    }

    case object([Member])
    case array([JSONText])
    /// A string, number, true, false or null, as written in the file.
    case scalar(String)

    static func string(_ text: String) -> JSONText { .scalar(quoted(text)) }

    static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        // A string can always be encoded.
        return String(decoding: try! encoder.encode(text), as: UTF8.self)
    }

    /// As it stands between the quotes.
    static func escaped(_ text: String) -> String { String(quoted(text).dropFirst().dropLast()) }

    /// The text inside a string's quotes. Nil for any other value.
    var text: String? {
        guard case .scalar(let raw) = self, raw.hasPrefix("\"") else { return nil }
        return Self.unquoted(raw)
    }

    private static func unquoted(_ raw: String) -> String? {
        try? JSONDecoder().decode(String.self, from: Data(raw.utf8))
    }

    var items: [JSONText]? {
        if case .array(let items) = self { items } else { nil }
    }

    /// The value of a key. Setting nil removes the key; a new key goes last.
    subscript(key: String) -> JSONText? {
        get {
            guard case .object(let members) = self else { return nil }
            return members.last { Self.unquoted($0.key) == key }?.value
        }
        set {
            guard case .object(var members) = self else { return }
            let index = members.lastIndex { Self.unquoted($0.key) == key }
            switch (index, newValue) {
            case (let index?, let value?): members[index].value = value
            case (let index?, nil): members.remove(at: index)
            case (nil, let value?): members.append(Member(key: Self.quoted(key), value: value))
            case (nil, nil): break
            }
            self = .object(members)
        }
    }

    /// Whether both say the same, in any order of the keys and any spelling.
    func meansTheSame(as other: JSONText) -> Bool {
        switch (self, other) {
        case (.object(let mine), .object(let others)):
            func names(_ members: [Member]) -> Set<String?> { Set(members.map { Self.unquoted($0.key) }) }
            return names(mine) == names(others) && names(mine).allSatisfy { name in
                guard let name, let value = self[name], let otherValue = other[name] else { return false }
                return value.meansTheSame(as: otherValue)
            }
        case (.array(let mine), .array(let others)):
            return mine.count == others.count && zip(mine, others).allSatisfy { $0.meansTheSame(as: $1) }
        case (.scalar(let mine), .scalar(let others)):
            if let text { return text == other.text }
            return mine == others || (Double(mine).map { $0 == Double(others) } ?? false)
        default:
            return false
        }
    }

    // MARK: Writing

    /// With two spaces for each level, as the services write their files.
    var data: Data { Data((written(indent: "") + "\n").utf8) }

    /// `indent` is what stands before the line that it begins on.
    func written(indent: String, step: String = "  ", newLine: String = "\n") -> String {
        let inner = indent + step
        func block(_ open: String, _ lines: [String], _ close: String) -> String {
            open + newLine + lines.map { inner + $0 }.joined(separator: ",\(newLine)") + newLine + indent + close
        }
        func text(_ value: JSONText) -> String { value.written(indent: inner, step: step, newLine: newLine) }
        switch self {
        case .scalar(let raw): return raw
        case .object(let members) where members.isEmpty: return "{}"
        case .array(let items) where items.isEmpty: return "[]"
        case .object(let members): return block("{", members.map { "\($0.key): \(text($0.value))" }, "}")
        case .array(let items): return block("[", items.map(text), "]")
        }
    }

    var onOneLine: String {
        switch self {
        case .scalar(let raw): raw
        case .object(let members):
            "{" + members.map { "\($0.key): \($0.value.onOneLine)" }.joined(separator: ", ") + "}"
        case .array(let items): "[" + items.map(\.onOneLine).joined(separator: ", ") + "]"
        }
    }

    // MARK: Reading

    /// Nil unless `data` is strict JSON. A file with comments is refused too,
    /// because the comments would be lost.
    init?(_ data: Data) {
        guard let node = Self.node(data) else { return nil }
        self = node.value
    }

    /// A value and where it stands in the file.
    struct Node {
        var value: JSONText
        var range: Range<Int>
        /// The members or items. A member starts at its key.
        var children: [(start: Int, node: Node)] = []
    }

    static func node(_ data: Data) -> Node? {
        guard (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil else { return nil }
        var reader = Reader(bytes: Array(data))
        guard let node = reader.node(), reader.isAtEnd else { return nil }
        return node
    }

    private struct Reader {
        let bytes: [UInt8]
        var position = 0

        init(bytes: [UInt8]) {
            self.bytes = bytes
        }

        var isAtEnd: Bool {
            mutating get {
                skipSpace()
                return position == bytes.count
            }
        }

        private mutating func skipSpace() {
            while position < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[position]) { position += 1 }
        }

        /// Moves past `character` if it comes next.
        private mutating func skip(_ character: Unicode.Scalar) -> Bool {
            skipSpace()
            guard position < bytes.count, bytes[position] == UInt8(ascii: character) else { return false }
            position += 1
            return true
        }

        mutating func node() -> Node? {
            skipSpace()
            let start = position
            var children: [(start: Int, node: Node)] = []
            if skip("{") {
                var members: [Member] = []
                if skip("}") { return Node(value: .object([]), range: start..<position) }
                repeat {
                    guard let key = node(), case .scalar(let name) = key.value, skip(":"),
                          let value = node() else { return nil }
                    members.append(Member(key: name, value: value.value))
                    children.append((key.range.lowerBound, value))
                } while skip(",")
                guard skip("}") else { return nil }
                return Node(value: .object(members), range: start..<position, children: children)
            }
            if skip("[") {
                if skip("]") { return Node(value: .array([]), range: start..<position) }
                repeat {
                    guard let item = node() else { return nil }
                    children.append((item.range.lowerBound, item))
                } while skip(",")
                guard skip("]") else { return nil }
                return Node(value: .array(children.map(\.node.value)), range: start..<position, children: children)
            }
            return scalar().map { Node(value: $0, range: start..<position) }
        }

        private mutating func scalar() -> JSONText? {
            let start = position
            if skip("\"") {
                while position < bytes.count, bytes[position] != UInt8(ascii: "\"") {
                    position += bytes[position] == UInt8(ascii: "\\") ? 2 : 1
                }
                position += 1
            } else {
                while position < bytes.count, !Array(",:]} \t\r\n".utf8).contains(bytes[position]) { position += 1 }
            }
            guard position > start, position <= bytes.count else { return nil }
            return .scalar(String(decoding: bytes[start..<position], as: UTF8.self))
        }
    }
}
