import RaceCore

/// Lets the race tell its alerts only once the user has answered whether the
/// Mac may show them. Alerts from before would be lost.
@MainActor
public final class AlertPermission {
    private let engine: RaceEngine
    private let ask: () async -> Void
    private var isAnswered = false
    private(set) var asking: Task<Void, Never>?

    /// - Parameter ask: Asks the user, and ends when there is an answer.
    public init(engine: RaceEngine, ask: @escaping () async -> Void) {
        self.engine = engine
        self.ask = ask
    }

    /// For the start, and after every change of the settings.
    public func use(_ settings: Settings) {
        guard !isAnswered else { return }
        // Without any alert there is no question. What happens then is no news later.
        engine.holdsAlerts = settings.hasAlerts
        // Not before the first window has said what the app does.
        guard settings.hasAlerts, settings.hasSeenWelcome, asking == nil else { return }
        asking = Task {
            await ask()
            isAnswered = true
            engine.holdsAlerts = false
        }
    }
}
