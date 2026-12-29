import RaceCore

/// Which lane is where while the panel is open.
///
/// Cars that wait for the user are at the top, or they could stay hidden below
/// "Show more". Other lanes keep their order, also after an answer.
struct LaneOrder: Equatable {
    private(set) var agents: [Agent] = []

    init(_ agents: [Agent] = []) {
        update(with: agents)
    }

    /// `keepsPlaces`: the pointer is on the lanes, and nothing may jump under it.
    /// Only a car that starts to wait still moves. A car that left keeps its lane,
    /// parked, until the pointer is gone.
    mutating func update(with news: [Agent], keepsPlaces: Bool = false) {
        let latest = Dictionary(news.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let known = Set(agents.map(\.id))
        let wasWaiting = Set(agents.filter { $0.state == .needsYou }.map(\.id))

        agents = agents.compactMap { old in
            if let agent = latest[old.id] { return agent }
            guard keepsPlaces else { return nil }
            var gone = old
            gone.state = .parked
            gone.helperCount = nil
            return gone
        } + news.filter { !known.contains($0.id) }

        for agent in agents where agent.state == .needsYou && !wasWaiting.contains(agent.id) {
            agents.removeAll { $0.id == agent.id }
            // Below those that already wait.
            agents.insert(agent, at: agents.firstIndex { !wasWaiting.contains($0.id) || $0.state != .needsYou } ?? 0)
            // Keep several new ones in their own order.
            if let index = agents.firstIndex(where: { $0.id == agent.id }) {
                var end = index
                while end + 1 < agents.count, agents[end + 1].state == .needsYou { end += 1 }
                agents.insert(agents.remove(at: index), at: end)
            }
        }
        if !keepsPlaces {
            agents = agents.filter { $0.state == .needsYou } + agents.filter { $0.state != .needsYou }
        }
    }
}
