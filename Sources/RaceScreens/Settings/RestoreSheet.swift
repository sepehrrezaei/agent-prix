import RaceCore
import SwiftUI

/// "Restore from backup" in Settings.
///
/// All steps have the same size, and the text scrolls above the buttons. See
/// `GrowingScroll` for what went wrong when the sheet measured its content.
struct RestoreSheet: View {
    var model: RestoreModel
    /// Says how each agent is connected afterwards.
    var setup: SetupModel
    /// The room on the screen.
    var maxHeight = CGFloat.infinity
    /// Opens the window that connects agents, with only these switched on.
    var connect: ([ServiceID]) -> Void = { _ in }
    static let size = CGSize(width: 520, height: 620)
    @State private var place: URL?
    @State private var password = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look

    var body: some View {
        PageWithButtons {
            VStack(alignment: .leading, spacing: 14) {
                switch model.step {
                case .open: opening
                case .choose: files
                case .done: ending
                }
            }
        } buttons: {
            buttons
        }
        // The next step starts at its top.
        .id(model.step)
        .font(look.type.body)
        .foregroundStyle(look.palette.text)
        .frame(width: Self.size.width, height: min(Self.size.height, maxHeight), alignment: .topLeading)
        .background(look.palette.card)
        .interactiveDismissDisabled(model.isBusy)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(look.type.title).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(look.type.small)
            .foregroundStyle(look.palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var buttons: some View {
        switch model.step {
        case .open:
            Button("Open", action: openBackup)
                .buttonStyle(SetupButtonStyle(isMain: true))
                .disabled(!canOpen)
            cancel
        case .choose:
            if model.reasonForNothing == nil { cancel } else { doneButton }
            // Alone in view, the way without a backup would look like the only one.
            if !model.chosen.isEmpty, !model.canBackUp { restoreButton("Restore") }
        case .done:
            doneButton
            if !lost.isEmpty {
                Button("Connect again…") {
                    let services = lost.map(\.id)
                    dismiss()
                    connect(services)
                }
                .buttonStyle(SetupButtonStyle())
            }
        }
    }

    private var cancel: some View {
        Button("Cancel") { dismiss() }
            .buttonStyle(SetupButtonStyle())
            .keyboardShortcut(.cancelAction)
            .disabled(model.isBusy)
    }

    // MARK: Open

    @ViewBuilder private var opening: some View {
        heading("Restore from backup")
        Text("Use this if a settings file is damaged. To take out only what this app added, “Remove connections” is "
            + "better, because it keeps your later changes.")
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
            Button("Choose backup…") { Task { place = await FilePanels.askForBackup() ?? place } }
                .buttonStyle(SetupButtonStyle())
            if let place {
                Text(place.lastPathComponent).lineLimit(1).truncationMode(.middle)
            }
        }
        .disabled(model.isBusy)
        SecureField("Password of the backup", text: $password)
            .textFieldStyle(.roundedBorder)
            .disabled(model.isBusy)
            .onSubmit(openBackup)
        note(model.isBusy ? "Opening…" : model.problem ?? "Nothing changes yet. The app does not keep the password.")
    }

    private var canOpen: Bool { place != nil && !password.isEmpty && !model.isBusy }

    private func openBackup() {
        guard canOpen, let place else { return }
        Task {
            await model.open(place, password: password)
            if model.step != .open { password = "" }
        }
    }

    // MARK: Choose

    private func restoreButton(_ title: String) -> some View {
        Button(title) { Task { await model.restoreWithoutBackup() } }
            .buttonStyle(SetupButtonStyle())
            .disabled(model.isBusy)
    }

    @ViewBuilder private var files: some View {
        heading(model.reasonForNothing == nil ? "Choose what to restore" : "Nothing to restore")
        Text(from).fixedSize(horizontal: false, vertical: true)
        if !model.isFromHere {
            Text("This backup is from another Mac or another user folder. Settings files can start programs, so go on "
                + "only if you made it yourself.")
                .font(look.type.strong)
                .fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.items) { file($0) }
        }
        if let reason = model.reasonForNothing {
            Text(reason).fixedSize(horizontal: false, vertical: true)
        } else if model.chosen.isEmpty {
            note("Choose only the file with the problem.")
        } else {
            if model.replacesFiles {
                Text("Each chosen file that is in the backup is replaced as a whole. Everything that you or the agent "
                    + "changed in it later is lost.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Quit first, or the agent can write its settings back").font(look.type.strong)
            ForEach(model.agents, id: \.self) { agent in
                Text(agent.wordsToQuit).fixedSize(horizontal: false, vertical: true)
            }
            if model.canBackUp {
                Text("A new backup of today’s files").font(look.type.strong)
                BackupForm(
                    action: "Save backup and restore", isBusy: model.isBusy, problem: model.problem
                ) { password, place in
                    Task { await model.restore(withBackup: password, at: place) }
                }
                restoreButton("Restore without a backup")
            }
        }
    }

    private var from: String {
        let date = model.date.formatted(date: .long, time: .shortened)
        return switch model.kind {
        case .beforeChange: "The backup has your settings files as they were on \(date)."
        case .oldCopies:
            "The backup is from \(date). Its files are older: they are from before you connected the agents."
        }
    }

    @ViewBuilder private func file(_ item: RestoreItem) -> some View {
        let words = VStack(alignment: .leading, spacing: 1) {
            name(item.service, item.file)
            note(item.words)
            if let warning = item.warning {
                Text(warning).font(look.type.small).fixedSize(horizontal: false, vertical: true)
            }
        }
        if model.reasonForNothing != nil {
            // Boxes that nobody can tick would look broken.
            words.accessibilityElement(children: .combine)
        } else {
            Toggle(isOn: Binding {
                model.chosen.contains(item.id)
            } set: { model.choose(item, $0) }) { words }
                .toggleStyle(.checkbox)
                .disabled(!item.canRestore || model.isBusy)
        }
    }

    /// On one line, because the text can come from a backup that someone changed.
    private func name(_ service: ServiceID, _ file: URL) -> some View {
        Text(verbatim: "\(service.displayName): \(file.pathForPeople)")
            .lineLimit(1)
            .truncationMode(.middle)
            .help(Text(verbatim: file.pathForPeople))
    }

    // MARK: Done

    /// The agents whose connection the restore took out, and that can have it back.
    private var lost: [SetupModel.Row] { model.isBusy ? [] : setup.rows.filter { model.canConnectAgain($0) } }

    @ViewBuilder private var ending: some View {
        let failed = model.results.count(where: { $0.problem != nil })
        heading(failed == 0 ? "Restored" : failed == model.results.count ? "Nothing was restored"
            : "Not every file was restored")
        ForEach(model.results) { result in
            VStack(alignment: .leading, spacing: 1) {
                name(result.service, result.file)
                note(result.problem ?? (result.tookOutOnly
                    ? "What \(AppIdentity.displayName) added is out" : "Restored"))
            }
            .accessibilityElement(children: .combine)
        }
        if let backup = model.newBackup {
            Text("The files from before this restore are in the new backup at \(backup.pathForPeople). "
                + "We don’t keep its password.")
                .fixedSize(horizontal: false, vertical: true)
        }
        if failed < model.results.count {
            Text("The connections now").font(look.type.strong)
            if model.isBusy {
                Text("Looking…")
            } else {
                ForEach(setup.rows.filter { model.services.contains($0.id) }) { row in
                    Text("\(row.setup.service.displayName): \(model.connectionWords(row))")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !lost.isEmpty {
                Text("Your restored files are as they were in the backup. To see the cars of an agent that is not "
                    + "connected, choose “Connect again…”.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            note("You can start your agents again. The backup that you opened is closed, and still where it was.")
        }
    }

    private var doneButton: some View {
        Button("Done") { dismiss() }
            .buttonStyle(SetupButtonStyle(isMain: true))
            .keyboardShortcut(.defaultAction)
    }
}
