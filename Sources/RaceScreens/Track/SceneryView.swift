import AppKit
import SwiftUI

/// The sky above a painted track, with hills, lamps and a stand full of people.
/// They pass by while a car drives.
struct SkyView: View {
    static let height: CGFloat = 66

    var scenery: Scenery
    var isDriving: Bool
    @Environment(\.look) private var look
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isStill) private var isStill

    var body: some View {
        ZStack {
            LinearGradient(
                stops: (colorScheme == .dark ? scenery.night : scenery.day).map {
                    // These colours have no second version to choose.
                    Gradient.Stop(color: $0.color.resolve(in: EnvironmentValues()), location: $0.place)
                },
                startPoint: .top, endPoint: .bottom)
            Circle().fill(scenery.sun).frame(width: 24, height: 24)
                .position(x: look.sizes.panelWidth / 2 - 4, y: 24)
            if isStill {
                Canvas { context, _ in scenery.drawLand(in: context) }
            } else {
                MovingLand(scenery: scenery, look: look, moves: isDriving && !reduceMotion)
            }
        }
        .frame(height: Self.height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Red and white blocks beside the track.
struct KerbView: View {
    var scenery: Scenery

    var body: some View {
        Stripes(first: scenery.kerb, second: scenery.kerbGap, firstWidth: 18, secondWidth: 18)
            .frame(height: 7)
            .accessibilityHidden(true)
    }
}

/// Fills its place with two colours in turn.
struct Stripes: View {
    var first: LookColor
    /// Nil leaves it empty.
    var second: LookColor?
    var firstWidth: CGFloat
    var secondWidth: CGFloat
    /// Slanted, like "/".
    var leans = false

    var body: some View {
        Canvas { context, size in
            if let second { context.fill(Path(CGRect(origin: .zero, size: size)), with: .style(second)) }
            let lean = leans ? size.height * 0.58 : 0
            for x in stride(from: leans ? -firstWidth - lean : 0, to: size.width, by: firstWidth + secondWidth) {
                context.fill(Path {
                    $0.move(x + lean, 0); $0.line(x + lean + firstWidth, 0)
                    $0.line(x + firstWidth, size.height); $0.line(x, size.height); $0.closeSubpath()
                }, with: .style(first))
            }
        }
    }
}

extension Scenery {
    /// After this many points the land looks the same again.
    static let landWidth: CGFloat = 800

    /// Twice, so that it can move by its own width.
    func drawLand(in context: GraphicsContext) {
        for x in [0, Self.landWidth] {
            var context = context
            context.translateBy(x: x, y: 0)
            context.fill(Path {
                $0.move(0, 66); $0.line(0, 42); $0.curve(130, 34, bend: 60, 16); $0.curve(260, 28, bend: 200, 52)
                $0.curve(410, 30, bend: 390, 22); $0.curve(580, 20, bend: 560, 20)
                $0.curve(710, 36, bend: 690, 36); $0.curve(800, 32, bend: 790, 36)
                $0.line(800, 66); $0.closeSubpath()
            }, with: .style(farHills))
            context.fill(Path {
                $0.move(0, 66); $0.line(0, 54); $0.curve(190, 50, bend: 90, 38); $0.curve(390, 48, bend: 300, 62)
                $0.curve(600, 52, bend: 540, 50); $0.curve(800, 48, bend: 760, 48)
                $0.line(800, 66); $0.closeSubpath()
            }, with: .style(nearHills))
            context.fill(Path {
                $0.addRect(CGRect(x: 296, y: 30, width: 164, height: 30))
                $0.move(288, 24); $0.line(468, 16); $0.line(468, 21); $0.line(288, 29); $0.closeSubpath()
                $0.addRect(CGRect(x: 0, y: 58, width: 800, height: 8))
                for (x, top) in Self.lampPosts { $0.addRect(CGRect(x: x - 1.5, y: top, width: 3, height: 60 - top)) }
            }, with: .style(stand))
            for index in 0..<14 {
                let place = CGPoint(x: 306 + 9 * CGFloat(index) + CGFloat(index % 2) * 2, y: 34 + CGFloat(index % 3) * 5)
                context.fill(
                    Path(ellipseIn: CGRect(x: place.x - 2, y: place.y - 2, width: 4, height: 4)),
                    with: .style(crowd[index % crowd.count]))
            }
            context.fill(Path {
                for (x, top) in Self.lampPosts { $0.addRect(CGRect(x: x - 10, y: top - 6, width: 20, height: 7)) }
            }, with: .style(lamps))
        }
    }

    private static let lampPosts: [(x: CGFloat, top: CGFloat)] = [(80, 20), (250, 16), (520, 12), (690, 18)]
}

private struct MovingLand: NSViewRepresentable {
    var scenery: Scenery
    var look: Look
    var moves: Bool

    func makeNSView(context: Context) -> MovingLandView { MovingLandView() }

    func updateNSView(_ view: MovingLandView, context: Context) {
        view.show(scenery, PictureMaker(
            look: look, isDark: context.environment.colorScheme == .dark, scale: context.environment.displayScale),
            moves: moves)
    }
}

private final class MovingLandView: NSView {
    private static let secondsPerRound = 60.0
    private var shown: PictureMaker?
    private var land: CALayer?

    override var isFlipped: Bool { true }

    func show(_ scenery: Scenery, _ maker: PictureMaker, moves: Bool) {
        wantsLayer = true
        layer?.masksToBounds = true
        if maker != shown {
            shown = maker
            land?.removeFromSuperlayer()
            let new = maker.layer(CGRect(x: 0, y: 0, width: 2 * Scenery.landWidth, height: SkyView.height)) {
                context, _ in scenery.drawLand(in: context)
            }
            layer?.addSublayer(new)
            land = new
        }
        guard let land else { return }
        if moves, land.animationKeys() == nil {
            land.move("transform.translation.x", to: -Scenery.landWidth, seconds: Self.secondsPerRound)
        }
        land.isPaused = !moves && land.animationKeys() != nil
    }
}
