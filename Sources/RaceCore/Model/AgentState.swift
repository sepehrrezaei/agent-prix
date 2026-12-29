/// What an agent is doing. The screens draw one car state for each case.
public enum AgentState: String, Hashable, Sendable, Codable, CaseIterable {
    case working
    /// Waits for the user. People see this as "Your turn".
    case needsYou
    case finished
    case parked
    /// The limit this agent uses is known to be empty.
    case outOfFuel
    /// No news for a while, and not checked yet.
    case noSignal
    /// A local model that is in memory but cannot report when it is busy.
    case loaded
}
