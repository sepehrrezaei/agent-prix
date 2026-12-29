import RaceCore
import SwiftUI

/// Every limit of one account, and how old the numbers are.
struct TankDetails: View {
    var tank: Tank
    var rules: FuelRules
    var words: TankWords
    var state: ConnectedState?
    var showStep: () -> Void = {}
    @Environment(\.look) private var look

    var body: some View {
        let isPainted = look.scenery != nil
        return VStack(alignment: .leading, spacing: isPainted ? 14 : 7) {
            if state == .stepLeft {
                Text("It is connected, but one step is left before its cars can appear.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Show me how", action: showStep)
                    .buttonStyle(SetupButtonStyle(isMain: true, isSmall: true))
                    .panelItem(.showStepOf(tank.id), cornerRadius: 8, choose: showStep)
            }
            if case .limits(let limits) = tank.fuel, !limits.isEmpty {
                if look.scenery == nil { table(limits) } else { bars(limits) }
            } else {
                Text(words.withoutLimits(tank, state)).fixedSize(horizontal: false, vertical: true)
            }
            if let updated = words.updated(tank) { quiet(updated) }
        }
        .font(look.type.body)
        .foregroundStyle(look.palette.text)
        .padding(.vertical, 12)
        .padding(.horizontal, isPainted ? look.sizes.cardPadding : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.palette.tankDetails, in: .rect(cornerRadius: isPainted ? 0 : 9))
        .padding(.top, isPainted ? 4 : 2)
        .padding(.bottom, isPainted ? 4 : 10)
    }

    /// A large bar for each limit.
    private func bars(_ limits: [Limit]) -> some View {
        ForEach(Array(limits.enumerated()), id: \.offset) { _, limit in
            let reading = rules.reading(of: limit, at: words.now)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(words.longName(limit)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(words.amountLeft(reading)).font(look.type.number).fixedSize()
                }
                LimitBar(reading: reading, color: look.palette.colors(for: tank.account.service).main)
                    .frame(height: 14)
                if let time = words.refuelTime(reading) { quiet("Refuels \(time)") }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(words.limit(limit, reading))
        }
    }

    private func table(_ limits: [Limit]) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 7) {
            GridRow {
                quiet("Limit").frame(maxWidth: .infinity, alignment: .leading)
                quiet("Left").gridColumnAlignment(.trailing)
                quiet("Refuels").gridColumnAlignment(.trailing)
            }
            // Each row says these words itself.
            .accessibilityHidden(true)
            // Two limits can have the same name.
            ForEach(Array(limits.enumerated()), id: \.offset) { _, limit in
                let reading = rules.reading(of: limit, at: words.now)
                GridRow {
                    Text(words.name(limit)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(words.limit(limit, reading))
                    Text(words.amount(reading)).fixedSize().accessibilityHidden(true)
                    Text(words.refuelTime(reading) ?? "").fixedSize().accessibilityHidden(true)
                }
            }
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(look.type.small).foregroundStyle(look.palette.secondaryText)
    }
}
