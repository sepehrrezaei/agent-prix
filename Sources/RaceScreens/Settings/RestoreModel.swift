import Foundation
import Observation
import RaceCore

/// Restores settings files from a backup, in three steps: open it, choose the
/// files, and see what happened. It changes files only in the second one.
@MainActor
@Observable
final class RestoreModel: Identifiable {
    enum Step { case open, choose, done }

    /// Without the content of the file, which can hold keys.
    struct Result: Identifiable {
        var service: ServiceID
        var file: URL
        /// Nil if it was restored.
        var problem: String?
        var id: URL { file }
    }

    private(set) var step = Step.open
    private(set) var isBusy = false
    /// Why the last try failed.
    private(set) var problem: String?

    private(set) var date = Date.distantPast
    private(set) var kind = BackupKind.beforeChange
    private(set) var isFromHere = true
    private(set) var items: [RestoreItem] = []
    private(set) var chosen: Set<URL> = []
    private(set) var results: [Result] = []
    /// What the restore did to connections.
    private(set) var effects: [ServiceID: RestoreEffect] = [:]
    /// Of the files as they were before the restore.
    private(set) var newBackup: URL?
    private var openedPlace: URL?

    private let findSetups: @Sendable () -> [any ServiceSetup]
    private let backup: any SettingsBackup
    private let afterwards: @MainActor ([ServiceID]) async -> Void

    init(
        setups: @escaping @Sendable () -> [any ServiceSetup], backup: any SettingsBackup,
        afterwards: @escaping @MainActor ([ServiceID]) async -> Void
    ) {
        findSetups = setups
        self.backup = backup
        self.afterwards = afterwards
    }

    private var chosenItems: [RestoreItem] { items.filter { chosen.contains($0.id) } }

    /// The agents that the user has to quit first.
    var agents: [ServiceID] {
        ServiceID.agentServices.filter { service in chosenItems.contains { $0.service == service } }
    }
    /// Why no file can be chosen. Nil if one can.
    var reasonForNothing: String? {
        if items.contains(where: \.canRestore) { return nil }
        if items.contains(where: { $0.state == .unknownPlace }) {
            return "The app can’t restore any of these files. The reason is below each one."
        }
        if items.allSatisfy({ $0.state == .same }) {
            return "Your files are already the same as in this backup. You don’t need to do anything."
        }
        // There was no file for our lines before, so there is nothing to put back.
        return "You don’t need to put any file back. To take out what this app added since then, use "
            + "“Remove connections” in Settings, under Teams."
    }

    /// There is something that a restore would replace.
    var canBackUp: Bool { chosenItems.contains { $0.current != nil } }

    func open(_ place: URL, password: String) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        typealias Opened = Swift.Result<(BackupContent, [RestoreItem]), any Error>
        let opened = await Task.detached { [backup, findSetups] in
            Opened {
                let content = try backup.open(place, password: password)
                // One that cannot be read does not stop the others.
                let setups = findSetups()
                let known = setups.flatMap { (try? $0.backupItems()) ?? [] }
                let items = RestoreItem.items(in: content, known: known).map { item in
                    var item = item
                    if item.canRestore, let data = item.saved {
                        item.effect = setups.first { $0.service == item.service }?
                            .effect(ofRestoring: data, to: item.file, replacing: item.current)
                    }
                    return item
                }
                return (content, items)
            }
        }.value
        switch opened {
        case .success((let content, let found)):
            problem = nil
            openedPlace = place
            (date, kind, isFromHere, items) = (content.date, content.kind, content.isFromHere, found)
            // Restore only the file with the problem, which only the user knows.
            chosen = []
            step = .choose
        case .failure(let error):
            problem = error.localizedDescription
        }
    }

    func choose(_ item: RestoreItem, _ isChosen: Bool) {
        guard item.canRestore, !isBusy else { return }
        if isChosen { chosen.insert(item.id) } else { chosen.remove(item.id) }
    }

    /// Replaces nothing unless the new backup is there.
    func restore(withBackup password: String, at chosenPlace: URL) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let place = BackupPlace(chosen: chosenPlace)
        // It can hold files that were not chosen, and nobody would have them then.
        if place.isReplacing, place.url.resolvingSymlinksInPath() == openedPlace?.resolvingSymlinksInPath() {
            problem = "This is the backup that you are restoring from, so it was not replaced. Nothing was changed. "
                + "Try again, and choose another name."
            return
        }
        // Exactly what will be replaced.
        let now = chosenItems.map { BackupItem(service: $0.service, file: $0.file, data: $0.current) }
        problem = await Task.detached { [backup] () -> String? in
            do {
                try backup.save(
                    now, kind: .beforeChange, password: password, to: place.url, replacing: place.isReplacing)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        guard problem == nil else { return }
        newBackup = place.url
        await replace()
    }

    func restoreWithoutBackup() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await replace()
    }

    /// One that fails does not stop the others.
    private func replace() async {
        let wanted = chosenItems
        guard !wanted.isEmpty else { return }
        results = await Task.detached { [findSetups] in
            let setups = findSetups()
            return wanted.map { item in
                var result = Result(service: item.service, file: item.file)
                if let data = item.saved, let setup = setups.first(where: { $0.service == item.service }) {
                    do { try setup.restore(data, to: item.file, replacing: item.current) }
                    catch { result.problem = error.localizedDescription }
                } else {
                    result.problem = "\(item.service.displayName) was not found."
                }
                return result
            }
        }.value
        for item in wanted where results.contains(where: { $0.id == item.id && $0.problem == nil }) {
            guard let effect = item.effect else { continue }
            if let other = effects[item.service], other.rawValue > effect.rawValue { continue }
            effects[item.service] = effect
        }
        step = .done
        // They can hold keys, and nobody needs them any more.
        items = []
        chosen = []
        // Can take seconds. The page says so for as long as `isBusy` holds.
        await afterwards(services)
    }

    /// The state of a connection on the last page, and why it changed.
    func connectionWords(_ row: SetupModel.Row) -> String {
        guard row.problem == nil, let effect = effects[row.id] else { return row.connectionWords }
        let name = row.setup.service.displayName
        return switch (effect, row.status) {
        case (.isFromBeforeConnecting, .notConnected):
            "Not connected, because the backup is from before you connected it"
        case (.breaksConnection, .notConnected):
            "Not connected, because the file in the backup does not have all the lines that connect it"
        case (.cannotBeRead, .notConnected):
            "Not connected, because the app cannot read the restored file. Put the file right first, and then "
                + "connect \(name) in Settings, under Teams"
        case (.takesApproval, .needsApproval):
            "Approve the connection once more in \(name), because the file in the backup does not have your approval"
        default: row.connectionWords
        }
    }

    /// The restore took this connection out, and connecting can work.
    func canConnectAgain(_ row: SetupModel.Row) -> Bool {
        guard row.status == .notConnected, let effect = effects[row.id] else { return false }
        return effect == .isFromBeforeConnecting || effect == .breaksConnection
    }

    /// Those with a file that was restored, or should have been.
    var services: [ServiceID] {
        ServiceID.agentServices.filter { service in results.contains { $0.service == service } }
    }
}

extension RestoreItem {
    /// What the user should know before choosing this file. Nil if nothing.
    var warning: String? {
        let name = service.displayName
        let after = " After restoring, \(name) is not connected. You can then connect it again."
        return switch effect {
        case nil: nil
        case .isFromBeforeConnecting: "This copy is from before you connected \(name)." + after
        case .breaksConnection: "This copy does not have all the lines that connect \(name)." + after
        case .cannotBeRead:
            "The app cannot read this copy, so it may be damaged. After restoring, \(name) is not connected, and the "
                + "app cannot connect it before you put the file right."
        case .takesApproval:
            "This copy does not have your approval of the connection. After restoring, you have to approve it in "
                + "\(name) again."
        }
    }

    /// The line below the file.
    var words: String {
        // The warning says it already.
        let isDamaged = looksDamaged && effect != .cannotBeRead
            ? ". The app cannot read the copy in the backup, so it may be damaged too" : ""
        return switch state {
        case .same: "The same as today’s file"
        case .differs: "Today’s file is different" + isDamaged
        case .missingNow: "There is no such file today" + isDamaged
        case .notInBackup: "Did not exist yet, so it is not in the backup"
        case .unknownPlace:
            "The app does not know this place, or cannot read it, so it writes nothing there. You can restore the "
                + "file by hand, with the “Read me” in the backup"
        }
    }
}
