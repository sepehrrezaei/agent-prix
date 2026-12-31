import Foundation
import Observation
import RaceCore

/// What the first start knows and does. It changes a settings file only in
/// `connect()`, which only the button calls.
@MainActor
@Observable
final class SetupModel {
    enum Page { case welcome, connect, backup, byHand, done }

    struct Row: Identifiable {
        var setup: any ServiceSetup
        /// Nil while we look.
        var status: SetupStatus?
        var places: Set<SetupPlace> = []
        /// The user wants it connected.
        var isChosen = false
        /// There may be lines of ours to take out.
        var canRemove = false
        /// See `ServiceSetup.oldCopies`.
        var hasOldCopies = false
        /// See `ServiceSetup.remark`.
        var remark: SetupRemark?
        var problem: String?
        /// What the last check of the lines that the user added found.
        var handProblem: String?

        var id: ServiceID { setup.service }
        var canConnect: Bool { status == .notConnected }
        /// Codex may still wait for the approval of the user.
        var isConnected: Bool { status == .connected || status == .needsApproval }
        /// All lines seem to be there, but the check knows better. Only the user
        /// can put that right.
        var isWrongByHand: Bool { handProblem != nil && (status == .connected || status == .needsApproval) }
        var canConnectByHand: Bool { canConnect || isWrongByHand }
        /// Connected, as far as we can know. The user may still have to approve it.
        var isGood: Bool {
            (status == .connected || status == .needsApproval) && problem == nil && handProblem == nil
        }
        /// Connected, but no car can come before the user did something.
        var hasStepLeft: Bool { isGood && (status == .needsApproval || remark?.stopsNews == true) }
        /// Nothing is left to do.
        var isReady: Bool { isGood && status == .connected && remark == nil }

        private var missingSettings: String {
            if places.isEmpty { return "Not found on this Mac" }
            if places == [.desktopApp] { return "Desktop app found. No agent settings yet." }
            return "No settings yet. Start the agent once."
        }

        /// The line below the name in Settings.
        var connectionWords: String {
            if let problem { return problem }
            if let handProblem { return handProblem }
            switch status {
            case nil: return "Looking…"
            case .connected: return remark?.text ?? "Connected"
            case .needsApproval: return "Approve the connection once in \(setup.service.displayName)"
            case .notConnected: return "Not connected"
            case .notFound: return missingSettings
            }
        }

        /// What connecting adds, and to which files. Nil when there is nothing to connect.
        var additions: String? {
            guard canConnect else { return nil }
            let words = "We add hooks to \(setup.files.map(\.pathForPeople).formatted())."
            guard setup.usesStatusLine else { return words }
            return words + " We also add a command to its status line, to read your limits. "
                + "If you have a status line of your own, it keeps working."
        }

        /// The line below the name.
        var words: String {
            if let problem { return problem }
            if let handProblem { return handProblem }
            switch status {
            case nil: return "Looking…"
            case .connected: return remark?.text ?? "Connected"
            case .needsApproval:
                return "Almost there: start \(setup.service.displayName) and approve the new hooks when it asks"
            case .notFound: return missingSettings
            case .notConnected:
                let found = switch (places.contains(.terminal), places.contains(.desktopApp)) {
                case (true, true): "Found in the terminal and the desktop app"
                case (true, false): "Found in the terminal"
                case (false, true): "Found in the desktop app"
                case (false, false): "Found its settings"
                }
                return setup.service == .codex ? "\(found). Codex will ask you to approve this once" : found
            }
        }
    }

    var page = Page.welcome
    @ObservationIgnored var returnToSettings: (() -> Void)?

    func backFromConnect() {
        if let returnToSettings {
            returnToSettings()
        } else {
            page = .welcome
        }
    }
    private(set) var rows: [Row]
    private(set) var isConnecting = false

    enum Removal { case running, done, failed }
    /// Nil until the user asked for it.
    private(set) var removal: Removal?

    private(set) var isSavingBackup = false
    private(set) var backupProblem: String?
    /// The backup of this window, to say where it is.
    private(set) var savedBackup: URL?

    /// Called for each service that the user has just connected.
    @ObservationIgnored var onConnect: (ServiceID) -> Void = { _ in }

    /// Called after each look at the Mac, and after removing.
    @ObservationIgnored var onLook: () -> Void = {}

    private let backup: any SettingsBackup
    private let findSetups: @Sendable () -> [any ServiceSetup]

    /// `setups` is asked for again each time we look, because a setup knows only
    /// the settings files that were there when it was made.
    init(setups: @autoclosure @escaping @Sendable () -> [any ServiceSetup], backup: any SettingsBackup) {
        findSetups = setups
        self.backup = backup
        rows = setups().map { Row(setup: $0) }
    }

    var chosen: [Row] { rows.filter { $0.canConnect && $0.isChosen } }

    var connectTitle: String {
        switch chosen.count {
        case 0: rows.contains { $0.status == nil } ? "Looking…" : "Choose an agent"
        case 1: "Connect 1 agent"
        default: "Connect \(chosen.count) agents"
        }
    }

    /// The agents of the last try to connect, and the backup saved for it.
    private var tried: [ServiceID] = []
    private var triedWithBackup: URL?

    var outcome: SetupOutcome {
        SetupOutcome(rows: rows.filter { tried.contains($0.id) }, backup: triedWithBackup)
    }

    /// For the button that leads back to the agents. Nil when none is left.
    var titleToGoOn: String? {
        let left = rows.filter(\.canConnectByHand)
        if left.isEmpty { return nil }
        return left.allSatisfy { tried.contains($0.id) } ? "Try again" : "Connect more agents"
    }

    /// Leads to what the user still has to do, also long after connecting.
    func showStepsLeft() async {
        await look()
        let left = rows.filter(\.hasStepLeft).map(\.id)
        if left.isEmpty { page = .connect } else { showOutcome(of: left) }
    }

    private func showOutcome(of services: [ServiceID], backup: URL? = nil) {
        tried = services
        triedWithBackup = backup
        page = .done
    }

    /// True once there is nothing left to choose, and something is connected.
    var isDone: Bool {
        !rows.contains { $0.canConnectByHand || $0.status == nil }
            && rows.contains { $0.status == .connected || $0.status == .needsApproval }
    }

    /// Counts the looks, and what the user connected or removed. A look that began
    /// before the last change of a service no longer counts for it.
    @ObservationIgnored private var timesLooked = 0
    @ObservationIgnored private var lastLook: [ServiceID: Int] = [:]

    private func leaveOutEarlierLooks(at service: ServiceID) {
        timesLooked += 1
        lastLook[service] = timesLooked
    }

    /// Looks at the Mac again. It keeps what the user chose.
    func look() async {
        timesLooked += 1
        let number = timesLooked
        let setups = await Task.detached { [findSetups] in findSetups() }.value
        if rows.isEmpty { rows = setups.map { Row(setup: $0) } }
        typealias Found = (any ServiceSetup, SetupStatus, Bool, Bool, SetupRemark?, Set<SetupPlace>, [String]?)
        await withTaskGroup(of: Found.self) { group in
            for setup in setups {
                let recheck = page == .connect && rows.contains { $0.id == setup.service && $0.handProblem != nil }
                let guide = try? handGuides[setup.service]?.get()
                group.addTask {
                    var problems: [String]?
                    if recheck {
                        do { problems = try setup.problemsByHand(guide) }
                        catch { problems = [error.localizedDescription] }
                    }
                    return (setup, setup.status, setup.canRemove, setup.hasOldCopies, setup.remark,
                            await setup.places(), problems)
                }
            }
            for await (setup, status, canRemove, hasOldCopies, remark, places, problems) in group {
                // A look that began later may be done already, and knows better.
                guard number > lastLook[setup.service, default: 0] else { continue }
                lastLook[setup.service] = number
                if let problems { handProblems[setup.service] = problems }
                change(setup.service) { row in
                    // What is found starts switched on, and only the first time.
                    if row.status == nil || row.status == .notFound {
                        row.isChosen = status == .notConnected && wanted?.contains(row.id) != false
                    }
                    if row.status != status || page == .connect { row.problem = nil }
                    if let problems {
                        row.handProblem = problems.isEmpty ? nil : problems.joined(separator: "\n")
                    }
                    row.setup = setup
                    row.status = status
                    row.places = places
                    row.canRemove = canRemove
                    row.hasOldCopies = hasOldCopies
                    row.remark = remark
                }
            }
        }
        // "Removed" is no longer true once something is connected again.
        if removal == .done, rows.contains(where: \.canRemove) { removal = nil }
        onLook()
    }

    func choose(_ service: ServiceID, _ isChosen: Bool) {
        change(service) { $0.isChosen = isChosen }
    }

    /// Someone asked to connect exactly these. It also counts for an agent that we
    /// have not looked at yet, or that was still connected at the last look.
    func choose(only services: [ServiceID]) {
        wanted = Set(services)
        for id in rows.map(\.id) { choose(id, services.contains(id)) }
    }
    /// Nil until then: every agent that is found starts switched on.
    private var wanted: Set<ServiceID>?

    // MARK: By hand

    /// What the user connects by hand. It stays while they work, also once it is
    /// connected.
    private(set) var byHand: [ServiceID] = []
    /// What the last check of each found. Empty means that all is well.
    private(set) var handProblems: [ServiceID: [String]] = [:]
    /// The steps as they were at first, so that they stay while someone works on
    /// the file.
    private(set) var handGuides: [ServiceID: Result<HandGuide, any Error>] = [:]

    func startByHand() {
        byHand = rows.filter(\.canConnectByHand).map(\.id)
        // Steps made from a file that is half done could take a mistake for a
        // text of the user, so the first ones stay until all is well.
        let wrong = Set(rows.filter { $0.handProblem != nil }.map(\.id))
        handProblems = handProblems.filter { wrong.contains($0.key) }
        handGuides = handGuides.filter { wrong.contains($0.key) }
        page = .byHand
    }

    private(set) var isLeavingByHand = false

    @ObservationIgnored private var guideDates: [ServiceID: [Date?]] = [:]

    private nonisolated static func modificationDates(_ setup: any ServiceSetup) -> [Date?] {
        setup.files.map { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
    }

    /// Just reading a guide is not an attempt to connect.
    func leaveByHand() async {
        guard page == .byHand, !isLeavingByHand else { return }
        isLeavingByHand = true
        defer { isLeavingByHand = false }
        for service in byHand where handGuides[service] != nil {
            guard let setup = rows.first(where: { $0.id == service })?.setup else { continue }
            let dates = await Task.detached { Self.modificationDates(setup) }.value
            if handProblems[service] != nil || guideDates[service] != dates {
                await checkByHand(service)
            }
        }
        // Unless all is well, which has a page of its own.
        if page == .byHand { page = .connect }
    }

    /// Those that passed their last check.
    var doneByHand: [ServiceID] { byHand.filter { handProblems[$0]?.isEmpty == true } }

    func finishByHand() { showOutcome(of: doneByHand) }

    func findSteps(_ service: ServiceID) async {
        if case .success(let guide) = handGuides[service], !guide.isBlocked { return }
        guard let setup = rows.first(where: { $0.id == service })?.setup else { return }
        let (dates, guide) = await Task.detached {
            (Self.modificationDates(setup), Result { try setup.stepsByHand() })
        }.value
        guideDates[service] = dates
        handGuides[service] = guide
    }

    func checkByHand(_ service: ServiceID) async {
        // There can be steps now, if there was something in the way.
        await findSteps(service)
        guard let setup = rows.first(where: { $0.id == service })?.setup else { return }
        let guide = try? handGuides[service]?.get()
        let problems = await Task.detached { () -> [String] in
            do { return try setup.checkByHand(guide) } catch { return [error.localizedDescription] }
        }.value
        leaveOutEarlierLooks(at: service)
        handProblems[service] = problems
        change(service) {
            $0.handProblem = problems.isEmpty ? nil : problems.joined(separator: "\n")
            // Of an earlier try, which no longer matters.
            $0.problem = nil
        }
        if problems.isEmpty { onConnect(service) }
        await look()
        if page == .byHand, doneByHand == byHand { finishByHand() }
    }

    // MARK: Backup

    var backupFiles: String {
        chosen.map { row in
            let paths = row.setup.filesToBackUp.map(\.pathForPeople).formatted()
            let files = "\(row.id.displayName) — \(paths)"
            guard row.id == .codex else { return files }
            return files + "\nCodex saves hook approvals in config.toml. Removing the connection removes our approvals."
        }.joined(separator: "\n")
    }

    /// Asks for a backup first, if there is anything to back up.
    func prepare() async {
        guard !isConnecting else { return }
        let setups = chosen.map(\.setup)
        let isNeeded = await Task.detached {
            // One that cannot be read is told when the backup is made.
            setups.contains { setup in (try? setup.backupItems().allSatisfy { $0.data == nil }) != true }
        }.value
        backupProblem = nil
        if isNeeded { page = .backup } else { await connect() }
    }

    /// Connects only once the backup is there.
    func connect(withBackup password: String, at chosenPlace: URL) async {
        let place = BackupPlace(chosen: chosenPlace)
        let setups = chosen.map(\.setup)
        let isSaved = await save(.beforeChange, password, place) { try setups.flatMap { try $0.backupItems() } }
        guard isSaved else { return }
        savedBackup = place.url
        // Exactly these, because another one can be found in the meantime.
        await connect(setups, backup: place.url)
    }

    func connectWithoutBackup() async {
        guard !isSavingBackup else { return }
        await connect()
        // There was nothing to connect any more.
        if page == .backup { page = .connect }
    }

    var hasOldCopies: Bool { rows.contains(where: \.hasOldCopies) }

    /// Moves the copies of an older version into a backup with a password.
    func protectOldCopies(with password: String, at place: URL) async -> Bool {
        let setups = rows.map(\.setup)
        guard await save(.oldCopies, password, BackupPlace(chosen: place), { setups.flatMap(\.oldCopies) }) else {
            return false
        }
        await deleteOldCopies(alsoUnreadable: false)
        if hasOldCopies {
            backupProblem = "The backup is there, but some copies could not be read or deleted, so they are still "
                + "on this Mac. “Delete…” takes them away."
        }
        return !hasOldCopies
    }

    /// For "Restore from backup". It keeps the content of the backup only as long
    /// as its window is open.
    func makeRestore() -> RestoreModel {
        RestoreModel(setups: findSetups, backup: backup) { [weak self] services in
            // What went wrong before is about files that are now replaced.
            for service in services {
                self?.change(service) {
                    $0.problem = nil
                    $0.handProblem = nil
                }
            }
            self?.removal = nil
            await self?.look()
        }
    }

    func deleteOldCopies(alsoUnreadable: Bool = true) async {
        let setups = rows.map(\.setup)
        let left = await Task.detached {
            setups.filter { setup in
                try? setup.deleteOldCopies(alsoUnreadable: alsoUnreadable)
                return setup.hasOldCopies
            }.map(\.service)
        }.value
        for setup in setups { change(setup.service) { $0.hasOldCopies = left.contains(setup.service) } }
    }

    private func save(
        _ kind: BackupKind, _ password: String, _ place: BackupPlace,
        _ items: @escaping @Sendable () throws -> [BackupItem]
    ) async -> Bool {
        guard !isSavingBackup else { return false }
        isSavingBackup = true
        defer { isSavingBackup = false }
        backupProblem = await Task.detached { [backup] () -> String? in
            do {
                try backup.save(
                    items(), kind: kind, password: password, to: place.url, replacing: place.isReplacing)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        return backupProblem == nil
    }

    /// Connects what the user chose. One that fails does not stop the others.
    func connect() async { await connect(chosen.map(\.setup)) }

    private func connect(_ setups: [any ServiceSetup], backup: URL? = nil) async {
        guard !isConnecting, !setups.isEmpty else { return }
        isConnecting = true
        defer { isConnecting = false }
        for setup in setups {
            typealias Connected = (SetupStatus, SetupRemark?, canRemove: Bool, String?)
            let (status, remark, canRemove, problem) = await Task.detached { () -> Connected in
                var problem: String?
                do { try setup.connect() } catch { problem = error.localizedDescription }
                // Also after a failure, which can leave lines in one of two files.
                return (setup.status, setup.remark, setup.canRemove, problem)
            }.value
            leaveOutEarlierLooks(at: setup.service)
            change(setup.service) {
                $0.canRemove = canRemove
                $0.status = status
                $0.remark = remark
                $0.problem = problem
                $0.handProblem = nil
            }
            if problem == nil { onConnect(setup.service) }
        }
        showOutcome(of: setups.map(\.service), backup: backup)
    }

    /// Also when no service counts as connected: an older version of the app, or
    /// a second settings folder, can have left some of our lines.
    var canRemove: Bool {
        removal != .running && rows.contains(where: \.canRemove)
    }

    /// Takes our lines out of every settings file. One that fails does not stop
    /// the others, and says why in its row.
    func removeAll() async {
        guard canRemove else { return }
        removal = .running
        var hasFailed = false
        // Another window may have connected files that were not there before.
        let setups = await Task.detached { [findSetups] in findSetups() }.value
        for setup in setups {
            let (status, problem) = await Task.detached { () -> (SetupStatus, String?) in
                do {
                    try setup.remove()
                    return (setup.status, nil)
                } catch {
                    return (setup.status, error.localizedDescription)
                }
            }.value
            if problem != nil { hasFailed = true }
            let (hasOldCopies, canRemove) = await Task.detached { (setup.hasOldCopies, setup.canRemove) }.value
            leaveOutEarlierLooks(at: setup.service)
            change(setup.service) {
                $0.setup = setup
                $0.hasOldCopies = hasOldCopies
                $0.canRemove = canRemove
                $0.status = status
                $0.problem = problem
                $0.handProblem = nil
            }
        }
        removal = hasFailed ? .failed : .done
        onLook()
    }

    private func change(_ service: ServiceID, _ change: (inout Row) -> Void) {
        guard let index = rows.firstIndex(where: { $0.id == service }) else { return }
        change(&rows[index])
    }
}
