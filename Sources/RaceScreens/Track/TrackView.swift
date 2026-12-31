import RaceCore
import SwiftUI

/// All lanes. More than six are behind a button.
struct TrackView: View {
    static let lanesAtFirst = 6

    var agents: [Agent]
    var now: Date
    @Binding var showsAll: Bool
    @Binding var opened: OpenDetails?
    /// What to say without cars.
    var content: PanelContent
    var openApp: (HostApp) -> Void
    var connect: () -> Void
    var watchDemo: () -> Void
    var showStep: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: 0) {
            if agents.isEmpty && content.detected.isEmpty {
                empty
            } else {
                if !agents.isEmpty { lanes }
                if agents.count > Self.lanesAtFirst { moreButton }
                ForEach(content.detected, id: \.self) { service in
                    HStack(spacing: 12) {
                        CarView(service: service, size: CGSize(width: 58, height: 25))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(service.displayName).font(look.type.strong).foregroundStyle(look.palette.trackText)
                            Text("Process detected. Activity unknown.")
                                .font(look.type.small).foregroundStyle(look.palette.trackSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, look.sizes.cardPadding)
                    .frame(minHeight: look.sizes.laneHeight)
                    .overlay(alignment: .top) {
                        if look.scenery == nil, !agents.isEmpty || service != content.detected.first { separator }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(look.palette.track, in: .rect(cornerRadius: look.sizes.cardCornerRadius))
        .clipShape(.rect(cornerRadius: look.sizes.cardCornerRadius))
    }

    private var shown: ArraySlice<Agent> { Self.shown(agents, showsAll: showsAll) }

    static func shown(_ agents: [Agent], showsAll: Bool) -> ArraySlice<Agent> {
        showsAll ? agents[...] : agents.prefix(lanesAtFirst)
    }

    private var lanes: some View {
        let longest = agents.map { $0.workedToday.total(at: now) }.max() ?? 0
        func progress(_ agent: Agent) -> Double {
            longest > 0 ? agent.workedToday.total(at: now) / longest : 0
        }
        return VStack(spacing: 0) {
            ForEach(shown) { agent in
                let details = OpenDetails.agent(agent.id)
                OpensDetails(details: details, opened: $opened) {
                    LaneView(agent: agent, words: LaneWords(agent, among: agents), progress: progress(agent))
                }
                .modifier(LitUnderPointer())
                .overlay(alignment: .top) { if agent.id != shown.first?.id, look.scenery == nil { separator } }
                if opened == details { CarDetails(agent: agent, now: now, openApp: openApp) }
            }
        }
        // One view for all cars. Open details move the lanes below them.
        .overlayPreferenceValue(CarPlaces.self) { places in
            GeometryReader { track in
                DrivingCars(cars: shown.filter { $0.state == .working }.compactMap { agent in
                    guard let place = places[agent.id] else { return nil }
                    return DrivingCars.Car(
                        service: agent.service,
                        top: track[place].maxY + look.sizes.carBottom - look.sizes.laneHeight,
                        start: track[place].minX, helpers: LaneView.badge(agent, look))
                })
            }
            .allowsHitTesting(false)
        }
    }

    private var separator: some View {
        Rectangle().fill(look.palette.line).frame(height: 1)
    }

    private var empty: some View {
        let isPainted = look.scenery != nil
        return VStack(spacing: isPainted ? 18 : 0) {
            VStack(spacing: 2) {
                Text(content.title).font(look.type.quietTrack).foregroundStyle(look.palette.trackText)
                Text(content.text)
                    .font(look.type.body).foregroundStyle(look.palette.trackSecondaryText)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if content.offersStart { startButtons.padding(.top, isPainted ? 0 : 16) }
            if content.offersStep {
                Button("Show me how", action: showStep)
                    .buttonStyle(SetupButtonStyle(isMain: true, isSmall: true))
                    .panelItem(.showStep, cornerRadius: 8, choose: showStep)
                    .padding(.top, isPainted ? 0 : 16)
            }
            if isPainted {
                HStack(spacing: 18) { ForEach(ServiceID.agentServices, id: \.self) { CarView(service: $0) } }
                    .opacity(0.85)
            }
        }
        .padding(.top, isPainted ? 22 : 26)
        .padding(.bottom, isPainted ? 14 : 26)
        .padding(.horizontal, look.sizes.cardPadding)
    }

    private var startButtons: some View {
        HStack(spacing: 8) {
            Button("Connect my agents", action: connect)
                .buttonStyle(SetupButtonStyle(isMain: true, isSmall: true))
                .panelItem(.connect, cornerRadius: 8, choose: connect)
            Button("Watch a demo race", action: watchDemo)
                .buttonStyle(SetupButtonStyle(isSmall: true))
                .panelItem(.watchDemo, cornerRadius: 8, choose: watchDemo)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        // Both fit beside each other only with a little less space around them.
        .padding(.horizontal, -6)
    }

    private var moreButton: some View {
        QuietButton(showsAll ? "Show less" : "Show \(agents.count - Self.lanesAtFirst) more", item: .moreLanes) {
            showsAll.toggle()
        }
        .background(look.palette.carDetails)
        .overlay(alignment: .top) { if look.scenery == nil { separator } }
    }
}

/// Shows that a lane can be clicked.
private struct LitUnderPointer: ViewModifier {
    @State private var isUnderPointer = false
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content
            .background { if isUnderPointer { Rectangle().fill(look.palette.trackText).opacity(0.05) } }
            .onHover { isUnderPointer = $0 }
    }
}

/// A button in grey words, over the whole width.
struct QuietButton: View {
    private let title: String
    private let item: PanelItem
    private let action: () -> Void
    @Environment(\.look) private var look

    init(_ title: String, item: PanelItem, action: @escaping () -> Void) {
        self.title = title
        self.item = item
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(look.type.body)
                .foregroundStyle(look.scenery == nil ? look.palette.secondaryText : look.palette.text)
                .frame(maxWidth: .infinity, minHeight: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panelItem(item, choose: action)
    }
}
