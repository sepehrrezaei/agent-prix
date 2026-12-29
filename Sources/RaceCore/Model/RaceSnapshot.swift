/// Everything the screens draw, at one moment.
///
/// Real agents and the demo both end up here, so a screen cannot tell them apart.
public struct RaceSnapshot: Hashable, Sendable, Codable {
    public var agents: [Agent]
    public var tanks: [Tank]

    public init(agents: [Agent] = [], tanks: [Tank] = []) {
        self.agents = agents
        self.tanks = tanks
    }

    public func hiding(_ services: Set<ServiceID>) -> RaceSnapshot {
        RaceSnapshot(
            agents: agents.filter { !services.contains($0.service) },
            tanks: tanks.filter { !services.contains($0.account.service) })
    }
}
