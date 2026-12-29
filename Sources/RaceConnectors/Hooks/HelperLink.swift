import Foundation
import RaceCore

/// The fixed place that hooks call: `~/.agent-prix/bin/agent-prix-helper`, a link
/// to the helper inside the app.
///
/// The hooks name this place and not the app, so they stay the same when the app
/// moves or is updated. Codex would otherwise ask for approval again.
public struct HelperLink: Sendable {
    /// The helper inside the running app.
    public static let bundled = Bundle.main.bundleURL.appending(path: "Contents/Helpers/\(fileName)")

    /// Hooks that lead to an empty place would look connected and tell us nothing.
    static func bundledIfThere(_ helper: URL = bundled) throws -> URL {
        guard FileManager.default.isExecutableFile(atPath: helper.path(percentEncoded: false)) else {
            throw HookSetup.Problem.helperIsMissing
        }
        return helper
    }

    static let fileName = "\(AppIdentity.slug)-helper"

    let link: URL

    init(folder: URL) {
        link = folder.appending(path: "bin/\(Self.fileName)")
    }

    public static let standard = HelperLink(
        folder: URL(filePath: SocketLocation.standard).deletingLastPathComponent())

    /// For every start of the app, which may have moved. Does nothing if no
    /// service was ever connected.
    public func refresh(to helper: URL) {
        let path = link.path(percentEncoded: false)
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil,
              FileManager.default.isExecutableFile(atPath: helper.path(percentEncoded: false)) else { return }
        try? update(to: helper)
    }

    /// Without it, every hook ends quietly and tells us nothing.
    var isThere: Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path(percentEncoded: false))) != nil
    }

    func update(to helper: URL) throws {
        let files = FileManager.default
        let path = link.path(percentEncoded: false), target = helper.path(percentEncoded: false)
        if (try? files.destinationOfSymbolicLink(atPath: path)) == target { return }
        // A program that someone else put here stays. This does not follow links.
        if let type = (try? files.attributesOfItem(atPath: path))?[.type] as? FileAttributeType,
           type != .typeSymbolicLink { throw HookSetup.Problem.placeIsTaken(link) }
        try files.createDirectory(
            at: link.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        // In one step, so that a hook never finds the place empty.
        let new = path + "-\(UUID().uuidString)"
        try files.createSymbolicLink(atPath: new, withDestinationPath: target)
        guard rename(new, path) == 0 else {
            try? files.removeItem(atPath: new)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// Ends well and silently even when the app was deleted, so that an agent
    /// never sees an error because of us.
    func command(for service: ServiceID) -> String {
        let path = link.path(percentEncoded: false).replacingOccurrences(of: "'", with: #"'\''"#)
        return "'\(path.dropLast(Self.fileName.count + 1))\(Self.commandEnd(for: service))"
    }

    /// The command from the name of the helper on, which is the same wherever it is.
    static func commandEnd(for service: ServiceID) -> String {
        "/\(fileName)' --service \(service.rawValue) 2>/dev/null || true"
    }

    /// The whole command as we write it, for any place of the helper. With
    /// anything before or after it, someone made it their own.
    static func isCommand(_ text: String, for service: ServiceID) -> Bool {
        let end = commandEnd(for: service)
        guard text.hasPrefix("'"), text.hasSuffix(end) else { return false }
        // A quote that ends the path early belongs to another command.
        return !text.dropFirst().dropLast(end.count).replacingOccurrences(of: #"'\''"#, with: "").contains("'")
    }
}
