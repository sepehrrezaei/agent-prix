import CryptoKit
import Foundation

/// What we did to one settings file, so that we can take exactly that out again.
/// It holds nothing that the user wrote, only where our own text is.
struct ConnectionNote: Codable, Sendable {
    var file: String
    /// There was no file before.
    var isNew: Bool
    /// Empty places for hooks that the user had already. See `HookPlan.emptyPlaces`.
    var emptyPlaces: [String]
    /// Our text in the file as we wrote it, in bytes.
    private var added: [Range<Int>] = []
    /// Of the file as we wrote it. Later changes move our text. Nil if we only
    /// know that our text is there.
    private var mark: String?

    init(path: String, isNew: Bool, emptyPlaces: [String]) {
        file = path
        self.isNew = isNew
        self.emptyPlaces = emptyPlaces
    }

    init(file: URL, isNew: Bool, emptyPlaces: [String], edit: JSONEdit) {
        self.file = file.path(percentEncoded: false)
        self.isNew = isNew
        self.emptyPlaces = emptyPlaces
        added = edit.added
        mark = Self.mark(of: edit.data)
    }

    /// The file as it was before, to the byte. Nil if it changed since.
    func original(of data: Data) -> Data? {
        mark == Self.mark(of: data) ? JSONEdit.removing(added, from: data) : nil
    }

    private static func mark(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
