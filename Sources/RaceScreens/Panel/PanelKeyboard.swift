import RaceCore
import SwiftUI

/// Everything in the panel that can be chosen, in the order the keys go.
enum PanelItem: Hashable {
    /// The button above the made-up race.
    case endDemo
    case details(OpenDetails)
    /// The button in the open details of a car.
    case openApp
    case moreLanes
    /// The two buttons while nothing is connected.
    case connect
    case watchDemo
    /// What is left to do, on the empty track and in the details of a tank.
    case showStep
    case showStepOf(AccountID)
    case settings

    @MainActor static func all(
        agents: [Agent], showsAllLanes: Bool, opened: OpenDetails?, tanks: [Tank], offersStart: Bool = false,
        offersStep: Bool = false, states: [ServiceID: ConnectedState] = [:], isDemo: Bool = false
    ) -> [PanelItem] {
        var items: [PanelItem] = isDemo ? [.endDemo] : []
        if offersStart { items += [.connect, .watchDemo] }
        if offersStep { items.append(.showStep) }
        for agent in TrackView.shown(agents, showsAll: showsAllLanes) {
            let details = OpenDetails.agent(agent.id)
            items.append(.details(details))
            if opened == details, CarDetails.canOpenApp(of: agent) { items.append(.openApp) }
        }
        if agents.count > TrackView.lanesAtFirst { items.append(.moreLanes) }
        for tank in tanks {
            items.append(.details(.tank(tank.id)))
            guard opened == .tank(tank.id), states[tank.account.service] == .stepLeft else { continue }
            items.append(.showStepOf(tank.id))
        }
        return items + [.settings]
    }

    /// The item to go to. The ends are joined, as with the Tab key elsewhere.
    static func next(from item: PanelItem?, in items: [PanelItem], back: Bool) -> PanelItem? {
        guard let item, let index = items.firstIndex(of: item) else { return back ? items.last : items.first }
        return items[(index + (back ? items.count - 1 : 1)) % items.count]
    }
}

/// The arrow keys and Tab go through the panel, and Space or Return chooses.
///
/// macOS reaches buttons with Tab only if the user turned that on in System
/// Settings, so the panel does not wait for it. The Escape key closes the panel,
/// see `MenuBarPanel`.
struct PanelKeyboard: ViewModifier {
    var items: [PanelItem]
    var showsAllLanes: Bool
    var scroll: ScrollViewProxy
    @FocusState private var focused: PanelItem?
    /// The mouse also moves the focus. Then the ring would only be in the way.
    @State private var showsRing = false
    /// The items before the last change.
    @State private var seen: [PanelItem] = []

    func body(content: Content) -> some View {
        content
            .environment(\.panelFocus, PanelFocus(focused: $focused, showsRing: showsRing))
            .onKeyPress(keys: [.downArrow, .upArrow, .tab, .backTab], phases: [.down, .repeat]) { press in
                go(back: press.key == .upArrow || press.key == .backTab || press.modifiers.contains(.shift))
                return .handled
            }
            .simultaneousGesture(TapGesture().onEnded { showsRing = false })
            .onAppear {
                focused = items.first
                seen = items
            }
            .onChange(of: showsAllLanes) { goToNewLanes() }
            .onChange(of: items) { old, new in
                seen = new
                guard let focused, !new.contains(focused) else { return }
                // A car left, or its details were closed. Stay close to there.
                let index = old.firstIndex(of: focused) ?? 0
                self.focused = old[..<index].last(where: new.contains) ?? new.first
            }
    }

    /// "Show more" puts lanes above itself. Without this, the next key would go
    /// past them, and the ring could be out of sight.
    private func goToNewLanes() {
        guard showsRing, focused == .moreLanes else { return }
        let next = showsAllLanes ? items.first { !seen.contains($0) } ?? .moreLanes : .moreLanes
        focused = next
        // The lanes get their place only after this change.
        Task { scroll.scrollTo(next) }
    }

    private func go(back: Bool) {
        // The first key only shows where the focus is.
        let next = showsRing || focused == nil ? PanelItem.next(from: focused, in: items, back: back) : focused
        showsRing = true
        focused = next
        if let next { scroll.scrollTo(next) }
    }
}

struct PanelFocus {
    var focused: FocusState<PanelItem?>.Binding
    var showsRing: Bool
}

extension EnvironmentValues {
    /// Nil outside the panel.
    @Entry var panelFocus: PanelFocus?
}

extension KeyEquivalent {
    /// What Tab sends together with Shift.
    static let backTab = KeyEquivalent("\u{19}")
}

extension View {
    /// Makes a button reachable with the keys of the panel.
    func panelItem(_ item: PanelItem, cornerRadius: CGFloat = 6, choose: @escaping () -> Void) -> some View {
        modifier(ChosenByKeyboard(item: item, cornerRadius: cornerRadius, choose: choose))
    }
}

private struct ChosenByKeyboard: ViewModifier {
    var item: PanelItem
    var cornerRadius: CGFloat
    var choose: () -> Void
    @Environment(\.panelFocus) private var focus

    func body(content: Content) -> some View {
        if let focus {
            content
                .focusable()
                .focused(focus.focused, equals: item)
                .focusEffectDisabled()
                .onKeyPress(keys: [.space, .return], phases: .down) { _ in
                    choose()
                    return .handled
                }
                .overlay {
                    if focus.showsRing, focus.focused.wrappedValue == item {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .id(item)
        } else {
            content
        }
    }
}
