import Foundation

/// A made-up race, to build and show the screens without any real agent.
public enum DemoSituation: String, CaseIterable, Sendable {
    /// A short story that repeats: agents ask, work on and finish.
    case race
    case nineAgents = "nine-agents"
    case everyState = "every-state"
    /// The two below are for measuring how much the panel costs.
    case sixDriving = "six-driving"
    case sixStanding = "six-standing"
    case everyTank = "every-tank"
    case emptyTank = "empty-tank"
    case noAgents = "no-agents"

    /// From the words after `--demo`, such as `--demo nine-agents`. Without a
    /// name it is the race. Nil when nobody asked for a demo.
    public init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "--demo") else { return nil }
        let name = index + 1 < arguments.count ? arguments[index + 1] : ""
        self = DemoSituation(rawValue: name) ?? .race
    }
}

/// One made-up agent.
struct DemoCar {
    var service: ServiceID
    var folder: String
    var session: String?
    /// 2 for a second agent in the same folder.
    var number = 1
    var app = "Terminal"
    var minutesWorked: Double
    var helpers = 0
    var state = AgentState.working
    /// Which tank of the service it uses.
    var account = AccountID.defaultKey

    var id: AgentID { AgentID(service: service, session: "demo-\(folder)-\(session ?? "")-\(number)") }

    private static let apps = [
        "Terminal": "com.apple.Terminal", "Claude": "com.anthropic.claudefordesktop",
        "Antigravity": "com.google.antigravity",
    ]

    func event(_ kind: AgentEvent.Kind, at time: Date) -> ConnectorUpdate {
        .agent(AgentEvent(
            agent: id, kind: kind, time: time, account: AccountID(service: service, key: account),
            projectFolder: "/Users/you/\(folder)",
            hostApp: HostApp(name: app, bundleIdentifier: Self.apps[app]), sessionName: session,
            // An agent that lost its signal has to be still there: this app is.
            process: state == .noSignal ? RunningProcess(id: getpid()) : nil))
    }

    /// The news that brings the car into its state.
    func arrive(at now: Date) -> [ConnectorUpdate] {
        let helpers = (0..<helpers).map { event(.helperStarted(id: "\($0)"), at: now) }
        switch state {
        case .working: return [event(.working, at: now)] + helpers
        case .needsYou: return [event(.needsYou, at: now - 180)]
        case .noSignal: return [event(.working, at: now - 660)]
        case .loaded: return [event(.loaded, at: now)]
        case .finished, .parked, .outOfFuel: return stay(at: now)
        }
    }

    /// The news that keeps it there. Without it a car would park or leave.
    func stay(at now: Date) -> [ConnectorUpdate] {
        switch state {
        case .working: [event(.working, at: now)]
        case .finished: [event(.working, at: now), event(.finished, at: now)]
        case .parked, .outOfFuel: [event(.working, at: now), event(.interrupted, at: now)]
        case .needsYou, .noSignal, .loaded: []
        }
    }
}

extension DemoSituation {
    var cars: [DemoCar] {
        switch self {
        case .race:
            Self.fourCars
        case .nineAgents:
            [
                DemoCar(service: .codex, folder: "checkout-app", minutesWorked: 48, state: .needsYou),
                DemoCar(service: .claudeCode, folder: "api-server", minutesWorked: 70, state: .needsYou),
                DemoCar(service: .claudeCode, folder: "checkout-app", minutesWorked: 96, helpers: 2),
                DemoCar(service: .claudeCode, folder: "docs-site", session: "Fix typos", minutesWorked: 35),
                DemoCar(service: .claudeCode, folder: "docs-site", session: "New search", minutesWorked: 80),
                DemoCar(service: .antigravity, folder: "weather-widget", app: "Antigravity", minutesWorked: 65),
                DemoCar(service: .codex, folder: "payments", minutesWorked: 22),
                DemoCar(service: .codex, folder: "payments", number: 2, minutesWorked: 12),
                DemoCar(
                    service: .antigravity, folder: "a-landing-page-with-a-very-long-name", app: "Antigravity",
                    minutesWorked: 5, state: .parked),
            ]
        case .everyState:
            [
                DemoCar(service: .claudeCode, folder: "working", minutesWorked: 96, helpers: 2),
                DemoCar(service: .codex, folder: "your-turn", minutesWorked: 48, state: .needsYou),
                DemoCar(service: .antigravity, folder: "finished", minutesWorked: 65, state: .finished),
                DemoCar(service: .claudeCode, folder: "parked", minutesWorked: 35, state: .parked),
                DemoCar(service: .codex, folder: "out-of-fuel", minutesWorked: 50, state: .outOfFuel),
                DemoCar(service: .antigravity, folder: "no-signal", minutesWorked: 20, state: .noSignal),
                DemoCar(service: .localModel, folder: "loaded", minutesWorked: 0, state: .loaded, account: "ollama"),
            ]
        case .sixDriving:
            (1...6).map { Self.numbered($0, .working) }
        case .sixStanding:
            (1...6).map { Self.numbered($0, .needsYou) }
        case .everyTank:
            Self.fourCars
        case .emptyTank:
            [
                DemoCar(service: .codex, folder: "checkout-app", minutesWorked: 48, state: .outOfFuel),
                DemoCar(service: .claudeCode, folder: "docs-site", minutesWorked: 35),
            ]
        case .noAgents:
            []
        }
    }

    private static func numbered(_ number: Int, _ state: AgentState) -> DemoCar {
        let services = [ServiceID.claudeCode, .codex, .antigravity]
        return DemoCar(
            service: services[number % 3], folder: "project-\(number)", minutesWorked: Double(number * 15),
            state: state)
    }

    private static let fourCars = [
        DemoCar(service: .codex, folder: "checkout-app", minutesWorked: 48, state: .needsYou),
        DemoCar(service: .claudeCode, folder: "checkout-app", app: "Claude", minutesWorked: 96, helpers: 2),
        DemoCar(service: .claudeCode, folder: "docs-site", minutesWorked: 35),
        DemoCar(service: .antigravity, folder: "weather-widget", app: "Antigravity", minutesWorked: 65),
    ]

    func tanks(at now: Date) -> [Tank] {
        /// A full hour, so that the time does not change with every report.
        func refuel(in hours: Double) -> Date {
            Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600 + hours).rounded(.up) * 3_600)
        }
        func limit(_ window: LimitWindow, _ left: Double, group: String? = nil, name: String? = nil) -> Limit {
            Limit(
                name: name ?? (window == .fiveHour ? "5-hour" : "Weekly"), group: group, window: window,
                level: FuelLeft(fraction: left / 100).map(Limit.Level.left) ?? .unknown,
                refuelsAt: refuel(in: window == .fiveHour ? 2 : 75))
        }
        func tank(
            _ service: ServiceID, _ fuel: Tank.Fuel, key: String = AccountID.defaultKey, name: String? = nil,
            credits: ExtraCredits? = nil
        ) -> Tank {
            Tank(
                account: AccountID(service: service, key: key), accountName: name, fuel: fuel, extraCredits: credits,
                updatedAt: fuel == .unknown ? nil : now)
        }

        let claude = tank(.claudeCode, .limits([limit(.fiveHour, 62), limit(.weekly, 74)]))
        let codex = tank(.codex, .limits([limit(.fiveHour, 81), limit(.weekly, 88)]))
        let antigravity = tank(.antigravity, .limits([
            limit(.fiveHour, 18, group: "Gemini"), limit(.weekly, 52, group: "Gemini"),
            limit(.fiveHour, 71, group: "Claude/GPT"), limit(.weekly, 80, group: "Claude/GPT"),
        ]))
        let emptyCodex = tank(.codex, .limits([limit(.fiveHour, 0), limit(.weekly, 37)]))
        let ollama = tank(.localModel, .noLimit, key: "ollama", name: "Ollama")

        switch self {
        case .race, .nineAgents, .noAgents, .sixDriving, .sixStanding: return [claude, codex, antigravity]
        case .everyState: return [claude, emptyCodex, antigravity, ollama]
        case .emptyTank: return [claude, emptyCodex, antigravity]
        case .everyTank:
            return [
                tank(.claudeCode, .unknown),
                tank(.claudeCode, .limits([limit(.weekly, 9)]), key: "work", name: "Work"),
                emptyCodex,
                tank(.codex, .limits([
                    limit(.fiveHour, 40), limit(.weekly, 64), limit(.other, 90, name: "30-day"),
                ]), key: "team", name: "Team", credits: .amount(21, unit: nil)),
                tank(.antigravity, .payPerUse),
                ollama,
            ]
        }
    }

    /// What happens `second` seconds after the start. It repeats every minute.
    func updates(atSecond second: Int, now: Date) -> [ConnectorUpdate] {
        let second = second % 60
        guard self == .race else {
            // Twice a minute, because a finished car parks after one.
            guard second % 30 == 0 else { return [] }
            return tanks(at: now).map(ConnectorUpdate.tank) + cars.flatMap { $0.stay(at: now) }
        }
        let (asking, withHelpers, finishing, steady) = (cars[0], cars[1], cars[2], cars[3])
        switch second {
        case 0: return [asking.event(.needsYou, at: now), steady.event(.working, at: now)]
        case 12: return [asking.event(.working, at: now)]
        case 20: return [withHelpers.event(.helperFinished(id: "1"), at: now)]
        case 26: return [finishing.event(.finished, at: now)]
        case 30: return tanks(at: now).map(ConnectorUpdate.tank)
        case 38: return [finishing.event(.working, at: now)]
        case 45: return [withHelpers.event(.helperStarted(id: "1"), at: now)]
        default: return []
        }
    }
}
