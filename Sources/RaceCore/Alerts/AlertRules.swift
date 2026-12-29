import Foundation

/// The limits that are low or empty and were told, until they refuel. Saved, so
/// that a restart of the app does not tell them again.
public struct AlertLog: Hashable, Sendable, Codable {
    struct Entry: Hashable, Sendable, Codable {
        var account: AccountID
        var limit: String
        var group: String?
        var isEmpty: Bool
        var lowestPercent: Int
        var refuelsAt: Date?
    }

    var entries: [Entry] = []

    public init() {}
}

/// Finds what is new between one moment of the race and the next.
///
/// Give it everything, also what people hid or switched off. Otherwise that
/// would look new when it comes back.
struct AlertRules {
    var fuel = FuelRules()
    var log = AlertLog()
    private var states: [AgentID: AgentState] = [:]
    /// The agents that wait and were told already.
    private var toldWaiting: Set<AgentID> = []

    /// Reports of one limit can differ a little. Only a bigger rise means that
    /// it refuelled before its time.
    private static let refuelledRise = 10

    /// `codex exec` sends a question that it refuses by itself, within 2.2 seconds
    /// in the recordings. Only a question that stays needs a person.
    private static let questionStays: TimeInterval = 3

    init(log: AlertLog = AlertLog()) {
        self.log = log
    }

    /// - Parameter isWanted: Only to choose between two alerts about one limit.
    ///   The result can hold others that nobody asked for.
    mutating func alerts(
        for race: RaceSnapshot, at now: Date, isWanted: (RaceAlert) -> Bool = { _ in true }
    ) -> [RaceAlert] {
        var alerts: [RaceAlert] = []
        for agent in race.agents {
            if agent.state == .finished, states[agent.id] != .finished { alerts.append(.finished(agent)) }
            guard agent.state == .needsYou else {
                toldWaiting.remove(agent.id)
                continue
            }
            if !toldWaiting.contains(agent.id), now >= agent.stateSince + Self.questionStays {
                toldWaiting.insert(agent.id)
                alerts.append(.waiting(agent))
            }
        }
        toldWaiting.formIntersection(race.agents.map(\.id))
        states = Dictionary(uniqueKeysWithValues: race.agents.map { ($0.id, $0.state) })

        for tank in race.tanks {
            guard case .limits(let limits) = tank.fuel else { continue }
            for limit in limits {
                if let alert = alert(for: limit, of: tank, among: limits, at: now, isWanted: isWanted) {
                    alerts.append(alert)
                }
            }
        }
        return alerts
    }

    /// For a new low level. People just set it, so what is low now is no news.
    mutating func use(_ fuel: FuelRules, for race: RaceSnapshot, at now: Date) {
        guard fuel != self.fuel else { return }
        self.fuel = fuel
        for tank in race.tanks {
            guard case .limits(let limits) = tank.fuel else { continue }
            for limit in limits {
                let status = fuel.reading(of: limit, at: now).status
                if status == .fine { log.entries.removeAll { $0.isFor(limit, of: tank) } }
                if status == .low { note(limit, of: tank, at: now) }
            }
        }
    }

    private mutating func alert(
        for limit: Limit, of tank: Tank, among limits: [Limit], at now: Date, isWanted: (RaceAlert) -> Bool
    ) -> RaceAlert? {
        let reading = fuel.reading(of: limit, at: now)
        let told = log.entries.first { $0.isFor(limit, of: tank) }
        let hasRefuelled = told.map { told in
            if let refuelsAt = told.refuelsAt, refuelsAt <= now { return true }
            return (reading.percent ?? 0) >= told.lowestPercent + Self.refuelledRise
        } ?? false
        if hasRefuelled { log.entries.removeAll { $0.isFor(limit, of: tank) } }

        if reading.status == .low || reading.status == .empty { note(limit, of: tank, at: now) }

        let wasEmpty = told?.isEmpty == true
        if reading.status == .empty { return hasRefuelled || !wasEmpty ? .empty(tank, limit) : nil }
        if hasRefuelled, wasEmpty {
            // Another empty limit still stops the same agents.
            let isStillEmpty = limits.contains {
                $0 != limit && ($0.group == nil || $0.group == limit.group)
                    && fuel.reading(of: $0, at: now).status == .empty
            }
            if isStillEmpty { return nil }
            // It can be low as well. One alert is enough, but not none.
            if reading.status != .low || isWanted(.refuelled(tank, limit)) { return .refuelled(tank, limit) }
        }
        return reading.status == .low && (told == nil || hasRefuelled) ? .low(tank, limit) : nil
    }

    private mutating func note(_ limit: Limit, of tank: Tank, at now: Date) {
        guard let percent = fuel.reading(of: limit, at: now).percent else { return }
        if let index = log.entries.firstIndex(where: { $0.isFor(limit, of: tank) }) {
            log.entries[index].isEmpty = log.entries[index].isEmpty || percent == 0
            log.entries[index].lowestPercent = min(log.entries[index].lowestPercent, percent)
            log.entries[index].refuelsAt = limit.refuelsAt
        } else {
            log.entries.append(AlertLog.Entry(
                account: tank.account, limit: limit.name, group: limit.group, isEmpty: percent == 0,
                lowestPercent: percent, refuelsAt: limit.refuelsAt))
        }
    }
}

private extension AlertLog.Entry {
    func isFor(_ limit: Limit, of tank: Tank) -> Bool {
        account == tank.account && self.limit == limit.name && group == limit.group
    }
}

private extension LimitReading {
    var percent: Int? {
        guard case .left(let fuel) = level else { return nil }
        return fuel.percent
    }
}
