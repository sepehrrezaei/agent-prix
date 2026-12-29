import RaceCore
import SwiftUI

/// One agent: its name, its state in words, and its car on the road.
///
/// A driving car and its road are left out: `DrivingCars` draws those, at the
/// place that `CarPlaces` says.
struct LaneView: View {
    var agent: Agent
    var words: LaneWords
    /// From 0 to 1. The car that worked longest today is at 1.
    var progress: Double
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LaneLayout(
            progress: progress, sizes: look.sizes,
            besideWords: CarScene.rangeBesideWords(agent.state, hasBadge: badge != nil, look.sizes)
        ) {
            name
            label
            if agent.state == .working {
                Color.clear.frame(height: 0)
                Color.clear
                    .frame(width: CarScene.size(look.sizes).width, height: CarScene.size(look.sizes).height)
                    .anchorPreference(key: CarPlaces.self, value: .bounds) { [agent.id: $0] }
            } else {
                RoadView()
                CarScene(service: agent.service, state: agent.state)
            }
        }
        .frame(height: look.sizes.laneHeight)
        .background { if agent.state == .needsYou, let color = look.palette.waitingLane { Rectangle().fill(color) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.spoken)
    }

    /// How many helpers, on the car itself.
    private var badge: String? { Self.badge(agent, look) }

    static func badge(_ agent: Agent, _ look: Look) -> String? {
        guard look.scenery != nil, agent.state == .working, let count = agent.helperCount, count > 0 else { return nil }
        return "+\(count)"
    }

    private var name: some View {
        HStack(spacing: 5) {
            // Two texts, so that a long folder name leaves room for what tells
            // two lanes apart. Two long ones share the room.
            HStack(spacing: 0) {
                Text(words.project).font(look.type.project).foregroundStyle(look.palette.trackText)
                if let detail = words.detail {
                    // The end can be the number of the agent.
                    Text(" · \(detail)").foregroundStyle(look.palette.trackSecondaryText).truncationMode(.middle)
                }
            }
            Text(words.service).foregroundStyle(look.palette.trackSecondaryText)
                // A long project name gives way first.
                .layoutPriority(1)
        }
        .font(look.type.label)
        .lineLimit(1)
    }

    /// Without the helpers when their number is on the car.
    private var labelWords: String {
        if badge != nil { return reduceMotion ? agent.state.words : "" }
        return reduceMotion ? words.stillLabel : words.label ?? ""
    }

    private var label: some View {
        Text(labelWords)
            .font(isStrong ? look.type.strongLabel : look.type.label)
            .foregroundStyle(labelColor)
            .lineLimit(1)
    }

    private var isStrong: Bool {
        agent.state == .needsYou || agent.state == .outOfFuel || (agent.state == .finished && look.scenery != nil)
    }

    private var labelColor: LookColor {
        switch agent.state {
        case .needsYou: look.palette.trackText
        case .finished where look.scenery != nil: look.palette.trackText
        case .outOfFuel: look.palette.trackLowFuelText
        default: look.palette.trackSecondaryText
        }
    }
}

/// Places the name, the label, the road and the car, in this order. The car's
/// bubble or number always stands in the gap between the name and the label.
struct LaneLayout: Layout {
    var progress: Double
    var sizes: Sizes
    /// The part of the car's width that reaches up beside the words.
    var besideWords: ClosedRange<CGFloat>?

    /// Between the name and the label, and beside a bubble.
    static let gap: CGFloat = 8

    /// The left edge of a car that nothing pushes aside.
    static func carStart(progress: Double, width: CGFloat, sizes: Sizes) -> CGFloat {
        sizes.lanePadding + (width * sizes.front - sizes.lanePadding) * min(max(progress, 0), 1)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: sizes.laneHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let inner = bounds.insetBy(dx: sizes.lanePadding, dy: 0)
        let label = subviews[1].sizeThatFits(.unspecified)
        let car = subviews[3].sizeThatFits(.unspecified)
        let between = Self.gap + (besideWords.map { $0.upperBound - $0.lowerBound + Self.gap } ?? 0)
        var room = inner.width - (label.width > 0 ? label.width + between : 0)
        if let besideWords {
            // The car stays in the lane, so the name ends before the last place it can take.
            room = min(room, bounds.maxX - car.width + besideWords.lowerBound - Self.gap - inner.minX)
        }
        let name = subviews[0].sizeThatFits(ProposedViewSize(width: room, height: nil))

        let top = bounds.minY + sizes.laneTop
        subviews[0].place(at: CGPoint(x: inner.minX, y: top), proposal: ProposedViewSize(name))
        subviews[1].place(at: CGPoint(x: inner.maxX - label.width, y: top), proposal: ProposedViewSize(label))

        let roadWidth = bounds.width - 2 * sizes.roadPadding
        let road = subviews[2].sizeThatFits(ProposedViewSize(width: roadWidth, height: nil))
        subviews[2].place(
            at: CGPoint(x: bounds.minX + sizes.roadPadding, y: bounds.maxY - sizes.roadBottom - road.height),
            proposal: ProposedViewSize(width: roadWidth, height: road.height))

        var x = bounds.minX + Self.carStart(progress: progress, width: bounds.width, sizes: sizes)
        if let besideWords {
            let first = inner.minX + name.width + Self.gap - besideWords.lowerBound
            let last = inner.maxX - label.width - Self.gap - besideWords.upperBound
            x = max(min(x, last), first)
        }
        // The car's shape begins a little inside its frame, so it may stand out
        // to the left by that much, but never leaves the lane.
        x = min(max(x, bounds.minX), bounds.maxX - car.width)
        subviews[3].place(
            at: CGPoint(x: x, y: bounds.maxY - sizes.carBottom - car.height), proposal: ProposedViewSize(car))
    }
}

/// Where each driving car is on the track, with the room around it.
struct CarPlaces: PreferenceKey {
    static let defaultValue: [AgentID: Anchor<CGRect>] = [:]

    static func reduce(value: inout [AgentID: Anchor<CGRect>], nextValue: () -> [AgentID: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}
