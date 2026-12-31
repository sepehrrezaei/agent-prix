import Foundation

/// Connects one service to the app, by changing its settings files. The app
/// calls `connect` and `remove` only after the user asked for it.
public protocol ServiceSetup: Sendable {
    var service: ServiceID { get }
    /// Reads files, so do not ask on the main thread.
    var status: SetupStatus { get }
    /// The settings files that `connect` changes.
    var files: [URL] { get }
    /// Whether `connect` also adds itself to the status line of the service.
    var usesStatusLine: Bool { get }
    /// Whether any file may hold our lines, also one that `files` no longer finds.
    var canRemove: Bool { get }
    /// What is wrong although it is connected. Nil if all is well.
    var remark: SetupRemark? { get }
    /// Where the service is installed. Can take seconds.
    func places() async -> Set<SetupPlace>
    /// What `connect` would do now. Changes nothing.
    func changes() throws -> [FileChange]
    /// Paths checked for a backup, including files that may not exist yet. No disk reads.
    var filesToBackUp: [URL] { get }
    /// The files as they are now, for a backup. Without data if there is no file yet.
    func backupItems() throws -> [BackupItem]
    func connect() throws
    /// The same changes as `connect` makes, for someone who makes them by hand.
    func stepsByHand() throws -> HandGuide
    /// What is still wrong with them, in words. Empty once it is connected.
    /// `guide` is the one that the user followed, if we still have it.
    func checkByHand(_ guide: HandGuide?) throws -> [String]
    /// Recheck edited files without installing the helper or writing notes.
    func problemsByHand(_ guide: HandGuide?) throws -> [String]
    /// Takes out only what `connect` added, also when it was added by hand.
    func remove() throws
    /// Puts a whole file back, or changes nothing. Only to a place of
    /// `backupItems()`, and only if the file there is still `current`.
    func restore(_ data: Data, to file: URL, replacing current: Data?) throws
    /// The way back for a file that did not exist when the backup was made: takes
    /// out only what `connect` added, and deletes the file if nothing else is in it.
    /// It can fail after a first part is out.
    func takeOut(of file: URL) throws
    /// Another file that `takeOut` would change now. Nil if there is none.
    func alsoChanged(byTakingOutOf file: URL) -> URL?
    /// What `takeOut` would find in `current`. Changes nothing.
    func createdSince(_ file: URL, _ current: Data) -> CreatedSince
    /// What `restore` would do to the connection. Nil if it stays as it is, and if
    /// there is none now. Without `data`, it is about `takeOut`. Changes nothing.
    func effect(ofRestoring data: Data?, to file: URL, replacing current: Data?) -> RestoreEffect?
    /// Whole copies without a password, which older versions of the app kept.
    var hasOldCopies: Bool { get }
    /// Those that can be read.
    var oldCopies: [BackupItem] { get }
    func deleteOldCopies(alsoUnreadable: Bool) throws
}

/// How to connect by hand.
public struct HandGuide: Sendable {
    public var steps: [HandStep]
    /// The user's own status line in each file, before the first step. Empty if
    /// there was none. It can hold private text: never show, log or save it.
    public var ownCommands: [URL: String]
    /// Lines of an older version have to go first, and then there are new steps.
    public var isBlocked: Bool { steps.contains { $0.text == nil } }

    public init(steps: [HandStep], ownCommands: [URL: String] = [:]) {
        self.steps = steps
        self.ownCommands = ownCommands
    }
}

/// One text to put into one settings file. It never holds anything of the user.
public struct HandStep: Hashable, Sendable {
    public var file: URL
    /// Where in the file, in words.
    public var place: String
    public var text: String?

    public init(file: URL, place: String, text: String? = nil) {
        self.file = file
        self.place = place
        self.text = text
    }
}

/// Something that only the user can put right.
public struct SetupRemark: Hashable, Sendable {
    public var text: String
    /// No car can come before it is put right.
    public var stopsNews: Bool

    public init(_ text: String, stopsNews: Bool) {
        self.text = text
        self.stopsNews = stopsNews
    }
}

public enum SetupStatus: Hashable, Sendable {
    /// The service has no settings folder on this Mac.
    case notFound
    case notConnected
    /// Connected, but the service waits until the user approves it there.
    case needsApproval
    case connected
}

public enum SetupPlace: Hashable, Sendable {
    case terminal
    case desktopApp
}

/// What connecting does to one settings file. It never holds the user's own
/// lines, because settings can contain keys and other private text.
public struct FileChange: Hashable, Sendable, Identifiable {
    public var file: URL
    /// The file does not exist yet.
    public var isNew: Bool
    /// The new lines, in order. Empty if the file has them already.
    public var addedLines: [String]
    /// The events whose hooks of ours are taken out first, because some are
    /// missing or old. `addedLines` has the new ones. Only names, because a hook
    /// that someone edited can hold private text.
    public var replacedHooks: [String]

    public var id: URL { file }

    public init(file: URL, isNew: Bool, addedLines: [String], replacedHooks: [String] = []) {
        self.file = file
        self.isNew = isNew
        self.addedLines = addedLines
        self.replacedHooks = replacedHooks
    }
}
