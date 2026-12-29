import CryptoKit
import Foundation
import RaceCore

/// Says in a backup which file belongs where, for "Restore from backup". Finder
/// hides it, because people have the "Read me".
struct BackupList: Codable {
    struct Entry: Codable {
        var service: String
        var file: String
        /// The path in the backup. Nil if there was no file.
        var copy: String?
    }

    static let name = ".\(AppIdentity.slug).json"
    private static let largestFile = 20_000_000

    var date: Date
    var isOldCopies: Bool
    var home: String
    /// Tells Macs apart, without saying which one it is.
    var mac: String?
    var files: [Entry]

    init(
        _ guide: RestoreGuide, kind: BackupKind, date: Date, home: URL = .homeDirectory,
        mac: String? = BackupList.thisMac
    ) {
        self.date = date
        isOldCopies = kind == .oldCopies
        self.home = Self.path(of: home)
        self.mac = mac
        files = guide.places.map {
            Entry(
                service: $0.service.rawValue, file: $0.original.path(percentEncoded: false),
                copy: $0.data == nil ? nil : $0.pathInBackup)
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    // MARK: Reading

    /// Anyone could have made the backup, so this reads only plain files in it.
    static func content(
        of volume: URL, home: URL = .homeDirectory, mac: String? = BackupList.thisMac
    ) throws -> BackupContent {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let list: BackupList, items: [BackupItem]
        do {
            list = try decoder.decode(BackupList.self, from: data(of: name, in: volume))
            let ownHome = path(of: home)
            items = try list.files.map { entry in
                // The same place in the folder of this user.
                let isInHome = !list.home.isEmpty && entry.file.hasPrefix(list.home + "/")
                let file = isInHome ? ownHome + String(entry.file.dropFirst(list.home.count)) : entry.file
                return BackupItem(
                    service: ServiceID(rawValue: entry.service), file: URL(filePath: file),
                    data: try entry.copy.map { try data(of: $0, in: volume) })
            }
        } catch {
            throw DiskImageBackup.Problem.notReadable
        }
        return BackupContent(
            kind: list.isOldCopies ? .oldCopies : .beforeChange, date: list.date,
            isFromHere: list.home == path(of: home) && list.mac != nil && list.mac == mac, items: items)
    }

    /// Never follows a link, which could lead to any file of the user.
    private static func data(of name: String, in volume: URL) throws -> Data {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw DiskImageBackup.Problem.notReadable
        }
        var file = volume
        for (index, part) in parts.enumerated() {
            file = file.appending(path: part)
            let found = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
            let isLast = index == parts.count - 1
            guard found[.type] as? FileAttributeType == (isLast ? .typeRegular : .typeDirectory),
                  !isLast || (found[.size] as? Int ?? .max) <= largestFile else {
                throw DiskImageBackup.Problem.notReadable
            }
        }
        return try Data(contentsOf: file)
    }

    private static func path(of home: URL) -> String {
        let path = home.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    static let thisMac: String? = {
        var id = [UInt8](repeating: 0, count: 16)
        var wait = timespec(tv_sec: 1, tv_nsec: 0)
        guard gethostuuid(&id, &wait) == 0 else { return nil }
        return SHA256.hash(data: Data(AppIdentity.slug.utf8) + Data(id)).map { String(format: "%02x", $0) }.joined()
    }()
}
