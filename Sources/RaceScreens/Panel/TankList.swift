import RaceCore
import SwiftUI

/// One row per account, with its 5-hour and its weekly limit side by side.
struct TankList: View {
    var tanks: [Tank]
    var rules: FuelRules
    var words: TankWords
    /// Of the services that are connected.
    var states: [ServiceID: ConnectedState] = [:]
    var showStep: () -> Void = {}
    @Binding var opened: OpenDetails?
    @Environment(\.look) private var look

    private var isPainted: Bool { look.scenery != nil }

    var body: some View {
        VStack(spacing: 0) {
            TankColumns {
                Text(isPainted ? "" : "Left")
            } amounts: {
                TwoLimits { Text(isPainted ? "5-hour left" : "5-hour") } weekly: { Text(isPainted ? "Weekly left" : "Weekly") }
            }
            .padding(.horizontal, look.sizes.cardPadding)
            .font(look.type.small)
            .foregroundStyle(look.palette.secondaryText)
            .padding(.top, 10)
            .padding(.bottom, 2)
            // Each row says these words itself.
            .accessibilityHidden(true)

            ForEach(tanks) { tank in
                let details = OpenDetails.tank(tank.id)
                let state = states[tank.account.service]
                OpensDetails(details: details, opened: $opened) {
                    TankRow(tank: tank, reading: rules.reading(of: tank, at: words.now), words: words, state: state)
                }
                .padding(.horizontal, look.sizes.cardPadding)
                if opened == details {
                    TankDetails(tank: tank, rules: rules, words: words, state: state, showStep: showStep)
                        .padding(.horizontal, isPainted ? 0 : look.sizes.cardPadding)
                }
            }
        }
        .padding(.bottom, isPainted ? 10 : 6)
        .background(look.palette.card, in: .rect(cornerRadius: look.sizes.cardCornerRadius))
    }
}

private struct TankRow: View {
    var tank: Tank
    var reading: TankReading
    var words: TankWords
    /// Nil when it is not connected, or in a demo.
    var state: ConnectedState?
    @Environment(\.look) private var look

    var body: some View {
        TankColumns {
            name
        } amounts: {
            VStack(alignment: .leading, spacing: look.sizes.barSpacing) {
                amounts
                if let credits = words.credits(tank) {
                    Text(credits).font(look.type.small).foregroundStyle(look.palette.secondaryText)
                }
            }
        }
        .font(look.type.body)
        .foregroundStyle(look.palette.text)
        .padding(.vertical, 6)
        .frame(minHeight: look.sizes.tankRowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.row(tank, reading, state))
    }

    private var isPainted: Bool { look.scenery != nil }

    private var name: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(words.name(tank)).font(look.type.tankName)
            if let account = words.accountName(tank) {
                Text(account).font(look.type.small).foregroundStyle(look.palette.secondaryText)
            }
            if let state = words.state(state) {
                Text(state)
                    .font(look.type.small)
                    .foregroundStyle(look.palette.secondaryText)
                    .minimumScaleFactor(0.85)
            }
        }
        .lineLimit(1)
    }

    @ViewBuilder private var amounts: some View {
        switch reading {
        case .otherLimits(let limit):
            Text(words.otherLimits).font(look.type.small)
            cell(limit)
        case .limits(let fiveHour, let weekly):
            TwoLimits {
                if let fiveHour { cell(fiveHour) }
            } weekly: {
                if let weekly { cell(weekly) }
            }
        case .unknown:
            Text(state == nil ? words.unknown : words.notKnownYet).font(look.type.number)
            HatchedBar().frame(height: look.sizes.barHeight)
        case .payPerUse:
            Text(words.payPerUse).font(look.type.number)
        case .noLimit:
            Text(words.noLimit).font(look.type.number)
            if isPainted {
                let colors = look.palette.colors(for: tank.account.service)
                Stripes(first: colors.main, second: colors.shade, firstWidth: 10, secondWidth: 10)
                    .clipShape(.capsule)
                    .frame(height: look.sizes.barHeight)
            }
        }
    }

    private func cell(_ reading: LimitReading) -> some View {
        LimitCell(reading: reading, color: look.palette.colors(for: tank.account.service).main, words: words)
    }
}

/// How much is left of one limit, and a bar.
private struct LimitCell: View {
    var reading: LimitReading
    var color: LookColor
    var words: TankWords
    @Environment(\.look) private var look


    var body: some View {
        VStack(alignment: .leading, spacing: look.sizes.barSpacing) {
            // The time goes below the number when both do not fit in one line.
            OneLineIfItFits(spacing: 4) { amount }
            LimitBar(reading: reading, color: color).frame(height: look.sizes.barHeight)
        }
    }

    @ViewBuilder private var amount: some View {
        Text(words.amount(reading))
            .font(reading.isLow ? look.type.lowNumber : look.type.number)
            .foregroundStyle(reading.isLow ? look.palette.lowFuelText : look.palette.text)
            .fixedSize()
        if let refuel = words.refuel(reading) {
            Text(refuel).font(look.type.small).foregroundStyle(look.palette.secondaryText).fixedSize()
        }
    }
}

/// Its texts side by side, or below each other when they are too wide. Each text is
/// there only once, unlike with `ViewThatFits`, see `GrowingScroll`.
private struct OneLineIfItFits: Layout {
    var spacing: CGFloat

    private struct Line {
        var size = CGSize.zero
        /// From the top to the first baseline of the line.
        var baseline: CGFloat = 0
    }

    private func line(_ subviews: Subviews) -> Line {
        let texts = subviews.map { $0.dimensions(in: .unspecified) }
        let baseline = texts.map { $0[VerticalAlignment.firstTextBaseline] }.max() ?? 0
        let below = texts.map { $0.height - $0[VerticalAlignment.firstTextBaseline] }.max() ?? 0
        let width = texts.map(\.width).reduce(0, +) + spacing * CGFloat(max(texts.count - 1, 0))
        return Line(size: CGSize(width: width, height: baseline + below), baseline: baseline)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let line = self.line(subviews)
        if line.size.width <= proposal.width ?? .infinity { return line.size }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let line = self.line(subviews)
        // As wide as the line only if `sizeThatFits` chose the line.
        let isLine = bounds.width >= line.size.width - 0.5
        var place = bounds.origin
        for text in subviews {
            let size = text.dimensions(in: .unspecified)
            if isLine {
                let top = bounds.minY + line.baseline - size[VerticalAlignment.firstTextBaseline]
                text.place(at: CGPoint(x: place.x, y: top), proposal: .unspecified)
                place.x += size.width + spacing
            } else {
                text.place(at: place, proposal: .unspecified)
                place.y += size.height
            }
        }
    }
}

private extension LimitReading {
    var isLow: Bool { status == .low || status == .empty }
}

/// What is left of one limit. It takes the height that it gets.
struct LimitBar: View {
    var reading: LimitReading
    /// While there is enough.
    var color: LookColor

    var body: some View {
        switch reading.level {
        case .unknown: HatchedBar()
        case .left(let fuel): FuelBar(fuel: fuel, color: color, isLow: reading.isLow)
        }
    }
}

private struct FuelBar: View {
    var fuel: FuelLeft
    var color: LookColor
    var isLow: Bool
    @Environment(\.look) private var look

    var body: some View {
        Capsule()
            .fill(look.palette.gauge)
            .overlay(alignment: .leading) {
                GeometryReader { bar in
                    fill.clipShape(.capsule).frame(width: bar.size.width * fuel.fraction)
                }
            }
            .clipShape(.capsule)
    }

    @ViewBuilder private var fill: some View {
        if isLow, let stripe = look.palette.lowFuelStripe {
            Stripes(first: look.palette.lowFuel, second: stripe, firstWidth: 8, secondWidth: 4.5, leans: true)
        } else {
            Rectangle().fill(isLow ? look.palette.lowFuel : color)
        }
    }
}

/// Nobody knows how much is left. Not an empty bar, which would say "Empty".
private struct HatchedBar: View {
    @Environment(\.look) private var look

    var body: some View {
        let isPainted = look.scenery != nil
        Stripes(
            first: look.palette.gauge, firstWidth: isPainted ? 7 : 4, secondWidth: isPainted ? 6 : 4, leans: isPainted)
            .clipShape(.capsule)
    }
}

/// The name, and beside it everything about the fuel.
private struct TankColumns<Name: View, Amounts: View>: View {
    @ViewBuilder var name: Name
    @ViewBuilder var amounts: Amounts
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: look.sizes.columnSpacing) {
            name.frame(width: look.sizes.tankNameWidth, alignment: .leading)
            amounts.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Two places of the same width. One keeps its width when it is empty.
private struct TwoLimits<FiveHour: View, Weekly: View>: View {
    @ViewBuilder var fiveHour: FiveHour
    @ViewBuilder var weekly: Weekly
    @Environment(\.look) private var look

    var body: some View {
        HStack(alignment: .top, spacing: look.sizes.columnSpacing) {
            ZStack(alignment: .leading) { Color.clear.frame(height: 0); fiveHour }
            ZStack(alignment: .leading) { Color.clear.frame(height: 0); weekly }
        }
    }
}
