import Foundation
import os
import RaceCore

/// Saves a backup as an encrypted disk image, using macOS disk tools. A
/// double click in Finder opens it, also without this app.
///
/// The files are written straight into the opened image, so there is never an
/// unprotected copy on the disk.
public struct DiskImageBackup: SettingsBackup {
    public enum Problem: Error, Equatable {
        case placeIsTaken
        case nothingToSave
        /// The user agreed to replace it, but Finder still shows what is in it.
        case oldOneIsOpen
        case failed
        case cannotOpen
        /// There is no list of files in it that we can read.
        case notReadable
        /// The app never makes one without a password.
        case notProtected
    }

    /// For the image until it is complete.
    var workFolder = URL.temporaryDirectory

    // Image commands and forced eject arrived in different macOS releases.
    var usesDiskImages = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    var usesEject = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0))

    public init() {}

    public func save(
        _ items: [BackupItem], kind: BackupKind, password: String, to place: URL, replacing: Bool
    ) throws {
        // For a new user, the files may not exist yet. The backup then says so, but
        // it is not worth another one.
        guard replacing ? items.contains(where: { $0.data != nil }) : !items.isEmpty else {
            throw Problem.nothingToSave
        }
        if replacing {
            // The Mac would show the old one again when someone opens the new one.
            guard try !isOpen(place) else { throw Problem.oldOneIsOpen }
        } else if FileManager.default.fileExists(atPath: place.path(percentEncoded: false)) {
            throw Problem.placeIsTaken
        }
        let now = Date.now, guide = RestoreGuide(items, kind: kind, now: now)
        do {
            var contents = guide.contents
            contents[BackupList.name] = try BackupList(guide, kind: kind, date: now).encoded()
            try inWorkFolder { folder in
                let image = try make(contents, password: Self.typed(password), in: folder)
                if replacing { try replace(place, with: image) } else { try copy(image, to: place) }
            }
        } catch {
            // The Mac's own words would name files that the user never saw.
            throw error as? Problem ?? Problem.failed
        }
    }

    public func open(_ place: URL, password: String) throws -> BackupContent {
        do {
            return try inWorkFolder { folder in
                // A copy, because the Mac opens the same image only once, and the
                // user may be looking at it. It needs the password too.
                let image = folder.appending(path: "backup.dmg").path(percentEncoded: false)
                try FileManager.default.copyItem(atPath: place.path(percentEncoded: false), toPath: image)
                // Such an image opens with any password.
                guard try isEncrypted(image) else { throw Problem.notProtected }
                var content: BackupContent?
                try open(image, in: folder, password: Self.typed(password), readOnly: true) { volume in
                    content = try BackupList.content(of: volume)
                }
                guard let content else { throw Problem.cannotOpen }
                return content
            }
        } catch {
            switch error as? Problem {
            case .notReadable?: throw Problem.notReadable
            case .notProtected?: throw Problem.notProtected
            default: throw Problem.cannotOpen
            }
        }
    }

    /// Nothing stays in it, whatever happens. If the app is ended, the next start
    /// cleans up.
    private func inWorkFolder<Result>(_ work: (URL) throws -> Result) throws -> Result {
        let name = "\(Self.folderStart)\(getpid())-\(UUID().uuidString)"
        let folder = workFolder.appending(path: name)
        Self.atWork.withLock { _ = $0.insert(name) }
        defer { Self.atWork.withLock { _ = $0.remove(name) } }
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let result = try work(folder)
            delete(folder)
            return result
        } catch {
            // The Mac may still open the image after we stopped waiting for it.
            if !(error is TimedOut) { delete(folder) }
            cleanUpLater()
            throw error
        }
    }

    /// Closes and deletes images that are still open, because the app was ended in
    /// the middle of a backup or the Mac did not close them. For the start of the app.
    public func cleanUp() {
        let names = (try? FileManager.default.contentsOfDirectory(
            atPath: workFolder.path(percentEncoded: false))) ?? []
        for name in names where name.hasPrefix(Self.folderStart) && !Self.atWork.withLock({ $0.contains(name) }) {
            // Another copy of the app may be at work right now.
            let digits = name.dropFirst(Self.folderStart.count).prefix { $0 != "-" }
            guard let id = pid_t(digits), id == getpid() || (kill(id, 0) != 0 && errno == ESRCH) else { continue }
            delete(workFolder.appending(path: name))
        }
    }

    private func cleanUpLater() {
        for seconds in [10.0, 60, 600] {
            DispatchQueue.global(qos: .background).asyncAfter(deadline: .now() + seconds) { cleanUp() }
        }
    }

    static let folderStart = "\(AppIdentity.slug)-backup-"
    /// The folders that this app uses right now.
    private static let atWork = OSAllocatedUnfairLock<Set<String>>(initialState: [])
    private struct TimedOut: Error {}

    /// Returns the path of the image, complete and checked.
    private func make(_ contents: [String: Data], password: Data, in folder: URL) throws -> String {
        let manager = FileManager.default
        let image = folder.appending(path: "backup.dmg").path(percentEncoded: false)
        let megabytes = 10 + 2 * contents.values.reduce(0) { $0 + $1.count } / 1_000_000
        let name = "\(AppIdentity.displayName) backup"
        let size = "\(megabytes)m"
        if usesDiskImages {
            try run(["image", "create", "blank", "--format", "RAW", "--encrypt", "--stdinpassphrase", "--fs", "APFS",
                     "--size", size, "--volumeName", name, image], password: password, modern: true)
        } else {
            try run(["create", "-size", size, "-fs", "HFS+", "-volname", name,
                     "-encryption", "AES-256", "-stdinpass", image], password: password)
        }

        try open(image, in: folder, password: password) { volume in
            for (name, data) in contents {
                let file = volume.appending(path: name)
                try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file)
                // A copy that someone takes out is then private too.
                try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
            }
        }
        // Someone may need this file one day, so it is worth a look now.
        try open(image, in: folder, password: password, readOnly: true) { volume in
            for (name, data) in contents {
                guard try Data(contentsOf: volume.appending(path: name)) == data else { throw Problem.failed }
            }
        }
        // Finder then opens it read-only, so nobody changes it by accident.
        try manager.setAttributes([.posixPermissions: 0o400], ofItemAtPath: image)
        return image
    }

    /// In one step, with a complete copy on the same disk. Until then, the old file
    /// stays as it is.
    private func replace(_ place: URL, with image: String) throws {
        let manager = FileManager.default
        let folder = try manager.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: place, create: true)
        defer { try? manager.removeItem(at: folder) }
        let new = folder.appending(path: place.lastPathComponent)
        try copy(image, to: new)
        guard rename(new.path(percentEncoded: false), place.path(percentEncoded: false)) == 0 else {
            throw Problem.failed
        }
    }

    /// The user has it open in Finder.
    // diskutil image info takes one image and can prompt for its password.
    // Keep hdiutil for the mounted-image list and password-free encryption check.
    private func isOpen(_ image: URL) throws -> Bool {
        let output = Pipe()
        try run(["info"], output: output)
        guard let words = try output.fileHandleForReading.readToEnd(), !words.isEmpty else { throw Problem.failed }
        let open = String(decoding: words, as: UTF8.self).split(separator: "\n").compactMap { line in
            line.hasPrefix("image-path") ? line.split(separator: ":", maxSplits: 1).last : nil
        }.map { URL(filePath: $0.trimmingCharacters(in: .whitespaces)).resolvingSymlinksInPath().path() }
        return open.contains(image.resolvingSymlinksInPath().path())
    }

    /// Never over another file. The place can be on another disk.
    private func copy(_ image: String, to place: URL) throws {
        let manager = FileManager.default
        let path = place.path(percentEncoded: false)
        do {
            try manager.copyItem(atPath: image, toPath: path)
            try HookSetup.flush(path)
            guard manager.contentsEqual(atPath: image, andPath: path) else { throw Problem.failed }
        } catch CocoaError.fileWriteFileExists {
            throw Problem.placeIsTaken
        } catch {
            // Half a backup is worse than none.
            try? manager.removeItem(atPath: path)
            throw error
        }
    }

    /// As the window of Finder gives it to the Mac, also for letters like é.
    static func typed(_ password: String) -> Data { Data(password.precomposedStringWithCanonicalMapping.utf8) }

    // MARK: The command

    private func open(
        _ image: String, in folder: URL, password: Data, readOnly: Bool = false, _ work: (URL) throws -> Void
    ) throws {
        let volume = Self.volume(in: folder)
        let path = volume.path(percentEncoded: false)
        try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)
        if usesDiskImages {
            let options = readOnly ? ["--readOnly"] : []
            try run(["image", "attach", "--stdinpassphrase", "--nobrowse", "--mountPoint", path]
                    + options + [image], password: password, modern: true)
        } else {
            try run(["attach", image, "-stdinpass", "-nobrowse", "-noautoopen", "-mountpoint", path]
                    + (readOnly ? ["-readonly"] : []), password: password)
        }
        let result = Result { try work(volume) }
        do { try eject(path) }
        // Something else, like Spotlight, can still look at it.
        catch { try eject(path, force: true) }
        try result.get()
    }

    private func eject(_ path: String, force: Bool = false) throws {
        if usesEject {
            try run(force ? ["eject", "force", path] : ["eject", path], modern: true)
        } else {
            try run(["detach", path] + (force ? ["-force"] : []))
        }
    }

    private static func volume(in folder: URL) -> URL {
        folder.appending(path: "volume", directoryHint: .isDirectory)
    }

    /// Never while the image is still open.
    private func delete(_ folder: URL) {
        func disk(_ url: URL) -> Int? {
            let path = url.path(percentEncoded: false)
            return (try? FileManager.default.attributesOfItem(atPath: path))?[.systemNumber] as? Int
        }
        let volume = Self.volume(in: folder)
        func isOpen() -> Bool { disk(volume).map { $0 != disk(folder) } ?? false }
        if isOpen() { try? eject(volume.path(percentEncoded: false), force: true) }
        if !isOpen() { try? FileManager.default.removeItem(at: folder) }
    }

    private func isEncrypted(_ image: String) throws -> Bool {
        let output = Pipe()
        try run(["isencrypted", image], output: output)
        let words = try output.fileHandleForReading.readToEnd() ?? Data()
        return String(decoding: words, as: UTF8.self).contains("encrypted: YES")
    }

    /// The password goes through a pipe, because other programs can see arguments.
    private func run(_ arguments: [String], password: Data? = nil, output: Pipe? = nil, modern: Bool = false) throws {
        let process = Process(), input = Pipe(), end = DispatchSemaphore(value: 0)
        process.executableURL = URL(filePath: modern ? "/usr/sbin/diskutil" : "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = input
        let sink: Any = if let output { output } else { FileHandle.nullDevice }
        process.standardOutput = sink
        process.standardError = sink
        process.terminationHandler = { _ in end.signal() }
        // Writing to a command that is gone must fail, not end the app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        if let password { try? input.fileHandleForWriting.write(contentsOf: password) }
        try? input.fileHandleForWriting.close()
        if end.wait(timeout: .now() + 60) == .timedOut {
            process.terminate()
            throw TimedOut()
        }
        guard process.terminationStatus == 0 else { throw Problem.failed }
    }
}

extension DiskImageBackup.Problem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .placeIsTaken:
            "The backup was not saved, because there is a file with this name already. Nothing was changed. "
                + "Try again, and choose another name."
        case .nothingToSave:
            "No backup was made, because there is no settings file to save. Nothing was changed, and no file was "
                + "replaced. Check what is chosen, or choose another name."
        case .oldOneIsOpen:
            "The backup was not saved, because the old one is still open. Nothing was changed. In the sidebar of "
                + "Finder, click the eject button next to “\(AppIdentity.displayName) backup”, and try again. Or "
                + "choose another name."
        case .failed: "The backup could not be made, so nothing was changed. Try again, or choose another place."
        case .cannotOpen:
            "The backup could not be opened. Check the password, and that this is a backup from "
                + "\(AppIdentity.displayName)."
        case .notProtected:
            "This file has no password, so it is not a backup from \(AppIdentity.displayName). Nothing was read."
        case .notReadable:
            "The app cannot read this backup. It may be from an older version, or not from "
                + "\(AppIdentity.displayName). If you know it, open it in Finder and follow its “Read me”."
        }
    }
}
