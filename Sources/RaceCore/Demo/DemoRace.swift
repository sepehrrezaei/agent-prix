import Foundation

/// Runs a made-up race in a core of its own.
///
/// The sample news goes the same way as real news, so a screen cannot tell the
/// difference. This engine never listens for real agents and has no file, so
/// the two never mix.
@MainActor
public final class DemoRace {
    public let engine: RaceEngine
    private let situation: DemoSituation
    private let start: Date
    private var lastSecond = 0
    private(set) var task: Task<Void, Never>?

    public init(_ situation: DemoSituation, now: Date = Date(), calendar: Calendar = .current) {
        self.situation = situation
        start = now
        var store = RaceStore(calendar: calendar)
        store.start(with: situation.cars.map {
            // Nothing was counted before: the cars arrive with news from the past.
            WorkLog.Entry(agent: $0.id, seconds: $0.minutesWorked * 60, countedUntil: .distantPast)
        }, at: now)
        engine = RaceEngine(store: store)

        for tank in situation.tanks(at: now) { engine.apply(.tank(tank)) }
        for update in situation.cars.flatMap({ $0.arrive(at: now) }) { engine.apply(update) }
        engine.advance(to: now)
    }

    /// Lets time pass until `stop()`, or until nobody holds this race any more.
    public func run() {
        run(every: .seconds(1)) { Date() }
    }

    func run(every step: Duration, clock: @escaping @MainActor () -> Date) {
        guard task == nil else { return }
        task = Task { [weak self] in
            // Cancelling ends the sleep early, and then time must stand still.
            while (try? await Task.sleep(for: step)) != nil, !Task.isCancelled {
                guard let self else { return }
                self.advance(to: clock())
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
    }

    public func advance(to now: Date) {
        let second = Int(now.timeIntervalSince(start))
        // After the Mac slept, the news of the last minute is enough.
        while lastSecond < second {
            lastSecond = max(lastSecond + 1, second - 59)
            let time = start + TimeInterval(lastSecond)
            for update in situation.updates(atSecond: lastSecond, now: time) { engine.apply(update) }
        }
        engine.advance(to: now)
    }
}
