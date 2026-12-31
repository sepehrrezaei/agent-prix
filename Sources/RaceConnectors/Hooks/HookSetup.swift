import CryptoKit
import Foundation
import RaceCore

/// Connects a service by adding our hooks to its settings, and removes them.
/// Call `connect` only after the user agreed to it.
public struct HookSetup: Sendable {
    public enum Problem: Error, Equatable {
        /// The file is not plain JSON, or holds something unexpected where the
        /// hooks belong. We never write over a file we cannot read.
        case unreadable(URL)
        /// Another program wrote to the file while we worked on it.
        case changedMeanwhile(URL)
        /// Our hooks are out, but the status line holds a call of our helper
        /// that someone changed. Only a person can tell what should stay.
        case changedStatusLine(URL)
        /// We could not add our hooks and be sure to get them out exactly again.
        case cannotGoBack(URL)
        /// The app was started with `swift run`, without the bundle that holds the helper.
        case helperIsMissing
        /// There is a file that is not ours where our helper has to be.
        case placeIsTaken(URL)
        /// Such as in a folder that is locked. The file stays as it was.
        case cannotWrite(URL)
    }

    let plan: HookPlan
    /// What will be changed. Show this to the user before connecting.
    public let files: [URL]
    let link: HelperLink
    private let notes: URL
    /// Whole copies that older versions of the app made. We make no new ones.
    private let backups: URL

    init(plan: HookPlan, files: [URL], link: HelperLink, notes: URL, backups: URL) {
        self.plan = plan
        self.files = files
        self.link = link
        self.notes = notes
        self.backups = backups
    }

    /// Nil for a service that needs no hooks.
    public init?(service: ServiceID, environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let plan = HookPlan.plan(for: service) else { return nil }
        self.init(
            plan: plan,
            files: plan.files(
                home: URL.homeDirectory, environment: environment),
            link: .standard,
            notes: SavedFiles.folder.appending(path: "connections", directoryHint: .isDirectory),
            backups: SavedFiles.folder.appending(path: "backups", directoryHint: .isDirectory))
    }

    var command: String { link.command(for: plan.service) }

    /// Codex skips the hooks until the user approves them, so it can need approval.
    public var status: SetupStatus {
        guard !files.isEmpty else { return .notFound }
        let isComplete = files.allSatisfy { file in
            (try? read(file)).map { plan.isComplete(in: $0.settings, command: command) } ?? false
        }
        guard isComplete, link.isThere else { return .notConnected }
        if plan.service == .codex, !files.allSatisfy(CodexHookApproval.isApproved) { return .needsApproval }
        return .connected
    }

    /// Adds the hooks to every file, or to none if one of them cannot be read.
    /// `helper` is the program inside this app that the hooks will reach.
    public func connect(helper: URL) throws {
        // Hooks that are fine stay where they are: Codex asks for approval again
        // when a hook moves.
        let changes = try files.compactMap { file -> Change? in
            let old = try read(file)
            if plan.isComplete(in: old.settings, command: command) { return nil }
            return try change(file, old.data, old.settings)
        }
        // First, so that no hook ever calls an empty place.
        try link.update(to: helper)
        for change in changes {
            // First, so that a crash cannot leave hooks that nobody knows of.
            try note(of: change.file).save(change.note)
            try write(change.new, to: change.file, expecting: change.old)
        }
    }

    struct Change {
        var file: URL
        var old: Data?
        var new: Data
        var note: ConnectionNote
    }

    /// What connecting does to a file. It fails if a setting of the user would get
    /// lost, or if we could not give the same bytes back.
    private func change(_ file: URL, _ old: Data?, _ settings: JSONText) throws -> Change {
        let own: Data, isNew: Bool
        if plan.removing(from: settings) == settings {
            own = old ?? Data()
            isNew = old == nil
        } else {
            // For a repair: the file without our old hooks.
            let first = try original(of: file, old, settings)
            own = first ?? Data()
            isNew = first == nil || note(of: file).load()?.isNew == true
        }
        guard let others = Self.settings(in: own), let wanted = plan.adding(command: command, to: others) else {
            throw Problem.unreadable(file)
        }
        let edit = try edited(own, to: wanted, file)
        let emptyPlaces = plan.emptyPlaces(in: others)
        guard edit.keepsAll, JSONEdit.removing(edit.added, from: edit.data) == own,
              let result = Self.settings(in: edit.data),
              plan.removing(from: result, keeping: emptyPlaces)?.meansTheSame(as: others) == true else {
            throw Problem.cannotGoBack(file)
        }
        return Change(
            file: file, old: old, new: edit.data,
            note: ConnectionNote(file: file, isNew: isNew, emptyPlaces: emptyPlaces, edit: edit))
    }

    private func edited(_ data: Data, to settings: JSONText, _ file: URL) throws -> JSONEdit {
        guard let edit = JSONEdit(data, to: settings) else { throw Problem.cannotGoBack(file) }
        return edit
    }

    /// Takes our hooks out, and nothing else. If nothing else changed in a file
    /// since connecting, it gets back exactly the bytes it had.
    public func remove() throws { try remove(from: filesToClean, wereThere: true) }

    /// - Parameter wereThere: False if a backup says that there was no file before
    ///   connecting. A file without any setting then goes as a whole.
    private func remove(from files: [URL], wereThere: Bool) throws {
        let changes = try files.map { file in
            let old = try read(file)
            let new = try original(of: file, old.data, old.settings)
            return (file, old, wereThere || !Self.isEmpty(new) ? new : nil)
        }
        for (file, old, new) in changes {
            // Now, because a link can only be followed while the file is there.
            let codexPaths = CodexHookApproval.paths(of: file)
            if let new, new != old.data {
                try write(new, to: file, expecting: old.data)
            } else if new == nil, old.data != nil {
                try checkUnchanged(file, old.data)
                try FileManager.default.removeItem(at: Self.target(of: file))
            }
            if plan.service == .codex {
                try removeApprovals(beside: file, hooks: old.settings, hooksPaths: codexPaths)
            }
            // Last, because they can be all that leads to these files.
            try? FileManager.default.removeItem(at: note(of: file).url)
            try? FileManager.default.removeItem(at: backup(of: file).url)
        }
        if let file = try files.first(where: { StatusLine.callsHelper(try read($0).settings) }) {
            throw Problem.changedStatusLine(file)
        }
    }

    private static func isEmpty(_ data: Data?) -> Bool { settings(in: data) == .object([]) }

    public func takeOut(of file: URL) throws {
        if files.contains(file) { return try remove(from: [file], wereThere: false) }
        guard filesToBackUp.contains(file) else { throw Problem.cannotWrite(file) }
        for hooksFile in files where CodexHookApproval.config(for: hooksFile) == file {
            try removeApprovals(
                beside: hooksFile, hooks: try read(hooksFile).settings,
                hooksPaths: CodexHookApproval.paths(of: hooksFile))
        }
    }

    public func alsoChanged(byTakingOutOf file: URL) -> URL? {
        guard plan.service == .codex, files.contains(file), let hooks = try? read(file).settings else { return nil }
        return withoutApprovals(
            beside: file, hooks: hooks, hooksPaths: CodexHookApproval.paths(of: file))?.config
    }

    public func createdSince(_ file: URL, _ current: Data) -> CreatedSince {
        guard files.contains(file) else {
            let hooksFiles = files.filter { CodexHookApproval.config(for: $0) == file }
            guard String(data: current, encoding: .utf8) != nil, !hooksFiles.isEmpty,
                  hooksFiles.allSatisfy({ (try? read($0)) != nil }) else { return .cannotBeRead }
            return hooksFiles.contains { alsoChanged(byTakingOutOf: $0) != nil } ? .alsoOthers : .nothingOurs
        }
        guard let now = Self.settings(in: current), let others = plan.removing(from: now),
              let rest = try? original(of: file, current, now) ?? Data() else { return .cannotBeRead }
        if others == now, !StatusLine.callsHelper(now) { return .nothingOurs }
        return Self.isEmpty(rest) ? .onlyOurs : .alsoOthers
    }

    /// Removing also takes our approvals out of the other settings of Codex.
    public var filesToBackUp: [URL] {
        plan.service == .codex ? files.flatMap { [$0, CodexHookApproval.config(for: $0)] } : files
    }

    public func restore(_ data: Data, to file: URL, replacing current: Data?) throws {
        guard filesToBackUp.contains(file) else { throw Problem.cannotWrite(file) }
        // The backup can be from a time with our hooks, and these need the helper.
        // A copy of the app without one leaves the link alone: it can lead to the
        // helper of the installed app.
        if let settings = Self.settings(in: data), let others = plan.removing(from: settings), others != settings,
           let helper = try? HelperLink.bundledIfThere() {
            try link.update(to: helper)
        }
        try write(data, to: file, expecting: current)
    }

    public func effect(ofRestoring data: Data?, to file: URL, replacing current: Data?) -> RestoreEffect? {
        let data = data ?? Data()
        guard files.contains(file) else { return takesApproval(data, file, current) ? .takesApproval : nil }
        guard let current, let now = Self.settings(in: current), plan.isComplete(in: now, command: command) else {
            return nil
        }
        guard let then = Self.settings(in: data) else { return .cannotBeRead }
        if plan.isComplete(in: then, command: command) { return nil }
        return plan.removing(from: then) == then ? .isFromBeforeConnecting : .breaksConnection
    }

    /// Whether our hooks are approved in `current`, and not in `data`.
    private func takesApproval(_ data: Data, _ config: URL, _ current: Data?) -> Bool {
        guard plan.service == .codex, let current else { return false }
        return files.contains { file in
            guard CodexHookApproval.config(for: file) == config, let hooks = try? read(file).settings else {
                return false
            }
            let paths = Array(CodexHookApproval.paths(of: file))
            func isApproved(_ config: Data) -> Bool {
                CodexHookApproval.isApproved(
                    hooks: hooks, config: String(decoding: config, as: UTF8.self), hooksPaths: paths)
            }
            return isApproved(current) && !isApproved(data)
        }
    }

    /// The file without our hooks. Nil if there should be none.
    private func original(of file: URL, _ data: Data?, _ settings: JSONText) throws -> Data? {
        guard let data else { return nil }
        let note = note(of: file).load()
        if let original = note?.original(of: data) {
            return note?.isNew == true && original.isEmpty ? nil : original
        }
        let copy = backup(of: file).load(), before = copy.flatMap { Self.settings(in: $0.content) }
        let emptyPlaces = note?.emptyPlaces ?? before.map(plan.emptyPlaces) ?? []
        guard let new = plan.removing(from: settings, keeping: emptyPlaces) else { throw Problem.unreadable(file) }
        if new == settings { return data }
        // An older version of the app changed the layout too, and kept a copy.
        if let copy, let before, plan.withoutEmptyPlace(before) == plan.withoutEmptyPlace(new) { return copy.content }
        if note?.isNew == true, new == .object([]) { return nil }
        return try edited(data, to: new, file).data
    }

    /// Whether there may be something to remove. Also for a file that we cannot
    /// read, because our lines could be in it.
    func mayHoldOurs(_ file: URL) -> Bool {
        guard let settings = try? read(file).settings, plan.removing(from: settings) == settings,
              !StatusLine.callsHelper(settings) else { return true }
        guard plan.service == .codex else { return false }
        return withoutApprovals(beside: file, hooks: settings, hooksPaths: CodexHookApproval.paths(of: file)) != nil
    }

    /// Codex keeps the user's approval of our hooks in its own settings. Those
    /// lines are about our hooks alone, so they go too.
    private func removeApprovals(beside hooksFile: URL, hooks: JSONText, hooksPaths: Set<String>) throws {
        guard let (config, old, new) = withoutApprovals(beside: hooksFile, hooks: hooks, hooksPaths: hooksPaths)
        else { return }
        try write(new, to: config, expecting: old)
    }

    /// Nil if there is nothing to take out.
    private func withoutApprovals(
        beside hooksFile: URL, hooks: JSONText, hooksPaths: Set<String>
    ) -> (config: URL, old: Data, new: Data)? {
        let config = CodexHookApproval.config(for: hooksFile)
        // Not text that we can put back byte for byte: leave it alone.
        guard let old = try? data(of: config), let text = String(data: old, encoding: .utf8),
              Data(text.utf8) == old else { return nil }
        let ours = CodexHookApproval.hashes(of: plan, command: command, and: hooks)
        let new = CodexHookApproval.removing(ours, hooksPaths: hooksPaths, from: text)
        return new == text ? nil : (config, old, Data(new.utf8))
    }

    // MARK: Files

    /// Also files that we connected earlier and do not find now. An app started
    /// from the Terminal knows folders that one opened in Finder does not.
    var filesToClean: [URL] {
        struct Saved: Codable { var file: String }
        var all = files
        for folder in [notes, backups] {
            let names = (try? FileManager.default.contentsOfDirectory(
                atPath: folder.path(percentEncoded: false))) ?? []
            for name in names.sorted() where name.hasPrefix("\(plan.service.rawValue)-") {
                guard let saved = SavedFile<Saved>(url: folder.appending(path: name)).load() else { continue }
                let file = URL(filePath: saved.file)
                if self.name(for: file) == name,
                   !all.contains(where: { Self.target(of: $0) == Self.target(of: file) }) { all.append(file) }
            }
        }
        return all
    }

    struct Backup: Codable, Sendable {
        /// For a person who has to find out what this belongs to.
        var file: String
        /// Nil if there was no file.
        var text: String?

        init(file: String, content: Data?) {
            self.file = file
            // Always possible: `JSONText` read it before.
            text = content.map { String(decoding: $0, as: UTF8.self) }
        }

        var content: Data? { text.map { Data($0.utf8) } }
    }

    func note(of file: URL) -> SavedFile<ConnectionNote> {
        SavedFile(url: notes.appending(path: name(for: file)))
    }

    private func backup(of file: URL) -> SavedFile<Backup> {
        SavedFile(url: backups.appending(path: name(for: file)))
    }

    public var oldCopies: [BackupItem] {
        copies.compactMap { saved in
            saved.load().flatMap { copy in
                copy.content.map { BackupItem(service: service, file: URL(filePath: copy.file), data: $0) }
            }
        }
    }

    /// Also when one cannot be read. One that only says that there was no file
    /// holds nothing to protect.
    public var hasOldCopies: Bool { copies.contains { $0.load().map { $0.text != nil } ?? true } }

    public func deleteOldCopies(alsoUnreadable: Bool) throws {
        for copy in copies {
            let content = copy.load()
            if content == nil, !alsoUnreadable { continue }
            // The copy can be all that leads to a file, and that says it was new.
            if let content {
                let file = URL(filePath: content.file), before = Self.settings(in: content.content)
                if note(of: file).load() == nil {
                    try note(of: file).save(ConnectionNote(
                        path: content.file, isNew: content.text == nil,
                        emptyPlaces: before.map(plan.emptyPlaces) ?? []))
                }
            }
            try FileManager.default.removeItem(at: copy.url)
        }
    }

    private var copies: [SavedFile<Backup>] {
        let names = (try? FileManager.default.contentsOfDirectory(
            atPath: backups.path(percentEncoded: false))) ?? []
        return names.sorted().filter { $0.hasPrefix("\(plan.service.rawValue)-") }
            .map { SavedFile(url: backups.appending(path: $0)) }
    }

    private func name(for file: URL) -> String {
        let path = Data(file.path(percentEncoded: false).utf8)
        let mark = SHA256.hash(data: path).prefix(6).map { String(format: "%02x", $0) }.joined()
        return "\(plan.service.rawValue)-\(mark).json"
    }

    /// Nil data if there is no file.
    func read(_ file: URL) throws -> (data: Data?, settings: JSONText) {
        let data = try data(of: file)
        guard let settings = Self.settings(in: data) else { throw Problem.unreadable(file) }
        return (data, settings)
    }

    func data(of file: URL) throws -> Data? {
        do { return try Data(contentsOf: Self.target(of: file)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        catch { throw Problem.unreadable(file) }
    }

    /// A missing or empty file has no settings yet. Nil if it cannot be read.
    static func settings(in data: Data?) -> JSONText? {
        guard let data, !data.isEmpty else { return .object([]) }
        guard let settings = JSONText(data), case .object = settings else { return nil }
        return settings
    }

    private func checkUnchanged(_ file: URL, _ expected: Data?) throws {
        guard try data(of: file) == expected else { throw Problem.changedMeanwhile(file) }
    }

    /// The Mac's own errors do not always name the file.
    private func write(_ data: Data, to file: URL, expecting old: Data?) throws {
        do {
            try replace(file, with: data, expecting: old)
        } catch let problem as Problem {
            throw problem
        } catch {
            throw Problem.cannotWrite(file)
        }
    }

    /// Replaces the file in one step and keeps its permissions.
    private func replace(_ file: URL, with data: Data, expecting old: Data?) throws {
        let manager = FileManager.default
        let target = Self.target(of: file)
        let path = target.path(percentEncoded: false)
        let permissions = (try? manager.attributesOfItem(atPath: path))?[.posixPermissions] ?? 0o600
        try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let new = path + ".\(AppIdentity.slug)-\(UUID().uuidString)"
        defer { try? manager.removeItem(atPath: new) }
        guard manager.createFile(atPath: new, contents: data, attributes: [.posixPermissions: permissions]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try Self.flush(new)
        try checkUnchanged(file, old)
        guard rename(new, path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Waits until the file is on the disk itself. Otherwise a power cut could
    /// leave an empty file in the place of the old one.
    static func flush(_ path: String) throws {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        // Some network disks know only the second one.
        guard fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// The real file behind a link. Many people keep their settings in another
    /// folder, and replacing the link would cut that off.
    static func target(of file: URL) -> URL {
        var file = file
        for _ in 0..<16 {
            let path = file.path(percentEncoded: false)
            guard let next = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { break }
            file = URL(filePath: next, relativeTo: file.deletingLastPathComponent()).absoluteURL
        }
        // The file may not be there yet, so only its folder can be followed.
        return file.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: file.lastPathComponent)
    }
}
