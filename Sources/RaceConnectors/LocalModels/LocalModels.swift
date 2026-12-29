import Foundation
import os
import RaceCore

/// Follows the model servers that the user added. It contacts no other address,
/// and nothing at all before the first one is added.
public final class LocalModels: PollConnector {
    public let service = ServiceID.localModel
    /// Short, because a car should drive while its model works. The servers are
    /// on this Mac, and without any added there is nothing to do.
    public let pollInterval = Duration.seconds(3)

    fileprivate struct State {
        var servers: [LocalServer] = []
        var statuses: [LocalServer: LocalServerStatus] = [:]
        /// What answers at an address that is not a well-known one.
        var programs: [LocalServer: ModelServer] = [:]
        /// The cars on the track.
        var shown: [LocalServer: Set<AgentID>] = [:]
        /// Since when a server gives no useful answer.
        var failingSince: [LocalServer: Date] = [:]
    }

    /// A server can be too busy to answer for a moment.
    static let patience: TimeInterval = 30

    private let state = OSAllocatedUnfairLock(initialState: State())
    /// Asks only servers that are still switched on.
    private let http: LocalHTTP

    public convenience init() { self.init(http: .live) }

    init(http: LocalHTTP) {
        self.http = LocalHTTP { [state] server, path in
            guard state.withLock({ $0.servers.contains(server) }) else { return .failed }
            return await http.get(server, path)
        }
    }

    /// Takes effect before the next question to a server. A car leaves at the
    /// next look, a moment later.
    public func use(_ servers: [LocalServer]) {
        state.withLock {
            $0.servers = servers
            $0.statuses = $0.statuses.filter { servers.contains($0.key) }
            $0.programs = $0.programs.filter { servers.contains($0.key) }
            $0.failingSince = $0.failingSince.filter { servers.contains($0.key) }
        }
    }

    /// Nil when the server was not added, or not asked yet.
    public func status(of server: LocalServer) -> LocalServerStatus? {
        state.withLock { $0.statuses[server] }
    }

    public func poll(now: Date) async -> [ConnectorUpdate] {
        var updates: [ConnectorUpdate] = []
        for server in state.withLock({ $0.servers }) {
            let (program, finding) = await look(at: server)
            if Task.isCancelled { return [] }
            updates += state.withLock { $0.take(finding, from: program, at: server, now: now) }
        }
        // Switched off, also while we were asking.
        updates += state.withLock { state in
            state.shown.keys.filter { !state.servers.contains($0) }.flatMap { state.show([], at: $0, now: now) }
        }
        return updates
    }

    private func look(at server: LocalServer) async -> (ModelServer?, ModelServer.Finding) {
        if let program = ModelServer(server) ?? state.withLock({ $0.programs[server] }) {
            return (program, await program.look(at: server, with: http))
        }
        for program in ModelServer.allCases {
            let finding = await program.look(at: server, with: http)
            switch finding {
            case .models: return (program, finding)
            case .refused, .failed, .needsKey: return (nil, finding)
            case .other: continue
            }
        }
        return (nil, .other)
    }

    /// Whether the server's program seems to be on this Mac. It looks only for
    /// files, so it needs no contact.
    public static func isInstalled(_ server: LocalServer) -> Bool {
        let home = NSHomeDirectory()
        let folders = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin"]
        let places = switch server {
        case .ollama:
            ["/Applications/Ollama.app", "\(home)/Applications/Ollama.app"] + folders.map { "\($0)/ollama" }
        case .lmStudio: ["/Applications/LM Studio.app", "\(home)/Applications/LM Studio.app"]
        case .llamaCpp: folders.map { "\($0)/llama-server" }
        default: [String]()
        }
        return places.contains { FileManager.default.fileExists(atPath: $0) }
    }
}

private extension LocalModels.State {
    mutating func take(
        _ finding: ModelServer.Finding, from program: ModelServer?, at server: LocalServer, now: Date
    ) -> [ConnectorUpdate] {
        guard servers.contains(server) else { return [] }
        if finding != .failed { failingSince[server] = nil }
        switch finding {
        case .failed:
            let since = failingSince[server] ?? now
            failingSince[server] = since
            // It may only be too busy to answer, so its cars stay for now.
            guard now >= since + LocalModels.patience else { return [] }
            statuses[server] = .notAnswering
            return show([], at: server, now: now)
        case .refused:
            statuses[server] = .notRunning
            // Another program may start here next.
            programs[server] = nil
            return show([], at: server, now: now)
        case .needsKey:
            statuses[server] = .needsKey
            return show([], at: server, now: now)
        case .other:
            statuses[server] = .unknown
            programs[server] = nil
            return show([], at: server, now: now)
        case .models(let models, let signal):
            programs[server] = program
            statuses[server] = .running(models: models.count, busySignal: signal)
            return show(models, at: server, now: now)
        }
    }

    /// The news that turns the cars of this server into these.
    mutating func show(_ models: [LoadedModel], at server: LocalServer, now: Date) -> [ConnectorUpdate] {
        let account = server.account
        let old = shown[server] ?? []
        // A server can name one model twice.
        let byKey = Dictionary(models.map { ($0.key, $0) }) { one, other in
            one.isBusy == true ? one : other
        }

        var updates = byKey.sorted { $0.key < $1.key }.map { key, model in
            ConnectorUpdate.agent(AgentEvent(
                agent: AgentID(service: .localModel, session: "\(account.key)/\(key)"),
                kind: model.isBusy == true ? .working : .loaded, time: now, account: account,
                hostApp: HostApp(name: programs[server]?.name ?? server.name), sessionName: model.name))
        }
        let new = Set(updates.compactMap { update in
            if case .agent(let event) = update { event.agent } else { nil }
        })
        updates += old.subtracting(new).map { .agent(AgentEvent(agent: $0, kind: .left, time: now)) }
        if !new.isEmpty {
            updates.append(.tank(Tank(account: account, accountName: server.name, fuel: .noLimit)))
        } else if !old.isEmpty {
            updates.append(.noTank(account))
        }
        shown[server] = new.isEmpty ? nil : new
        return updates
    }
}

private extension ModelServer {
    var name: String {
        switch self {
        case .ollama: LocalServer.ollama.name
        case .lmStudio: LocalServer.lmStudio.name
        case .llamaCpp: LocalServer.llamaCpp.name
        }
    }
}
