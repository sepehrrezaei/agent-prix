import RaceCore
import SwiftUI

/// What opens from the menu bar: the track, what is left, and Settings.
public struct PanelView: View {
    private let engine: RaceEngine
    private let settings: SettingsStore
    private let maxHeight: CGFloat
    private let isDemo: Bool
    private let start: PanelStart?
    private let openApp: (HostApp) -> Void
    private let openSettings: () -> Void
    private let connect: () -> Void
    private let watchDemo: () -> Void
    private let endDemo: () -> Void
    private let showStep: () -> Void
    // They last as long as the panel is open.
    @State private var order = LaneOrder()
    @State private var showsAllLanes = false
    @State private var isPointerOnLanes = false
    @State private var opened: OpenDetails?
    private var look: Look { Look(settings.settings) }
    /// The Settings button has some room of its own around its text. The scrolling
    /// part would cut it off, so the panel takes it from its own edge.
    private static let buttonMargin: CGFloat = 6
    private var bottomPadding: CGFloat {
        look.sizes.panelPadding - (look.scenery == nil ? Self.buttonMargin : 0)
    }

    /// - Parameters:
    ///   - maxHeight: The room on the screen. More content than that scrolls.
    ///   - isDemo: Says that all of it is made up, with a button to end it.
    ///   - start: What to say while nothing is connected. Nil in a demo.
    public init(
        engine: RaceEngine, settings: SettingsStore, maxHeight: CGFloat = .infinity, isDemo: Bool = false,
        start: PanelStart? = nil, openApp: @escaping (HostApp) -> Void = { _ in },
        openSettings: @escaping () -> Void = {}, connect: @escaping () -> Void = {},
        watchDemo: @escaping () -> Void = {}, endDemo: @escaping () -> Void = {},
        showStep: @escaping () -> Void = {}
    ) {
        self.init(
            engine: engine, settings: settings, maxHeight: maxHeight, isDemo: isDemo, start: start, opened: nil,
            openApp: openApp, openSettings: openSettings, connect: connect, watchDemo: watchDemo, endDemo: endDemo,
            showStep: showStep)
    }

    init(
        engine: RaceEngine, settings: SettingsStore, maxHeight: CGFloat = .infinity, isDemo: Bool = false,
        start: PanelStart? = nil, opened: OpenDetails?, openApp: @escaping (HostApp) -> Void = { _ in },
        openSettings: @escaping () -> Void = {}, connect: @escaping () -> Void = {},
        watchDemo: @escaping () -> Void = {}, endDemo: @escaping () -> Void = {},
        showStep: @escaping () -> Void = {}
    ) {
        self.engine = engine
        self.settings = settings
        self.maxHeight = maxHeight
        self.openApp = openApp
        self.openSettings = openSettings
        self.isDemo = isDemo
        self.start = start
        self.connect = connect
        self.watchDemo = watchDemo
        self.endDemo = endDemo
        self.showStep = showStep
        _opened = State(initialValue: opened)
    }

    private var updatedOrder: LaneOrder {
        var order = order
        order.update(with: engine.snapshot.agents, keepsPlaces: isPointerOnLanes)
        return order
    }

    private var content: PanelContent {
        PanelContent(
            engine.snapshot, start: start, hidden: settings.settings.hiddenServices,
            awaitingEvents: engine.awaitingEvents)
    }

    private var items: [PanelItem] {
        let content = content
        return PanelItem.all(
            agents: updatedOrder.agents, showsAllLanes: showsAllLanes, opened: opened, tanks: content.tanks,
            offersStart: content.offersStart, offersStep: content.offersStep, states: content.states, isDemo: isDemo)
    }

    public var body: some View {
        let content = content
        // Refuel times pass even when no news arrives.
        return TimelineView(.everyMinute) { timeline in
            ScrollViewReader { scroll in
                GrowingScroll(maxHeight: maxHeight - look.sizes.panelPadding - bottomPadding) {
                    VStack(spacing: look.sizes.panelPadding) {
                        if isDemo { DemoNote(end: endDemo) }
                        if let scenery = look.scenery { top(scenery) }
                        TrackView(
                            agents: updatedOrder.agents, now: max(timeline.date, Date()), showsAll: $showsAllLanes,
                            opened: $opened, content: content, openApp: openApp, connect: connect,
                            watchDemo: watchDemo, showStep: showStep)
                            .onHover { isPointerOnLanes = $0 }
                        if let scenery = look.scenery { KerbView(scenery: scenery) }
                        if let text = content.limitsText {
                            Text(text)
                                .font(look.type.body)
                                .foregroundStyle(look.palette.secondaryText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, look.sizes.cardPadding)
                                .frame(maxWidth: .infinity, minHeight: look.sizes.laneHeight)
                        }
                        if !content.tanks.isEmpty {
                            TankList(
                                tanks: content.tanks,
                                rules: FuelRules(lowPercent: settings.settings.lowFuelPercent),
                                // Not the timeline's time, which is the start of the minute.
                                words: TankWords(now: max(timeline.date, Date())),
                                states: content.states, showStep: showStep, opened: $opened)
                        }
                        if look.scenery == nil {
                            QuietButton("Settings…", item: .settings, action: openSettings)
                                .padding(.top, -Self.buttonMargin)
                        }
                    }
                }
                .modifier(PanelKeyboard(items: items, showsAllLanes: showsAllLanes, scroll: scroll))
            }
        }
        .padding([.top, .horizontal], look.sizes.panelPadding)
        .padding(.bottom, bottomPadding)
        .frame(width: look.sizes.panelWidth)
        .background(look.palette.panel, in: .rect(cornerRadius: look.sizes.panelCornerRadius))
        // Paint goes up to the edge.
        .clipShape(.rect(cornerRadius: look.scenery == nil ? 0 : look.sizes.panelCornerRadius))
        .environment(\.look, look)
        .modifier(ChosenTrack(colorScheme: look.scenery == nil ? nil : settings.settings.track.colorScheme))
        .onChange(of: updatedOrder, initial: true) { order = $1 }
        .task { await start?.look() }
    }

    private func top(_ scenery: Scenery) -> some View {
        VStack(spacing: 0) {
            SkyView(scenery: scenery, isDriving: engine.snapshot.agents.contains { $0.state == .working })
                .overlay(alignment: .topTrailing) {
                    SettingsIconButton(action: openSettings).padding(8)
                }
            KerbView(scenery: scenery)
        }
        // The keys go to Settings last, and so does VoiceOver.
        .accessibilitySortPriority(-1)
    }
}

/// So that nobody takes the made-up race for their own.
private struct DemoNote: View {
    var end: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("This is a demo").font(look.type.strong).foregroundStyle(look.palette.text)
                Text("The cars and limits are made up.")
                    .font(look.type.small).foregroundStyle(look.palette.secondaryText)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("End demo", action: end)
                .buttonStyle(SetupButtonStyle(isSmall: true))
                .panelItem(.endDemo, cornerRadius: 8, choose: end)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, look.sizes.cardPadding)
        .background(look.palette.card, in: .rect(cornerRadius: look.sizes.cardCornerRadius))
    }
}

/// Day or night for the whole panel, whatever the Mac uses.
private struct ChosenTrack: ViewModifier {
    var colorScheme: ColorScheme?
    @Environment(\.colorScheme) private var macColorScheme

    func body(content: Content) -> some View {
        content.environment(\.colorScheme, colorScheme ?? macColorScheme)
    }
}

/// Settings, as an icon on the painted sky.
private struct SettingsIconButton: View {
    var action: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        Button(action: action) {
            Canvas { [look] context, _ in
                let color = GraphicsContext.Shading.style(look.palette.carHelmet)
                context.stroke(Path {
                    $0.move(8, 12); $0.line(17, 12); $0.move(22, 12); $0.line(24, 12)
                    $0.move(8, 20); $0.line(10, 20); $0.move(15, 20); $0.line(24, 20)
                    $0.addEllipse(in: CGRect(x: 17, y: 9.5, width: 5, height: 5))
                    $0.addEllipse(in: CGRect(x: 10, y: 17.5, width: 5, height: 5))
                }, with: color, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
            }
            .frame(width: 32, height: 32)
            .background(look.palette.carWindow.opacity(0.8), in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panelItem(.settings, cornerRadius: 9, choose: action)
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}
