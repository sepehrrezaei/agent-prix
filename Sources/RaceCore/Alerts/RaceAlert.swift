/// Something people may want to hear about while the panel is closed.
/// Not just "Alert", which SwiftUI has too.
public enum RaceAlert: Hashable, Sendable {
    case waiting(Agent)
    /// The agent itself is done, not only one of its helpers.
    case finished(Agent)
    case low(Tank, Limit)
    case empty(Tank, Limit)
    /// Only after `empty`.
    case refuelled(Tank, Limit)

    public var service: ServiceID {
        switch self {
        case .waiting(let agent), .finished(let agent): agent.service
        case .low(let tank, _), .empty(let tank, _), .refuelled(let tank, _): tank.account.service
        }
    }

    /// And not about a limit.
    var isAboutAnAgent: Bool {
        switch self {
        case .waiting, .finished: true
        case .low, .empty, .refuelled: false
        }
    }

    func isWanted(in settings: Settings) -> Bool {
        if settings.hiddenServices.contains(service) { return false }
        return switch self {
        case .waiting: settings.alertsWhenWaiting
        case .finished: settings.alertsWhenFinished
        case .low: settings.alertsWhenLow
        case .empty, .refuelled: settings.alertsWhenEmpty
        }
    }
}
