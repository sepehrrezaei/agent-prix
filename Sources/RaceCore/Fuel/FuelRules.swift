import Foundation

/// One limit as the first view shows it.
public struct LimitReading: Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case unknown
        case fine
        case low
        case empty
    }

    public var level: Limit.Level
    public var status: Status
    /// Nil when the service gives no time. Then leave the time out.
    public var refuelsAt: Date?

    public init(level: Limit.Level, status: Status, refuelsAt: Date? = nil) {
        self.level = level
        self.status = status
        self.refuelsAt = refuelsAt
    }
}

/// What the row of one account shows before anyone clicks it.
public enum TankReading: Hashable, Sendable {
    case unknown
    case payPerUse
    case noLimit
    /// Nil means that the service does not report that limit, so its place
    /// stays empty. That differs from a limit it names without a number.
    /// Only windows outside the two standard columns were reported.
    case otherLimits(LimitReading)
    case limits(fiveHour: LimitReading?, weekly: LimitReading?)
}

/// Turns what a service reports into what people see. It knows no plans: a tank
/// holds whatever was reported, and the details list all of it.
///
/// A limit without a group covers the whole account. A limit with a group
/// covers only the agents that use that model group.
public struct FuelRules: Hashable, Sendable {
    public static let defaultLowPercent = 25

    /// A limit is low when it shows less than this.
    public var lowPercent: Int

    public init(lowPercent: Int = FuelRules.defaultLowPercent) {
        self.lowPercent = lowPercent
    }

    public func reading(of tank: Tank, at now: Date) -> TankReading {
        switch tank.fuel {
        case .unknown: .unknown
        case .payPerUse: .payPerUse
        case .noLimit: .noLimit
        case .limits(let limits) where limits.isEmpty: .unknown
        case .limits(let limits):
            if limits.allSatisfy({ $0.window == .other }),
               let other = reading(of: .other, in: limits, at: now) {
                .otherLimits(other)
            } else {
                .limits(
                    fiveHour: reading(of: .fiveHour, in: limits, at: now),
                    weekly: reading(of: .weekly, in: limits, at: now)
                )
            }
        }
    }

    /// One limit for the details, by the same rules as the first view.
    public func reading(of limit: Limit, at now: Date) -> LimitReading {
        // The number is from before the limit refuelled, and nobody has
        // reported a new one yet. Saying "full" would be a guess.
        if let refuelsAt = limit.refuelsAt, refuelsAt <= now {
            return LimitReading(level: .unknown, status: .unknown)
        }
        return LimitReading(level: limit.level, status: status(of: limit.level), refuelsAt: limit.refuelsAt)
    }

    /// Whether an agent is known to have no fuel.
    ///
    /// - Parameter limitGroup: The model group the agent uses. Nil if it is not
    ///   known: then every group has to be empty.
    public func isOutOfFuel(_ tank: Tank, limitGroup: String?, at now: Date) -> Bool {
        // An empty list says nothing about fuel. `.reported` never makes one, but
        // decoding can.
        guard case .limits(let limits) = tank.fuel, !limits.isEmpty, !hasCreditsLeft(tank) else { return false }

        func hasEmptyLimit(_ group: String?) -> Bool {
            limits.contains { $0.group == group && reading(of: $0, at: now).status == .empty }
        }
        if hasEmptyLimit(nil) { return true }

        let groups = Set(limits.map(\.group))
        if let limitGroup, groups.contains(limitGroup) { return hasEmptyLimit(limitGroup) }
        // Limits without a group count too: they are not empty, so the agent
        // may be using those.
        return groups.allSatisfy(hasEmptyLimit)
    }

    private func status(of level: Limit.Level) -> LimitReading.Status {
        guard case .left(let fuel) = level else { return .unknown }
        if fuel.isEmpty { return .empty }
        // Judged on the percent people see, so "25%" is never marked as low.
        return fuel.percent < lowPercent ? .low : .fine
    }

    private func reading(of window: LimitWindow, in limits: [Limit], at now: Date) -> LimitReading? {
        let matching = limits.filter { $0.window == window }
        let wholeAccount = matching.filter { $0.group == nil }
        if !wholeAccount.isEmpty { return tightest(wholeAccount, at: now) }

        var groups: [String?] = []
        for limit in matching where !groups.contains(limit.group) { groups.append(limit.group) }
        let readings = groups.compactMap { group in
            tightest(matching.filter { $0.group == group }, at: now)
        }
        if let lowest = lowestWithFuel(readings) { return lowest }
        if let unknown = readings.first(where: { $0.status == .unknown }) { return unknown }
        // Every group is empty, so there is fuel again when the first one refuels.
        return readings.min { ($0.refuelsAt ?? .distantFuture) < ($1.refuelsAt ?? .distantFuture) }
    }

    /// All these limits apply at once, so one empty limit is enough to stop.
    private func tightest(_ limits: [Limit], at now: Date) -> LimitReading? {
        let readings = limits.map { reading(of: $0, at: now) }
        let empty = readings.filter { $0.status == .empty }
        if var last = empty.first {
            // Fuel returns when the last of them refuels, if all give a time.
            let times = empty.compactMap(\.refuelsAt)
            last.refuelsAt = times.count == empty.count ? times.max() : nil
            return last
        }
        return lowestWithFuel(readings) ?? readings.first
    }

    private func lowestWithFuel(_ readings: [LimitReading]) -> LimitReading? {
        var lowest: (reading: LimitReading, fuel: FuelLeft)?
        for reading in readings {
            guard case .left(let fuel) = reading.level, !fuel.isEmpty else { continue }
            if let current = lowest, current.fuel <= fuel { continue }
            lowest = (reading, fuel)
        }
        return lowest?.reading
    }

    /// With credits left an agent can go on after its limit is empty.
    private func hasCreditsLeft(_ tank: Tank) -> Bool {
        switch tank.extraCredits {
        case .unlimited: true
        case .amount(let amount, _): amount > 0
        case nil: false
        }
    }
}
