import Foundation

extension ServiceID {
    /// How to quit an agent before its settings file is replaced. One that is
    /// running can write its own settings back.
    public var wordsToQuit: String {
        let apps = switch self {
        case .codex: "Quit the ChatGPT app, because Codex is a part of it, and the Codex app. Also quit"
        case .claudeCode: "Quit the Claude app, because Claude Code is a part of it. Also quit"
        case .antigravity: "Quit the Antigravity app and the Gemini app. Also quit"
        default: "Quit"
        }
        return "\(apps) your editor if \(displayName) runs in it, and close each Terminal window where it runs."
    }
}
