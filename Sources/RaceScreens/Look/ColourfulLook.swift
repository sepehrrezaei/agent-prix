import RaceCore
import SwiftUI

extension Look {
    /// A painted track, by day or by night. Every colour and size of the
    /// colourful look is in this file. The light colours are the day.
    public static let colourful = Look(
        palette: Palette(
            panel: LookColor(0xFFFFFF, dark: 0x17102F),
            card: LookColor(0xFFFFFF, dark: 0x17102F),
            sidebar: LookColor(0xF1EFF8, dark: 0x241A45),
            text: LookColor(0x1C1533, dark: 0xFFFFFF),
            secondaryText: LookColor(0x585270, dark: 0xC3BFE0),
            line: LookColor(0xDCD8E8, dark: 0x3A3260),
            gauge: LookColor(0xDEDAEB, dark: 0x3A3260),
            road: LookColor(0xB2B0B7, dark: 0xA6A5AB),
            track: LookColor(0x55515F, dark: 0x3A3744),
            trackText: LookColor(0xFFFFFF),
            trackSecondaryText: LookColor(0xE9E6F7),
            // Lighter by day than in the mockup, which had too little contrast.
            trackLowFuelText: LookColor(0xFFD0D1, dark: 0xFFA3A6),
            // Darker by day than in the mockup, for the same reason.
            waitingLane: LookColor(0x625E6C, dark: 0x504D59),
            carDetails: LookColor(0xF1EFF8, dark: 0x241A45),
            tankDetails: LookColor(0xF1EFF8, dark: 0x241A45),
            lowFuel: LookColor(0xFF5A5F),
            lowFuelStripe: LookColor(0xC93A44),
            lowFuelText: LookColor(0xC4202B, dark: 0xFF7A80),
            button: LookColor(0x1C1533, dark: 0xFFFFFF),
            buttonText: LookColor(0xFFFFFF, dark: 0x17102F),
            quietButton: LookColor(0xF1EFF8, dark: 0x241A45),
            carWindow: LookColor(0x17102F),
            carTyre: LookColor(0x0F0A26),
            carWheel: LookColor(0xD5D1EA),
            carHelmet: LookColor(0xFFFFFF),
            bubble: LookColor(0xFFFFFF),
            bubbleDots: LookColor(0x17102F),
            flagPole: LookColor(0xFFFFFF),
            flagCloth: LookColor(0xFFFFFF),
            services: [.claudeCode: colors(.orange), .codex: colors(.teal), .antigravity: colors(.blue)],
            otherService: ServiceColors(main: LookColor(0xE8E4F4), shade: LookColor(0x9A92B8))
        ),
        type: Typography(
            body: .system(size: 14, weight: .medium),
            strong: .system(size: 14, weight: .semibold),
            small: .system(size: 13, weight: .medium),
            title: .system(size: 30, weight: .bold),
            heading: .system(size: 20, weight: .bold),
            large: .system(size: 16),
            project: Saira.semibold(14),
            label: Saira.semibold(13),
            strongLabel: Saira.bold(13),
            tankName: .system(size: 14, weight: .medium),
            number: Saira.semibold(15),
            lowNumber: Saira.semibold(15),
            quietTrack: Saira.semibold(18)
        ),
        sizes: Sizes(
            panelWidth: 400,
            panelPadding: 0,
            panelCornerRadius: 14,
            cardCornerRadius: 0,
            cardPadding: 14,
            laneHeight: 62,
            lanePadding: 12,
            laneTop: 3,
            carBottom: 4,
            roadBottom: 0,
            roadPadding: 0,
            front: 0.5,
            car: CGSize(width: 88, height: 37.5),
            barHeight: 8,
            // Saira brings some room of its own.
            barSpacing: 1,
            tankRowHeight: 46,
            tankNameWidth: 104,
            columnSpacing: 10,
            setupWidth: 640
        ),
        motion: Motion(
            secondsPerWheelTurn: 0.4, roadPattern: 60, roadDash: 30, secondsPerRoadPattern: 0.5,
            drift: 14, secondsPerDrift: 6),
        fades: [.parked: 0.6, .noSignal: 0.75],
        scenery: Scenery(
            day: [.init(0x59B4EE, at: 0), .init(0xBFE4FA, at: 0.7), .init(0xEEF8FF, at: 1)],
            night: [.init(0x24184F, at: 0), .init(0x6A3588, at: 0.55), .init(0xE0607C, at: 1)],
            sun: LookColor(0xFFF6CF, dark: 0xFFE9C9),
            farHills: LookColor(0x8CC9A0, dark: 0x4A2A78),
            nearHills: LookColor(0x4D9A6C, dark: 0x2B1A57),
            stand: LookColor(0x2F7550, dark: 0x1B1140),
            lamps: LookColor(0xFFFFFF, dark: 0xFFF3C4),
            crowd: [LookColor(0xFF8A5C), LookColor(0xFFFFFF), LookColor(0x4FD1C5), LookColor(0x7FB0FF)],
            kerb: LookColor(0xE6394B),
            kerbGap: LookColor(0xFFFFFF),
            wind: LookColor(0xC6C5CA, dark: 0xBDBCC1),
            smoke: LookColor(0xCFCBDC),
            lightSmoke: LookColor(0xEFEDF6))
    )

    public static func colors(_ team: TeamColor) -> ServiceColors {
        switch team {
        case .orange: ServiceColors(main: LookColor(0xFF8A5C), shade: LookColor(0xC9552B))
        case .teal: ServiceColors(main: LookColor(0x4FD1C5), shade: LookColor(0x1F8B82))
        case .blue: ServiceColors(main: LookColor(0x7FB0FF), shade: LookColor(0x3F6FD1))
        case .pink: ServiceColors(main: LookColor(0xF58AC0), shade: LookColor(0xC24D8B))
        }
    }
}

/// What is painted around the track.
public struct Scenery: Hashable, Sendable {
    struct Stop: Hashable, Sendable {
        var color: LookColor
        var place: CGFloat

        init(_ color: UInt32, at place: CGFloat) {
            self.color = LookColor(color)
            self.place = place
        }
    }

    /// The sky, from the top down.
    var day: [Stop]
    var night: [Stop]
    var sun: LookColor
    var farHills: LookColor
    var nearHills: LookColor
    var stand: LookColor
    var lamps: LookColor
    var crowd: [LookColor]
    var kerb: LookColor
    var kerbGap: LookColor
    /// The lines behind a driving car.
    var wind: LookColor
    var smoke: LookColor
    var lightSmoke: LookColor
}

extension TrackChoice {
    /// Nil to follow the Mac.
    var colorScheme: ColorScheme? {
        switch self {
        case .followMac: nil
        case .day: .light
        case .night: .dark
        }
    }
}
