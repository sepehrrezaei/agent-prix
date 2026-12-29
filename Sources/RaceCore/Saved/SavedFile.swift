import Foundation

/// One small JSON file on this Mac. Nothing else that the app knows is saved.
public struct SavedFile<Value: Codable & Sendable>: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Nil when there is no file yet, or it is damaged. Defaults then apply.
    public func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// The new file replaces the old one in one step, so a crash leaves either
    /// the old or the new one, never half of it.
    public func save(_ value: Value) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        let files = FileManager.default
        try files.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path(percentEncoded: false))
    }
}

/// Where the app keeps its files.
public enum SavedFiles {
    public static let folder = URL.applicationSupportDirectory
        .appending(path: AppIdentity.slug, directoryHint: .isDirectory)

    public static let settings = SavedFile<Settings>(url: folder.appending(path: "settings.json"))
    public static let workLog = SavedFile<WorkLog>(url: folder.appending(path: "worked-today.json"))
    public static let alertLog = SavedFile<AlertLog>(url: folder.appending(path: "told-limits.json"))
}
