// The safeguards are adapted from CodexBar (AntigravityProviderDescriptor.swift, CLIUsageCommand.swift)
// https://github.com/steipete/CodexBar at 4fe80b9893462a85ea3a472f76afdcba2d913a27
// Copyright (c) 2026 Peter Steinberger, MIT licence. See CREDITS.md.

import Foundation
import RaceCore

/// Reads the limits of the Antigravity account from `agy usage --json`.
///
/// Antigravity does the signing in. We never see a password or token.
public struct AntigravityLimits: PollConnector {
    public let service = ServiceID.antigravity
    public let pollInterval = Duration.seconds(300)

    /// An older `agy` does not know the command, and could take it as a
    /// question for a model.
    static let oldestVersion = [1, 5, 22]

    private let finder: CommandFinder
    private let locate: @Sendable (CommandFinder) async -> String?
    private let timeLimit: Duration

    public init() {
        self.init(finder: CommandFinder(), timeLimit: .seconds(90)) { finder in
            let inApps = ["/Applications", "\(finder.home)/Applications"]
                .map { "\($0)/Gemini.app/Contents/Helpers/agy" }
            return await finder.find("agy", apps: inApps)
        }
    }

    init(finder: CommandFinder, timeLimit: Duration, locate: @escaping @Sendable (CommandFinder) async -> String?) {
        self.finder = finder
        self.timeLimit = timeLimit
        self.locate = locate
    }

    public func poll(now: Date) async -> [ConnectorUpdate] {
        let account = AccountID(service: service)
        guard let executable = await locate(finder) else {
            return [finder.hasSettings(of: .antigravity) ? .tank(Tank(account: account)) : .noTank(account)]
        }
        let limits = await limits(from: executable)
        return [.tank(Tank(
            account: account, fuel: .reported(limits), updatedAt: limits.isEmpty ? nil : now))]
    }

    private func limits(from executable: String) async -> [Limit] {
        guard let folder = Self.makeFolder() else { return [] }
        defer { try? FileManager.default.removeItem(at: folder) }

        let environment = await childEnvironment(for: executable, folder: folder)
        func run(_ arguments: [String], timeLimit: Duration) async -> Data? {
            await Command(
                executable: executable, arguments: arguments, environment: environment, folder: folder,
                timeLimit: timeLimit
            ).output()
        }
        guard let version = await run(["--version"], timeLimit: min(timeLimit, .seconds(5))),
            Self.isSupported(version: String(decoding: version, as: UTF8.self)),
            let report = await run(["usage", "--json"], timeLimit: timeLimit)
        else { return [] }
        return AntigravityUsageReport.limits(in: report)
    }

    /// Anything but three plain numbers counts as not supported.
    static func isSupported(version: String) -> Bool {
        let parts = version.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard parts.count == 3, numbers.count == 3 else { return false }
        return !numbers.lexicographicallyPrecedes(oldestVersion)
    }

    private func childEnvironment(for executable: String, folder: URL) async -> [String: String] {
        var environment = await finder.environment(for: executable)
        for key in ["CREDENTIALS_JSON", "CLIENT_ID", "CLIENT_SECRET"] {
            environment["ANTIGRAVITY_OAUTH_\(key)"] = nil
        }
        environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        // When signed out, `agy` opens a login page in the browser. These
        // stand-ins keep a check in the background from doing that.
        let path = folder.path(percentEncoded: false)
        environment["PATH"] = "\(path):\(environment["PATH"] ?? "")"
        environment["BROWSER"] = "\(path)/open"
        return environment
    }

    /// An empty folder with the stand-ins, so `agy` never runs in a project.
    private static func makeFolder() -> URL? {
        let files = FileManager.default
        let folder = files.temporaryDirectory
            .appending(path: "\(AppIdentity.slug)-usage-\(UUID().uuidString)", directoryHint: .notDirectory)
        let onlyUser: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: onlyUser)
        } catch {
            return nil
        }
        for name in ["open", "xdg-open"] {
            guard files.createFile(
                atPath: folder.appending(path: name).path(percentEncoded: false),
                contents: Data("#!/bin/sh\nexit 1\n".utf8), attributes: onlyUser)
            else {
                try? files.removeItem(at: folder)
                return nil
            }
        }
        return folder
    }
}
