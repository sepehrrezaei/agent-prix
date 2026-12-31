import RaceCore
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case general = "General"
    case teams = "Teams"
    case fuel = "Fuel and alerts"
    case local = "Local models"
}

struct SettingsView: View {
    static let size = CGSize(width: 720, height: 560)

    var settings: SettingsStore
    var setup: SetupModel
    /// Nil in a demo, which then does not show the switch.
    var login: LoginItemModel?
    /// See `SettingsWindow`.
    var connect: ([ServiceID]) -> Void
    var notificationsAreOff: () async -> Bool
    var localServers: LocalServerInfo
    @State var showsNotificationsAreOff = false
    @State var page = SettingsPage.general
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 16) {
                Text(page.rawValue).font(look.type.heading).accessibilityAddTraits(.isHeader)
                switch page {
                case .general: GeneralPage(settings: settings, login: login)
                case .teams:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            TeamsPage(settings: settings, setup: setup, connect: connect)
                        }
                    }
                case .fuel: FuelPage(settings: settings, notificationsAreOff: showsNotificationsAreOff)
                case .local: LocalModelsPage(settings: settings, info: localServers)
                }
                Spacer(minLength: 0)
            }
            .padding(.init(top: 20, leading: 22, bottom: 24, trailing: 22))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .font(look.type.body)
        .foregroundStyle(look.palette.text)
        .background(look.palette.panel)
        .ignoresSafeArea()
        .task {
            showsNotificationsAreOff = await notificationsAreOff()
            await setup.look()
        }
        // Much can change elsewhere: System Settings, Codex, the connect window.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { change in
            // Our panel, a sheet and a file window change nothing by opening.
            guard let window = change.object as? NSWindow, !(window is NSPanel), !window.isSheet else { return }
            login?.look()
            Task {
                showsNotificationsAreOff = await notificationsAreOff()
                await setup.look()
            }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 2) {
            ForEach(SettingsPage.allCases, id: \.self) { item in
                Button { page = item } label: {
                    Text(item.rawValue)
                        .font(item == page ? look.type.strong : look.type.body)
                        .foregroundStyle(item == page ? look.palette.buttonText : look.palette.text)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            if item == page { RoundedRectangle(cornerRadius: 8).fill(look.palette.button) }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == page ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        // Below the window's buttons.
        .padding(.init(top: 44, leading: 10, bottom: 14, trailing: 10))
        .frame(width: 176)
        .background(look.palette.sidebar)
    }
}

// MARK: Pages

private struct GeneralPage: View {
    @Bindable var settings: SettingsStore
    var login: LoginItemModel?

    var body: some View {
        HStack(spacing: 14) {
            LookCard("Calm", "Plain, follows light and dark", choice: .calm, chosen: $settings.settings.look)
            LookCard("Colourful", "A painted track in team colours", choice: .colourful, chosen: $settings.settings.look)
        }
        SettingsCard {
            if settings.settings.look == .colourful {
                SettingsRow("Track", note: "Only in the colourful look") {
                    Picker("Track", selection: $settings.settings.track) {
                        Text("Follow Mac").tag(TrackChoice.followMac)
                        Text("Day").tag(TrackChoice.day)
                        Text("Night").tag(TrackChoice.night)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsLine()
            }
            SettingsRow("Show in menu bar", note: "When it is hidden, open the app again to get back here") {
                SettingsSwitch("Show in menu bar", isOn: $settings.settings.showsInMenuBar)
            }
            SettingsLine()
            SettingsRow("Keep parked cars for", note: "Then they leave the track") {
                Picker("Keep parked cars for", selection: $settings.settings.parkedCarMinutes) {
                    Text("5 min").tag(5)
                    Text("15 min").tag(15)
                    Text("1 hour").tag(60)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if let login {
                SettingsLine()
                LoginRow(login: login)
            }
        }
    }
}

private struct LoginRow: View {
    @Bindable var login: LoginItemModel

    var body: some View {
        SettingsRow("Open at login", note: login.note) {
            SettingsSwitch("Open at login", isOn: $login.isOn)
        }
    }
}

/// One look with a small picture of it.
private struct LookCard: View {
    private let title: String
    private let note: String
    private let choice: LookChoice
    @Binding private var chosen: LookChoice
    @Environment(\.look) private var look

    init(_ title: String, _ note: String, choice: LookChoice, chosen: Binding<LookChoice>) {
        self.title = title
        self.note = note
        self.choice = choice
        _chosen = chosen
    }

    var body: some View {
        Button { chosen = choice } label: {
            VStack(alignment: .leading, spacing: 8) {
                picture.frame(maxWidth: .infinity).frame(height: 92).clipShape(.rect(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(look.type.strong)
                    SettingsNote(note)
                }
                .padding(.init(top: 0, leading: 4, bottom: 2, trailing: 4))
            }
            .padding(11)
            .background(look.palette.card, in: .rect(cornerRadius: 12))
            .overlay {
                if chosen == choice {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(look.palette.button, lineWidth: 3)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Without `accessibilityElement`, which would take the press away.
        .accessibilityLabel("\(title) look. \(note)")
        .accessibilityAddTraits(chosen == choice ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var picture: some View {
        switch choice {
        case .calm:
            VStack(spacing: 0) {
                lane(.claudeCode, width: 64, start: 84)
                lane(.codex, width: 64, start: 30)
            }
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity)
            .background(look.palette.panel)
        case .colourful:
            let painted = Look.colourful
            VStack(spacing: 0) {
                if let scenery = painted.scenery { KerbView(scenery: scenery) }
                VStack(spacing: 4) {
                    lane(.claudeCode, width: 74, start: 14, hasRoad: false)
                    lane(.codex, width: 74, start: 84, hasRoad: false)
                }
                .frame(maxHeight: .infinity)
            }
            .background(painted.palette.track)
            .environment(\.look, painted)
        }
    }

    private func lane(_ service: ServiceID, width: CGFloat, start: CGFloat, hasRoad: Bool = true) -> some View {
        CarView(service: service, size: CGSize(width: width, height: width * 0.427))
            .padding(.leading, start)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { if hasRoad { RoadView() } }
            .padding(.bottom, hasRoad ? 5 : 0)
    }
}

/// The four colours a service can have.
private struct TeamColors: View {
    var name: String
    /// For a service whose own colour is none of the four: the way back to it.
    var ownColor: (name: String, color: LookColor)?
    @Binding var chosen: TeamColor?
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 10) {
            if let ownColor { choice(nil, ownColor.name, ownColor.color) }
            ForEach(TeamColor.allCases, id: \.self) { choice($0, $0.name, Look.colors($0).main) }
        }
    }

    private func choice(_ team: TeamColor?, _ colorName: String, _ color: LookColor) -> some View {
        Button { chosen = team } label: {
            Circle()
                .fill(color)
                .overlay {
                    if chosen == team {
                        Circle().strokeBorder(look.palette.text, lineWidth: 3)
                    } else {
                        Circle().strokeBorder(.black.opacity(0.2))
                    }
                }
                .frame(width: 24, height: 24)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(colorName)
        .accessibilityLabel("\(colorName) for \(name)")
        .accessibilityAddTraits(chosen == team ? .isSelected : [])
    }
}

private extension TeamColor {
    var name: String {
        switch self {
        case .orange: "Orange"
        case .teal: "Teal"
        case .blue: "Blue"
        case .pink: "Pink"
        }
    }
}

private struct TeamsPage: View {
    @Bindable var settings: SettingsStore
    var setup: SetupModel
    /// See `SettingsWindow`.
    var connect: ([ServiceID]) -> Void
    @State private var asksToRemove = false
    @State private var restore: RestoreModel?
    @State private var showsHow = false
    @Environment(\.look) private var look

    var body: some View {
        Text(isColourful ? "Each service has its own car shape, so you can tell them apart in any colour."
            : "Each service has its own car shape.")
            .foregroundStyle(look.palette.secondaryText)
        Text("The switch shows or hides a connected agent in the panel. It does not connect or remove anything.")
            .foregroundStyle(look.palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        SettingsCard {
            ForEach(setup.rows) { row in
                if row.id != setup.rows.first?.id { SettingsLine() }
                team(row)
            }
            // They need no connection, so they are not among the others.
            if isColourful, !settings.settings.localServers.isEmpty {
                if !setup.rows.isEmpty { SettingsLine() }
                localTeam
            }
        }
        SettingsCard {
            SettingsRow("Remove connections", note: removalNote) {
                Button("Remove…") { asksToRemove = true }
                    .buttonStyle(SetupButtonStyle())
                    .disabled(!setup.canRemove)
            }
            SettingsLine()
            SettingsRow("Restore from backup", note: "Puts whole settings files back, from a backup of this app") {
                Button("Restore…") { restore = setup.makeRestore() }
                    .buttonStyle(SetupButtonStyle())
            }
        }
        .confirmationDialog("Remove all connections?", isPresented: $asksToRemove) {
            Button("Remove", role: .destructive) { Task { await setup.removeAll() } }
        } message: {
            Text("The app takes its own lines out of every settings file, and the approvals that Codex saved for "
                + "them. Your own settings stay, also those that you changed since then. "
                + "Your agents go on, but new ones no longer appear on the track.")
        }
        .sheet(item: $restore) {
            // It hangs below the title bar of this window.
            RestoreSheet(
                model: $0, setup: setup, maxHeight: SetupWindow.roomOnScreen - 60, connect: connect)
        }
        if setup.hasOldCopies { OldCopiesCard(setup: setup) }
    }

    private var isColourful: Bool { settings.settings.look == .colourful }

    private var removalNote: String {
        switch setup.removal {
        case nil: "Takes out only what this app added to the agents’ settings files"
        case .running: "Removing…"
        case .done: "Removed"
        case .failed: "Not everything could be removed. See above"
        }
    }

    private func car(_ service: ServiceID) -> some View {
        CarView(service: service, size: CGSize(width: 58, height: 25))
            // The car as it looks in the panel.
            .environment(\.look, Look(settings.settings))
    }

    /// One colour for all local models.
    private var localTeam: some View {
        let name = "Local models"
        return HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 12) {
                    car(.localModel)
                    Text(name).font(look.type.strong)
                }
                SettingsNote("One colour for all servers")
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            TeamColors(
                name: name, ownColor: ("Grey", Look.colourful.palette.colors(for: .localModel).main),
                chosen: Binding {
                    settings.settings.teamColors[.localModel]
                } set: { settings.settings.teamColors[.localModel] = $0 })
            .fixedSize()
        }
        .modifier(SettingsRowFrame())
    }

    private func team(_ row: SetupModel.Row) -> some View {
        let name = row.setup.service.displayName
        return HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 12) {
                    car(row.id)
                    Text(name).font(look.type.strong)
                }
                SettingsNote(row.connectionWords)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                switch row.status {
                case .notConnected:
                    Button("Connect…") { connect([row.id]) }
                        .buttonStyle(SetupButtonStyle())
                        .accessibilityLabel("Connect \(name)")
                case .needsApproval:
                    Button("Show how") { showsHow = true }
                        .buttonStyle(SetupButtonStyle())
                        .popover(isPresented: $showsHow) {
                            ApprovalSteps().frame(width: 340, alignment: .leading).padding(16)
                        }
                default:
                    if isColourful {
                        TeamColors(name: name, chosen: Binding {
                            Look.teamColor(of: row.id, settings.settings)
                        } set: { settings.settings.teamColors[row.id] = $0 })
                    }
                }
                SettingsSwitch("Show \(name)", isOn: Binding {
                    row.isConnected && !settings.settings.hiddenServices.contains(row.id)
                } set: { isShown in
                    if isShown {
                        settings.settings.hiddenServices.remove(row.id)
                    } else {
                        settings.settings.hiddenServices.insert(row.id)
                    }
                })
                .disabled(!row.isConnected)
                .help(row.isConnected ? "Show \(name) in the panel" : "Connect \(name) first")
            }
            .fixedSize()
        }
        .modifier(SettingsRowFrame())
    }
}

private struct FuelPage: View {
    @Bindable var settings: SettingsStore
    var notificationsAreOff: Bool
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Notify me when").font(look.type.strong).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if notificationsAreOff {
                    SettingsNote("Notifications are off on this Mac")
                    Button("Turn On…", action: openNotificationSettings)
                        .buttonStyle(SetupButtonStyle(isSmall: true))
                }
            }
            SettingsCard {
                alertRow("An agent is waiting for you", $settings.settings.alertsWhenWaiting)
                SettingsLine()
                alertRow("An agent finishes", $settings.settings.alertsWhenFinished)
                SettingsLine()
                alertRow("Fuel is low", $settings.settings.alertsWhenLow)
                SettingsLine()
                alertRow("A tank is empty or refuelled", $settings.settings.alertsWhenEmpty)
                SettingsLine()
                alertRow("Play a sound", $settings.settings.alertsPlaySound)
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Fuel").font(look.type.strong).accessibilityAddTraits(.isHeader)
            SettingsCard {
                SettingsRow("Fuel counts as low below") {
                    HStack(spacing: 10) {
                        Slider(value: Binding {
                            Double(settings.settings.lowFuelPercent)
                        } set: {
                            settings.settings.lowFuelPercent = Int($0.rounded())
                        }, in: 5...50) { Text("Low fuel level") }
                            .labelsHidden()
                            .frame(width: 150)
                            .accessibilityValue("\(settings.settings.lowFuelPercent)%")
                        Text("\(settings.settings.lowFuelPercent)%")
                            .font(look.type.strong)
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }
}

private extension FuelPage {
    func alertRow(_ title: String, _ isOn: Binding<Bool>) -> some View {
        SettingsRow(title) { SettingsSwitch(title, isOn: isOn) }
    }

    func openNotificationSettings() {
        let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        let app = Bundle.main.bundleIdentifier.map { "?id=\($0)" } ?? ""
        if let url = URL(string: page + app) { NSWorkspace.shared.open(url) }
    }
}
