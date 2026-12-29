import Foundation
import RaceCore

/// What each Codex agent does, from its hooks.
/// https://learn.chatgpt.com/docs/hooks.md
///
/// `codex exec` sends `PermissionRequest` too, although it cannot ask anyone, and
/// nothing in the event tells the two apart. If it goes on after the refusal, the
/// car shows "Needs you" until its next command has ended.
public struct CodexActivity: PushConnector {
    public let service = ServiceID.codex

    public init() {}

    public func updates(from input: HookInput) -> [ConnectorUpdate] {
        guard let payload = HookPayload(input) else { return [] }
        return SessionHooks.updates(
            service: service, payload: payload, input: input, kind: SessionHooks.sharedKind(of: payload))
    }

    /// Codex expects JSON after these events. An empty object changes nothing.
    public func answer(to input: HookInput) -> String? {
        switch HookPayload(input)?.text("hook_event_name") {
        case "Stop", "SubagentStop", "Interrupt": "{}"
        default: nil
        }
    }
}
