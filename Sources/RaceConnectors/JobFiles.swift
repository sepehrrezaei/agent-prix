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
        let current = snapshots(at: now)
        var changes: [ConnectorUpdate] = []
        for (id, job) in current where previous[id] != job {
            let kind = job.kind
            // A heartbeat keeps an active car alive, but cannot finish it twice.
            if previous[id]?.kind == kind && (kind == .finished || kind == .interrupted) { continue }
            changes.append(.agent(AgentEvent(agent: id, kind: kind, time: now, sessionName: id.session)))
        }
        for id in previous.keys where current[id] == nil {
            changes.append(.agent(AgentEvent(agent: id, kind: .left, time: now)))
        }
        previous = current
        return changes
    }

    private func snapshots(at now: Date) -> [AgentID: Snapshot] {
        let fd = open(folder.path(percentEncoded: false), O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return [:] }
        guard let directory = fdopendir(fd) else { close(fd); return [:] }
        defer { closedir(directory) }
        var result: [AgentID: Snapshot] = [:]
        // Bound directory work even when it contains only junk.
        for _ in 0..<256 {
            guard !Task.isCancelled, result.count < 64, let entry = readdir(directory) else { break }
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            let parts = name.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3, parts[2] == "json",
                  Self.valid(parts[0]), Self.valid(parts[1]),
                  let job = readJob(name, in: fd, at: now) else { continue }
            let source = ServiceID(rawValue: "job-" + parts[0])
            result[AgentID(service: source, session: String(parts[1]))] = job
        }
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
