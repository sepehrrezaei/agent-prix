import RaceCore
import SwiftUI

extension Look {
    /// Plain greys, one colour per service, and red only for low or empty fuel.
    /// Every colour and size of the calm look is in this file.
    public static let calm = Look(
        palette: Palette(
            panel: LookColor(0xF2F2F5, dark: 0x232326),
            card: LookColor(0xFFFFFF, dark: 0x2F2F33),
            sidebar: LookColor(0xE8E8EC, dark: 0x1C1C1F),
            text: LookColor(0x1D1D1F, dark: 0xF5F5F7),
            secondaryText: LookColor(0x63636A, dark: 0xB0B0B8),
            line: LookColor(0xE3E3E8, dark: 0x414147),
            gauge: LookColor(0xE3E3E8, dark: 0x4A4A51),
            road: LookColor(0xB9B9C0, dark: 0x6A6A73),
            track: LookColor(0xFFFFFF, dark: 0x2F2F33),
            trackText: LookColor(0x1D1D1F, dark: 0xF5F5F7),
            trackSecondaryText: LookColor(0x63636A, dark: 0xB0B0B8),
            trackLowFuelText: LookColor(0xC4161C, dark: 0xFF8F88),
            carDetails: LookColor(0xFFFFFF, dark: 0x2F2F33),
            tankDetails: LookColor(0xF2F2F5, dark: 0x232326),
            lowFuel: LookColor(0xD9262E, dark: 0xFF5A52),
            lowFuelText: LookColor(0xC4161C, dark: 0xFF8F88),
            button: LookColor(0x0A6FE0),
            buttonText: LookColor(0xFFFFFF),
            quietButton: LookColor(0xE9E9EE, dark: 0x45454C),
            carWindow: LookColor(0x2C2C30, dark: 0x1C1C1F),
            carTyre: LookColor(0x2C2C30, dark: 0x1C1C1F),
            carWheel: LookColor(0xD9D9DE),
            carHelmet: LookColor(0xFFFFFF),
            bubble: LookColor(0x1D1D1F, dark: 0xF5F5F7),
            bubbleDots: LookColor(0xFFFFFF, dark: 0x2F2F33),
            flagPole: LookColor(0x1D1D1F, dark: 0xF5F5F7),
            flagCloth: LookColor(0xE3E3E8, dark: 0x4A4A51),
            services: [
                .claudeCode: ServiceColors(main: LookColor(0xD97757), shade: LookColor(0xA9502F)),
                .codex: ServiceColors(
                    main: LookColor(0x7466F0, dark: 0x9D93FF), shade: LookColor(0x4A3CC4, dark: 0x7064E0)),
                .antigravity: ServiceColors(
                    main: LookColor(0x2F86FF, dark: 0x5A9DFF), shade: LookColor(0x1A5CC0, dark: 0x2F74DD)),
            ],
            otherService: ServiceColors(
                main: LookColor(0x7C7C83, dark: 0xB9B9C1), shade: LookColor(0x55555B, dark: 0x8B8B94))
        ),
        type: Typography(
            body: .system(size: 14),
            strong: .system(size: 14, weight: .semibold),
            small: .system(size: 13),
            title: .system(size: 30, weight: .bold),
            heading: .system(size: 20, weight: .bold),
            large: .system(size: 16),
            project: .system(size: 14, weight: .semibold),
            label: .system(size: 14),
            strongLabel: .system(size: 14, weight: .semibold),
            tankName: .system(size: 14, weight: .semibold),
            number: .system(size: 14),
            lowNumber: .system(size: 14, weight: .semibold),
            quietTrack: .system(size: 14, weight: .semibold)
        ),
        sizes: Sizes(
            panelWidth: 380,
            panelPadding: 10,
            panelCornerRadius: 16,
            cardCornerRadius: 11,
            cardPadding: 14,
            laneHeight: 72,
            lanePadding: 14,
            laneTop: 8,
            carBottom: 9,
            roadBottom: 9,
            roadPadding: 14,
            front: 0.52,
            car: CGSize(width: 75, height: 32),
            barHeight: 6,
            barSpacing: 5,
            tankRowHeight: 48,
            tankNameWidth: 100,
            columnSpacing: 12,
            setupWidth: 640
        ),
        motion: Motion(
            secondsPerWheelTurn: 0.6, roadPattern: 20, roadDash: 12, secondsPerRoadPattern: 0.7,
            drift: 10, secondsPerDrift: 7),
        fades: [.parked: 0.45, .noSignal: 0.45, .outOfFuel: 0.45]
    )
}
