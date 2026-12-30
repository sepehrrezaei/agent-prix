import Foundation
import RaceCore

/// What each Antigravity agent does, from its hooks.
/// https://antigravity.google/docs/hooks/
///
/// Antigravity has no event for the question whether it may do something, so these
/// cars show "Needs you" only when the agent itself asks with `ask_question`. It
/// also says nothing when the user cancels or closes it.
public struct AntigravityActivity: PushConnector {
    public let service = ServiceID.antigravity

    public init() {}

    public func updates(from input: HookInput) -> [ConnectorUpdate] {
        guard let payload = HookPayload(input), let conversation = payload.text("conversationId")
        else { return [] }
        // A helper is a conversation of its own that names its parent.
        let parent = payload.text("rootConversationId") ?? conversation
        let isHelper = parent != conversation
        guard let kind = kind(of: payload, helper: isHelper ? conversation : nil) else { return [] }

        let model = payload.text("modelName")
        var event = AgentEvent(
            agent: AgentID(service: service, session: parent),
            kind: kind,
            time: input.receivedAt,
            helper: isHelper ? conversation : nil,
            projectFolder: payload.text("cwd"),
            hostApp: HostApp(environment: input.environment),
            limitGroup: model.flatMap(Self.limitGroup),
            process: input.process
        )
        if payload.text("hookEventName") == "PostInvocation" { event.endedInvocation = true }
        if model != nil, event.limitGroup == nil { event.clearsLimitGroup = true }
        switch kind {
        case .helperStarted, .helperFinished: event.helper = nil
        default: break
        }
        return [.agent(event)]
    }

    private func kind(of payload: HookPayload, helper: String?) -> AgentEvent.Kind? {
        switch payload.text("hookEventName") {
        case "SessionStart": helper.map { .helperStarted(id: $0) } ?? .appeared
        case "PreToolUse" where payload.part("toolCall")?.text("name") == "ask_question":
            // The tool lasts until the user has answered.
            .needsYou
        case "PreInvocation", "PostInvocation", "PreToolUse", "PostToolUse": .working
        case "Stop":
            if ["USER_CANCELED", "ERROR"].contains(payload.text("terminationReason")) {
                helper.map { .helperFinished(id: $0) } ?? .interrupted
            } else if payload.flag("fullyIdle") == true {
                helper.map { .helperFinished(id: $0) } ?? .finished
            } else {
                // Helpers or commands go on in the background. After commands it
                // speaks again, but after its last helper it may not.
                helper == nil ? .finishedExceptHelpers : .working
            }
        default: nil
        }
    }

    /// Events name the model, and the limits name a group of models. The names
    /// are those of `AntigravityLimits`. Nil for a model we do not know.
    private static func limitGroup(ofModel model: String) -> String? {
        let model = model.lowercased()
        if model.hasPrefix("gemini") { return "Gemini Models" }
        if model.hasPrefix("claude") || model.hasPrefix("gpt") { return "Claude and GPT models" }
        return nil
    }

    /// Antigravity expects JSON after every event. These change nothing.
    public func answer(to input: HookInput) -> String? {
        guard let event = HookPayload(input)?.text("hookEventName") else { return nil }
        return event == "Stop" ? #"{"decision":"allow"}"# : "{}"
    }
}
