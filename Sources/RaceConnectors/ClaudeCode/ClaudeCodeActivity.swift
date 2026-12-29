import Foundation
import RaceCore

/// What each Claude Code agent does, from its hooks, and what is left on its
/// account, from its status line.
/// https://code.claude.com/docs/en/hooks
public struct ClaudeCodeActivity: PushConnector {
    public let service = ServiceID.claudeCode

    /// Other notifications, such as `idle_prompt`, do not ask for anything.
    private static let questions: Set<String> = [
        "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input",
    ]

    public init() {}

    public func updates(from input: HookInput) -> [ConnectorUpdate] {
        guard let payload = HookPayload(input) else { return [] }
        let account = ClaudeCodeAccount(environment: input.environment)
        // Only the status line's data has no event name.
        if payload.text("hook_event_name") == nil {
            // A local model has no limits from Claude to tell about.
            guard payload.text("session_id") != nil, account.id.service == service else { return [] }
            return [.heard(ClaudeCodeLimits.tank(from: payload, account: account, at: input.receivedAt))]
        }
        var kind = kind(of: payload)
        // `claude -p` cannot ask anyone. It refuses by itself and goes on.
        if kind == .needsYou, input.environment["CLAUDE_CODE_ENTRYPOINT"] == "sdk-cli" { kind = .working }
        let updates = SessionHooks.updates(
            service: service, payload: payload, input: input, kind: kind, account: account.id)
        // The event names the folder a command went to last. The car is named
        // after the project, which stays the same.
        guard let project = input.environment["CLAUDE_PROJECT_DIR"], !project.isEmpty else { return updates }
        return updates.map { update in
            guard case .agent(var event) = update else { return update }
            event.projectFolder = project
            return .agent(event)
        }
    }

    private func kind(of payload: HookPayload) -> AgentEvent.Kind? {
        switch payload.text("hook_event_name") {
        case "Elicitation": .needsYou
        case "Notification":
            payload.text("notification_type").flatMap { Self.questions.contains($0) ? .needsYou : nil }
        case "PostToolUseFailure", "ElicitationResult": .working
        case "StopFailure": .interrupted
        case "Stop" where hasRunningHelper(payload):
            // It waits for a helper, and goes on by itself when that is done.
            .working
        default: SessionHooks.sharedKind(of: payload)
        }
    }

    /// A command left running, such as a server, does not count: it may never end.
    private func hasRunningHelper(_ payload: HookPayload) -> Bool {
        payload.list("background_tasks").contains {
            $0["type"] as? String == "subagent" && $0["status"] as? String == "running"
        }
    }
}
