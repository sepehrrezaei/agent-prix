import RaceCore
import SwiftUI

/// Everything that decides how the app looks. It holds no data and no states,
/// so each look is one value, such as `calm`.
public struct Look: Hashable, Sendable {
    public var palette: Palette
    public var type: Typography
    public var sizes: Sizes
    public var motion: Motion
    /// How much of a car still shows in a state that fades it.
    public var fades: [AgentState: Double]
    /// Only a painted look has a sky, kerbs, and small extras on the cars.
    public var scenery: Scenery?
}

public struct ServiceColors: Hashable, Sendable {
    /// The car's body, and the bar of each limit.
    public var main: LookColor
    /// The lower part of the car, so its shape has depth.
    public var shade: LookColor
}

public struct Palette: Hashable, Sendable {
    public var panel: LookColor
    public var card: LookColor
    /// The list of pages in Settings.
    public var sidebar: LookColor
    public var text: LookColor
    public var secondaryText: LookColor
    public var line: LookColor
    /// The part of a bar that is used up.
    public var gauge: LookColor
    public var road: LookColor
    /// The lanes, and the words on them.
    public var track: LookColor
    public var trackText: LookColor
    public var trackSecondaryText: LookColor
    public var trackLowFuelText: LookColor
    /// A lane whose agent waits for the user. Nil for no other colour.
    public var waitingLane: LookColor?
    /// Behind the details of a car or a tank.
    public var carDetails: LookColor
    public var tankDetails: LookColor
    /// Low or empty fuel, and nothing else.
    public var lowFuel: LookColor
    /// Stripes in the red bar.
    public var lowFuelStripe: LookColor?
    /// The same red for words, which need more contrast than a bar.
    public var lowFuelText: LookColor
    public var button: LookColor
    public var buttonText: LookColor
    /// Behind the text of a button that is not the main one.
    public var quietButton: LookColor

    public var carWindow: LookColor
    public var carTyre: LookColor
    public var carWheel: LookColor
    public var carHelmet: LookColor
    public var bubble: LookColor
    public var bubbleDots: LookColor
    public var flagPole: LookColor
    public var flagCloth: LookColor

    public var services: [ServiceID: ServiceColors]
    /// For local models, and for a service that has no colour of its own.
    public var otherService: ServiceColors

    public func colors(for service: ServiceID) -> ServiceColors {
        services[service] ?? otherService
    }
}

public struct Typography: Hashable, Sendable {
    public var body: Font
    public var strong: Font
    public var small: Font
    /// For the windows of the first start.
    public var title: Font
    /// For a page of Settings.
    public var heading: Font
    public var large: Font
    /// The project of a lane, and the state beside its car.
    public var project: Font
    public var label: Font
    public var strongLabel: Font
    public var tankName: Font
    /// What is left of a limit.
    public var number: Font
    public var lowNumber: Font
    public var quietTrack: Font
}

/// In points.
public struct Sizes: Hashable, Sendable {
    public var panelWidth: CGFloat
    public var panelPadding: CGFloat
    public var panelCornerRadius: CGFloat
    public var cardCornerRadius: CGFloat
    /// Between the edge of a card and what is in it.
    public var cardPadding: CGFloat
    public var laneHeight: CGFloat
    /// Between the edge of a lane and its words.
    public var lanePadding: CGFloat
    public var laneTop: CGFloat
    /// Below a car, and below its road.
    public var carBottom: CGFloat
    public var roadBottom: CGFloat
    public var roadPadding: CGFloat
    /// The front car stands here, as part of the lane's width.
    public var front: Double
    public var car: CGSize
    public var barHeight: CGFloat
    /// Between a number and its bar.
    public var barSpacing: CGFloat
    public var tankRowHeight: CGFloat
    public var tankNameWidth: CGFloat
    /// Between the name and the limits, and between the two limits.
    public var columnSpacing: CGFloat
    public var setupWidth: CGFloat
}

public struct Motion: Hashable, Sendable {
    /// A fixed limit. Following the full speed of the screen costs more, and
    /// looks no better at this size.
    static let framesPerSecond: Float = 30

    public var secondsPerWheelTurn: Double
    public var roadPattern: CGFloat
    public var roadDash: CGFloat
    public var secondsPerRoadPattern: Double
    /// The car slowly drifts ahead by this much and back.
    public var drift: CGFloat
    public var secondsPerDrift: Double
}

extension EnvironmentValues {
    /// The look that all screens draw with.
    @Entry public var look: Look = .calm
}
