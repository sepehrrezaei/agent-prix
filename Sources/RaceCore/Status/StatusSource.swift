import Foundation

/// Where the status command gets its report: from the running app, or without
/// it from the services themselves.
@MainActor
public final class StatusSource {
    private let read: () -> RaceSnapshot?
    private let askForLimits: @Sendable () async -> [Tank]
    private let settings: () -> Settings
    private let now: () -> Date
    /// The answer of the services, kept while the app does not answer.
    private var limits: (tanks: [Tank], askedAt: Date)?

    /// Asking a service starts its command, so not every second.
    private static let askAgainAfter: TimeInterval = 5 * 60

    public init(
        read: @escaping () -> RaceSnapshot? = { StatusClient.read() },
        askForLimits: @escaping @Sendable () async -> [Tank],
        settings: @escaping () -> Settings = { StatusSource.savedSettings() },
        now: @escaping () -> Date = { Date() }
    ) {
        self.read = read
        self.askForLimits = askForLimits
        self.settings = settings
        self.now = now
    }

    public func report() async -> String {
        if let race = read() {
            // The app may have newer numbers than our last answer. If it stops
            // answering, ask again.
            limits = nil
            return text(for: race)
        }
        if limits.map({ now().timeIntervalSince($0.askedAt) > Self.askAgainAfter }) ?? true {
            limits = (await askForLimits(), now())
        }
        // Closed, or it runs and cannot answer. We cannot tell which.
        return """
            \(AppIdentity.displayName) does not answer, so its agents cannot be listed. It may be closed.

            \(text(for: RaceSnapshot(tanks: limits?.tanks ?? [])))
            """
    }

    /// Reads the settings each time, because they can change while this watches.
    private func text(for race: RaceSnapshot) -> String {
        let settings = settings()
        return Self.text(for: race.hiding(settings.hiddenServices), settings: settings, at: now())
    }

    /// A limit counts as low from the level that the user has set.
    public nonisolated static func text(for race: RaceSnapshot, settings: Settings, at now: Date) -> String {
        StatusReport(rules: FuelRules(lowPercent: settings.lowFuelPercent)).text(for: race, at: now)
    }

    public nonisolated static func savedSettings() -> Settings {
        SavedFiles.settings.load() ?? Settings()
    }
}
