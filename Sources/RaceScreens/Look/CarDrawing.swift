import RaceCore
import SwiftUI

/// The shape of one car, facing right, without its colours.
public struct CarDrawing: Sendable {
    /// All cars are drawn on a canvas of this size and then scaled.
    public static let canvas = CGSize(width: 96, height: 41)

    enum Part: Sendable {
        case body, shade, window, helmet
    }

    struct Layer: Sendable {
        let part: Part
        /// The width of the line. Nil fills the path instead.
        let stroke: CGFloat?
        let path: Path

        init(_ part: Part, stroke: CGFloat? = nil, _ draw: (inout Path) -> Void) {
            self.part = part
            self.stroke = stroke
            self.path = Path(draw)
        }
    }

    /// Where the middle of each wheel is, from the left.
    let wheels: [CGFloat]
    let wheelRadius: CGFloat
    let layers: [Layer]
    private static let wheelY: CGFloat = 32

    /// Draws the car over the whole of `size`.
    public func draw(
        in context: GraphicsContext, size: CGSize, colors: ServiceColors, palette: Palette, wheelAngle: Angle = .zero
    ) {
        drawBody(in: context, size: size, colors: colors, palette: palette)
        for index in wheels.indices {
            let place = wheelFrame(index, size: size)
            var wheel = context
            wheel.translateBy(x: place.midX, y: place.midY)
            wheel.rotate(by: wheelAngle)
            wheel.translateBy(x: -place.width / 2, y: -place.height / 2)
            drawWheel(in: wheel, size: place.size, palette: palette)
        }
    }

    /// Where a wheel is on a car of this size.
    func wheelFrame(_ index: Int, size: CGSize) -> CGRect {
        let (x, y) = (size.width / Self.canvas.width, size.height / Self.canvas.height)
        return CGRect(
            x: (wheels[index] - wheelRadius) * x, y: (Self.wheelY - wheelRadius) * y,
            width: 2 * wheelRadius * x, height: 2 * wheelRadius * y)
    }

    /// The car without its wheels.
    func drawBody(in context: GraphicsContext, size: CGSize, colors: ServiceColors, palette: Palette) {
        var context = context
        context.scaleBy(x: size.width / Self.canvas.width, y: size.height / Self.canvas.height)
        for layer in layers {
            let color = switch layer.part {
            case .body: colors.main
            case .shade: colors.shade
            case .window: palette.carWindow
            case .helmet: palette.carHelmet
            }
            if let stroke = layer.stroke {
                context.stroke(layer.path, with: .style(color), lineWidth: stroke)
            } else {
                context.fill(layer.path, with: .style(color))
            }
        }
    }

    /// One wheel over the whole of `size`.
    func drawWheel(in context: GraphicsContext, size: CGSize, palette: Palette) {
        var context = context
        context.scaleBy(x: size.width / (2 * wheelRadius), y: size.height / (2 * wheelRadius))
        context.translateBy(x: wheelRadius, y: wheelRadius)
        func circle(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        }
        context.fill(circle(wheelRadius), with: .style(palette.carTyre))
        context.fill(circle(wheelRadius - 4.5), with: .style(palette.carWheel))
        let spoke = wheelRadius - 1.5
        let spokes = Path {
            $0.move(to: CGPoint(x: 0, y: -spoke))
            $0.addLine(to: CGPoint(x: 0, y: spoke))
            $0.move(to: CGPoint(x: -spoke, y: 0))
            $0.addLine(to: CGPoint(x: spoke, y: 0))
        }
        context.stroke(spokes, with: .style(palette.carWheel), lineWidth: 1.4)
    }
}

/// A service's car in its colour. The car carries no icon.
public struct CarView: View {
    private let service: ServiceID
    private let wheelAngle: Angle
    private let size: CGSize?
    @Environment(\.look) private var look

    /// - Parameter size: Nil for the size of a car in its lane.
    public init(service: ServiceID, wheelAngle: Angle = .zero, size: CGSize? = nil) {
        self.service = service
        self.size = size
        self.wheelAngle = wheelAngle
    }

    public var body: some View {
        Canvas { context, size in
            CarDrawing.car(for: service).draw(
                in: context, size: size, colors: look.palette.colors(for: service),
                palette: look.palette, wheelAngle: wheelAngle)
        }
        .frame(width: (size ?? look.sizes.car).width, height: (size ?? look.sizes.car).height)
        // The lane says the service and the state in words.
        .accessibilityHidden(true)
    }
}
