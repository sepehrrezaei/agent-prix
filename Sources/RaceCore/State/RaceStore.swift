// Adapted from AgentPet (SessionStore.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation

/// Turns updates from connectors into the race.
///
/// It never reads the clock: events carry their time, and `advance(to:)` moves
/// time on. This keeps every rule testable.
public struct RaceStore: Sendable {
    /// A finished car parks after this time.
    public var parkAfter: TimeInterval = 60
    /// A parked car leaves the track after this time. A setting.
    public var leaveAfter: TimeInterval = 15 * 60

    /// A working car shows "No signal" after this long without news. Long, since
    /// an agent sends nothing while one command runs.
    public var quietAfter: TimeInterval = 10 * 60
    /// A car without a signal parks after this time, unless its process runs.
    public var parkLostAfter: TimeInterval = 60
    /// An agent that sent news this recently still has fuel, whatever the last
    /// report says. Reports come late, and it may be paying in another way.
    public var emptyAfterQuiet: TimeInterval = 60

    /// An agent that only waited for its helpers has finished this long after the
    /// last one. Before that, a helper's answer may still wake it.
    public var finishAfterHelpers: TimeInterval = 5

    private let calendar: Calendar
    private var entries: [AgentID: Entry] = [:]
    private var tanks: [Tank] = []
    private var nextPosition = 0
    private var today: Date?
    /// Time worked today before the app started, for agents not seen since.
    private var workedBefore: [AgentID: WorkLog.Entry] = [:]

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Agents in the order they came onto the track. Sorting is up to the screen.
    public var snapshot: RaceSnapshot {
        RaceSnapshot(
            agents: entries.values.filter(\.isOnTrack).sorted { $0.position < $1.position }.map(\.agent),
            tanks: tanks
        )
    }

    public mutating func apply(_ update: ConnectorUpdate) {
        switch update {
        case .agent(let event): apply(event)
        case .tank(let tank): apply(tank)
        case .heard(let tank): hear(tank)
        case .noTank(let account): tanks.removeAll { $0.account == account }
        }
    }

    /// Applies the rules that depend only on time. Call it every few seconds.
    ///
    /// `isRunning` says whether the process of an agent still runs. An agent whose
    /// process is not known never counts as stopped.
    public mutating func advance(to now: Date, isRunning: (RunningProcess) -> Bool) {
        // Only a clock tick can move the day back. A late event cannot.
        if let today, now < today {
            self.today = calendar.startOfDay(for: now)
            workedBefore = [:]
            entries = entries.filter(\.value.isOnTrack)
            for id in entries.keys {
                entries[id]?.correctDay(at: now)
            }
        }
        startNewDayIfNeeded(at: now)
        let rules = self
        for id in entries.keys {
            entries[id]?.advance(to: now, tanks: tanks, rules: rules, isRunning: isRunning)
        }
    }

    /// Time worked on the day of `now`, to save.
    public func workLog(at now: Date) -> WorkLog {
        var store = self
        store.startNewDayIfNeeded(at: now)
        let rules = store
        let seen = store.entries.mapValues { entry in
            var entry = entry
            // The Mac may have slept since the last news.
            entry.stopSilentWork(at: now, rules: rules)
            return entry.logEntry(at: now)
        }
        return WorkLog(
            day: WorkLog.day(of: now, in: calendar),
            entries: seen.merging(store.workedBefore) { seen, _ in seen }
                .values
                .filter { $0.seconds > 0 }
                .sorted {
                    ($0.agent.service.rawValue, $0.agent.session) < ($1.agent.service.rawValue, $1.agent.session)
                }
        )
    }

    /// Takes up the time saved earlier. Call it before the first event. A log of
    /// another day changes nothing.
    public mutating func restore(_ log: WorkLog, at now: Date) {
        guard log.day == WorkLog.day(of: now, in: calendar) else { return }
        // A damaged file can hold any number.
        let longest = now.timeIntervalSince(calendar.startOfDay(for: now))
        start(with: log.entries.filter { $0.seconds <= longest }, at: now)
    }

    /// Takes these times as they are. A made-up race shows hours of work also
    /// just after midnight.
    mutating func start(with entries: [WorkLog.Entry], at now: Date) {
        startNewDayIfNeeded(at: now)
        for var entry in entries where entry.seconds > 0 {
            // The clock of the Mac may have been changed.
            entry.countedUntil = min(entry.countedUntil, now)
            workedBefore[entry.agent] = entry
        }
    }

    private mutating func apply(_ tank: Tank) {
        if let index = tanks.firstIndex(where: { $0.account == tank.account }) {
            tanks[index] = tank
        } else {
            tanks.append(tank)
        }
    }

    private mutating func hear(_ tank: Tank) {
        if let known = tanks.first(where: { $0.account == tank.account }) {
            if let newer = known.updated(byHearing: tank) { apply(newer) }
        } else {
            apply(tank)
        }
    }

    private mutating func apply(_ event: AgentEvent) {
        startNewDayIfNeeded(at: event.time)

        let known = entries[event.agent]
        // Two pieces of news can overtake each other on their way here.
        if let known, known.isLate(event) { return }
        // Only the agent's own news brings a car onto the track. Late news from
        // a helper must not bring back a car that left.
        let entersTrack = known?.isOnTrack != true
        if entersTrack, !event.bringsCarOntoTrack { return }

        var entry = known ?? Entry(event, workedBefore: workedBefore.removeValue(forKey: event.agent))
        // Keep the original timestamps for ordering, but never start a work
        // interval before today, even for an agent first seen after midnight.
        if let today, event.time < today {
            entry.countedUntil = max(entry.countedUntil ?? today, today)
        }
        let oldFolder = entry.agent.projectFolder
        entry.stopSilentWork(at: event.time, rules: self)
        entry.learn(from: event)
        if entersTrack {
            entry.position = nextPosition
            nextPosition += 1
        }
        if entersTrack || entry.agent.projectFolder != oldFolder {
            entry.agent.numberInFolder = freeNumber(for: entry.agent)
        }
        entry.apply(event, entersTrack: entersTrack, helperGrace: finishAfterHelpers)
        entry.checkFuel(in: tanks, at: event.time, rules: self)
        entries[event.agent] = entry
    }

    /// The lowest number that no other car of this service has in this folder.
    private func freeNumber(for agent: Agent) -> Int {
        let taken = Set(entries.values.filter {
            $0.isOnTrack && $0.agent.id != agent.id && $0.agent.service == agent.service
                && $0.agent.projectFolder == agent.projectFolder
        }.map(\.agent.numberInFolder))
        return (1...).first { !taken.contains($0) }!
    }

    private mutating func startNewDayIfNeeded(at now: Date) {
        let day = calendar.startOfDay(for: now)
        defer { today = max(today ?? day, day) }
        guard let today, day > today else { return }
        // Cars off the track were kept only for their time worked today.
        entries = entries.filter(\.value.isOnTrack)
        workedBefore = [:]
        for id in entries.keys { entries[id]?.startNewDay(at: day) }
    }
}

private extension AgentEvent {
    var bringsCarOntoTrack: Bool {
        guard helper == nil else { return false }
        switch kind {
        case .appeared, .working, .needsYou, .finished, .finishedExceptHelpers, .interrupted, .loaded: return true
        case .helperStarted, .helperFinished, .left: return false
        }
    }
}

/// One agent, with what the store needs to follow it.
private struct Entry: Sendable {
    /// Someone who can wait for the user.
    enum Asker: Hashable { case agent, helper(String) }

    var agent: Agent
    var isOnTrack = false
    var position = 0
    /// What the agent itself does. The car shows "Needs you" instead for as long
    /// as anyone in `waiting` waits.
    var ownState = AgentState.parked
    var waiting: Set<Asker> = []
    /// Nil until the service reports a helper for the first time.
    var helpers: Set<String>?
    /// Its own work is done, so it finishes with the last of them.
    var finishesWithHelpers = false
    /// The last known helper can stop just before the parent's Stop arrives.
    var lastHelperEnded: Date?
    var process: RunningProcess?
    /// The newest news from the agent or any of its helpers.
    var lastNews: Date
    /// The newest news of each. They work at the same time, so news from one says
    /// nothing about the order of news from another.
    var newsTimes: [Asker: Date] = [:]
    /// Older news from helpers is about helpers that are gone.
    var helpersGoneAt = Date.distantPast
    /// While the car shows "Out of fuel": since when it showed `ownState`.
    var shownBeforeEmpty: Date?
    /// The time worked holds everything before this moment. Nil if it is new.
    var countedUntil: Date?

    init(_ event: AgentEvent, workedBefore: WorkLog.Entry?) {
        countedUntil = workedBefore?.countedUntil
        lastNews = event.time
        agent = Agent(
            id: event.agent,
            account: event.account ?? AccountID(service: event.agent.service),
            state: .parked,
            stateSince: event.time,
            workedToday: WorkTime(completed: workedBefore?.seconds ?? 0)
        )
    }

    func logEntry(at now: Date) -> WorkLog.Entry {
        let work = agent.workedToday
        // Running time can start after `now`, when old news came again.
        let end = work.runningSince.map { max($0, now) } ?? countedUntil ?? now
        return WorkLog.Entry(agent: agent.id, seconds: work.total(at: now), countedUntil: end)
    }

    /// Whether newer news from the same agent or helper is already here.
    func isLate(_ event: AgentEvent) -> Bool {
        let sender = event.sender
        if sender != .agent, event.time < helpersGoneAt { return true }
        return newsTimes[sender].map { event.time < $0 } ?? false
    }

    /// Takes over what the event says and keeps the rest.
    mutating func learn(from event: AgentEvent) {
        if let account = event.account { agent.account = account }
        if event.sender == .agent, event.limitGroup != nil || event.clearsLimitGroup == true {
            agent.limitGroup = event.limitGroup
        }
        if let folder = event.projectFolder, event.helper == nil { agent.projectFolder = folder }
        // A helper can run in a process of its own, which ends before the agent.
        if let process = event.process, event.helper == nil { self.process = process }
        lastNews = max(lastNews, event.time)
        newsTimes[event.sender] = event.time
        if let app = event.hostApp { agent.hostApp = app }
        if let name = event.sessionName, event.helper == nil { agent.sessionName = name }
    }

    mutating func apply(_ event: AgentEvent, entersTrack: Bool, helperGrace: TimeInterval) {
        let asker = event.helper.map(Asker.helper) ?? .agent
        let isOwnNews = event.helper == nil
        let wasParked = ownState == .parked
        // News from a helper can be older than the last news of its parent.
        let time = lastNews
        // It works again, or says itself how it ended.
        let recentHelper = lastHelperEnded.map { abs(event.time.timeIntervalSince($0)) <= helperGrace } ?? false
        if event.sender == .agent {
            finishesWithHelpers = false
            // PostInvocation precedes Stop even when no new work began.
            if event.endedInvocation != true { lastHelperEnded = nil }
        }

        switch event.kind {
        case .appeared:
            // Some services also send this in the middle of work.
            // After a lost signal nobody knows whether it still works.
            if entersTrack || agent.state == .noSignal { ownState = .parked }
        case .working:
            // A helper that works on does not answer a question of its parent.
            waiting.remove(asker)
            if isOwnNews { ownState = .working }
        case .needsYou:
            waiting.insert(asker)
            // Once answered, the agent goes on working.
            if isOwnNews { ownState = .working }
        case .finished:
            waiting.remove(asker)
            if isOwnNews { ownState = .finished }
        case .finishedExceptHelpers:
            waiting.remove(asker)
            if isOwnNews {
                ownState = .working
                // Without a current or just-finished helper, background
                // commands can still be running.
                finishesWithHelpers = helpers?.isEmpty == false || recentHelper
            }
        case .interrupted:
            waiting.remove(asker)
            if isOwnNews {
                // Its helpers stop with it, and may not say so.
                waiting = []
                if helpers != nil { helpers = [] }
                forgetHelperNews(before: time)
                ownState = .parked
            }
        case .loaded:
            waiting.remove(asker)
            if isOwnNews {
                waiting = []
                ownState = .loaded
            }
        case .helperStarted(let id):
            lastHelperEnded = nil
            helpers = (helpers ?? []).union([id])
        case .helperFinished(let id):
            if helpers == [id] { lastHelperEnded = event.time }
            helpers = (helpers ?? []).subtracting([id])
            waiting.remove(.helper(id))
        case .left:
            guard let helper = event.helper else {
                leave(at: time)
                return
            }
            helpers?.remove(helper)
            waiting.remove(asker)
        }

        isOnTrack = true
        agent.helperCount = helpers?.count
        // Keep the original parking deadline while fuel hides the parked state.
        if waiting.isEmpty, ownState == .parked, agent.state == .outOfFuel,
           !entersTrack, wasParked { return }
        show(waiting.isEmpty ? ownState : .needsYou, at: time, restart: entersTrack)
    }

    mutating func advance(to now: Date, tanks: [Tank], rules: RaceStore, isRunning: (RunningProcess) -> Bool) {
        clockMayHaveGoneBack(to: now)
        guard isOnTrack else { return }
        stopSilentWork(at: now, rules: rules)
        let hasStopped = process.map { !isRunning($0) } ?? false
        if finishesWithHelpers, helpers?.isEmpty == true, agent.state == .working,
           hasStopped || now >= lastNews + rules.finishAfterHelpers {
            finishesWithHelpers = false
            ownState = .finished
            show(.finished, at: lastNews)
            // Even if it has closed already, its flag shows until the next look.
            return
        }
        // An agent that has stopped does not wait for fuel. One that is only
        // silent may do so, and that says more than "No signal".
        if !hasStopped { checkFuel(in: tanks, at: now, rules: rules) }
        checkSignal(at: now, rules: rules, hasStopped: hasStopped)
        if agent.state == .finished, now >= agent.stateSince + rules.parkAfter {
            ownState = .parked
            // Parked since the minute was over, not since we looked.
            show(.parked, at: agent.stateSince + rules.parkAfter)
        }
        // Without a process we cannot confirm that a silent agent is
        // still waiting for a refill. Use the same timeout as parking.
        if process == nil, ownState == .working, agent.state == .outOfFuel,
           now >= agent.stateSince + rules.leaveAfter {
            leave(at: now)
        }
        // Also when a parked car shows "Out of fuel" in the meantime.
        if waiting.isEmpty, ownState == .parked,
           now >= (shownBeforeEmpty ?? agent.stateSince) + rules.leaveAfter {
            leave(at: now)
        }
        // It may just have parked.
        if !hasStopped { checkFuel(in: tanks, at: now, rules: rules) }
    }

    /// Silence counts as work only until the signal is lost. The Mac may have
    /// slept since, so this must not depend on when somebody looks.
    mutating func stopSilentWork(at now: Date, rules: RaceStore) {
        let end = lastNews + rules.quietAfter
        if now > end { stopWork(at: end) }
    }

    /// Without this, all news would count as late until the clock has caught up.
    private mutating func clockMayHaveGoneBack(to now: Date) {
        guard lastNews > now else { return }
        lastNews = now
        newsTimes = newsTimes.mapValues { min($0, now) }
        helpersGoneAt = min(helpersGoneAt, now)
    }

    /// Shows "Out of fuel" on a car that stands still, if the limit it uses is
    /// known to be empty. A question or a flag goes first.
    mutating func checkFuel(in tanks: [Tank], at now: Date, rules: RaceStore) {
        guard isOnTrack, waiting.isEmpty, ownState == .working || ownState == .parked else { return }
        let tank = tanks.first { $0.account == agent.account }
        var isEmpty = tank.map { FuelRules().isOutOfFuel($0, limitGroup: agent.limitGroup, at: now) } ?? false
        if isEmpty, ownState == .working, shownBeforeEmpty == nil {
            let reportedAt = tank?.updatedAt ?? .distantPast
            isEmpty = reportedAt > lastNews && now >= lastNews + rules.emptyAfterQuiet
        }

        if isEmpty, shownBeforeEmpty == nil {
            let since = agent.stateSince
            show(.outOfFuel, at: now)
            shownBeforeEmpty = since
        } else if !isEmpty, let since = shownBeforeEmpty {
            show(ownState, at: now)
            // Refuelling does not give a parked car more time on the track.
            if ownState == .parked { agent.stateSince = since }
        }
    }

    private mutating func checkSignal(at now: Date, rules: RaceStore, hasStopped: Bool) {
        switch agent.state {
        case .working where hasStopped || now >= lastNews + rules.quietAfter,
             .needsYou where hasStopped,
             .outOfFuel where hasStopped && ownState == .working:
            // Ended without a word, or silent for long. A question goes with its
            // agent, but silence alone never takes a question away.
            // It goes on as before when it is heard again.
            waiting = []
            ownState = .working
            show(.noSignal, at: now)
        case .noSignal where now >= agent.stateSince + rules.parkLostAfter && (hasStopped || process == nil):
            // Parked like any other car: forget the process, so that the car
            // does not leave at once.
            process = nil
            finishesWithHelpers = false
            helpers = helpers.map { _ in [] }
            agent.helperCount = helpers?.count
            ownState = .parked
            show(.parked, at: now)
        case .finished where hasStopped, .parked where hasStopped, .outOfFuel where hasStopped:
            // Closed after its work was done. Not every service says so.
            leave(at: now)
        default:
            break
        }
    }

    mutating func correctDay(at now: Date) {
        countedUntil = nil
        agent.workedToday = WorkTime(runningSince: agent.workedToday.runningSince == nil ? nil : now)
    }

    mutating func startNewDay(at midnight: Date) {
        agent.workedToday.completed = 0
        if let since = agent.workedToday.runningSince {
            agent.workedToday.runningSince = max(since, midnight)
        }
    }

    /// Keeps the entry, so that time worked today survives if it comes back.
    private mutating func leave(at time: Date) {
        ownState = .parked
        waiting = []
        forgetHelperNews(before: time)
        helpers = nil
        finishesWithHelpers = false
        process = nil
        agent.helperCount = nil
        show(.parked, at: time)
        isOnTrack = false
    }

    private mutating func forgetHelperNews(before time: Date) {
        helpersGoneAt = time
        newsTimes = newsTimes.filter { $0.key == .agent }
    }

    private mutating func show(_ state: AgentState, at time: Date, restart: Bool = false) {
        // Only working counts, not the time spent waiting for the user.
        if state == .working {
            // Old news can arrive again. The time before it is counted already.
            agent.workedToday.runningSince = agent.workedToday.runningSince
                ?? countedUntil.map { max($0, time) } ?? time
        } else {
            stopWork(at: time)
        }
        guard state != agent.state || restart else { return }
        shownBeforeEmpty = nil
        agent.state = state
        agent.stateSince = time
    }

    private mutating func stopWork(at time: Date) {
        guard let since = agent.workedToday.runningSince else { return }
        agent.workedToday.completed = agent.workedToday.total(at: time)
        agent.workedToday.runningSince = nil
        countedUntil = max(since, time)
    }
}

private extension AgentEvent {
    /// Who the news is about.
    var sender: Entry.Asker {
        switch kind {
        case .helperStarted(let id), .helperFinished(let id): .helper(id)
        default: helper.map(Entry.Asker.helper) ?? .agent
        }
    }
}
