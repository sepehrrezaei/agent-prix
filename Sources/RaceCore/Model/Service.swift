/// A service that runs agents or models, such as Codex.
///
/// Not an enum, so that a connector or an outside tool can add a service
/// without a change to the core.
public struct ServiceID: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let claudeCode = ServiceID(rawValue: "claude-code")
    public static let codex = ServiceID(rawValue: "codex")
    public static let antigravity = ServiceID(rawValue: "antigravity")
    /// Any model server on this Mac. The account tells the servers apart.
    public static let localModel = ServiceID(rawValue: "local-model")

    /// The services that run agents, in the order of the screens.
    public static let agentServices = [claudeCode, codex, antigravity]

    /// The name people see. A service we do not know shows its own id.
    public var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .localModel: "Local model"
        default: rawValue
        }
    }
}

/// One account at a service. All agents of an account share one tank.
public struct AccountID: Hashable, Sendable, Codable {
    public let service: ServiceID
    /// Tells accounts of one service apart, such as a settings folder.
    /// Never an email address or a login token.
    public let key: String

    public init(service: ServiceID, key: String = AccountID.defaultKey) {
        self.service = service
        self.key = key
    }

    public static let defaultKey = "default"
}
