import Foundation

/// Names one agent session. Two agents in one folder have different sessions.
public struct AgentID: Hashable, Sendable, Codable {
    public let service: ServiceID
    public let session: String

    public init(service: ServiceID, session: String) {
        self.service = service
        self.session = session
    }
}

/// The app an agent runs in, such as Terminal.
public struct HostApp: Hashable, Sendable, Codable {
    public var name: String
    /// Needed to bring the app to the front. Nil if it is not known.
    public var bundleIdentifier: String?

    public init(name: String, bundleIdentifier: String? = nil) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
    }
}

/// Time worked today, without the time spent waiting for the user.
///
/// It holds a start time instead of a running total, so a screen can count up
/// without a new update from the core every second.
public struct WorkTime: Hashable, Sendable, Codable {
    /// Stretches of work that ended today.
    public var completed: TimeInterval
    /// When the current stretch began, or midnight if it began before today.
    /// Nil when the agent is not working.
    public var runningSince: Date?

    public init(completed: TimeInterval = 0, runningSince: Date? = nil) {
        self.completed = completed
        self.runningSince = runningSince
    }

    public func total(at now: Date) -> TimeInterval {
        completed + current(at: now)
    }

    /// The current stretch only.
    public func current(at now: Date) -> TimeInterval {
        guard let runningSince else { return 0 }
        return max(0, now.timeIntervalSince(runningSince))
    }
}

/// One running agent, as the screens see it: one lane and one car.
public struct Agent: Identifiable, Hashable, Sendable, Codable {
    public let id: AgentID
    /// The account whose tank this agent uses.
    public var account: AccountID
    /// The model group whose limits it uses, as named in `Limit.group`. Nil when
    /// it is not known.
    public var limitGroup: String?
    /// Full path. The lane shows its last part.
    public var projectFolder: String?
    public var hostApp: HostApp?
    /// The name the service gives the session, if it gives one.
    public var sessionName: String?
    /// 1 for the first agent of its service in this folder, 2 for the next.
    /// It does not change while the agent runs.
    public var numberInFolder: Int
    /// Running helpers. Nil when the service does not report them, which is not
    /// the same as 0.
    public var helperCount: Int?
    public var state: AgentState
    public var stateSince: Date
    public var workedToday: WorkTime

    public var service: ServiceID { id.service }

    public init(
        id: AgentID,
        account: AccountID,
        limitGroup: String? = nil,
        projectFolder: String? = nil,
        hostApp: HostApp? = nil,
        sessionName: String? = nil,
        numberInFolder: Int = 1,
        helperCount: Int? = nil,
        state: AgentState,
        stateSince: Date,
        workedToday: WorkTime = WorkTime()
    ) {
        self.id = id
        self.account = account
        self.limitGroup = limitGroup
        self.projectFolder = projectFolder
        self.hostApp = hostApp
        self.sessionName = sessionName
        self.numberInFolder = numberInFolder
        self.helperCount = helperCount
        self.state = state
        self.stateSince = stateSince
        self.workedToday = workedToday
    }
}
