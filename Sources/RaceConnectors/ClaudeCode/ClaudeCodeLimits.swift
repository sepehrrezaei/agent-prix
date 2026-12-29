// Adapted from NosyNotch (Usage.swift: ingestClaudeStatusLine)
// https://github.com/ddkbs/nosynotch at fe57a8eb9602f7487cf3de2c5e10bca9428c6631
// Copyright (c) 2026 David Kubus, MIT licence. See CREDITS.md.

import Foundation
import RaceCore

/// Which account an agent uses. Each settings folder has its own sign-in, and a
/// local model needs none.
struct ClaudeCodeAccount: Equatable {
    var id: AccountID
    /// Nil for the usual folder.
    var name: String?

    private init(id: AccountID, name: String?) {
        self.id = id
        self.name = name
    }

    init(environment: [String: String]) {
        if let program = Self.modelProgram(at: environment["ANTHROPIC_BASE_URL"] ?? "") {
            self.init(id: AccountID(service: .localModel, key: program.key), name: program.name)
            return
        }
        let home = environment["HOME"] ?? NSHomeDirectory()
        self.init(folder: environment["CLAUDE_CONFIG_DIR"] ?? "", home: home)
    }

    /// The program with models that Claude Code was sent to, or nil for Claude.
    ///
    /// Only the addresses from the guides of these programs count. Any other
    /// address may lead to Claude after all, such as a company's gateway, and
    /// then the Claude tank is the right one. See docs/recorded-events.md.
    private static func modelProgram(at address: String) -> (key: String, name: String)? {
        guard let url = URL(string: address), let host = url.host()?.lowercased() else { return nil }
        if host == "ollama.com" { return ("ollama", "Ollama") }
        guard ["localhost", "127.0.0.1", "::1", "0.0.0.0"].contains(host) else { return nil }
        return switch url.port {
        case 11434: ("ollama", "Ollama")
        case 1234: ("lm-studio", "LM Studio")
        default: nil
        }
    }

    init(folder: String, home: String) {
        func standard(_ path: String) -> String {
            let path = (path as NSString).standardizingPath
            return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
        let folder = standard(folder)
        guard !folder.isEmpty, folder != standard(home + "/.claude") else {
            id = AccountID(service: .claudeCode)
            return
        }
        id = AccountID(service: .claudeCode, key: folder)
        let last = (folder as NSString).lastPathComponent
        name = [".claude-", ".claude_"].first { last.hasPrefix($0) && last != $0 }
            .map { String(last.dropFirst($0.count)) } ?? last
    }
}

/// Claude Code tells what is left only to its status line. So all this can do is
/// say which accounts there are: each is "Unknown" until a session reports.
///
/// The desktop app has no status line, so an account used only there stays that
/// way. https://github.com/anthropics/claude-code/issues/41456
public struct ClaudeCodeLimits: PollConnector {
    public let service = ServiceID.claudeCode
    public let pollInterval = Duration.seconds(300)
    private let home: URL
    private let environment: [String: String]

    public init() {
        self.init(home: .homeDirectory, environment: ProcessInfo.processInfo.environment)
    }

    init(home: URL, environment: [String: String]) {
        self.home = home
        self.environment = environment
    }

    public func poll(now: Date) async -> [ConnectorUpdate] {
        HookPlan.claudeCode.files(home: home, environment: environment).map { file in
            let account = ClaudeCodeAccount(
                folder: file.deletingLastPathComponent().path(percentEncoded: false),
                home: home.path(percentEncoded: false))
            return .heard(Tank(account: account.id, accountName: account.name))
        }
    }

    /// From the data of a status line.
    /// https://code.claude.com/docs/en/statusline
    static func tank(from payload: HookPayload, account: ClaudeCodeAccount, at now: Date) -> Tank {
        var tank = Tank(account: account.id, accountName: account.name)
        guard let report = payload.part("rate_limits") else { return tank }

        func limit(_ key: String, _ name: String, _ window: LimitWindow) -> Limit? {
            guard let part = report.part(key) else { return nil }
            return Limit(
                name: name, window: window,
                level: Limit.Level(FuelLeft(percentUsed: part.number("used_percentage") ?? .nan)),
                refuelsAt: part.number("resets_at").flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil })
        }
        let fiveHour = limit("five_hour", "5-hour", .fiveHour)
        let weekly = limit("seven_day", "Weekly", .weekly)
        var limits: [Limit] = []
        if fiveHour != nil || weekly != nil {
            // A subscription has both. One is left out just after it refuelled.
            limits = [
                fiveHour ?? Limit(name: "5-hour", window: .fiveHour, level: .unknown),
                weekly ?? Limit(name: "Weekly", window: .weekly, level: .unknown),
            ]
        }
        // Set by a company for each person.
        if let spending = limit("spend_limit", "Spending", .other) { limits.append(spending) }
        guard limits.contains(where: { $0.level != .unknown }) else { return tank }
        tank.fuel = .limits(limits)
        tank.updatedAt = now
        return tank
    }
}
