import Foundation
import RaceCore

/// Claude Code and Codex send almost the same events with the same field names.
enum SessionHooks {
    static func updates(
        service: ServiceID, payload: HookPayload, input: HookInput, kind: AgentEvent.Kind?,
        account: AccountID? = nil
    ) -> [ConnectorUpdate] {
        guard let kind, let session = payload.text("session_id") else { return [] }
        // An event from inside a helper carries the parent's session.
        var helper = payload.text("agent_id")
        switch kind {
        case .helperStarted, .helperFinished: helper = nil
        default: break
        }
        return [.agent(AgentEvent(
            agent: AgentID(service: service, session: session),
            kind: kind,
            time: input.receivedAt,
            helper: helper,
            account: account,
            projectFolder: payload.text("cwd"),
            // Since version 0.180, one Codex in the background serves the windows
            // of every terminal, and does not say which one.
            hostApp: input.isShared ? nil : HostApp(environment: input.environment),
            sessionName: payload.text("session_title"),
            process: input.process
        ))]
    }

    /// What the events with the same meaning in both services say.
    static func sharedKind(of payload: HookPayload) -> AgentEvent.Kind? {
        switch payload.text("hook_event_name") {
        case "SessionStart": .appeared
        case "UserPromptSubmit", "PreToolUse", "PostToolUse": .working
        case "PermissionRequest": .needsYou
        case "Stop": .finished
        case "Interrupt": .interrupted
        case "SessionEnd": .left
        case "SubagentStart": payload.text("agent_id").map { .helperStarted(id: $0) }
        case "SubagentStop": payload.text("agent_id").map { .helperFinished(id: $0) }
        default: nil
        }
    }
}
