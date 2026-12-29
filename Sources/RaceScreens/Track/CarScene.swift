import RaceCore
import SwiftUI

/// The line below a car, along the middle of `rect`. It moves while a car drives.
enum Road {
    static let height: CGFloat = 2

    static func draw(in context: GraphicsContext, size: CGSize, look: Look, isDriving: Bool) {
        var line = Path()
        line.move(to: CGPoint(x: 0, y: size.height / 2))
        line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
        var context = context
        // A painted road has the same marks everywhere. Only a car makes them move.
        let isDashed = isDriving || look.scenery != nil
        context.opacity = isDashed ? 1 : 0.55
        let motion = look.motion
        context.stroke(line, with: .style(look.palette.road), style: StrokeStyle(
            lineWidth: height, dash: isDashed ? [motion.roadDash, motion.roadPattern - motion.roadDash] : []))
    }
}

/// A road without a driving car.
struct RoadView: View {
    @Environment(\.look) private var look

    var body: some View {
        Canvas { [look] context, size in
            Road.draw(in: context, size: size, look: look, isDriving: false)
        }
        .frame(height: Road.height)
        .accessibilityHidden(true)
    }
}

/// One car that stands, with what its state adds: a speech bubble, a flag, smoke or a fade.
///
/// The frame is larger than the car. It has room for the bubble above and for
/// the flag on the right. Exhaust gas on the left goes past the frame.
struct CarScene: View {
    var service: ServiceID
    var state: AgentState
    @Environment(\.look) private var look

    /// Room around the car, in the units of `CarDrawing.canvas`.
    private static let above: CGFloat = 16
    private static let right: CGFloat = 22
    /// In whole points, so the car stays sharp.
    private static let left: CGFloat = 10
    /// Where the bubble is, from the left.
    private static let bubble: ClosedRange<CGFloat> = 60...94

    static func scale(_ sizes: Sizes) -> CGFloat { sizes.car.width / CarDrawing.canvas.width }

    static func size(_ sizes: Sizes) -> CGSize {
        CGSize(
            width: sizes.car.width + right * scale(sizes),
            height: sizes.car.height + above * scale(sizes))
    }

    /// The part of the width where something reaches up beside the words: the
    /// bubble, or the number of helpers.
    static func rangeBesideWords(_ state: AgentState, hasBadge: Bool, _ sizes: Sizes) -> ClosedRange<CGFloat>? {
        let range: ClosedRange<CGFloat>
        switch state {
        case .needsYou: range = bubble
        case .working where hasBadge: range = CarExtras.badgeFrame.minX...CarExtras.badgeFrame.maxX
        default: return nil
        }
        return range.lowerBound * scale(sizes)...range.upperBound * scale(sizes)
    }

    var body: some View {
        let size = Self.size(look.sizes)
        let scale = Self.scale(look.sizes)
        Canvas { [look, service, state] context, _ in
            var context = context
            context.translateBy(x: Self.left, y: Self.above * scale)
            CarDrawing.car(for: service).draw(
                in: context, size: look.sizes.car, colors: look.palette.colors(for: service),
                palette: look.palette)
            context.scaleBy(x: scale, y: scale)
            switch state {
            case .needsYou: Self.drawBubble(in: context, palette: look.palette)
            case .finished: Self.drawFlag(in: context, palette: look.palette)
            case .outOfFuel: if let scenery = look.scenery { CarExtras.drawSmoke(in: context, scenery: scenery) }
            case .loaded: if let scenery = look.scenery { CarExtras.drawExhaust(in: context, scenery: scenery) }
            default: break
            }
        }
        .frame(width: size.width + Self.left, height: size.height)
        .padding(.leading, -Self.left)
        .opacity(look.fades[state] ?? 1)
        .accessibilityHidden(true)
    }

    private static func drawBubble(in context: GraphicsContext, palette: Palette) {
        let shape = Path {
            $0.addRoundedRect(in: CGRect(x: 60, y: -15, width: 34, height: 15), cornerSize: CGSize(width: 6, height: 6))
            $0.move(79, -1); $0.line(73, 6); $0.line(73, -1); $0.closeSubpath()
        }
        context.fill(shape, with: .style(palette.bubble))
        for x in [70.0, 77, 84] {
            context.fill(
                Path(ellipseIn: CGRect(x: x - 2.2, y: -9.7, width: 4.4, height: 4.4)), with: .style(palette.bubbleDots))
        }
    }

    private static func drawFlag(in context: GraphicsContext, palette: Palette) {
        context.stroke(Path { $0.move(97, 34); $0.line(97, -6) }, with: .style(palette.flagPole), lineWidth: 2)
        context.fill(Path(CGRect(x: 97, y: -6, width: 20, height: 14)), with: .style(palette.flagCloth))
        let squares = Path {
            for (x, y) in [(97.0, -6.0), (107, -6), (102, 1), (112, 1)] {
                $0.addRect(CGRect(x: x, y: y, width: 5, height: 7))
            }
        }
        context.fill(squares, with: .style(palette.carWindow))
    }
}

/// Small things around a car, in the units of `CarDrawing.canvas`.
@MainActor
enum CarExtras {
    static let windFrame = CGRect(x: -30, y: 12, width: 28, height: 21)
    static let badgeFrame = CGRect(x: 18, y: -6, width: 20, height: 20)

    static func layer(
        _ frame: CGRect, _ pictures: PictureMaker, draw: @escaping (GraphicsContext) -> Void
    ) -> CALayer {
        let scale = CarScene.scale(pictures.look.sizes)
        return pictures.layer(frame.applying(CGAffineTransform(scaleX: scale, y: scale))) { context, _ in
            var context = context
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -frame.minX, y: -frame.minY)
            draw(context)
        }
    }

    static func drawWind(in context: GraphicsContext, scenery: Scenery) {
        context.stroke(Path {
            $0.move(-18, 14); $0.line(-4, 14)
            $0.move(-28, 23); $0.line(-8, 23)
            $0.move(-14, 31); $0.line(-5, 31)
        }, with: .style(scenery.wind), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }

    static func drawBadge(_ text: String, in context: GraphicsContext, palette: Palette) {
        let circle = Path(ellipseIn: badgeFrame.insetBy(dx: 1, dy: 1))
        context.fill(circle, with: .style(palette.carWindow))
        context.stroke(circle, with: .style(palette.carHelmet), lineWidth: 1.5)
        context.draw(
            Text(text).font(Saira.bold(text.count > 2 ? 9 : 11)).foregroundStyle(palette.carHelmet),
            at: CGPoint(x: badgeFrame.midX, y: badgeFrame.midY))
    }

    static func drawSmoke(in context: GraphicsContext, scenery: Scenery) {
        context.fill(Path(ellipseIn: CGRect(x: 74, y: 2, width: 12, height: 12)), with: .style(scenery.smoke))
        context.fill(Path(ellipseIn: CGRect(x: 83.5, y: -3.5, width: 9, height: 9)), with: .style(scenery.lightSmoke))
    }

    static func drawExhaust(in context: GraphicsContext, scenery: Scenery) {
        context.fill(Path(ellipseIn: CGRect(x: -8, y: 20, width: 8, height: 8)), with: .style(scenery.smoke))
    }
}
