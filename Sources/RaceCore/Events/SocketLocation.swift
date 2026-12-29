import Foundation

/// Where the app and the helper meet.
public enum SocketLocation {
    /// In the home folder because a socket path can hold only 103 bytes. The
    /// home folder comes from the system and not from `HOME`, which an agent
    /// may have changed for the commands it runs.
    public static var standard: String {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } }
            ?? NSHomeDirectory()
        return home + "/.\(AppIdentity.slug)/events.sock"
    }

    /// Where the status command asks for the race, in the same folder.
    public static func status(beside events: String) -> String {
        (events as NSString).deletingLastPathComponent + "/status.sock"
    }
}
