import Foundation

/// What a connector tells the core about one agent.
///
/// There is no field for conversation or question text, and none may be added:
/// a connector drops that text before it makes an event.
public struct AgentEvent: Hashable, Sendable, Codable {
    public enum Kind: Hashable, Sendable, Codable {
        /// The session is open but has not started work.
        case appeared
        case working
        case needsYou
        case finished
        /// Its own work is done, and only its helpers still work. It says nothing
        /// more unless one of them wakes it.
        case finishedExceptHelpers
        /// Stopped by the user or by an error, so there is no flag.
        case interrupted
        /// A local model that is in memory but cannot report when it is busy.
        case loaded
        case helperStarted(id: String)
        case helperFinished(id: String)
        /// The session ended, so the car leaves at once.
        case left
    }

    public var agent: AgentID
    public var kind: Kind
    public var time: Date
    /// The helper (sub-agent) in which this happened. Nil for the agent itself.
    /// The agent is always the parent, so a helper never gets its own car.
    public var helper: String?
    /// The fields below may be nil when an event does not say. The core then
    /// keeps what it already knows.
    public var account: AccountID?
    public var projectFolder: String?
    public var hostApp: HostApp?
    public var sessionName: String?
    /// The model group whose limits this agent uses, as named in `Limit.group`.
    public var limitGroup: String?
    /// True when a reported model has no known group. Absent in older
    /// messages and when the connector has no new information.
    public var clearsLimitGroup: Bool?
    /// A model call ended without starting new work. Older helpers omit this.
    public var endedInvocation: Bool?
    /// The agent's own process, used to check whether it still runs.
    public var process: RunningProcess?

    public init(
        agent: AgentID,
        kind: Kind,
        time: Date,
        helper: String? = nil,
        account: AccountID? = nil,
        projectFolder: String? = nil,
        hostApp: HostApp? = nil,
        sessionName: String? = nil,
        limitGroup: String? = nil,
        process: RunningProcess? = nil
    ) {
        self.agent = agent
        self.kind = kind
        self.time = time
        self.helper = helper
        self.account = account
        self.projectFolder = projectFolder
        self.hostApp = hostApp
        self.sessionName = sessionName
        self.limitGroup = limitGroup
        self.process = process
    }
}
