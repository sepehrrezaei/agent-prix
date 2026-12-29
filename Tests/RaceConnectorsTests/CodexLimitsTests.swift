// Adapted from CodexBar (CodexUsageFetcherFallbackTests.swift)
// https://github.com/steipete/CodexBar at 4fe80b9893462a85ea3a472f76afdcba2d913a27
// Copyright (c) 2026 Peter Steinberger, MIT licence. See CREDITS.md.

import Foundation
import RaceCore
import Testing

@testable import RaceConnectors

@Suite struct CodexLimitsTests {
    private let now = Date(timeIntervalSince1970: 1_000)
    private let refuel = Date(timeIntervalSince1970: 1_776_216_359)

    /// Answers like the app server, with these results.
    private func server(limits: String, account: String = "{}") throws -> FakeTool {
        try FakeTool("""
            echo "$*" > "$HOME/arguments"
            while read -r line; do
              echo "$line" >> "$HOME/received"
              case "$line" in
                *'"initialize"'*) echo '{"method":"news","params":{}}'; echo '{"id":1,"result":{}}' ;;
                *rateLimits*) echo '{"id":2,\(limits)}' ;;
                *account*) echo '{"id":3,"result":\(account)}' ;;
              esac
            done
            """)
    }

    private func tank(_ tool: FakeTool, timeLimit: Duration = .seconds(20)) async throws -> Tank {
        let path = tool.path
        let updates = await CodexLimits(finder: tool.finder, timeLimit: timeLimit) { _ in path }.poll(now: now)
        guard updates.count == 1, case .tank(let tank) = updates[0] else { throw NoTank() }
        return tank
    }
    private struct NoTank: Error {}

    private func left(_ percent: Double) throws -> Limit.Level {
        .left(try #require(FuelLeft(percentUsed: 100 - percent)))
    }

    @Test func readsEveryLimit() async throws {
        let main = """
            {"limitId":"codex","primary":{"usedPercent":19,"windowDurationMins":300,"resetsAt":1776216359},\
            "secondary":{"usedPercent":12,"windowDurationMins":10080},\
            "credits":{"hasCredits":true,"unlimited":false,"balance":"21"}}
            """
        let other = """
            {"limitId":"other","limitName":"Small model",\
            "primary":{"usedPercent":100,"windowDurationMins":43200}}
            """
        let tool = try server(limits: """
            "result":{"rateLimits":\(main),"rateLimitsByLimitId":{"codex":\(main),"other":\(other)}}
            """)
        #expect(try await tank(tool) == Tank(
            account: AccountID(service: .codex),
            fuel: .limits([
                Limit(name: "5-hour", window: .fiveHour, level: try left(81), refuelsAt: refuel),
                Limit(name: "Weekly", window: .weekly, level: try left(88)),
                Limit(name: "30-day", group: "Small model", window: .other, level: try left(0)),
            ]),
            extraCredits: .amount(21, unit: nil),
            updatedAt: now))

        #expect(tool.note("arguments") == "-s read-only -a never app-server\n")
        let received = try #require(tool.note("received"))
        #expect(received.contains(#""name":"\#(AppIdentity.slug)""#))
        #expect(received.contains(#""method":"initialized""#))
        #expect(!received.contains("account/read"))
    }

    @Test(arguments: [false, true])
    func readsBothWaysOfWritingNames(snakeCase: Bool) async throws {
        let limits = snakeCase
            ? """
            "result":{"rate_limits":{"primary":{"used_percent":"oops","window_duration_mins":300}},\
            "rate_limits_by_limit_id":{"team_pool":{"limit_name":"Team",\
            "individual_limit":{"limit":"400","used":100,"resets_at":1776216359}}}}
            """
            : """
            "result":{"rateLimits":{"primary":{"usedPercent":"oops","windowDurationMins":300}},\
            "rateLimitsByLimitId":{"team_pool":{"limitName":"Team",\
            "individualLimit":{"remainingPercent":75,"resetsAt":1776216359}}}}
            """
        // A number that cannot be read is unknown, and the other limits stay.
        #expect(try await tank(server(limits: limits)).fuel == .limits([
            Limit(name: "5-hour", window: .fiveHour, level: .unknown),
            Limit(name: "Spending", group: "Team, spending", window: .other, level: try left(75), refuelsAt: refuel),
        ]))
    }

    @Test(arguments: ["null", "7", #""text""#, "[]"])
    func aPoolThatCannotBeReadDoesNotLoseTheOthers(broken: String) async throws {
        let main = #"{"limitId":"codex","primary":{"usedPercent":19,"windowDurationMins":300,"resetsAt":1776216359}}"#
        let model = #"{"limitName":"Small model","primary":{"usedPercent":40,"windowDurationMins":10080}}"#
        let limits = """
            "result":{"rateLimits":\(main),\
            "rateLimitsByLimitId":{"broken":\(broken),"codex":\(main),"small":\(model)}}
            """
        #expect(try await tank(server(limits: limits)).fuel == .limits([
            Limit(name: "5-hour", window: .fiveHour, level: try left(81), refuelsAt: refuel),
            Limit(name: "Weekly", group: "Small model", window: .weekly, level: try left(60)),
        ]))
    }

    @Test(arguments: [#""rateLimits":null,"#, #""rateLimits":[],"#, ""])
    func aMainEntryThatCannotBeReadDoesNotLoseTheOthers(main: String) async throws {
        let codex = #"{"limitId":"codex","primary":{"usedPercent":19,"windowDurationMins":300,"resetsAt":1776216359}}"#
        let model = #"{"limitName":"Small model","primary":{"usedPercent":40,"windowDurationMins":10080}}"#
        let small = Limit(name: "Weekly", group: "Small model", window: .weekly, level: try left(60))
        let both = #""result":{\#(main)"rateLimitsByLimitId":{"codex":\#(codex),"small":\#(model)}}"#
        #expect(try await tank(server(limits: both)).fuel == .limits([
            Limit(name: "5-hour", window: .fiveHour, level: try left(81), refuelsAt: refuel), small,
        ]))
        let one = #""result":{\#(main)"rateLimitsByLimitId":{"small":\#(model)}}"#
        #expect(try await tank(server(limits: one)).fuel == .limits([small]))
        #expect(try await tank(server(limits: #""result":{\#(main)"x":1}"#)).fuel == .unknown)
    }

    @Test func anAccountWithAKeyPaysPerUse() async throws {
        let refused = #""error":{"code":-1,"message":"sign in first"}"#
        let withKey = try await tank(server(limits: refused, account: #"{"account":{"type":"apiKey"}}"#))
        #expect(withKey.fuel == .payPerUse)
        let signedOut = try await tank(server(limits: refused, account: #"{"account":null}"#))
        #expect(signedOut == Tank(account: AccountID(service: .codex)))
    }

    /// Such as a desktop app that comes without the command.
    @Test func codexHasNoRowOnlyWhenItWasNeverUsed() async throws {
        let tool = try FakeTool("")
        let limits = CodexLimits(finder: tool.finder, timeLimit: .seconds(1)) { _ in nil }
        #expect(await limits.poll(now: now) == [.noTank(AccountID(service: .codex))])
        try FileManager.default.createDirectory(
            at: tool.folder.appending(path: ".codex"), withIntermediateDirectories: true)
        #expect(await limits.poll(now: now) == [.tank(Tank(account: AccountID(service: .codex)))])
    }

    @Test func aBrokenOrSlowCodexIsUnknown() async throws {
        let unknown = Tank(account: AccountID(service: .codex))
        #expect(try await tank(FakeTool("echo not json; exit 1")) == unknown)

        let slow = try FakeTool(#"echo $$ > "$HOME/id"; while :; do sleep 0.1; done"#)
        #expect(try await tank(slow, timeLimit: .seconds(1)) == unknown)
        #expect(try await slow.ends("id"))
    }

    @Test func leavesNoServerBehind() async throws {
        let tool = try FakeTool("""
            echo $$ > "$HOME/id"
            read -r line; echo '{"id":1,"result":{}}'
            read -r line; read -r line; echo '{"id":2,"result":{"rateLimits":{}}}'
            while :; do sleep 0.1; done
            """)
        // It answered, but reported no limit.
        #expect(try await tank(tool).fuel == .unknown)
        #expect(try await tool.ends("id"))
    }
}
