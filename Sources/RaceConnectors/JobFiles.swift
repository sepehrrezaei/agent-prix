import Darwin
import Foundation
import RaceCore

/// Each tool owns its own snapshots. A crashed writer stops renewing its jobs.
public actor JobFiles: PollConnector {
    public nonisolated let service = ServiceID(rawValue: "jobs")
    public nonisolated let pollInterval = Duration.seconds(2)
    private let folder: URL
    private struct Snapshot: Equatable {
        let kind: AgentEvent.Kind
        let modified: Int
    }

    private var previous: [AgentID: Snapshot] = [:]

    public init(folder: URL = SavedFiles.folder.appending(path: "jobs", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    private var staleSince: [AgentID: Date] = [:]
    private var reportedLimit = false

    private struct Job: Decodable {
        let version: Int
        let state: String

        var kind: AgentEvent.Kind? {
            guard version == 1 else { return nil }
            switch state {
            case "working": return .working
            case "needsYou": return .needsYou
            case "finished": return .finished
            case "interrupted": return .interrupted
            default: return nil
            }
        }
    }

    public func poll(now: Date) async -> [ConnectorUpdate] {
        var stale = Set<AgentID>()
        var current = snapshots(at: now, stale: &stale)
        staleSince = staleSince.filter { stale.contains($0.key) }
        var changes: [ConnectorUpdate] = []
        for (id, job) in current where previous[id] != job {
            let kind = job.kind
            // A heartbeat keeps an active car alive, but cannot finish it twice.
            if previous[id]?.kind == kind && (kind == .finished || kind == .interrupted) { continue }
            changes.append(.agent(AgentEvent(agent: id, kind: kind, time: now, sessionName: id.session)))
        }
        for (id, job) in previous where current[id] == nil {
            if stale.contains(id) {
                // RaceStore owns parking and removal after a terminal event.
                if job.kind == .finished || job.kind == .interrupted { continue }
                // On wake the publisher may not yet have sent its first heartbeat.
                let first = staleSince[id] ?? now
                if now.timeIntervalSince(first) < 25 {
                    staleSince[id] = first
                    current[id] = job
                    continue
                }
                staleSince[id] = nil
            }
            changes.append(.agent(AgentEvent(agent: id, kind: .left, time: now)))
        }
        previous = current
        return changes
    }

    private func snapshots(at now: Date, stale: inout Set<AgentID>) -> [AgentID: Snapshot] {
        let fd = open(folder.path(percentEncoded: false), O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return [:] }
        guard let directory = fdopendir(fd) else { close(fd); return [:] }
        defer { closedir(directory) }
        var result: [AgentID: Snapshot] = [:]
        var listed = 0, reads = 0
        while !Task.isCancelled, let entry = readdir(directory) {
            guard listed < 4096, reads < 256, result.count < 64 else {
                if !reportedLimit {
                    NSLog("Job folder limit reached (4096 entries, 256 reads or 64 jobs). Clean up old job files.")
                    reportedLimit = true
                }
                return result
            }
            listed += 1
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            let parts = name.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3, parts[2] == "json",
                  Self.valid(parts[0]), Self.valid(parts[1]) else { continue }
            let source = ServiceID(rawValue: "job-" + parts[0])
            let id = AgentID(service: source, session: String(parts[1]))
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid() else { continue }
            if now.timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) > 60 {
                if previous[id] != nil { stale.insert(id) }
                continue
            }
            reads += 1
            result[id] = readJob(name, in: fd, at: now)
        }
        reportedLimit = false
        return result
    }

    private static func valid(_ token: Substring) -> Bool {
        (1...32).contains(token.utf8.count) && token.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }

    private func readJob(_ name: String, in directory: Int32, at now: Date) -> Snapshot? {
        // Check the opened descriptor so a rename cannot substitute a link or FIFO.
        let fd = openat(directory, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), (1...4096).contains(info.st_size),
              (0...60).contains(now.timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec)),
              let data = try? file.read(upToCount: 4097), data.count == info.st_size,
              let job = try? JSONDecoder().decode(Job.self, from: data), let kind = job.kind else { return nil }
        return Snapshot(kind: kind, modified: info.st_mtimespec.tv_sec)
    }
}
