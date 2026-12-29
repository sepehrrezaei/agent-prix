import Foundation
import Observation

/// What people can change. "Open at login" is not here, because the Mac keeps it.
public struct Settings: Hashable, Sendable, Codable {
    /// A limit is low when it shows less than this.
    public var lowFuelPercent = FuelRules.defaultLowPercent
    public var parkedCarMinutes = 15
    public var showsInMenuBar = true
    public var look = LookChoice.calm
    /// Only in the colourful look.
    public var track = TrackChoice.followMac
    /// Only in the colourful look, and only for services with another colour than their own.
    public var teamColors: [ServiceID: TeamColor] = [:]
    /// Their agents and limits are not shown. The app still follows them, so the
    /// time worked today is right when they come back.
    public var hiddenServices: Set<ServiceID> = []
    /// Only these are contacted.
    public var localServers: [LocalServer] = []
    public var alertsWhenWaiting = true
    public var alertsWhenFinished = false
    public var alertsWhenLow = true
    /// Also when it refuels after that.
    public var alertsWhenEmpty = true
    public var alertsPlaySound = false
    /// The first start is over: its window was closed once.
    public var hasSeenWelcome = false

    public var hasAlerts: Bool { alertsWhenWaiting || alertsWhenFinished || alertsWhenLow || alertsWhenEmpty }

    /// Up to a day. Anything else in the file is damage.
    private static let parkedCarRange = 1...(24 * 60)

    public init() {}

    /// Every setting is read on its own, so a new one, or one that is damaged,
    /// does not reset the others.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? container.decode(Int.self, forKey: .lowFuelPercent), (0...100).contains(value) {
            lowFuelPercent = value
        }
        if let value = try? container.decode(Int.self, forKey: .parkedCarMinutes), Self.parkedCarRange.contains(value) {
            parkedCarMinutes = value
        }
        if let value = try? container.decode(Bool.self, forKey: .showsInMenuBar) { showsInMenuBar = value }
        if let value = try? container.decode(LookChoice.self, forKey: .look) { look = value }
        if let value = try? container.decode(TrackChoice.self, forKey: .track) { track = value }
        if let value = try? container.decode([ServiceID: TeamColor].self, forKey: .teamColors) { teamColors = value }
        if let value = try? container.decode(Set<ServiceID>.self, forKey: .hiddenServices) { hiddenServices = value }
        if let value = try? container.decode([LocalServer].self, forKey: .localServers) { localServers = value }
        if let value = try? container.decode(Bool.self, forKey: .alertsWhenWaiting) { alertsWhenWaiting = value }
        if let value = try? container.decode(Bool.self, forKey: .alertsWhenFinished) { alertsWhenFinished = value }
        if let value = try? container.decode(Bool.self, forKey: .alertsWhenLow) { alertsWhenLow = value }
        if let value = try? container.decode(Bool.self, forKey: .alertsWhenEmpty) { alertsWhenEmpty = value }
        if let value = try? container.decode(Bool.self, forKey: .alertsPlaySound) { alertsPlaySound = value }
        if let value = try? container.decode(Bool.self, forKey: .hasSeenWelcome) { hasSeenWelcome = value }
    }
}

/// How the panel looks. Other windows are always calm.
public enum LookChoice: String, Sendable, Codable, CaseIterable {
    case calm, colourful
}

public enum TrackChoice: String, Sendable, Codable, CaseIterable {
    case followMac, day, night
}

/// The colours people can give a service in the colourful look.
public enum TeamColor: String, Sendable, Codable, CaseIterable {
    case orange, teal, blue, pink
}

/// The settings in use. A change is saved at once.
@MainActor
@Observable
public final class SettingsStore {
    public var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            do {
                try file?.save(settings)
            } catch {
                NSLog("Cannot save the settings: \(error)")
            }
            onChange?(settings)
        }
    }

    /// For the parts that are not screens. Screens follow `settings` by themselves.
    @ObservationIgnored public var onChange: ((Settings) -> Void)?
    @ObservationIgnored private let file: SavedFile<Settings>?

    public init(file: SavedFile<Settings> = SavedFiles.settings) {
        self.file = file
        settings = file.load() ?? Settings()
    }

    /// Changes work as usual, but are forgotten when the app quits.
    public init(unsaved settings: Settings) {
        file = nil
        self.settings = settings
    }
}
