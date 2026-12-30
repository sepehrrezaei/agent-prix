// Adapted from AgentPet (EventSocketServer.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation

/// Receives updates from the helper, inside the app.
///
/// Only programs of the same Mac user can connect: the folder is closed to
/// others, the socket is too, and each caller's user is checked.
public final class UpdateServer: @unchecked Sendable {
    /// How long one caller may take. The helper writes at once, so this ends
    /// only a stuck connection.
    static let clientTimeout: TimeInterval = 0.5
    /// Far more than a real update needs.
    static let maximumSize = 256 * 1024

    private let path: String
    /// All state below is used on this queue only. Callers are served one at a
    /// time, so updates arrive in the order they were sent.
    private let queue = DispatchQueue(label: "\(AppIdentity.slug).update-server")
    private let queueKey = DispatchSpecificKey<Void>()
    private var listener: Listener?
    private var source: (any DispatchSourceRead)?

    public init(path: String = SocketLocation.standard) {
        self.path = path
        queue.setSpecific(key: queueKey, value: ())
    }

    deinit {
        // `stop()` was not called: close the socket, and leave the file for the
        // next start to replace.
        source?.cancel()
    }

    /// Starts to listen. `onUpdate` runs on a background queue, once per update.
    public func start(onUpdate: @escaping @Sendable (ConnectorUpdate) -> Void) throws {
        try queue.sync {
            guard source == nil else { return }
            let listener = try Self.listen(at: path)
            self.listener = listener
            let fd = listener.fd
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptCallers(fd, onUpdate: onUpdate) }
            source.setCancelHandler { close(fd) }
            self.source = source
            source.activate()
        }
    }

    public func stop() {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            stopOnQueue()
        } else {
            queue.sync { stopOnQueue() }
        }
    }

    private func stopOnQueue() {
        listener?.removeSocket()
        listener = nil
        source?.cancel()
        source = nil
    }

    // MARK: - Listening

    struct Listener {
        let fd: Int32
        let path: String
        let identity: stat

        func removeSocket() {
            try? UpdateServer.withFolderLock(for: path) {
                guard let current = try UpdateServer.socketInfo(path),
                      current.st_dev == identity.st_dev, current.st_ino == identity.st_ino else { return }
                _ = unlink(path)
            }
        }
    }

    // Serialize the entire probe, bind and listen sequence across app processes.
    // Lock the directory itself so a crash cannot leave a lock file behind.
    private static func withFolderLock<T>(for path: String, _ body: () throws -> T) throws -> T {
        let folder = (path as NSString).deletingLastPathComponent
        let fd = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw SocketError.system(call: "open", errno: errno) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw SocketError.system(call: "flock", errno: errno) }
        return try body()
    }

    private static func socketInfo(_ path: String) throws -> stat? {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            if errno == ENOENT { return nil }
            throw SocketError.system(call: "lstat", errno: errno)
        }
        guard info.st_mode & S_IFMT == S_IFSOCK else {
            throw SocketError.pathOccupied(path)
        }
        return info
    }

    static func listen(at path: String) throws -> Listener {
        guard UnixSocket.withAddress(path, { _, _ in true }) == true else { throw SocketError.pathTooLong }
        try closeFolderToOthers((path as NSString).deletingLastPathComponent)
        return try withFolderLock(for: path) {
            if let old = try socketInfo(path) {
                try removeStaleSocket(at: path, old: old)
            }
            return try bindListener(at: path)
        }
    }

    private static func requireRefusal(at path: String) throws {
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        guard probe >= 0 else { throw SocketError.system(call: "socket", errno: errno) }
        defer { close(probe) }
        let result = UnixSocket.withAddress(path) { Darwin.connect(probe, $0, $1) }
        if result == 0 { throw SocketError.alreadyRunning }
        guard errno == ECONNREFUSED else { throw SocketError.system(call: "connect", errno: errno) }
    }

    private static func removeStaleSocket(at path: String, old: stat) throws {
        try requireRefusal(at: path)
        // A full accept queue can also refuse a connection on macOS. Give
        // a busy listener a chance to drain it. Sustained overload can
        // still look like a stale socket after both probes.
        usleep(50_000)
        try requireRefusal(at: path)
        guard let current = try socketInfo(path),
              current.st_dev == old.st_dev, current.st_ino == old.st_ino else { throw SocketError.alreadyRunning }
        guard unlink(path) == 0 else { throw SocketError.system(call: "unlink", errno: errno) }
    }

    private static func bindListener(at path: String) throws -> Listener {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SocketError.system(call: "socket", errno: errno) }
        do {
            guard let bound = UnixSocket.withAddress(path, { bind(fd, $0, $1) }) else {
                throw SocketError.pathTooLong
            }
            guard bound == 0 else { throw SocketError.system(call: "bind", errno: errno) }
            guard chmod(path, 0o600) == 0 else { throw SocketError.system(call: "chmod", errno: errno) }
            guard Darwin.listen(fd, 128) == 0 else { throw SocketError.system(call: "listen", errno: errno) }
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw SocketError.system(call: "fcntl", errno: errno) }
            guard let identity = try socketInfo(path) else { throw SocketError.system(call: "lstat", errno: ENOENT) }
            return Listener(fd: fd, path: path, identity: identity)
        } catch {
            close(fd)
            throw error
        }
    }

    private static func closeFolderToOthers(_ folder: String) throws {
        if mkdir(folder, 0o700) != 0, errno != EEXIST {
            throw SocketError.system(call: "mkdir", errno: errno)
        }
        var info = stat()
        guard lstat(folder, &info) == 0 else { throw SocketError.system(call: "lstat", errno: errno) }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { throw SocketError.unsafeFolder }
        guard chmod(folder, 0o700) == 0 else { throw SocketError.system(call: "chmod", errno: errno) }
    }

    // MARK: - Callers

    enum AcceptErrorAction: Equatable {
        /// Nobody else is waiting.
        case wait
        case retry
        /// Pause first, so that an error that stays cannot use a whole
        /// processor core.
        case pause
        /// The socket itself is gone.
        case stop
    }

    static func action(forAcceptError code: Int32) -> AcceptErrorAction {
        switch code {
        case EAGAIN: .wait
        case EINTR, ECONNABORTED: .retry
        case EBADF, EINVAL, ENOTSOCK: .stop
        default: .pause
        }
    }

    private func acceptCallers(_ fd: Int32, onUpdate: (ConnectorUpdate) -> Void) {
        while true {
            let caller = accept(fd, nil, nil)
            if caller >= 0 {
                let data = Self.read(from: caller)
                close(caller)
                for update in Self.decode(data) {
                    onUpdate(update)
                    if source == nil { return }
                }
                continue
            }
            switch Self.action(forAcceptError: errno) {
            case .wait:
                return
            case .retry:
                continue
            case .pause:
                usleep(50_000)
                return
            case .stop:
                stopOnQueue()
                return
            }
        }
    }

    /// Reads until the caller closes, or runs out of time or space.
    private static func read(from fd: Int32) -> Data {
        var user = uid_t()
        var group = gid_t()
        guard getpeereid(fd, &user, &group) == 0, user == getuid() else { return Data() }

        // The caller inherits "do not wait" from the listening socket.
        _ = fcntl(fd, F_SETFL, 0)
        let deadline = Date(timeIntervalSinceNow: clientTimeout)
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while data.count < maximumSize {
            let timeLeft = deadline.timeIntervalSinceNow
            // A timeout of zero would mean "wait for ever".
            guard timeLeft > 0.001 else { break }
            UnixSocket.setTimeout(fd, option: SO_RCVTIMEO, seconds: timeLeft)
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            data.append(contentsOf: chunk[..<count])
        }
        return data
    }

    /// Skips lines it cannot read, such as those from an older helper.
    static func decode(_ data: Data) -> [ConnectorUpdate] {
        let decoder = JSONDecoder()
        return data.split(separator: 0x0A).compactMap {
            try? decoder.decode(ConnectorUpdate.self, from: Data($0))
        }
    }
}
