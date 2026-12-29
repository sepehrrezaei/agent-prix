// Adapted from AgentPet (ClaudeHookPayload.swift, AntigravityHookPayload.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation
import RaceCore

/// Reads single fields of a hook's data. Prompts, answers and tool input are in
/// there too: never read those fields.
struct HookPayload {
    private let fields: [String: Any]

    init?(_ input: HookInput) {
        self.init(try? JSONSerialization.jsonObject(with: input.payload))
    }

    private init?(_ value: Any?) {
        guard let fields = value as? [String: Any] else { return nil }
        self.fields = fields
    }

    /// Nil also for an empty text.
    func text(_ name: String) -> String? {
        (fields[name] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    func flag(_ name: String) -> Bool? { fields[name] as? Bool }

    /// Nil also for true and false, which JSON reading turns into numbers.
    func number(_ name: String) -> Double? {
        guard let number = fields[name] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }

    func part(_ name: String) -> HookPayload? { HookPayload(fields[name]) }

    func list(_ name: String) -> [[String: Any]] { fields[name] as? [[String: Any]] ?? [] }
}

extension HostApp {
    /// The app that the agent was started from. macOS passes its identifier on
    /// to every program the app starts.
    init?(environment: [String: String]) {
        guard let identifier = environment["__CFBundleIdentifier"], !identifier.isEmpty else { return nil }
        guard let name = Self.names[identifier] else { return nil }
        self.init(name: name, bundleIdentifier: identifier)
    }

    private static let names = [
        "com.apple.Terminal": "Terminal",
        "com.googlecode.iterm2": "iTerm",
        "com.microsoft.VSCode": "Visual Studio Code",
        "com.anthropic.claudefordesktop": "Claude",
        "com.openai.codex": "ChatGPT",
        "com.google.antigravity": "Antigravity",
        "com.apple.dt.Xcode": "Xcode",
    ]
}
