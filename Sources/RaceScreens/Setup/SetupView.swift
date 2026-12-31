import RaceCore
import SwiftUI

/// The first start: what the app is, and then which agents to connect.
///
/// All pages have the same size, and more text than that scrolls.
struct SetupView: View {
    static let height: CGFloat = 640

    @Bindable var model: SetupModel
    var watchDemo: () -> Void
    /// Closes the window and shows the panel.
    var finish: () -> Void = {}
    var close: () -> Void
    /// The room on the screen.
    var maxHeight: CGFloat = .infinity
    @Environment(\.look) private var look

    var body: some View {
        Group {
            switch model.page {
            case .welcome: WelcomePage(connect: { model.page = .connect }, watchDemo: watchDemo)
            case .connect: ConnectPage(model: model, finish: finish)
            case .backup: BackupPage(model: model)
            case .byHand: ByHandPage(model: model)
            case .done:
                DonePage(model: model, outcome: model.outcome, finish: finish, close: close)
            }
        }
        .frame(width: look.sizes.setupWidth, height: min(Self.height, maxHeight), alignment: .top)
        .font(look.type.body)
        .foregroundStyle(look.palette.text)
        .background(look.palette.card)
    }
}

/// A page with its buttons at the bottom. They stay in view, and the rest scrolls
/// above them. It fills the height that it gets, and never measures its content.
struct PageWithButtons<Content: View, Buttons: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    private static var buttonHeight: CGFloat { 36 }
    private static var margin: CGFloat { 28 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.init(top: Self.margin, leading: 32, bottom: 20, trailing: 32))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 10) { buttons }
                .frame(height: Self.buttonHeight)
                .padding(.init(top: 12, leading: 32, bottom: Self.margin, trailing: 32))
        }
    }
}

private struct WelcomePage: View {
    var connect: () -> Void
    var watchDemo: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            race
            .padding(.init(top: 20, leading: 32, bottom: 4, trailing: 32))
            .background(look.palette.panel)

            VStack(alignment: .leading, spacing: 0) {
                Text("Watch your agents race").font(look.type.title).padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                Text("Every coding agent you run becomes a car. Fuel is what is left on your plan. "
                    + "Everything stays on this Mac.")
                    .font(look.type.large)
                    .foregroundStyle(look.palette.secondaryText)
                    .frame(maxWidth: 440, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 20)
                HStack(spacing: 10) {
                    Button("Connect my agents", action: connect)
                        .buttonStyle(SetupButtonStyle(isMain: true))
                        .keyboardShortcut(.defaultAction)
                    Button("Watch a demo race", action: watchDemo).buttonStyle(SetupButtonStyle())
                }
            }
            .padding(.init(top: 26, leading: 32, bottom: 28, trailing: 32))
        }
    }

    /// The panel's lanes, a little larger.
    private var race: some View {
        var look = look
        look.sizes.laneHeight = 104
        look.sizes.car = CGSize(width: 156, height: 66)
        let cars: [(ServiceID, place: CGFloat)] = [(.claudeCode, 0.58), (.codex, 0.26), (.antigravity, 0.42)]
        return GeometryReader { [look] track in
            DrivingCars(cars: cars.enumerated().map { lane, car in
                DrivingCars.Car(
                    service: car.0, top: CGFloat(lane) * look.sizes.laneHeight, start: track.size.width * car.place)
            })
        }
        .frame(height: CGFloat(cars.count) * look.sizes.laneHeight)
        .environment(\.look, look)
    }
}

private struct ConnectPage: View {
    @Bindable var model: SetupModel
    var finish: () -> Void
    @State private var shownChanges: SetupModel.Row?
    @Environment(\.look) private var look

    var body: some View {
        PageWithButtons {
            Text("Connect your agents").font(look.type.title).padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            Text("We add a few lines, called hooks, to the settings files named below, so each agent can report "
                + "when it works, waits or finishes. Your own settings stay. First you can save a "
                + "backup that only you can open.")
                .font(look.type.large)
                .foregroundStyle(look.palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 18)

            VStack(spacing: 0) {
                if model.rows.isEmpty {
                    Text("Checking settings folders… If the shell doesn’t respond, we’ll retry automatically.")
                        .padding()
                }
                ForEach(model.rows) { row in
                    if row.id != model.rows.first?.id { Rectangle().fill(look.palette.line).frame(height: 1) }
                    ConnectRow(
                        row: row, isChosen: Binding { row.isChosen } set: { model.choose(row.id, $0) },
                        showChanges: { shownChanges = row })
                }
            }
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(look.palette.line) }

            Text("You can take this out again at any time: open Settings, choose Teams, and then "
                + "“Remove connections”. It takes out only what we added.")
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)

            Text("Everything stays on this Mac. To add our lines we read each of these files as a whole, also any "
                + "keys that you keep in it, but we store no copy for ourselves. The agents send our helper parts "
                + "of the conversation with their news. It uses only what the race needs, such as the folder and "
                + "the title of a session, and drops the rest at once."
                + (model.hasOldCopies ? " Copies from an older version are still here: see Settings, Teams." : ""))
                .foregroundStyle(look.palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            if let backup = model.savedBackup {
                Text("Your backup is at \(backup.pathForPeople). We don’t keep its password.")
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 20)
            }
        } buttons: {
            if model.isDone {
                Button("Done", action: finish)
                    .buttonStyle(SetupButtonStyle(isMain: true))
                    .keyboardShortcut(.defaultAction)
            } else if model.rows.contains(where: { $0.canConnect || $0.status == nil }) {
                // Not the default key: it changes files, so it needs a real choice.
                Button(model.connectTitle) { Task { await model.prepare() } }
                    .buttonStyle(SetupButtonStyle(isMain: true))
                    .disabled(model.chosen.isEmpty || model.isConnecting)
            }
            if model.rows.contains(where: \.canConnectByHand) {
                Button("Add the lines myself") { model.startByHand() }.buttonStyle(SetupButtonStyle())
            }
            Button("Back") { model.backFromConnect() }
                .buttonStyle(SetupButtonStyle())
                .disabled(model.isConnecting)
        }
        .sheet(item: $shownChanges) { row in
            ChangesView(setup: row.setup) { shownChanges = nil }
        }
        .task { await model.look() }
        // Someone may have installed or approved something in the meantime.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.look() }
        }
    }
}

private struct ConnectRow: View {
    var row: SetupModel.Row
    @Binding var isChosen: Bool
    var showChanges: () -> Void
    @Environment(\.look) private var look

    private var name: String { row.setup.service.displayName }

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 14) {
                    CarView(service: row.setup.service, size: CGSize(width: 58, height: 25))
                    Text(name).font(look.type.strong)
                }
                // What is connected needs no choice any more, so it stands out.
                Text(row.words)
                    .font(row.isReady || row.hasStepLeft ? look.type.strong : look.type.small)
                    .foregroundStyle(row.isReady || row.hasStepLeft ? look.palette.text : look.palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if let additions = row.additions {
                    Text(additions)
                        .font(look.type.small)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if row.isReady { ConnectedMark() }
            if row.canConnect {
                HStack(spacing: 10) {
                    Button("See changes", action: showChanges)
                        .buttonStyle(SetupButtonStyle())
                        .accessibilityLabel("See changes for \(name)")
                    Toggle("Connect \(name)", isOn: $isChosen).toggleStyle(.switch).labelsHidden()
                }
                .fixedSize()
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        // Otherwise the window makes a row as low as that, and its texts overlap.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The exact lines that connecting adds, before anything is changed.
struct ChangesView: View {
    let setup: any ServiceSetup
    var close: () -> Void
    @State private var changes: Result<[FileChange], any Error>?
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Changes for \(setup.service.displayName)").font(look.type.strong)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch changes {
                    case nil: Text("Looking…")
                    case .failure(let problem): Text(problem.localizedDescription)
                    case .success(let changes): ForEach(changes) { ChangedFile(change: $0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 320)
            Button("Close", action: close)
                .buttonStyle(SetupButtonStyle())
                .keyboardShortcut(.cancelAction)
        }
        .padding(20)
        .frame(width: look.sizes.setupWidth - 60)
        .foregroundStyle(look.palette.text)
        .background(look.palette.card)
        .task {
            let setup = setup
            changes = await Task.detached { Result { try setup.changes() } }.value
        }
    }
}

struct ChangedFile: View {
    var change: FileChange
    @Environment(\.look) private var look

    var words: String {
        if change.addedLines.isEmpty { return "Nothing changes in this file." }
        if change.isNew { return "This file is new. It will hold these lines:" }
        let own = "Your own settings stay as they are:"
        guard !change.replacedHooks.isEmpty else { return "These lines are added. \(own)" }
        return "Some hooks of this app are missing or old. Those for \(change.replacedHooks.formatted()) "
            + "are taken out, and then these lines are added. \(own)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(change.file.pathForPeople).font(look.type.strong)
            Text(words).foregroundStyle(look.palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if !change.addedLines.isEmpty {
                Text(change.addedLines.map { "+ \($0)" }.joined(separator: "\n"))
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(look.palette.panel, in: .rect(cornerRadius: 8))
            }
        }
        .font(look.type.body)
    }
}

struct SetupButtonStyle: ButtonStyle {
    var isMain = false
    /// For the panel.
    var isSmall = false
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(look.type.strong)
            .foregroundStyle(isMain ? look.palette.buttonText : look.palette.text)
            .padding(.vertical, isSmall ? 4 : 6)
            .padding(.horizontal, 16)
            .frame(minHeight: isSmall ? 32 : 36)
            .background(isMain ? look.palette.button : look.palette.quietButton, in: .rect(cornerRadius: isSmall ? 8 : 9))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
    }
}
