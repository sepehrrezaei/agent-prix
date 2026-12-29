import Foundation
import RaceCore

/// What the helper does with one call from a hook:
/// `<slug>-helper --service codex`, with the hook's data on standard input.
public struct HelperCommand: Equatable, Sendable {
    public var service: ServiceID
    /// Set only by tests.
    public var socketPath: String

    /// Nil when the call does not name a service. Unknown words are skipped, so
    /// an old hook keeps working with a new helper.
    public init?(arguments: [String]) {
        func value(after name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        guard let service = value(after: "--service") else { return nil }
        self.service = ServiceID(rawValue: service)
        self.socketPath = value(after: "--socket") ?? SocketLocation.standard
    }

    /// What to print for the agent, if it expects anything.
    public func answer(to input: HookInput, connectors: [any PushConnector] = RaceConnectors.push) -> String? {
        connectors.first { $0.service == service }?.answer(to: input)
    }

    /// Conversation text stops here: only what the connector returns is sent.
    @discardableResult
    public func run(input: HookInput, connectors: [any PushConnector] = RaceConnectors.push) -> Bool {
        guard let connector = connectors.first(where: { $0.service == service }) else { return false }
        return UpdateSender.send(connector.updates(from: input), to: socketPath)
    }
}
