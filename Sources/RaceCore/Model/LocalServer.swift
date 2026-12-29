import Foundation

/// A server with models on this Mac.
///
/// It has only a port and no host, so it can never lead to another computer,
/// whatever is typed or stands in the settings file.
public struct LocalServer: Hashable, Sendable, Codable, Identifiable {
    public let port: Int

    // The usual ports of these programs.
    public static let ollama = LocalServer(knownPort: 11434)
    public static let lmStudio = LocalServer(knownPort: 1234)
    public static let llamaCpp = LocalServer(knownPort: 8080)
    /// In the order of the screens.
    public static let known = [ollama, lmStudio, llamaCpp]

    public var id: Int { port }

    private init(knownPort: Int) { port = knownPort }

    /// Nil for anything but an address on this Mac. Takes what people copy, such
    /// as "localhost:8080" or "http://127.0.0.1:8080/v1".
    public init?(address: String) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: text.contains("://") ? text : "http://" + text),
              parts.scheme?.lowercased() == "http", parts.user == nil, parts.password == nil,
              let host = parts.host?.lowercased(),
              ["localhost", "127.0.0.1", "::1", "[::1]", "0.0.0.0"].contains(host) else { return nil }
        self.init(port: parts.port ?? 80)
    }

    private init?(port: Int) {
        guard (1...65_535).contains(port) else { return nil }
        self.port = port
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let server = LocalServer(port: try container.decode(Int.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a port")
        }
        self = server
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(port)
    }

    public var name: String {
        switch self {
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .llamaCpp: "llama.cpp"
        default: "localhost:\(port)"
        }
    }

    /// The first two are the same as for Claude Code on these servers.
    public var account: AccountID {
        let key = switch self {
        case .ollama: "ollama"
        case .lmStudio: "lm-studio"
        case .llamaCpp: "llama-cpp"
        default: name
        }
        return AccountID(service: .localModel, key: key)
    }
}

/// What the app heard from a server that the user added.
public enum LocalServerStatus: Hashable, Sendable {
    case notRunning
    /// It is there, but gave no useful answer for a while.
    case notAnswering
    /// It answers only to a key, and we never ask for one.
    case needsKey
    /// Something answers, but it is no server that we know.
    case unknown
    case running(models: Int, busySignal: BusySignal)

    public enum BusySignal: Hashable, Sendable {
        case none
        case reported
        /// Asking for it counts as use, so the server never puts its model to sleep.
        case reportedButKeepsAwake
    }
}
