import RaceCore
import SwiftUI

/// What came of the last try to connect, in words. What the user still has to do
/// comes first.
struct SetupOutcome {
    /// Only the agents of that try, as they are now.
    var rows: [SetupModel.Row]
    /// The backup that was saved for it.
    var backup: URL?

    private var waiting: [SetupModel.Row] { rows.filter(\.hasStepLeft) }
    private var connected: [SetupModel.Row] { rows.filter { $0.isGood && !$0.hasStepLeft } }
    private var failed: [SetupModel.Row] { rows.filter { !$0.isGood } }

    /// Only Codex asks for one.
    var needsApproval: Bool { waiting.contains { $0.status == .needsApproval } }

    var hasWorked: Bool { rows.contains(where: \.isGood) }

    var title: String {
        if !waiting.isEmpty { return "One step left in \(Self.names(waiting))" }
        if failed.isEmpty { return Self.areConnected(connected) }
        if connected.isEmpty { return Self.areNotConnected(failed) }
        return "\(Self.areConnected(connected)), \(Self.names(failed)) \(failed.count == 1 ? "is" : "are") not"
    }

    var text: String {
        guard hasWorked else {
            // None after the user removed the connection.
            let hasReason = failed.contains { $0.problem != nil || $0.isWrongByHand }
            return (hasReason ? "The reason is below. " : "") + "You can try again, or add the lines yourself."
        }
        guard !waiting.isEmpty else { return "Start an agent, and its car drives in." }
        var sentences = waiting.map(Self.step)
        if !connected.isEmpty { sentences.append(Self.areConnected(connected) + ".") }
        if !failed.isEmpty { sentences.append(Self.areNotConnected(failed) + ".") }
        return sentences.joined(separator: " ")
    }

    /// The line below the name of one agent.
    func words(_ row: SetupModel.Row) -> String {
        if row.isGood { return row.status == .needsApproval ? "Connected, waits for your approval" : row.words }
        guard row.problem != nil || row.isWrongByHand else { return "Not connected" }
        return "Not connected. \(row.words)"
    }

    private static func step(_ row: SetupModel.Row) -> String {
        let name = row.setup.service.displayName
        if row.status == .needsApproval {
            return "\(name) runs the new lines only after you approve them there. Until then, its cars do not appear."
        }
        return "\(name) has all hooks switched off, so its cars do not appear. Open the settings file that is named "
            + "below, and take out “disableAllHooks”."
    }

    private static func areConnected(_ rows: [SetupModel.Row]) -> String {
        "\(names(rows)) \(rows.count == 1 ? "is" : "are") connected"
    }

    private static func areNotConnected(_ rows: [SetupModel.Row]) -> String {
        "\(names(rows)) \(rows.count == 1 ? "is" : "are") not connected"
    }

    private static func names(_ rows: [SetupModel.Row]) -> String {
        let names = rows.map(\.setup.service.displayName)
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// Follows every way to connect: with a backup, without one, and by hand.
struct DonePage: View {
    var model: SetupModel
    var outcome: SetupOutcome
    /// Closes the window and shows the panel.
    var finish: () -> Void
    var close: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        PageWithButtons {
            Text(outcome.title).font(look.type.title)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            Text(outcome.text)
                .font(look.type.large)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 18)

            VStack(spacing: 0) {
                ForEach(outcome.rows) { row in
                    if row.id != outcome.rows.first?.id { Rectangle().fill(look.palette.line).frame(height: 1) }
                    OutcomeRow(row: row, words: outcome.words(row))
                }
            }
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(look.palette.line) }
            .padding(.bottom, 16)

            if outcome.needsApproval { ApprovalSteps().padding(.bottom, 18) }

            VStack(alignment: .leading, spacing: 8) {
                if outcome.hasWorked {
                    Text("Open the race here or click the car in the menu bar. "
                        + "If you hid the icon, it appears only while the race is open.")
                }
                if let backup = outcome.backup {
                    Text("Your backup is at \(backup.pathForPeople). We don’t keep its password.")
                }
                if outcome.hasWorked {
                    Text("To remove the connection, open Settings, choose Teams, and then “Remove connections”. "
                        + "It takes out only what was added.")
                }
            }
            .foregroundStyle(look.palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        } buttons: {
            if outcome.hasWorked {
                Button("Show me the race", action: finish)
                    .buttonStyle(SetupButtonStyle(isMain: true))
                    .keyboardShortcut(.defaultAction)
                if let title = model.titleToGoOn {
                    Button(title) { model.page = .connect }.buttonStyle(SetupButtonStyle())
                }
            } else {
                Button("Try again") { model.page = .connect }.buttonStyle(SetupButtonStyle(isMain: true))
                Button("Close", action: close).buttonStyle(SetupButtonStyle())
            }
        }
        .task { await model.look() }
        // The user comes back from approving the hooks, or from Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await model.look() }
        }
    }
}

private struct OutcomeRow: View {
    var row: SetupModel.Row
    var words: String
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 14) {
            CarView(service: row.setup.service, size: CGSize(width: 58, height: 25))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.setup.service.displayName).font(look.type.strong)
                Text(words)
                    .foregroundStyle(look.palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if row.isReady { ConnectedMark() }
        }
        .accessibilityElement(children: .combine)
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Words beside it say the same.
struct ConnectedMark: View {
    @Environment(\.look) private var look

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 20))
            .foregroundStyle(look.palette.button)
            .accessibilityHidden(true)
    }
}
