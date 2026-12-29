// Without SwiftUI, which has a `Settings` of its own.
import RaceCore

extension Look {
    /// The colour of a service in the colourful look, if it is one that people can choose.
    static func teamColor(of service: ServiceID, _ settings: Settings) -> TeamColor? {
        settings.teamColors[service]
            ?? TeamColor.allCases.first { colors($0) == Look.colourful.palette.colors(for: service) }
    }

    /// The look that people chose for the panel.
    public init(_ settings: Settings) {
        switch settings.look {
        case .calm: self = .calm
        case .colourful:
            self = .colourful
            for (service, team) in settings.teamColors { palette.services[service] = Self.colors(team) }
        }
    }
}
