// Adapted from AgentPet (AgentHooks.swift, HookInstaller.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// and NosyNotch (HookInstaller.swift: the Claude Code settings folders)
// https://github.com/ddkbs/nosynotch at fe57a8eb9602f7487cf3de2c5e10bca9428c6631
// MIT licence for both. See CREDITS.md.

import Foundation
import RaceCore

/// Which hooks a service needs, and how its settings file holds them. This only
/// changes values in memory. `HookSetup` works with the files.
struct HookPlan: Equatable, Sendable {
    /// Where in the file the events are.
    enum Place: Equatable, Sendable {
        /// `{"hooks": {event: [{"hooks": [handler]}]}}`
        case hooksKey
        /// `{name: {event: [...]}}`, where only tool events have the inner list.
        case ownGroup
    }

    var service: ServiceID
    var place: Place
    var events: [String]
    /// Claude Code tells its limits only to the status line.
    var usesStatusLine = false
    /// Events that an older version of the app used too. Their hooks and approvals
    /// can still be there, and go with the others.
    var formerEvents: [String] = []

    static let claudeCode = HookPlan(service: .claudeCode, place: .hooksKey, events: [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse",
        "PostToolUseFailure", "Notification", "Elicitation", "ElicitationResult",
        "SubagentStart", "SubagentStop", "Stop", "StopFailure", "Interrupt", "SessionEnd",
    ], usesStatusLine: true)
    /// Do not change these without need: Codex asks the user to approve every
    /// changed hook again. It waits for each hook, so there is none before a tool:
    /// the car drives already, and `PostToolUse` tells that a question was answered.
    static let codex = HookPlan(service: .codex, place: .hooksKey, events: [
        "SessionStart", "UserPromptSubmit", "PermissionRequest", "PostToolUse",
        "SubagentStart", "SubagentStop", "Stop", "Interrupt", "SessionEnd",
    ], formerEvents: ["PreToolUse"])
    static let antigravity = HookPlan(service: .antigravity, place: .ownGroup, events: [
        "SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "PostInvocation", "Stop",
    ])

    static func plan(for service: ServiceID) -> HookPlan? {
        [claudeCode, codex, antigravity].first { $0.service == service }
    }

    // MARK: Our own entries

    /// Seconds. The helper ends by itself after one. Codex allows at most three
    /// for `SessionEnd`.
    private static let timeout = "3"

    private func handler(command: String) -> JSONText {
        .object([
            .init(key: "\"type\"", value: .string("command")),
            .init(key: "\"command\"", value: .string(command)),
            .init(key: "\"timeout\"", value: .scalar(Self.timeout)),
        ])
    }

    func entry(_ event: String, command: String) -> JSONText {
        if place == .ownGroup, !event.hasSuffix("ToolUse") { return handler(command: command) }
        let inner = JSONText.Member(key: "\"hooks\"", value: .array([handler(command: command)]))
        // Antigravity wants to be told that all tools count.
        return place == .ownGroup
            ? .object([.init(key: "\"matcher\"", value: .string("*")), inner]) : .object([inner])
    }

    /// Only a hook exactly as we write it, never one that someone put more around.
    func isOurs(_ handler: JSONText) -> Bool {
        handler["command"]?.text.map { HelperLink.isCommand($0, for: service) } ?? false
    }

    // MARK: Changes

    var root: String { place == .hooksKey ? "hooks" : AppIdentity.slug }

    /// Nil if the file has something unexpected where the hooks belong.
    func adding(command: String, to settings: JSONText) -> JSONText? {
        guard case .object = settings,
              var settings = removing(from: settings, keeping: emptyPlaces(in: settings)) else { return nil }
        var hooks = settings[root] ?? .object([])
        guard case .object = hooks else { return nil }
        for event in events {
            guard let list = (hooks[event] ?? .array([])).items else { return nil }
            hooks[event] = .array(list + [entry(event, command: command)])
        }
        settings[root] = hooks
        return usesStatusLine ? StatusLine.adding(command: command, to: settings) : settings
    }

    /// Takes out our entries in every event, also those an older version added.
    /// A place that is empty then goes too, except `emptyPlaces`. Nil if the
    /// hooks cannot be read.
    func removing(from settings: JSONText, keeping emptyPlaces: [String] = []) -> JSONText? {
        guard case .object = settings else { return nil }
        let settings = usesStatusLine ? StatusLine.removing(from: settings) : settings
        guard var hooks = settings[root] else { return settings }
        guard case .object(let members) = hooks else { return nil }
        var kept: [JSONText.Member] = []
        for member in members {
            guard let list = member.value.items else {
                kept.append(member)
                continue
            }
            let rest = list.compactMap(withoutOurs)
            if rest == list { kept.append(member) }
            else if !rest.isEmpty || isKept(member, emptyPlaces) {
                kept.append(.init(key: member.key, value: .array(rest)))
            }
        }
        guard kept != members else { return settings }
        hooks = .object(kept)
        var result = settings
        result[root] = kept.isEmpty && !emptyPlaces.contains(root) ? nil : hooks
        return result
    }

    private func isKept(_ event: JSONText.Member, _ emptyPlaces: [String]) -> Bool {
        JSONText.scalar(event.key).text.map { emptyPlaces.contains($0) } ?? false
    }

    /// The events without a hook, and the place for all of them if it is empty.
    func emptyPlaces(in settings: JSONText) -> [String] {
        guard case .object(let members)? = settings[root] else { return [] }
        if members.isEmpty { return [root] }
        return members.filter { $0.value == .array([]) }.compactMap { JSONText.scalar($0.key).text }
    }

    /// The events that have one of our hooks, also those an older version added.
    func eventsWithOurs(in settings: JSONText) -> [String] {
        guard case .object(let members)? = settings[root] else { return [] }
        return members.compactMap { member in
            guard let list = member.value.items, list.compactMap(withoutOurs) != list else { return nil }
            return JSONText.scalar(member.key).text
        }
    }

    /// To compare files: an empty place for hooks means the same as none, and
    /// a status line may be spelled in another way.
    func withoutEmptyPlace(_ settings: JSONText) -> JSONText {
        var settings = usesStatusLine ? StatusLine.respelled(settings) : settings
        if settings[root] == .object([]) { settings[root] = nil }
        return settings
    }

    private func withoutOurs(_ entry: JSONText) -> JSONText? {
        if isOurs(entry) { return nil }
        guard let handlers = entry["hooks"]?.items, handlers.contains(where: isOurs) else { return entry }
        let rest = handlers.filter { !isOurs($0) }
        guard !rest.isEmpty else { return nil }
        var entry = entry
        entry["hooks"] = .array(rest)
        return entry
    }

    /// Whether every event has the hook we would add now, however it is written.
    func isComplete(in settings: JSONText, command: String) -> Bool {
        events.allSatisfy { event in
            let ours = entry(event, command: command)
            return settings[root]?[event]?.items?.contains { $0.meansTheSame(as: ours) } ?? false
        } && (!usesStatusLine || StatusLine.adding(command: command, to: settings).meansTheSame(as: settings))
    }

    // MARK: Files

    /// The settings files of this service on this Mac. Empty if the service has
    /// never been used here.
    func files(home: URL, environment: [String: String]) -> [URL] {
        let manager = FileManager.default
        func exists(_ url: URL) -> Bool { manager.fileExists(atPath: url.path(percentEncoded: false)) }
        func folder(_ variable: String) -> URL? {
            environment[variable].flatMap {
                $0.isEmpty ? nil : URL(filePath: ($0 as NSString).expandingTildeInPath, directoryHint: .isDirectory)
            }
        }

        switch service {
        case .claudeCode:
            var folders = [home.appending(path: ".claude", directoryHint: .isDirectory)]
            if let own = folder("CLAUDE_CONFIG_DIR") { folders.append(own) }
            let names = (try? manager.contentsOfDirectory(atPath: home.path(percentEncoded: false))) ?? []
            folders += names.sorted().filter { $0.hasPrefix(".claude-") || $0.hasPrefix(".claude_") }
                .map { home.appending(path: $0, directoryHint: .isDirectory) }
                // Other tools use such names too.
                .filter { folder in ["settings.json", "projects"].contains { exists(folder.appending(path: $0)) } }
            // Folders and files can be links to the same place.
            var seen = Set<URL>()
            return folders.filter(exists).map { $0.appending(path: "settings.json") }
                .filter { seen.insert(HookSetup.target(of: $0)).inserted }
        case .codex:
            let own = folder("CODEX_HOME") ?? home.appending(path: ".codex", directoryHint: .isDirectory)
            return exists(own) ? [own.appending(path: "hooks.json")] : []
        case .antigravity:
            let gemini = home.appending(path: ".gemini", directoryHint: .isDirectory)
            let isUsed = ["antigravity", "antigravity-cli", "antigravity-ide"]
                .contains { exists(gemini.appending(path: $0)) }
            return isUsed ? [gemini.appending(path: "config/hooks.json")] : []
        default:
            return []
        }
    }
}
