import Foundation
import Observation
import os

/// Runs the race: takes updates from connectors, moves time on and publishes
/// what to draw. It needs no window.
@MainActor
@Observable
public final class RaceEngine {
    public private(set) var snapshot = RaceSnapshot()

    /// A process tells us nothing about sessions, time worked or alerts.
    @ObservationIgnored private var startupProcesses: [RunningProcess: ServiceID]
    public private(set) var awaitingEvents: Set<ServiceID>

    @ObservationIgnored private var store: RaceStore
    @ObservationIgnored private var settings = Settings()
    /// Called once for each alert that the settings ask for.
    @ObservationIgnored public var onAlert: ((RaceAlert) -> Void)?
    /// True while the Mac cannot show alerts yet. What still holds is told
    /// afterwards, and nothing counts as told before.
    @ObservationIgnored public var holdsAlerts = false
    @ObservationIgnored private var alertRules: AlertRules
    @ObservationIgnored private var savedAlertLog: AlertLog
    @ObservationIgnored private let alertLogFile: SavedFile<AlertLog>?
    @ObservationIgnored private let server: UpdateServer
    @ObservationIgnored private let statusServer: StatusServer
    /// The same as `snapshot`, for the status command, which asks on another thread.
    @ObservationIgnored private let shared = OSAllocatedUnfairLock(initialState: RaceSnapshot())
    @ObservationIgnored private let workLogFile: SavedFile<WorkLog>?
    @ObservationIgnored private var savedLog: WorkLog?
    @ObservationIgnored private var savedAt = Date.distantPast
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// The agents that are connected. Nil if that does not matter, as in a demo.
    @ObservationIgnored private var connected: Set<ServiceID>?
    @ObservationIgnored private var connectors: [any PollConnector] = []
    /// By the place in `connectors`. Only those that are asked right now.
    @ObservationIgnored private var polls: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var updates: AsyncStream<ConnectorUpdate>.Continuation?

    /// How often time moves on. Cars change after minutes, so this can be slow.
    private static let tick = Duration.seconds(5)
    /// A crash loses at most this much of the time worked.
    private static let saveInterval: TimeInterval = 60

    /// Without the files nothing is saved. The demo has none.
    public init(
        store: RaceStore = RaceStore(), socketPath: String = SocketLocation.standard,
        workLogFile: SavedFile<WorkLog>? = nil, alertLogFile: SavedFile<AlertLog>? = nil, now: Date = Date(),
        startupProcesses: [RunningProcess: ServiceID] = [:]
    ) {
        self.startupProcesses = startupProcesses
        awaitingEvents = Set(startupProcesses.values)
        self.store = store
        self.workLogFile = workLogFile
        self.alertLogFile = alertLogFile
        savedAlertLog = alertLogFile?.load() ?? AlertLog()
        alertRules = AlertRules(log: savedAlertLog)
        server = UpdateServer(path: socketPath)
        statusServer = StatusServer(path: SocketLocation.status(beside: socketPath))
        if let log = workLogFile?.load() { self.store.restore(log, at: now) }
    }

    /// Takes effect at once.
    public func use(_ settings: Settings) {
        store.leaveAfter = TimeInterval(settings.parkedCarMinutes) * 60
        self.settings = settings
        let now = Date()
        alertRules.use(
            FuelRules(lowPercent: settings.lowFuelPercent), for: holdsAlerts ? RaceSnapshot() : store.snapshot, at: now)
        if tasks.isEmpty { publish(at: now) } else { advance(to: now) }
    }

    /// The limits of other agents are neither shown nor asked for. Takes effect at
    /// once, so an agent that was just connected is asked right away.
    public func use(connected: Set<ServiceID>) {
        guard connected != self.connected else { return }
        self.connected = connected
        ask()
        publish(at: Date())
    }

    /// Whether to ask a service. Local models need no connection.
    private func isAsked(_ service: ServiceID) -> Bool {
        guard let connected, ServiceID.agentServices.contains(service) else { return true }
        return connected.contains(service)
    }

    /// An agent that sends us news is connected in some way that we do not see,
    /// so its limits belong to its car.
    private func showsLimits(of service: ServiceID, in race: RaceSnapshot) -> Bool {
        isAsked(service) || race.agents.contains { $0.service == service }
    }

    /// Starts and stops the polls, so that exactly the right ones run.
    private func ask() {
        guard let updates else { return }
        for (index, connector) in connectors.enumerated() {
            if !isAsked(connector.service) {
                polls.removeValue(forKey: index)?.cancel()
            } else if polls[index] == nil {
                polls[index] = Task.detached {
                    while !Task.isCancelled {
                        let answer = await connector.poll(now: Date())
                        // One that was stopped can say that it knows nothing.
                        if Task.isCancelled { return }
                        for update in answer { updates.yield(update) }
                        try? await Task.sleep(for: connector.pollInterval)
                    }
                }
            }
        }
    }

    /// Starts to listen, and to ask the services that have to be asked.
    public func start(connectors: [any PollConnector]) throws {
        guard tasks.isEmpty else { return }
        let (updates, continuation) = AsyncStream<ConnectorUpdate>.makeStream()
        try server.start { continuation.yield($0) }
        do {
            try statusServer.start { [shared] in shared.withLock { $0 } }
        } catch {
            // Only the status command needs it, so the race goes on.
            NSLog("The status command cannot connect: \(error)")
        }

        // One stream keeps the updates in order.
        tasks.append(Task { [weak self] in
            for await update in updates { self?.apply(update) }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                self?.advance(to: Date())
                try? await Task.sleep(for: Self.tick, tolerance: .seconds(1))
            }
        })
        self.connectors = []
        self.updates = continuation
        addLimitReaders(connectors)
    }

    /// The socket can listen while the app finds the service settings folders.
    public func addLimitReaders(_ readers: [any PollConnector]) {
        guard updates != nil else { return }
        connectors.append(contentsOf: readers)
        ask()
    }

    public func stop() {
        // Another copy of the app may be the one that saves.
        if !tasks.isEmpty { saveWorkLog(at: Date()) }
        tasks.forEach { $0.cancel() }
        tasks = []
        polls.values.forEach { $0.cancel() }
        polls = [:]
        updates = nil
        server.stop()
        statusServer.stop()
    }

    /// The demo sends its sample updates here too.
    public func apply(_ update: ConnectorUpdate, at now: Date = Date()) {
        store.apply(update)
        // Helper and exit events can leave the service without a session car.
        if case .agent(let event) = update, awaitingEvents.contains(event.agent.service),
           store.snapshot.agents.contains(where: { $0.service == event.agent.service }) {
            startupProcesses = startupProcesses.filter { $0.value != event.agent.service }
            awaitingEvents.remove(event.agent.service)
        }
        publish(at: now)
    }

    public func advance(to now: Date) {
        if !startupProcesses.isEmpty {
            startupProcesses = startupProcesses.filter { $0.key.isRunning }
            let remaining = Set(startupProcesses.values)
            if remaining != awaitingEvents { awaitingEvents = remaining }
        }
        store.advance(to: now, isRunning: \.isRunning)
        publish(at: now)
        if now >= savedAt + Self.saveInterval { saveWorkLog(at: now) }
    }

    private func saveWorkLog(at now: Date) {
        guard let workLogFile else { return }
        savedAt = now
        let log = store.workLog(at: now)
        guard log != savedLog else { return }
        do {
            try workLogFile.save(log)
            savedLog = log
        } catch {
            NSLog("Cannot save the time worked: \(error)")
        }
    }

    private func publish(at now: Date) {
        let race = store.snapshot
        sendAlerts(for: race, at: now)
        // Screens redraw on every change, so skip those that change nothing.
        var new = race.hiding(settings.hiddenServices)
        new.tanks.removeAll { !showsLimits(of: $0.account.service, in: race) }
        guard new != snapshot else { return }
        snapshot = new
        shared.withLock { [new] in $0 = new }
    }

    /// Also when nothing changed: a limit refuels when its time comes.
    private func sendAlerts(for race: RaceSnapshot, at now: Date) {
        guard !holdsAlerts else { return }
        let withLimits = Set(race.tanks.map(\.account.service).filter { showsLimits(of: $0, in: race) })
        let isWanted = { [settings] (alert: RaceAlert) in
            alert.isWanted(in: settings) && (alert.isAboutAnAgent || withLimits.contains(alert.service))
        }
        let alerts = alertRules.alerts(for: race, at: now, isWanted: isWanted)
        // A new low level changes the log too.
        if alertRules.log != savedAlertLog {
            do {
                try alertLogFile?.save(alertRules.log)
                savedAlertLog = alertRules.log
            } catch {
                NSLog("Cannot save which limits were told: \(error)")
            }
        }
        for alert in alerts where isWanted(alert) { onAlert?(alert) }
    }
}
