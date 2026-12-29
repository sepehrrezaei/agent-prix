// Adapted from CodexBar (UsageFetcher.swift, response types)
// https://github.com/steipete/CodexBar at 4fe80b9893462a85ea3a472f76afdcba2d913a27
// Copyright (c) 2026 Peter Steinberger, MIT licence. See CREDITS.md.

import Foundation
import RaceCore

/// The answer to `account/rateLimits/read`.
///
/// Every field is read on its own, so one that is missing or has changed does
/// not lose the others.
struct CodexRateLimits: Decodable {
    /// The account's main limits. Nil if they cannot be read.
    var main: Pool?
    /// All limits by id, the main ones included. Older versions leave it out.
    var pools: [String: Pool]

    struct Pool: Decodable {
        var id: String?
        var name: String?
        var primary: Window?
        var secondary: Window?
        var spending: Spending?
        var credits: Credits?

        private enum CodingKeys: String, CodingKey {
            case limitId, limitName, primary, secondary, individualLimit, credits
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = container.value(.limitId)
            name = container.value(.limitName)
            primary = container.value(.primary)
            secondary = container.value(.secondary)
            spending = container.value(.individualLimit)
            credits = container.value(.credits)
        }
    }

    struct Window: Decodable {
        var usedPercent: Double?
        var minutes: Int?
        var refuelsAt: Date?

        private enum CodingKeys: String, CodingKey {
            case usedPercent, windowDurationMins, resetsAt
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            usedPercent = container.number(.usedPercent)
            minutes = container.number(.windowDurationMins).flatMap { Int(exactly: $0) }
            refuelsAt = container.time(.resetsAt)
        }
    }

    /// The most that a workspace lets one person spend.
    struct Spending: Decodable {
        var percentLeft: Double?
        var refuelsAt: Date?

        private enum CodingKeys: String, CodingKey {
            case limit, used, remainingPercent, resetsAt
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            percentLeft = container.number(.remainingPercent)
            if percentLeft == nil, let limit = container.number(.limit), limit > 0,
                let used = container.number(.used) {
                percentLeft = (limit - used) / limit * 100
            }
            refuelsAt = container.time(.resetsAt)
        }
    }

    struct Credits: Decodable {
        var hasCredits: Bool?
        var unlimited: Bool?
        var balance: String?
    }

    private enum CodingKeys: String, CodingKey {
        case rateLimits, rateLimitsByLimitId
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let entries: [String: PoolEntry]? = container.value(.rateLimitsByLimitId)
        pools = (entries ?? [:]).compactMapValues(\.pool)
        // The main limits are among the others too, as "codex".
        main = container.value(.rateLimits) ?? pools["codex"]
        if main == nil, pools.isEmpty {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No limits"))
        }
    }

    /// Nil for a pool that cannot be read, so the others stay.
    private struct PoolEntry: Decodable {
        var pool: Pool?

        init(from decoder: any Decoder) throws {
            pool = try? Pool(from: decoder)
        }
    }

    func tank(account: AccountID, now: Date) -> Tank {
        // The main limits have no group, because they are for the whole account.
        var limits = main?.limits(group: nil) ?? []
        let others = pools.filter { key, pool in
            // Without an id, "codex" is the main one.
            (pool.id ?? key) != (main?.id ?? "codex")
        }
        for (key, pool) in others.sorted(by: { $0.key < $1.key }) {
            limits += pool.limits(group: pool.name ?? pool.id ?? key)
        }
        return Tank(account: account, fuel: .reported(limits), extraCredits: main?.extraCredits, updatedAt: now)
    }
}

extension CodexRateLimits.Pool {
    fileprivate func limits(group: String?) -> [Limit] {
        var limits = [primary, secondary].compactMap { $0 }.map { window in
            Limit(
                name: window.name, group: group,
                window: window.minutes.map(LimitWindow.init(minutes:)) ?? .other,
                level: Limit.Level(FuelLeft(percentUsed: window.usedPercent ?? .nan)),
                refuelsAt: window.refuelsAt)
        }
        if let spending {
            // A group of its own: when it is used up, the other limits may
            // still have fuel.
            limits.append(Limit(
                name: "Spending", group: group.map { "\($0), spending" } ?? "Spending", window: .other,
                level: Limit.Level(FuelLeft(fraction: (spending.percentLeft ?? .nan) / 100)),
                refuelsAt: spending.refuelsAt))
        }
        return limits
    }

    /// Nil when there are none, so that nobody reads about credits they never had.
    fileprivate var extraCredits: ExtraCredits? {
        guard let credits else { return nil }
        if credits.unlimited == true { return .unlimited }
        guard credits.hasCredits == true, let balance = credits.balance.flatMap({ Decimal(string: $0) }) else {
            return nil
        }
        return .amount(balance, unit: nil)
    }
}

extension CodexRateLimits.Window {
    fileprivate var name: String {
        guard let minutes, minutes > 0 else { return "Limit" }
        if minutes == 7 * 24 * 60 { return "Weekly" }
        if minutes % (24 * 60) == 0 { return "\(minutes / (24 * 60))-day" }
        if minutes % 60 == 0 { return "\(minutes / 60)-hour" }
        return "\(minutes)-minute"
    }
}

extension Limit.Level {
    /// No number means unknown, never empty.
    init(_ fuel: FuelLeft?) {
        self = fuel.map(Limit.Level.left) ?? .unknown
    }
}

extension KeyedDecodingContainer {
    fileprivate func value<Value: Decodable>(_ key: Key) -> Value? {
        try? decodeIfPresent(Value.self, forKey: key)
    }

    /// Some versions send a number as text.
    fileprivate func number(_ key: Key) -> Double? {
        let number: Double? = value(key)
        let text: String? = value(key)
        return number ?? text.flatMap(Double.init)
    }

    fileprivate func time(_ key: Key) -> Date? {
        number(key).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
    }
}
