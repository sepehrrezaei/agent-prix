// Adapted from AgentPet (EventSender.swift, EventSocketServer.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation

public enum SocketError: Error, Equatable {
    case system(call: String, errno: Int32)
    case pathTooLong
    /// A file, folder or symbolic link occupies the socket path.
    case pathOccupied(String)
    /// The folder is a link, or belongs to another user.
    case unsafeFolder
    /// Another copy of the app already listens here.
    case alreadyRunning
}

/// The few socket calls that the app and the helper share.
enum UnixSocket {
    /// Runs `body` with the address of `path`, or returns nil if it is too long.
    static func withAddress<T>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        // One byte stays free for the closing zero.
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    /// Returns a connected socket that the caller closes, or nil if nobody listens.
    static func connect(to path: String) -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        // Without this, writing to an app that just quit would kill the helper.
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        guard withAddress(path, { Darwin.connect(fd, $0, $1) }) == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    static func setTimeout(_ fd: Int32, option: Int32, seconds: TimeInterval) {
        var time = timeval(
            tv_sec: Int(seconds),
            tv_usec: Int32(seconds.truncatingRemainder(dividingBy: 1) * 1_000_000)
        )
        setsockopt(fd, SOL_SOCKET, option, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    static func write(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let count = Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset)
                if count < 0, errno == EINTR { continue }
                if count <= 0 { return false }
                offset += count
            }
            return true
        }
    }
}
