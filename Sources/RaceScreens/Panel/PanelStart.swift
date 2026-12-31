import Foundation
import Observation
import RaceCore

/// What the panel has to know while it has little to show: whether any agent is
/// connected, and whether we have looked for limits long enough.
@MainActor
@Observable
public final class PanelStart {
    /// What we found on this Mac.
    struct Connections: Equatable {
        /// Any service has a settings folder here.
        var isAnyFound = false
        var ready: [ServiceID] = []
        /// Connected, but no car can come before the user did something there.
        var waiting: [ServiceID] = []

        init(_ setups: [any ServiceSetup]) {
            for setup in setups {
                switch setup.status {
                case .notFound: continue
                case .notConnected: break
                case .needsApproval: waiting.append(setup.service)
                case .connected:
                    if setup.remark?.stopsNews == true {
                        waiting.append(setup.service)
                    } else {
                        ready.append(setup.service)
                    }
                }
                isAnyFound = true
            }
        }
    }

    enum Failure: Equatable {
        case alreadyRunning, other
        case pathOccupied(String)
    }

    /// Nil until we have looked.
    private(set) var connections: Connections?
    private(set) var isWaitOver = false
    /// Why no news can arrive at all.
    private(set) var failure: Failure?

    /// Called each time we have looked, with every agent that is connected.
    @ObservationIgnored public var onLook: ((Set<ServiceID>) -> Void)?
    @ObservationIgnored private let findSetups: @Sendable () -> [any ServiceSetup]
    @ObservationIgnored private let waitEnds: ContinuousClock.Instant

    /// - Parameter wait: How long the panel may say that it is looking, from now
    ///   on. A limit that arrives later still appears.
    public init(
        setups: @autoclosure @escaping @Sendable () -> [any ServiceSetup], wait: Duration = .seconds(8)
    ) {
        findSetups = setups
        waitEnds = ContinuousClock.now + wait
    }

    /// Looks each time the panel opens, and stays until the wait is over.
    public func look() async {
        await lookForConnections()
        guard !isWaitOver else { return }
        do {
            try await Task.sleep(until: waitEnds, clock: .continuous)
            isWaitOver = true
        } catch {
            // The panel was closed. The next one goes on.
        }
    }

    public func lookForConnections() async {
        let found = await Task.detached { [findSetups] () -> Connections? in
            let setups = findSetups()
            return setups.isEmpty ? nil : Connections(setups)
        }.value
        guard let found else { return }
        // Even the same value would draw the panel again.
        if connections != found { connections = found }
        onLook?(Set(found.ready + found.waiting))
    }

    /// The app cannot receive news from agents.
    public func cannotListen(_ error: any Error) {
        switch error as? SocketError {
        case .alreadyRunning: failure = .alreadyRunning
        case .pathOccupied(let path): failure = .pathOccupied(path)
        default: failure = .other
        }
    }
}

/// What to say about an agent that is connected.
enum ConnectedState { case ready, stepLeft, racing }

/// What the panel shows, and what it says in place of cars and limits.
struct PanelContent: Equatable {
    var detected: [ServiceID] = []
    var title = "The track is quiet"
    var text = "Start an agent and its car drives in."
    /// With buttons to connect agents and to watch the demo.
    var offersStart = false
    /// With a button that explains what is left to do.
    var offersStep = false
    /// Also one for each connected service that has not reported anything.
    var tanks: [Tank]
    /// Only of services that are connected.
    var states: [ServiceID: ConnectedState] = [:]
    /// In place of the limits. Nil when there is nothing to say.
    var limitsText: String?

    /// Without `start`, as in a demo, all counts as connected.
    @MainActor
    init(_ race: RaceSnapshot, start: PanelStart?, hidden: Set<ServiceID>, awaitingEvents: Set<ServiceID> = []) {
        tanks = race.tanks
        if race.agents.isEmpty, let start {
            if let failure = start.failure {
                explain(failure)
                return
            }
            if let found = start.connections, found.ready.isEmpty, found.waiting.isEmpty {
                offerStart(isFound: found.isAnyFound)
                return
            }
        }
        if let found = start?.connections { add(found, racing: Set(race.agents.map(\.service)), hidden: hidden) }
        if start?.failure == nil {
            detected = ServiceID.agentServices.filter { awaitingEvents.contains($0) && states[$0] == .ready }
        }
        guard tanks.isEmpty else { return }
        let services = Set(ServiceID.agentServices)
        if hidden.isSuperset(of: services) {
            limitsText = "Every service is hidden in Settings."
        } else if let start, !start.isWaitOver {
            limitsText = "Looking for your limits…"
        } else if hidden.isDisjoint(with: services) {
            limitsText = "No limits yet. This can take a minute. "
                + "If none appear, check that you are signed in to your agent."
        } else {
            limitsText = "No limits yet from the services you show. The others are hidden in Settings."
        }
    }

    /// Someone who has just connected an agent must find it here.
    private mutating func add(_ found: PanelStart.Connections, racing: Set<ServiceID>, hidden: Set<ServiceID>) {
        for service in ServiceID.agentServices where !hidden.contains(service) {
            let isWaiting = found.waiting.contains(service)
            guard isWaiting || found.ready.contains(service) else { continue }
            states[service] = racing.contains(service) ? .racing : isWaiting ? .stepLeft : .ready
            if !tanks.contains(where: { $0.account.service == service }) {
                tanks.append(Tank(account: AccountID(service: service)))
            }
        }
        let waiting = ServiceID.agentServices.filter { states[$0] == .stepLeft }
        guard racing.isEmpty, let first = waiting.first, !states.values.contains(.ready) else { return }
        title = "One step left in \(first.displayName)"
        text = "It is connected, but its car can’t drive in yet."
        offersStep = true
    }

    private mutating func explain(_ failure: PanelStart.Failure) {
        switch failure {
        case .alreadyRunning:
            title = "\(AppIdentity.displayName) is already open"
            text = "Another copy gets the news from your agents. "
                + "To quit this one, right-click its icon in the menu bar."
        case .pathOccupied(let path):
            title = "The connection path is in use"
            text = "Quit the app. In Finder, move the item at \(path) to a safe place, then reopen the app."
        case .other:
            title = "Your agents cannot reach this app"
            text = "Right-click its icon in the menu bar to quit it, and then open it again."
        }
    }

    private mutating func offerStart(isFound: Bool) {
        offersStart = true
        if !isFound {
            title = "No agent settings found"
            text = "Install \(Self.anyService) if needed. Start it once, then connect it here."
        } else {
            title = "No agent is connected yet"
            text = "Connect one, and its car drives in when it works."
        }
        // "Unknown" for something that people do not use only looks broken.
        tanks.removeAll { $0.fuel == .unknown }
    }

    private static var anyService: String {
        let names = ServiceID.agentServices.map(\.displayName)
        return names.dropLast().joined(separator: ", ") + " or " + (names.last ?? "")
    }
}
