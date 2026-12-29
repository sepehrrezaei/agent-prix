import Foundation

/// A settings file as it is now, for a backup. It can hold keys, so never show or
/// log `data`.
public struct BackupItem: Hashable, Sendable {
    /// The agent that the file belongs to.
    public var service: ServiceID
    /// Where the file belongs.
    public var file: URL
    /// Nil if there is no file. The backup then says so.
    public var data: Data?

    public init(service: ServiceID, file: URL, data: Data?) {
        self.service = service
        self.file = file
        self.data = data
    }
}

public enum BackupKind: Sendable {
    /// The files as they are right before we change them.
    case beforeChange
    /// The copies without a password that older versions of the app made.
    case oldCopies
}

/// Makes a backup that only its password opens. The user keeps the file and the
/// password, and the app keeps neither.
public protocol SettingsBackup: Sendable {
    /// Can take seconds. If it fails, it leaves nothing behind.
    /// - Parameter replacing: The user agreed to replace the file at `place`. It
    ///   stays as it is until the new backup is complete.
    func save(_ items: [BackupItem], kind: BackupKind, password: String, to place: URL, replacing: Bool) throws
    /// Reads a backup and closes it again. It changes nothing, and can take seconds.
    func open(_ place: URL, password: String) throws -> BackupContent
}

/// Where the user wants to have a new backup.
public struct BackupPlace: Sendable {
    public var url: URL
    /// The window of the Mac has asked, and the user agreed.
    public var isReplacing: Bool

    /// Right after the user chose it. A file with another name than the one that
    /// was chosen is never replaced, because nobody asked about that one.
    public init(chosen: URL) {
        url = chosen.asDiskImage
        isReplacing = url == chosen && FileManager.default.fileExists(atPath: chosen.path(percentEncoded: false))
    }
}

public enum BackupName {
    /// With the time, so that it is hardly ever taken.
    public static func suggested(at date: Date, in zone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(AppIdentity.displayName) backup \(format.string(from: date)).dmg"
    }
}

extension URL {
    /// The same place with the ending that Finder needs to open a disk image. A
    /// name like "backup 28.12" has an ending too, but the wrong one.
    public var asDiskImage: URL {
        pathExtension.lowercased() == "dmg" ? self : appendingPathExtension("dmg")
    }
}

public enum BackupPassword {
    public static let shortest = 8

    /// What is wrong with it, or nil.
    public static func problem(_ password: String, again: String) -> String? {
        if password.count < shortest { return "Use at least \(shortest) characters" }
        return password == again ? nil : "The two passwords are not the same"
    }
}
