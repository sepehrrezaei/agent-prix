import Foundation

/// What a backup holds. All of it comes from a file that anyone could have
/// changed, so its places only count when the app knows them too.
public struct BackupContent: Sendable {
    public var kind: BackupKind
    public var date: Date
    /// Made on this Mac, and for this user folder.
    public var isFromHere: Bool
    public var items: [BackupItem]

    public init(kind: BackupKind, date: Date, isFromHere: Bool, items: [BackupItem]) {
        self.kind = kind
        self.date = date
        self.isFromHere = isFromHere
        self.items = items
    }
}

/// What restoring a file does to the connection that its agent has now. With
/// several files, the last of these counts.
public enum RestoreEffect: Int, Sendable {
    /// Our lines stay, but not what the user approved in the agent.
    case takesApproval
    /// None of our lines are in the copy, so it is older than the connection.
    case isFromBeforeConnecting
    /// Some are, but not all that we need.
    case breaksConnection
    /// The app cannot read the copy, so it can add no lines to it either.
    case cannotBeRead
}

/// What a file holds that was not there when the backup was made.
public enum CreatedSince: Sendable {
    /// Without what this app added, there would be no file.
    case onlyOurs
    /// The agent, the user or another tool wrote to it too.
    case alsoOthers
    case nothingOurs
    /// The app cannot tell, because this file or one that it depends on is damaged.
    case cannotBeRead
}

/// One file of a backup next to the one that is there now. Never show or log
/// `saved` and `current`.
public struct RestoreItem: Identifiable, Sendable {
    public enum State: Hashable, Sendable {
        case same, differs, missingNow
        /// There was no file when the backup was made, and there is none now.
        case notInBackup
        /// There was no file then, but there is one now.
        case createdSince(CreatedSince)
        /// The app does not write there.
        case unknownPlace
    }

    public var service: ServiceID
    public var file: URL
    public var saved: Data?
    public var current: Data?
    public var state: State
    /// The backup was made of whatever was there, also of a damaged file.
    public var looksDamaged: Bool
    /// Nil if the connection stays as it is.
    public var effect: RestoreEffect?

    /// Another file that taking our lines out of this one changes too.
    public var alsoChanges: URL?

    public var id: URL { file }
    public var canRestore: Bool {
        switch state {
        case .differs, .missingNow, .createdSince(.onlyOurs), .createdSince(.alsoOthers): true
        default: false
        }
    }
    /// There is no copy to put back, so only what this app added goes.
    public var takesOutOnly: Bool { canRestore && saved == nil }

    private static func looksDamaged(_ item: BackupItem) -> Bool {
        guard let data = item.data, !data.isEmpty, item.file.pathExtension == "json" else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) == nil
    }

    /// - Parameters:
    ///   - known: The files that the app itself found, as they are now.
    ///   - created: What one of these holds that the backup says was not there.
    public static func items(
        in backup: BackupContent, known: [BackupItem], created: (BackupItem) -> CreatedSince
    ) -> [RestoreItem] {
        func path(_ file: URL) -> String { file.path(percentEncoded: false) }
        var seen = Set<String>()
        return backup.items.filter { seen.insert(path($0.file)).inserted }.map { item in
            let place = known.first { $0.service == item.service && path($0.file) == path(item.file) }
            let state: State = if item.data == nil {
                if let place, place.data != nil { .createdSince(created(place)) } else { .notInBackup }
            } else if let place {
                place.data == nil ? .missingNow : place.data == item.data ? .same : .differs
            } else {
                .unknownPlace
            }
            // Never the place from the backup, if we have our own.
            return RestoreItem(
                service: item.service, file: place?.file ?? item.file, saved: item.data, current: place?.data,
                state: state, looksDamaged: looksDamaged(item))
        }
    }
}
