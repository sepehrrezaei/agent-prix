import Foundation

/// One process on this Mac. The start time tells it apart from a later process
/// that gets the same number.
public struct RunningProcess: Hashable, Sendable, Codable {
    public let id: Int32
    public let startedAt: Date

    public init(id: Int32, startedAt: Date) {
        self.id = id
        self.startedAt = startedAt
    }

    /// Nil when no such process runs.
    public init?(id: Int32) {
        guard let info = Self.info(id) else { return nil }
        self = info.process
    }

    /// Whether it runs in the background on its own: the program that started it
    /// is gone, or never waited for it.
    public var isOnItsOwn: Bool { Self.info(id)?.parent == 1 }

    public var isRunning: Bool { Self.info(id)?.process == self }

    /// The agent that called a hook. A hook usually runs through a shell, so
    /// this goes up from `id` to the first process that is not one.
    public static func agent(above id: Int32) -> RunningProcess? {
        var id = id
        // Far deeper than any real chain, and an end if the system reports a loop.
        for _ in 0..<16 {
            // 1 is launchd: the caller is already gone.
            guard id > 1, let info = info(id) else { return nil }
            if !shells.contains(info.name) { return info.process }
            id = info.parent
        }
        return nil
    }

    /// One snapshot of this user's processes. Never read arguments or the environment.
    public static func agentsAtLaunch() -> [RunningProcess: ServiceID] {
        let services: [String: ServiceID] = ["claude": .claudeCode, "codex": .codex, "agy": .antigravity]
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: geteuid())]
        var size = 0
        guard sysctl(&query, 4, nil, &size, nil, 0) == 0 else { return [:] }
        // Leave room for processes that start between the two calls.
        let stride = MemoryLayout<kinfo_proc>.stride
        var entries = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = entries.count * stride
        let result = entries.withUnsafeMutableBytes { sysctl(&query, 4, $0.baseAddress, &size, nil, 0) }
        guard result == 0 else { return [:] }
        var found: [RunningProcess: ServiceID] = [:]
        for entry in entries.prefix(size / stride) where Int32(entry.kp_proc.p_stat) != SZOMB {
            let item = details(entry)
            if let service = services[item.name] {
                found[item.process] = service
            } else if item.name.first?.isNumber == true, item.process.isNativeClaude {
                found[item.process] = .claudeCode
            }
        }
        return found
    }

    // The native claude symlink resolves to a version-numbered executable.
    private var isNativeClaude: Bool {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let count = proc_pidpath(id, &path, UInt32(path.count))
        guard count > 0 else { return false }
        let parts = String(decoding: path.prefix(Int(count)), as: UTF8.self).split(separator: "/")
        return parts.dropLast().suffix(2) == ["claude", "versions"]
    }

    private static let shells: Set = ["sh", "bash", "zsh", "dash", "fish", "ksh", "csh", "tcsh"]

    private static func info(_ id: Int32) -> (process: RunningProcess, parent: Int32, name: String)? {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, id]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        // A process that is not there gives no error, but a size of 0.
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0,
              Int32(info.kp_proc.p_stat) != SZOMB else { return nil }
        return details(info)
    }

    private static func details(_ info: kinfo_proc) -> (process: RunningProcess, parent: Int32, name: String) {
        let start = info.kp_proc.p_starttime
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return (
            RunningProcess(id: info.kp_proc.p_pid, startedAt: Date(
                timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)),
            info.kp_eproc.e_ppid,
            name
        )
    }
}
