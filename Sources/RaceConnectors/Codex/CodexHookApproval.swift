// Adapted from AgentPet (CodexHookConfig.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import CryptoKit
import Foundation

/// Codex runs a hook only after the user approved it. It then saves a hash of the
/// hook in `config.toml`. We never approve for the user. We only read that file,
/// and take the approvals of our own hooks out when the user removes them.
enum CodexHookApproval {
    /// Whether all our hooks in this `hooks.json` are approved as they are now.
    static func isApproved(hooksFile: URL) -> Bool {
        let config = config(for: hooksFile)
        guard let hooks = (try? Data(contentsOf: hooksFile)).flatMap(JSONText.init),
              let text = try? String(contentsOf: config, encoding: .utf8) else { return false }
        return isApproved(hooks: hooks, config: text, hooksPaths: Array(paths(of: hooksFile)))
    }

    static func config(for hooksFile: URL) -> URL {
        hooksFile.deletingLastPathComponent().appending(path: "config.toml")
    }

    /// How Codex may write the place of this file.
    static func paths(of hooksFile: URL) -> Set<String> {
        Set([hooksFile, hooksFile.resolvingSymlinksInPath(), HookSetup.target(of: hooksFile)]
            .map { $0.path(percentEncoded: false) })
    }

    static func isApproved(hooks: JSONText, config: String, hooksPaths: [String]) -> Bool {
        guard case .object(let events)? = hooks["hooks"] else { return false }
        let approved = approvedHashes(in: config)
        var found = false
        for event in events {
            guard let name = JSONText.scalar(event.key).text else { continue }
            let eventName = snakeCase(name)
            for (groupIndex, group) in (event.value.items ?? []).enumerated() {
                for (index, handler) in (group["hooks"]?.items ?? []).enumerated() where HookPlan.codex.isOurs(handler) {
                    found = true
                    let place = ":\(eventName):\(groupIndex):\(index)"
                    guard let hash = hash(event: eventName, group: group, handler: handler),
                          hooksPaths.contains(where: { approved[$0 + place] == hash }) else { return false }
                }
            }
        }
        return found
    }

    /// The hash that Codex makes of one of our hooks: SHA-256 of compact JSON with
    /// sorted keys, with Codex's own defaults filled in.
    static func hash(event: String, group: JSONText, handler: JSONText) -> String? {
        guard let command = handler["command"]?.text, case .scalar(let timeout)? = handler["timeout"],
              let seconds = Int(timeout) else { return nil }
        let isShort = event == "session_end" || event == "interrupt"
        var identity: [String: Any] = [
            "event_name": event,
            "hooks": [[
                "async": false, "command": command, "type": "command",
                "timeout": isShort ? min(max(seconds, 1), 3) : max(seconds, 1),
            ] as [String: Any]],
        ]
        if let matcher = group["matcher"]?.text { identity["matcher"] = matcher }
        guard let data = try? JSONSerialization.data(
            withJSONObject: identity, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func snakeCase(_ name: String) -> String {
        String(name.replacing(/[A-Z]/) { "_" + $0.output }.lowercased().trimmingPrefix("_"))
    }

    /// Scan TOML strings before recognizing tables. A quoted delimiter in a
    /// comment, literal string or escaped basic string cannot start a table.
    private struct Strings {
        private var multiline: UInt8?

        mutating func startsInText(_ line: String) -> Bool {
            let inside = multiline != nil
            let bytes = Array(line.utf8)
            var quote = multiline
            var i = 0
            while i < bytes.count {
                let byte = bytes[i]
                if quote == nil, byte == 35 { break } // Comment
                if quote == 34, byte == 92 { i += 2; continue } // Escape
                guard byte == 34 || byte == 39 else { i += 1; continue }
                if let quote, byte != quote { i += 1; continue }
                let triple = i + 2 < bytes.count && bytes[i + 1] == byte && bytes[i + 2] == byte
                if quote == nil {
                    quote = byte
                    if triple { multiline = byte; i += 2 }
                } else if multiline == nil {
                    quote = nil
                } else if triple {
                    multiline = nil
                    quote = nil
                    i += 2
                    // A fourth or fifth quote belongs to the same closing run.
                    while i + 1 < bytes.count, bytes[i + 1] == byte { i += 1 }
                }
                i += 1
            }
            return inside
        }
    }

    // MARK: Removing

    /// The hashes of our hooks by the name of their event: as we write them now or
    /// did before, and as they are in the file.
    static func hashes(of plan: HookPlan, command: String, and settings: JSONText) -> [String: Set<String>] {
        var hashes: [String: Set<String>] = [:]
        func add(_ event: String, _ group: JSONText) {
            let name = snakeCase(event)
            for handler in group["hooks"]?.items ?? [] where plan.isOurs(handler) {
                if let hash = hash(event: name, group: group, handler: handler) {
                    hashes[name, default: []].insert(hash)
                }
            }
        }
        for event in plan.events + plan.formerEvents { add(event, plan.entry(event, command: command)) }
        if case .object(let events)? = settings["hooks"] {
            for event in events {
                guard let name = JSONText.scalar(event.key).text else { continue }
                for group in event.value.items ?? [] { add(name, group) }
            }
        }
        return hashes
    }

    /// The same text without the approvals of our hooks. A hash holds the whole
    /// command, so a table with one of ours cannot be about another hook. A table
    /// with anything in it that we do not know stays, and so does every other line.
    static func removing(_ ours: [String: Set<String>], hooksPaths: Set<String>, from config: String) -> String {
        func isOurs(_ place: String, _ hash: String) -> Bool {
            hooksPaths.contains { path in
                guard place.hasPrefix(path + ":") else { return false }
                let rest = place.dropFirst(path.count + 1).split(separator: ":", omittingEmptySubsequences: false)
                return rest.count == 3 && ours[String(rest[0])]?.contains(hash) == true
            }
        }
        // By bytes, because "\r\n" is one character in Swift.
        let lines = config.utf8.split(separator: 0x0A, omittingEmptySubsequences: false)
            .map { String(Substring($0)) }
        let words = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var kept: [String] = []
        /// Set inside a text of several lines, where nothing is a table.
        var strings = Strings()
        /// Where `[hooks.state]` alone is, which Codex writes before its first approval.
        var header: Int?
        var hasRemoved = false, hasOthers = false
        var index = 0
        while index < lines.count {
            let line = words[index]
            let inText = strings.startsInText(line)
            if !inText, isHeaderAlone(line), let place = place(in: line),
               let table = approval(in: words, after: index), isOurs(place, table.hash) {
                index = table.end
                hasRemoved = true
                // With one of the empty lines around it.
                guard index == lines.count || words[index].isEmpty else { continue }
                if let last = kept.last, last.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    kept.removeLast()
                } else if kept.isEmpty, index < lines.count - 1 {
                    index += 1
                }
                continue
            }
            if !inText {
                if line.wholeMatch(of: /\[\s*hooks\.state\s*\]/) != nil {
                    header = kept.count
                } else if line.firstMatch(of: /^\[+\s*hooks\.state\s*\./) != nil {
                    hasOthers = true
                }
            }
            kept.append(lines[index])
            index += 1
        }
        if hasRemoved, !hasOthers, let header { removeHeader(at: header, from: &kept) }
        // The last line has no line end, so it cannot keep half of a Windows one.
        if hasRemoved, lines.last?.hasSuffix("\r") == false, let last = kept.last, last.hasSuffix("\r") {
            kept[kept.count - 1] = String(last.dropLast())
        }
        return kept.joined(separator: "\n")
    }

    /// Without a note of the user behind it.
    private static func isHeaderAlone(_ line: String) -> Bool {
        line.wholeMatch(of: /\[\s*hooks\.state\.(?:"[^"]+"|'[^']+')\s*\]/) != nil
    }

    /// Takes the header out if nothing is under it, with one of the empty lines
    /// around it.
    private static func removeHeader(at index: Int, from lines: inout [String]) {
        func isEmpty(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if let next = lines[(index + 1)...].first(where: { !isEmpty($0) }),
           !next.trimmingCharacters(in: .whitespaces).hasPrefix("[") { return }
        lines.remove(at: index)
        guard index == lines.count || isEmpty(lines[index]) else { return }
        if index > 0, isEmpty(lines[index - 1]) {
            lines.remove(at: index - 1)
        } else if index == 0, lines.count > 1 {
            lines.remove(at: 0)
        }
    }

    /// The hash in the table that starts at `header`, and the line after its last
    /// value. Nil if there is anything else in it.
    private static func approval(in lines: [String], after header: Int) -> (hash: String, end: Int)? {
        var hash: String?
        var end = header + 1
        var hasComment = false
        for index in lines.indices.dropFirst(header + 1) {
            let line = lines[index]
            if line.hasPrefix("[") { break }
            if line.isEmpty { continue }
            // Behind the last value, a comment belongs to what follows.
            if line.hasPrefix("#") {
                hasComment = true
                continue
            }
            if hasComment { return nil }
            if let match = line.wholeMatch(of: /"?trusted_hash"?\s*=\s*["']([^"']+)["']/) {
                hash = String(match.1)
            } else if line.wholeMatch(of: /"?enabled"?\s*=\s*(true|false)/) == nil {
                return nil
            }
            end = index + 1
        }
        return hash.map { ($0, end) }
    }

    // MARK: Reading

    /// The place in `[hooks.state."<place>"]`, or nil for any other line.
    private static func place(in line: String) -> String? {
        line.firstMatch(of: /^\[\s*hooks\.state\.(?:"([^"]+)"|'([^']+)')\s*\]/)
            .flatMap { ($0.1 ?? $0.2).map(String.init) }
    }

    /// Reads the tables `[hooks.state."<place>"]` that Codex writes. Turned off
    /// hooks are left out.
    static func approvedHashes(in config: String) -> [String: String] {
        var hashes: [String: String] = [:]
        var off: Set<String> = []
        var place: String?
        var strings = Strings()
        for line in config.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if strings.startsInText(line) { continue }
            if line.hasPrefix("[") {
                place = Self.place(in: line)
            } else if let place {
                if let match = line.firstMatch(of: /^"?trusted_hash"?\s*=\s*["']([^"']+)["']/) {
                    hashes[place] = String(match.1)
                } else if line.firstMatch(of: /^"?enabled"?\s*=\s*false\b/) != nil {
                    off.insert(place)
                }
            }
        }
        return hashes.filter { !off.contains($0.key) }
    }
}
