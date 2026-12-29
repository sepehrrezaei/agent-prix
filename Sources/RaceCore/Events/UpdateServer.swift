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
    private var source: (any DispatchSourceRead)?

    public init(path: String = SocketLocation.standard) {
        self.path = path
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
            let fd = try Self.listen(at: path)
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptCallers(fd, onUpdate: onUpdate) }
            source.setCancelHandler { close(fd) }
            self.source = source
            source.activate()
        }
    }

    public func stop() {
        queue.sync {
            guard let source else { return }
            unlink(path)
            source.cancel()
            self.source = nil
        }
    }

    // MARK: - Listening

    static func listen(at path: String) throws -> Int32 {
        // Checked first, so that a path we cannot use changes nothing on disk.
        guard UnixSocket.withAddress(path, { _, _ in true }) == true else { throw SocketError.pathTooLong }
        try closeFolderToOthers((path as NSString).deletingLastPathComponent)

        if let other = UnixSocket.connect(to: path) {
            close(other)
            throw SocketError.alreadyRunning
        }
        // Nobody answers, so a file here is left over from a crash.
        unlink(path)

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
            return fd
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
                Self.decode(data).forEach(onUpdate)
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
                source?.cancel()
                source = nil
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
