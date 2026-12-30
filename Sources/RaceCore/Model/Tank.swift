import Foundation

/// The part of a limit that is left, from 0 (empty) to 1 (full).
///
/// It cannot hold "unknown": a service that gives no number has no `FuelLeft`.
public struct FuelLeft: Hashable, Comparable, Sendable, Codable {
    public let fraction: Double

    /// Nil when the value is not a real number. Values outside 0 to 1 are cut
    /// off, because services report a little more than 100% used at times.
    public init?(fraction: Double) {
        guard fraction.isFinite else { return nil }
        self.fraction = min(max(fraction, 0), 1)
    }

    public init?(percentUsed: Double) {
        self.init(fraction: (100 - percentUsed) / 100)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let value = FuelLeft(fraction: try container.decode(Double.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a real number")
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(fraction)
    }

    public var isEmpty: Bool { fraction == 0 }

    /// Whole percent to show. 0 and 100 appear only when they are exactly true,
    /// so a nearly empty limit never reads as empty.
    public var percent: Int {
        if fraction == 0 { return 0 }
        if fraction == 1 { return 100 }
        return min(max(Int((fraction * 100).rounded()), 1), 99)
    }

    public static func < (lhs: FuelLeft, rhs: FuelLeft) -> Bool {
        lhs.fraction < rhs.fraction
    }
}

/// How long a limit lasts before it refuels.
public enum LimitWindow: Hashable, Sendable, Codable {
    case fiveHour
    case weekly
    /// Summarized when neither standard window is reported.
    case other

    public init(minutes: Int) {
        switch minutes {
        case 5 * 60: self = .fiveHour
        case 7 * 24 * 60: self = .weekly
        default: self = .other
        }
    }
}

/// One limit that a service reports.
public struct Limit: Hashable, Sendable, Codable {
    public enum Level: Hashable, Sendable, Codable {
        /// The service named this limit but gave no number.
        case unknown
        case left(FuelLeft)
    }

    /// As shown in the details, such as "5-hour".
    public var name: String
    /// The model group it belongs to, such as "Gemini". Nil without groups.
    public var group: String?
    public var window: LimitWindow
    public var level: Level
    /// Nil when the service gives no time.
    public var refuelsAt: Date?

    public init(name: String, group: String? = nil, window: LimitWindow, level: Level, refuelsAt: Date? = nil) {
        self.name = name
        self.group = group
        self.window = window
        self.level = level
        self.refuelsAt = refuelsAt
    }
}

/// Credits on top of a subscription.
public enum ExtraCredits: Hashable, Sendable, Codable {
    /// The unit is as the service reports it, such as "USD", or nil.
    case amount(Decimal, unit: String?)
    case unlimited
}

/// What is left on one account.
public struct Tank: Identifiable, Hashable, Sendable, Codable {
    public enum Fuel: Hashable, Sendable, Codable {
        /// Nothing reported yet. Shown as "Unknown", never as 0%.
        case unknown
        /// Every limit the service reports, in its order. Make this case with
        /// `Fuel.reported(_:)`, which turns an empty list into `unknown`.
        case limits([Limit])
        case payPerUse
        /// A model on this Mac.
        case noLimit

        public static func reported(_ limits: [Limit]) -> Fuel {
            limits.isEmpty ? .unknown : .limits(limits)
        }
    }

    public var account: AccountID
    /// Shown beside the service name when it has several accounts.
    public var accountName: String?
    public var fuel: Fuel
    /// Nil when the service does not report credits.
    public var extraCredits: ExtraCredits?
    /// When the service last gave these numbers. Nil when it never did.
    public var updatedAt: Date?

    public var id: AccountID { account }

    public init(
        account: AccountID,
        accountName: String? = nil,
        fuel: Fuel = .unknown,
        extraCredits: ExtraCredits? = nil,
        updatedAt: Date? = nil
    ) {
        self.account = account
        self.accountName = accountName
        self.fuel = fuel
        self.extraCredits = extraCredits
        self.updatedAt = updatedAt
    }
}

extension Tank {
    /// After this time, numbers that look older win too. Limits can also fill up
    /// early, for example with a bigger plan, and that looks the same.
    private static let trustedFor: TimeInterval = 30 * 60

    /// This tank with what another session heard, or nil if that is older.
    ///
    /// A session repeats the numbers from its own last answer. Until a limit
    /// refuels it only goes down, so of two numbers the lower one is newer. This
    /// holds for each limit on its own.
    func updated(byHearing heard: Tank) -> Tank? {
        guard case .limits(var limits) = heard.fuel else { return nil }
        guard case .limits(let known) = fuel else { return heard }

        func match(_ limit: Limit, in limits: [Limit]) -> Limit? {
            limits.first { $0.name == limit.name && $0.group == limit.group }
        }
        let isTrusted = updatedAt.flatMap { mine in heard.updatedAt.map { $0 < mine + Self.trustedFor } } ?? false
        var keepsOurs = false
        for index in limits.indices {
            guard let ours = match(limits[index], in: known) else { continue }
            if limits[index].level == .unknown {
                // A session leaves out a limit that has just refuelled. The number
                // we have turns into "Unknown" by itself at that time.
                limits[index] = ours
            } else if isTrusted, limits[index].isOlder(than: ours) {
                limits[index] = ours
                keepsOurs = true
            }
        }
        limits += known.filter { match($0, in: limits) == nil }
        if keepsOurs, limits.count == known.count, limits.allSatisfy(known.contains) { return nil }
        var tank = heard
        tank.fuel = .limits(limits)
        // Not newer than the number that stays, or that would be trusted for ever.
        if keepsOurs { tank.updatedAt = updatedAt }
        return tank
    }
}

private extension Limit {
    func isOlder(than other: Limit) -> Bool {
        guard case .left(let fuel) = level, case .left(let otherFuel) = other.level,
              let refuelsAt, let otherRefuelsAt = other.refuelsAt else { return false }
        // The same moment can be reported a few seconds apart.
        let difference = refuelsAt.timeIntervalSince(otherRefuelsAt)
        if abs(difference) > 60 { return difference < 0 }
        return fuel > otherFuel
    }
}
