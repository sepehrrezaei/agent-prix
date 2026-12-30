import Foundation
import os

/// Lets the status command see the race that the app shows. Whoever connects
/// gets the race as JSON. The folder and the socket are closed to other users.
public final class StatusServer: Sendable {
    private let path: String
    private let queue = DispatchQueue(label: "\(AppIdentity.slug).status-server")
    private let source = OSAllocatedUnfairLock<(source: any DispatchSourceRead, listener: UpdateServer.Listener)?>(uncheckedState: nil)

    public init(path: String) {
        self.path = path
    }

    deinit { stop() }

    /// `snapshot` runs on a background queue.
    public func start(snapshot: @escaping @Sendable () -> RaceSnapshot) throws {
        let listener = try UpdateServer.listen(at: path)
        let fd = listener.fd
        let new = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        new.setEventHandler {
            let caller = accept(fd, nil, nil)
            // A pause, so that an error that stays cannot use a whole processor core.
            guard caller >= 0 else { return _ = usleep(50_000) }
            defer { close(caller) }
            Self.answer(caller, with: snapshot())
        }
        new.setCancelHandler { close(fd) }
        source.withLockUnchecked { $0 = (new, listener) }
        new.activate()
    }

    public func stop() {
        source.withLockUnchecked { source in
            guard let old = source else { return }
            old.listener.removeSocket()
            old.source.cancel()
            source = nil
        }
    }

    private static func answer(_ caller: Int32, with snapshot: RaceSnapshot) {
        var user = uid_t()
        var group = gid_t()
        guard getpeereid(caller, &user, &group) == 0, user == getuid(),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        // The caller inherits "do not wait" from the listening socket.
        _ = fcntl(caller, F_SETFL, 0)
        var on: Int32 = 1
        setsockopt(caller, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        UnixSocket.setTimeout(caller, option: SO_SNDTIMEO, seconds: 0.5)
        _ = UnixSocket.write(data, to: caller)
    }
}

public enum StatusClient {
    /// The race of the running app. Nil when the app is closed or does not answer.
    public static func read(
        from path: String = SocketLocation.status(beside: SocketLocation.standard)
    ) -> RaceSnapshot? {
        guard let fd = UnixSocket.connect(to: path) else { return nil }
        defer { close(fd) }
        UnixSocket.setTimeout(fd, option: SO_RCVTIMEO, seconds: 2)
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { return nil }
            if count == 0 { break }
            data.append(contentsOf: chunk[..<count])
        }
        return try? JSONDecoder().decode(RaceSnapshot.self, from: data)
    }
}
