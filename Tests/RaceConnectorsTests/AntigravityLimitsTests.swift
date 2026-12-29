// Adapted from CodexBar (AntigravityCLIUsageReportTests.swift)
// https://github.com/steipete/CodexBar at 4fe80b9893462a85ea3a472f76afdcba2d913a27
// Copyright (c) 2026 Peter Steinberger, MIT licence. See CREDITS.md.

import Foundation
import RaceCore
import Testing

@testable import RaceConnectors

@Suite struct AntigravityLimitsTests {
    private let now = Date(timeIntervalSince1970: 1_000)
    private let account = AccountID(service: .antigravity)

    private static func report(status: String = "SUCCESS", command: String = "usage") -> String {
        """
        {"status":"\(status)","response":"Text we do not read","command":{"name":"\(command)","data":{"groups":[
          {"name":"Gemini Models","buckets":[
            {"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.86,
             "reset_time":"2026-09-17T18:40:27Z"},
            {"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.95,
             "reset_time":"2026-09-13T03:48:04.250Z"}]},
          {"name":"Claude and GPT models","buckets":[
            {"id":"3p-weekly","window":"weekly","remaining_fraction":0},
            {"id":"3p-5h","window":"5h"},
            {"id":"3p-day","name":"Daily Limit","window":"day","remaining_fraction":0.5,"disabled":true}]}
        ]}}}
        """
    }

    private func tank(_ tool: FakeTool, timeLimit: Duration = .seconds(20)) async throws -> Tank {
        let path = tool.path
        var finder = tool.finder
        finder.environment["ANTIGRAVITY_OAUTH_CREDENTIALS_JSON"] = "made up"
        finder.environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "false"
        let updates = await AntigravityLimits(finder: finder, timeLimit: timeLimit) { _ in path }.poll(now: now)
        guard updates.count == 1, case .tank(let tank) = updates[0] else { throw NoTank() }
        return tank
    }
    private struct NoTank: Error {}

    @Test func readsEveryGroupAndLimit() async throws {
        let limits = AntigravityUsageReport.limits(in: Data(Self.report().utf8))
        func left(_ fraction: Double) throws -> Limit.Level { .left(try #require(FuelLeft(fraction: fraction))) }
        let (gemini, others) = ("Gemini Models", "Claude and GPT models")
        #expect(limits.map(\.name) == [
            "Weekly Limit Remaining", "Five Hour Limit Remaining", "Weekly", "5-hour", "Daily Limit",
        ])
        #expect(limits.map(\.group) == [gemini, gemini, others, others, others])
        #expect(limits.map(\.window) == [.weekly, .fiveHour, .weekly, .fiveHour, .other])
        #expect(limits.map(\.level) == [try left(0.86), try left(0.95), try left(0), .unknown, .unknown])
        #expect(limits[0].refuelsAt == Date(timeIntervalSince1970: 1_789_670_427))
        #expect(limits[1].refuelsAt != nil)
        #expect(limits[2].refuelsAt == nil)
    }

    @Test func limitsWithTheSameWindowKeepTheirNames() {
        let report = """
            {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[
              {"id":"a","name":"Weekly, Pro","window":"weekly","remaining_fraction":0.5},
              {"id":"b","name":"Weekly, Flash","window":"weekly","remaining_fraction":0.9},
              {"id":"c","name":" ","window":"weekly","remaining_fraction":1}]}]}}}
            """
        let limits = AntigravityUsageReport.limits(in: Data(report.utf8))
        #expect(limits.map(\.name) == ["Weekly, Pro", "Weekly, Flash", "Weekly"])
        #expect(limits.map(\.window) == [.weekly, .weekly, .weekly])
    }

    @Test(arguments: [report(status: "ERROR"), report(command: "models"), "not json", "{}"])
    func aReportWeCannotReadGivesNothing(report: String) {
        #expect(AntigravityUsageReport.limits(in: Data(report.utf8)).isEmpty)
    }

    @Test func asksSafely() async throws {
        let tool = try FakeTool("""
            printf '%s %s\\n' "$*" "$AGY_CLI_DISABLE_AUTO_UPDATE" >> "$HOME/calls"
            [ "$1" = --version ] && { echo 1.5.22; exit 0; }
            [ -z "${ANTIGRAVITY_OAUTH_CREDENTIALS_JSON+x}" ] || exit 1
            read -r line && exit 1
            pwd > "$HOME/folder"
            command -v open > "$HOME/open"
            open https://example.invalid && exit 1
            "$BROWSER" https://example.invalid && exit 1
            cat <<'REPORT'
            \(Self.report())
            REPORT
            """)
        let tank = try await tank(tool)
        guard case .limits(let limits) = tank.fuel else {
            Issue.record("No limits: \(tank)")
            return
        }
        #expect(limits.count == 5)
        #expect(tank.updatedAt == now)
        #expect(tool.note("calls") == "--version true\nusage --json true\n")

        // It ran in a folder of its own, which is gone, and so are the stand-ins.
        let folder = try #require(tool.note("folder")).trimmingCharacters(in: .newlines)
        #expect(folder.contains("\(AppIdentity.slug)-usage-"))
        #expect(!FileManager.default.fileExists(atPath: folder))
        #expect(tool.note("open")?.contains("\(AppIdentity.slug)-usage-") == true)
    }

    @Test(arguments: ["1.5.21", "1.2.30", "0.9.99", "running", "", "1.5.22-preview", "1.5"])
    func anOldVersionIsUnknownAndNotAsked(version: String) async throws {
        let tool = try FakeTool("""
            [ "$1" = --version ] && { echo '\(version)'; exit 0; }
            touch "$HOME/asked"
            """)
        #expect(try await tank(tool) == Tank(account: account))
        #expect(tool.note("asked") == nil)
    }

    @Test(arguments: ["1.5.22", "1.5.25", "1.10.0", "2.0.0"])
    func newerVersionsAreSupported(version: String) {
        #expect(AntigravityLimits.isSupported(version: "\(version)\n"))
    }

    /// Such as a desktop app that comes without the command.
    @Test func antigravityHasNoRowOnlyWhenItWasNeverUsed() async throws {
        let tool = try FakeTool("")
        let limits = AntigravityLimits(finder: tool.finder, timeLimit: .seconds(1)) { _ in nil }
        #expect(await limits.poll(now: now) == [.noTank(account)])
        try FileManager.default.createDirectory(
            at: tool.folder.appending(path: ".gemini/antigravity"), withIntermediateDirectories: true)
        #expect(await limits.poll(now: now) == [.tank(Tank(account: account))])
    }

    @Test func aFailingAgyIsUnknown() async throws {
        let failing = try FakeTool(#"[ "$1" = --version ] && { echo 1.5.22; exit 0; }; exit 7"#)
        #expect(try await tank(failing) == Tank(account: account))
    }
}
