import RaceCore
import SwiftUI

extension CarDrawing {
    /// Each service has its own shape, so that colour is never the only sign.
    /// Local models, and services without a car of their own, get the pickup.
    public static func car(for service: ServiceID) -> CarDrawing {
        switch service {
        case .claudeCode: .formula
        case .codex: .coupe
        case .antigravity: .rally
        default: .pickup
        }
    }

    /// Low and open, with a rear wing and a helmet.
    public static let formula = CarDrawing(
        wheels: [21, 74],
        wheelRadius: 8.5,
        layers: [
            Layer(.body) {
                $0.move(6, 32); $0.line(9, 22); $0.line(28, 20); $0.curve(44, 11, bend: 36, 11); $0.line(49, 11)
                $0.line(52, 19); $0.line(72, 22); $0.line(90, 28); $0.line(90, 32); $0.closeSubpath()
            },
            Layer(.shade) {
                $0.move(6, 32); $0.line(7, 27); $0.line(89, 27); $0.line(90, 32); $0.closeSubpath()
            },
            Layer(.shade, stroke: 4) {
                $0.move(4, 13); $0.line(19, 13)
                $0.move(11, 13); $0.line(11, 23)
            },
            Layer(.shade, stroke: 4) {
                $0.move(80, 33); $0.line(95, 33)
            },
            Layer(.helmet) { $0.addEllipse(in: CGRect(x: 45, y: 9, width: 10, height: 10)) },
            Layer(.window) {
                $0.move(50, 12); $0.line(55, 12); $0.line(55, 16); $0.line(50, 16); $0.closeSubpath()
            },
            Layer(.window, stroke: 2) {
                $0.move(42, 19); $0.curve(60, 20, bend: 50, 16)
            },
        ]
    )

    /// A smooth roof and a small spoiler.
    public static let coupe = CarDrawing(
        wheels: [22, 75],
        wheelRadius: 8,
        layers: [
            Layer(.body) {
                $0.move(4, 33); $0.line(5, 21); $0.curve(13, 16, bend: 6, 17); $0.line(27, 14)
                $0.curve(50, 6, bend: 37, 6); $0.line(56, 6); $0.curve(72, 16, bend: 64, 7); $0.line(86, 19)
                $0.curve(92, 28, bend: 92, 21); $0.line(92, 33); $0.closeSubpath()
            },
            Layer(.shade) {
                $0.move(4, 33); $0.line(5, 27); $0.line(92, 27); $0.line(92, 33); $0.closeSubpath()
            },
            Layer(.shade, stroke: 3.5) {
                $0.move(3, 12); $0.line(16, 12)
                $0.move(13, 12); $0.line(16, 17)
            },
            Layer(.window) {
                $0.move(33, 15); $0.curve(49, 9, bend: 41, 9); $0.line(49, 15); $0.closeSubpath()
                $0.move(52, 9); $0.line(56, 9); $0.curve(66, 16, bend: 61, 10); $0.line(52, 15); $0.closeSubpath()
            },
        ]
    )

    /// A tall box with a roof bar and a mud flap.
    public static let rally = CarDrawing(
        wheels: [24, 75],
        wheelRadius: 8.5,
        layers: [
            Layer(.body) {
                $0.move(5, 32); $0.line(5, 12); $0.curve(13, 6, bend: 6, 6); $0.line(49, 6); $0.line(63, 17)
                $0.line(84, 19); $0.curve(91, 27, bend: 91, 20); $0.line(91, 32); $0.closeSubpath()
            },
            Layer(.shade) {
                $0.move(5, 32); $0.line(5, 26); $0.line(91, 26); $0.line(91, 32); $0.closeSubpath()
            },
            Layer(.window) {
                $0.move(12, 10); $0.line(26, 10); $0.line(26, 18); $0.line(12, 18); $0.closeSubpath()
                $0.move(30, 10); $0.line(47, 10); $0.line(56, 18); $0.line(30, 18); $0.closeSubpath()
            },
            Layer(.shade, stroke: 3) {
                $0.move(14, 4); $0.line(40, 4)
            },
            Layer(.shade) {
                $0.move(5, 27); $0.line(10, 27); $0.line(10, 38); $0.line(5, 38); $0.closeSubpath()
            },
        ]
    )

    /// A cab in the middle and a load behind it.
    public static let pickup = CarDrawing(
        wheels: [21, 75],
        wheelRadius: 8.5,
        layers: [
            Layer(.body) {
                $0.move(4, 32); $0.line(4, 17); $0.line(37, 17); $0.line(41, 6); $0.line(58, 6); $0.line(69, 17)
                $0.line(86, 19); $0.curve(92, 27, bend: 92, 20); $0.line(92, 32); $0.closeSubpath()
            },
            Layer(.shade) {
                $0.move(4, 32); $0.line(4, 26); $0.line(92, 26); $0.line(92, 32); $0.closeSubpath()
            },
            Layer(.window) {
                $0.move(42, 16); $0.line(45, 9); $0.line(56, 9); $0.line(63, 16); $0.closeSubpath()
            },
            Layer(.shade, stroke: 3) {
                $0.move(6, 17); $0.line(35, 17)
            },
            Layer(.shade) {
                $0.move(10, 9); $0.line(28, 9); $0.line(28, 16); $0.line(10, 16); $0.closeSubpath()
            },
            Layer(.helmet, stroke: 1.5) {
                $0.move(13, 12); $0.line(25, 12)
            },
        ]
    )
}
