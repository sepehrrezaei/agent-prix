import AppKit
import RaceCore
import SwiftUI

/// The three versions of the app's one icon. It never moves.
public enum MenuBarIcon: CaseIterable, Sendable {
    /// An outline: no agent works.
    case idle
    /// A filled car.
    case working
    /// The filled car with a dot, until the user answers.
    case yourTurn

    public init(for race: RaceSnapshot) {
        if race.agents.contains(where: { $0.state == .needsYou }) {
            self = .yourTurn
        } else if race.agents.contains(where: { $0.state == .working }) {
            self = .working
        } else {
            self = .idle
        }
    }

    /// What VoiceOver reads.
    var words: String {
        switch self {
        case .idle: "No agent works"
        case .working: "Agents work"
        case .yourTurn: "An agent waits for you"
        }
    }

    private static let canvas = CGSize(width: 40, height: 20)
    private static let size = CGSize(width: 34, height: 17)

    /// One colour, so the Mac can match it to the menu bar.
    public var image: NSImage {
        let image = NSImage(size: Self.size, flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: bounds.width / Self.canvas.width, y: bounds.height / Self.canvas.height)
            draw(in: context)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "\(AppIdentity.displayName): \(words)"
        return image
    }

    private func draw(in context: CGContext) {
        func fill(_ path: Path, cutOut: Bool = false) {
            context.setBlendMode(cutOut ? .clear : .normal)
            context.addPath(path.cgPath)
            context.fillPath()
        }
        func outline(_ path: Path, width: CGFloat) {
            context.setBlendMode(.normal)
            context.setLineWidth(width)
            context.addPath(path.cgPath)
            context.strokePath()
        }
        func circle(_ x: CGFloat, _ y: CGFloat, radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }

        if self == .idle {
            outline(Self.car, width: 1.7)
        } else {
            fill(Self.car)
            fill(Self.windows, cutOut: true)
        }
        for x: CGFloat in [11, 28] {
            fill(circle(x, 15.5, radius: 4), cutOut: true)
            if self == .idle {
                outline(circle(x, 15.5, radius: 2.7), width: 1.5)
            } else {
                fill(circle(x, 15.5, radius: 2.7))
            }
        }
        if self == .yourTurn {
            fill(circle(35, 5, radius: 6), cutOut: true)
            fill(circle(35, 5, radius: 4.3))
        }
    }

    private static let car = Path {
        $0.move(3, 14); $0.curve(7, 9.4, bend: 3, 10); $0.line(11, 8.6); $0.curve(19, 4, bend: 14, 4)
        $0.line(21.5, 4); $0.curve(28.5, 8.6, bend: 25.5, 4); $0.line(33, 9.4); $0.curve(36, 14, bend: 36, 10.2)
        $0.line(36, 15); $0.line(3, 15); $0.closeSubpath()
    }

    private static let windows = Path {
        $0.move(13.5, 8.6); $0.curve(19, 6, bend: 16, 6); $0.line(19, 8.6); $0.closeSubpath()
        $0.move(21, 6); $0.line(21.7, 6); $0.curve(25.7, 8.6, bend: 24, 6.1); $0.line(21, 8.6); $0.closeSubpath()
    }
}
