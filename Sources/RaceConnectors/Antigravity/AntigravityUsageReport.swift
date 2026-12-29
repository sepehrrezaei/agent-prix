// Adapted from CodexBar (AntigravityQuotaSummaryParser.swift, parseCLIUsageReport)
// https://github.com/steipete/CodexBar at 4fe80b9893462a85ea3a472f76afdcba2d913a27
// Copyright (c) 2026 Peter Steinberger, MIT licence. See CREDITS.md.

import Foundation
import RaceCore

/// What `agy usage --json` prints.
struct AntigravityUsageReport: Decodable {
    struct Command: Decodable {
        var name: String
        var data: Usage
    }
    struct Usage: Decodable {
        var groups: [Group]?
    }
    /// Models that share their limits.
    struct Group: Decodable {
        var name: String?
        var buckets: [Bucket]?
    }
    struct Bucket: Decodable {
        var id: String?
        var name: String?
        var window: String?
        var remainingFraction: Double?
        var resetTime: String?
        var disabled: Bool?
    }

    var status: String
    var command: Command

    /// Every limit of every group, or an empty list for a report we cannot read.
    static func limits(in data: Data) -> [Limit] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let report = try? decoder.decode(Self.self, from: data),
            report.status == "SUCCESS", report.command.name == "usage"
        else { return [] }
        return (report.command.data.groups ?? []).flatMap { group in
            (group.buckets ?? []).map { $0.limit(group: group.name ?? "Other models") }
        }
    }
}

extension AntigravityUsageReport.Bucket {
    fileprivate func limit(group: String) -> Limit {
        // Two limits can share a window, so their own names come first.
        let reported = name.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
        let known: (name: String, window: LimitWindow)? = switch window {
        case "5h": ("5-hour", .fiveHour)
        case "weekly": ("Weekly", .weekly)
        default: nil
        }
        let fuel = disabled == true ? nil : remainingFraction.flatMap(FuelLeft.init(fraction:))
        return Limit(
            name: reported ?? known?.name ?? id ?? "Limit", group: group, window: known?.window ?? .other,
            level: Limit.Level(fuel), refuelsAt: resetTime.flatMap(Self.date))
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
