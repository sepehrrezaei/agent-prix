// Adapted from AgentPet (EventSender.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation

/// Hands updates to the app. The helper uses it.
public enum UpdateSender {
    /// How long the app may keep the helper waiting.
    static let writeTimeout: TimeInterval = 0.2

    /// Returns false when the app is closed or busy. The updates are then lost
    /// on purpose: nothing about an event is written to disk.
    @discardableResult
    public static func send(_ updates: [ConnectorUpdate], to path: String = SocketLocation.standard) -> Bool {
        guard !updates.isEmpty, let data = try? encode(updates),
              let fd = UnixSocket.connect(to: path) else { return false }
        defer { close(fd) }
        UnixSocket.setTimeout(fd, option: SO_SNDTIMEO, seconds: writeTimeout)
        return UnixSocket.write(data, to: fd)
    }

    /// One JSON object per line.
    static func encode(_ updates: [ConnectorUpdate]) throws -> Data {
        let encoder = JSONEncoder()
        return try updates.reduce(into: Data()) { data, update in
            data += try encoder.encode(update)
            data.append(0x0A)
        }
    }
}
