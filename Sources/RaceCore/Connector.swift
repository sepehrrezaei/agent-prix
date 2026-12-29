import Foundation

/// One piece of news from a connector. A connector for activity sends agents, a
/// connector for limits sends tanks, and one connector may send both.
public enum ConnectorUpdate: Hashable, Sendable, Codable {
    case agent(AgentEvent)
    /// Replaces what was known about this account.
    case tank(Tank)
    /// What one session last heard about its account. Another session may have
    /// heard newer numbers, so the core compares them. Without limits it only
    /// says that the account exists.
    case heard(Tank)
    /// The account is gone, such as a local server that stopped.
    case noTank(AccountID)
}

/// The part all connectors share. A service has one connector that follows
/// `PushConnector`, `PollConnector` or both.
public protocol Connector: Sendable {
    var service: ServiceID { get }
}

/// What a service hands to the helper, for example through a hook.
public struct HookInput: Sendable {
    /// Exactly what arrived on standard input. It can hold private text.
    public var payload: Data
    public var environment: [String: String]
    /// The agent that called the hook. Nil if it cannot be found.
    public var process: RunningProcess?
    /// Whether that process belongs to no app, and may serve several windows.
    /// Its environment is then that of whoever started it first.
    public var isShared: Bool
    public var receivedAt: Date

    public init(
        payload: Data,
        environment: [String: String] = [:],
        process: RunningProcess? = nil,
        isShared: Bool = false,
        receivedAt: Date
    ) {
        self.payload = payload
        self.environment = environment
        self.process = process
        self.isShared = isShared
        self.receivedAt = receivedAt
    }
}

/// For a service that calls us, through a hook or a status line.
///
/// This runs inside the helper, before every tool call of the agent. It must be
/// quick, and must not read files or wait. Only the updates it returns leave
/// the helper, so conversation text is dropped here.
public protocol PushConnector: Connector {
    /// Returns an empty list for input it does not know.
    func updates(from input: HookInput) -> [ConnectorUpdate]
    /// What the hook must print so that the agent goes on as if there were no
    /// hook. Nil to print nothing. Never a decision about the agent's work.
    func answer(to input: HookInput) -> String?
}

extension PushConnector {
    public func answer(to input: HookInput) -> String? { nil }
}

/// For a service that we have to ask. This runs inside the app.
public protocol PollConnector: Connector {
    var pollInterval: Duration { get }
    /// Never throws: a missing or broken service gives a tank that is `unknown`,
    /// or an empty list. Must stop soon after its task is cancelled.
    func poll(now: Date) async -> [ConnectorUpdate]
}
