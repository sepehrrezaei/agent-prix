import RaceCore
import SwiftUI

/// What the page asks about servers. It contacts none itself.
public struct LocalServerInfo {
    var status: (LocalServer) -> LocalServerStatus?
    var isInstalled: (LocalServer) -> Bool

    public init(status: @escaping (LocalServer) -> LocalServerStatus?, isInstalled: @escaping (LocalServer) -> Bool) {
        self.status = status
        self.isInstalled = isInstalled
    }

    /// The line below the name.
    func words(for server: LocalServer, isOn: Bool) -> String {
        guard isOn else { return isInstalled(server) ? "Found on this Mac" : "Not found on this Mac" }
        switch status(server) {
        case nil: return "Looking…"
        case .notRunning: return "Not running"
        case .notAnswering: return "Running, but it does not answer"
        case .needsKey: return "Asks for a key, which this app never uses"
        case .unknown: return "Something else answers at this address"
        case .running(models: 0, _): return "Running, with no model in memory"
        case .running(_, .none): return "Shows “Loaded”, because it does not report when it is busy"
        case .running(_, .reported): return "Its car drives while it is busy"
        case .running(_, .reportedButKeepsAwake):
            return "Its car drives while it is busy. This also keeps the model from going to sleep. "
                + "To avoid that, start the server with --metrics"
        }
    }
}

struct LocalModelsPage: View {
    @Bindable var settings: SettingsStore
    var info: LocalServerInfo
    @State private var address = ""
    @State private var isRefused = false
    @Environment(\.look) private var look

    private var others: [LocalServer] {
        settings.settings.localServers.filter { !LocalServer.known.contains($0) }
    }

    var body: some View {
        // Only then is there more than fits. A list that never scrolls feels calmer.
        if others.count > 2 { ScrollView { cards } } else { cards }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Off until you add one. Local models race with a “No limit” tank.")
                .foregroundStyle(look.palette.secondaryText)
            // The answers come from elsewhere, so look again now and then.
            TimelineView(.periodic(from: .now, by: 1)) { _ in servers }
            SettingsCard {
                SettingsRow(
                    "Another server on this Mac",
                    note: isRefused ? "Use an address on this Mac, such as http://localhost:9000" : nil
                ) {
                    TextField("Server address", text: $address, prompt: Text(verbatim: "http://localhost:9000"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 180)
                        .onSubmit(add)
                    Button("Add", action: add).buttonStyle(SetupButtonStyle())
                }
            }
        }
    }

    private var servers: some View {
        SettingsCard {
            ForEach(LocalServer.known + others) { server in
                if server != LocalServer.known.first { SettingsLine() }
                row(server)
            }
        }
    }

    private func row(_ server: LocalServer) -> some View {
        let isOn = settings.settings.localServers.contains(server)
        return HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: server.name).font(look.type.strong)
                SettingsNote(info.words(for: server, isOn: isOn))
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if LocalServer.known.contains(server) {
                SettingsSwitch(server.name, isOn: Binding { isOn } set: { set(server, isOn: $0) })
            } else {
                Button("Remove") { set(server, isOn: false) }
                    .buttonStyle(SetupButtonStyle())
                    .accessibilityLabel("Remove \(server.name)")
            }
        }
        .modifier(SettingsRowFrame())
    }

    private func add() {
        guard let server = LocalServer(address: address) else {
            isRefused = true
            return
        }
        set(server, isOn: true)
        isRefused = false
        address = ""
    }

    private func set(_ server: LocalServer, isOn: Bool) {
        settings.settings.localServers.removeAll { $0 == server }
        if isOn { settings.settings.localServers.append(server) }
    }
}
