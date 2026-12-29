import AppKit
import RaceCore
import SwiftUI

/// The roads and cars of all lanes whose agent works.
///
/// The parts are pictures that Core Animation moves, see `PictureMaker`.
struct DrivingCars: View {
    struct Car: Equatable {
        var service: ServiceID
        /// The top edge of its lane.
        var top: CGFloat
        /// The left edge of the car.
        var start: CGFloat
        /// Only where a look shows them as a number on the car.
        var helpers: String?
    }

    var cars: [Car]
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isStill) private var isStill
    @Environment(\.secondsDriven) private var secondsDriven

    var body: some View {
        Group {
            if isStill {
                Canvas { drawStill(in: $0, width: $1.width) }
            } else if !cars.isEmpty {
                MovingCars(cars: cars, look: look, moves: !reduceMotion)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawStill(in context: GraphicsContext, width: CGFloat) {
        let motion = look.motion
        /// From 0 to 1, and then from 0 again.
        func part(of seconds: Double) -> Double { (secondsDriven / seconds).truncatingRemainder(dividingBy: 1) }
        for car in cars {
            var (road, body) = Self.frames(of: car, width: width, sizes: look.sizes)
            body.origin.x += motion.drift * (1 - cos(2 * .pi * part(of: 2 * motion.secondsPerDrift))) / 2
            var place = context
            place.clip(to: Path(road))
            place.translateBy(x: road.minX - motion.roadPattern * part(of: motion.secondsPerRoadPattern), y: road.minY)
            road.size.width += motion.roadPattern
            Road.draw(in: place, size: road.size, look: look, isDriving: true)
            place = context
            place.translateBy(x: body.minX, y: body.minY)
            CarDrawing.car(for: car.service).draw(
                in: place, size: body.size, colors: look.palette.colors(for: car.service), palette: look.palette,
                wheelAngle: .radians(2 * .pi * part(of: motion.secondsPerWheelTurn)))
            place.scaleBy(x: CarScene.scale(look.sizes), y: CarScene.scale(look.sizes))
            if let scenery = look.scenery { CarExtras.drawWind(in: place, scenery: scenery) }
            if let helpers = car.helpers { CarExtras.drawBadge(helpers, in: place, palette: look.palette) }
        }
    }

    /// Where the road and the car are, from the top left.
    fileprivate static func frames(of car: Car, width: CGFloat, sizes: Sizes) -> (road: CGRect, body: CGRect) {
        let bottom = car.top + sizes.laneHeight
        return (
            CGRect(
                x: sizes.roadPadding, y: bottom - sizes.roadBottom - Road.height,
                width: width - 2 * sizes.roadPadding, height: Road.height),
            CGRect(
                origin: CGPoint(x: car.start, y: bottom - sizes.carBottom - sizes.car.height),
                size: sizes.car)
        )
    }
}

extension EnvironmentValues {
    /// For saved pictures, which cannot hold anything that moves.
    @Entry var isStill = false
    /// How far the wheels and roads have moved in a saved picture, to make a
    /// moving picture out of many. The wind and the land always stand still.
    @Entry var secondsDriven = 0.0
}

private struct MovingCars: NSViewRepresentable {
    var cars: [DrivingCars.Car]
    var look: Look
    var moves: Bool

    func makeNSView(context: Context) -> MovingCarsView { MovingCarsView() }

    func updateNSView(_ view: MovingCarsView, context: Context) {
        view.show(MovingCarsView.Scene(
            cars: cars, pictures: PictureMaker(
                look: look, isDark: context.environment.colorScheme == .dark,
                scale: context.environment.displayScale),
            moves: moves))
    }
}

private final class MovingCarsView: NSView {
    struct Scene: Equatable {
        var cars: [DrivingCars.Car]
        var pictures: PictureMaker
        var moves: Bool
        var width: CGFloat = 0
    }

    private var scene: Scene?
    /// The scene the layers show now.
    private var shown: Scene?
    private var lanes: [AgentLayers] = []

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ scene: Scene) {
        self.scene = scene
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard var scene, bounds.width > 0 else { return }
        scene.width = bounds.width
        guard scene != shown else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let isSameLook = shown.map {
            $0.pictures == scene.pictures && $0.width == scene.width && $0.moves == scene.moves
                && $0.cars.map(\.service) == scene.cars.map(\.service)
        } ?? false
        if !isSameLook {
            lanes.forEach { $0.remove() }
            lanes = scene.cars.map { AgentLayers($0.service, scene: scene) }
            for lane in lanes { lane.add(to: layer) }
        }
        for (lane, car) in zip(lanes, scene.cars) {
            let (road, body) = DrivingCars.frames(of: car, width: scene.width, sizes: scene.pictures.look.sizes)
            lane.road.frame = road
            lane.car.frame = body
            lane.show(helpers: car.helpers, pictures: scene.pictures)
        }
        CATransaction.commit()
        shown = scene
    }
}

/// The pictures of one lane: the road, and a car with two wheels.
@MainActor
private final class AgentLayers {
    let road = CALayer()
    let car = CALayer()
    private var badge: CALayer?
    private var helpers: String?

    init(_ service: ServiceID, scene: MovingCarsView.Scene) {
        let pictures = scene.pictures
        let look = pictures.look
        let motion = look.motion
        let drawing = CarDrawing.car(for: service)
        let size = look.sizes.car

        // One pattern longer than the lane, so that it can move by a pattern.
        let length = scene.width - 2 * look.sizes.roadPadding + motion.roadPattern
        let dashes = pictures.layer(CGRect(x: 0, y: 0, width: length, height: Road.height)) {
            Road.draw(in: $0, size: $1, look: look, isDriving: true)
        }
        road.masksToBounds = true
        road.addSublayer(dashes)

        car.addSublayer(pictures.layer(CGRect(origin: .zero, size: size)) {
            drawing.drawBody(
                in: $0, size: $1, colors: look.palette.colors(for: service), palette: look.palette)
        })
        let wheels = drawing.wheels.indices.map { index in
            pictures.layer(drawing.wheelFrame(index, size: size)) {
                drawing.drawWheel(in: $0, size: $1, palette: look.palette)
            }
        }
        wheels.forEach(car.addSublayer)
        let wind = look.scenery.map { scenery in
            CarExtras.layer(CarExtras.windFrame, pictures) { CarExtras.drawWind(in: $0, scenery: scenery) }
        }
        if let wind { car.addSublayer(wind) }

        guard scene.moves else { return }
        dashes.move("transform.translation.x", to: -motion.roadPattern, seconds: motion.secondsPerRoadPattern)
        for wheel in wheels { wheel.move("transform.rotation.z", to: 2 * .pi, seconds: motion.secondsPerWheelTurn) }
        wind?.move("transform.translation.x", to: -11, seconds: 0.35)
        car.move("transform.translation.x", to: motion.drift, seconds: motion.secondsPerDrift, andBack: true)
    }

    /// Changes only the number, so the car does not jump.
    func show(helpers: String?, pictures: PictureMaker) {
        guard helpers != self.helpers else { return }
        self.helpers = helpers
        badge?.removeFromSuperlayer()
        badge = helpers.map { text in
            CarExtras.layer(CarExtras.badgeFrame, pictures) {
                CarExtras.drawBadge(text, in: $0, palette: pictures.look.palette)
            }
        }
        if let badge { car.addSublayer(badge) }
    }

    func add(to layer: CALayer?) {
        layer?.addSublayer(road)
        layer?.addSublayer(car)
    }

    func remove() {
        road.removeFromSuperlayer()
        car.removeFromSuperlayer()
    }
}
