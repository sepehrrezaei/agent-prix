import RaceCore
import SwiftUI

/// Offers a backup before anything is changed, and says what it is for.
struct BackupPage: View {
    var model: SetupModel
    @Environment(\.look) private var look

    private var isBusy: Bool { model.isSavingBackup || model.isConnecting }

    var body: some View {
        PageWithButtons {
            VStack(alignment: .leading, spacing: 14) {
                Text("First, a backup that only you can open").font(look.type.title)
                    .accessibilityAddTraits(.isHeader)
                BackupFact(
                    "Why", "We add only our own lines, and check first that they come out again exactly. If something "
                        + "still goes wrong, this file has your settings as they are now.")
                BackupFact(
                    "What is in it", "A copy of the settings files that we change when you connect or remove, and a "
                        + "“Read me” that says step by step how to restore them. "
                        + "These files can hold keys, so the backup gets a password.")
                BackupFact(
                    "Who can open it", "Only someone who has the password. We don’t keep it, so this app can’t open the "
                        + "backup without you. If you forget the password, nobody can open it.")
                BackupFact(
                    "How", "It is an encrypted disk image, made by your Mac. Double-click it in Finder and type the "
                        + "password. You don’t need this app for that.")
                BackupForm(
                    action: "Save backup and connect", isBusy: isBusy, problem: model.backupProblem
                ) { password, place in
                    Task { await model.connect(withBackup: password, at: place) }
                }
                // Not with the fixed buttons: on a small screen, it would be the only
                // way in view.
                Button("Connect without a backup") { Task { await model.connectWithoutBackup() } }
                    .buttonStyle(SetupButtonStyle())
                    .disabled(isBusy)
                Text("Without a backup, there is no copy to go back to if something goes wrong.")
                    .font(look.type.small)
                    .foregroundStyle(look.palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } buttons: {
            Button("Back") { model.page = .connect }
                .buttonStyle(SetupButtonStyle())
                .disabled(isBusy)
        }
    }
}

private struct BackupFact: View {
    private let title: String
    private let text: String
    @Environment(\.look) private var look

    init(_ title: String, _ text: String) {
        self.title = title
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(look.type.strong)
            Text(text)
                .foregroundStyle(look.palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Asks for the password and the place.
struct BackupForm: View {
    var action: String
    var isBusy: Bool
    var problem: String?
    var save: (_ password: String, _ place: URL) -> Void
    @State private var password = ""
    @State private var again = ""
    @State private var asksForPlace = false
    @Environment(\.look) private var look

    private var mistake: String? { BackupPassword.problem(password, again: again) }

    private var note: String {
        if isBusy { return "Working…" }
        if !password.isEmpty, let mistake { return mistake }
        return "At least \(BackupPassword.shortest) characters. Keep it in a safe place."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SecureField("Password", text: $password)
                SecureField("Password again", text: $again)
            }
            .textFieldStyle(.roundedBorder)
            Text(note)
                .font(look.type.small)
                .foregroundStyle(look.palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let problem, !isBusy {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                    Text(problem).fixedSize(horizontal: false, vertical: true)
                }
                .font(look.type.strong)
                .accessibilityElement(children: .combine)
            }
            Button(action) {
                asksForPlace = true
                Task {
                    let place = await FilePanels.askForNewBackup()
                    asksForPlace = false
                    if let place { save(password, place) }
                }
            }
            .buttonStyle(SetupButtonStyle(isMain: true))
            .disabled(mistake != nil)
        }
        .disabled(isBusy || asksForPlace)
    }
}

/// In Settings: what to do with the copies that older versions made.
struct OldCopiesCard: View {
    var setup: SetupModel
    @State private var asksToDelete = false
    @State private var asksForPassword = false
    @Environment(\.look) private var look

    var body: some View {
        SettingsCard {
            SettingsRow(
                "Copies without a password",
                note: "An older version kept whole copies of your settings files. They can hold keys"
            ) {
                HStack(spacing: 10) {
                    Button("Protect…") { asksForPassword = true }
                    Button("Delete…") { asksToDelete = true }
                }
                .buttonStyle(SetupButtonStyle())
                .fixedSize()
            }
        }
        .confirmationDialog("Delete the copies without a password?", isPresented: $asksToDelete) {
            Button("Delete", role: .destructive) { Task { await setup.deleteOldCopies() } }
        } message: {
            Text("Your settings files stay as they are, and you can still remove the connections. "
                + "Only the spaces and line breaks of the first files are then lost.")
        }
        .sheet(isPresented: $asksForPassword) {
            PageWithButtons {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Protect the copies with a password").font(look.type.strong)
                        .accessibilityAddTraits(.isHeader)
                    Text("They move into an encrypted disk image that only the password opens. We don’t keep the "
                        + "password. If you forget it, nobody can open the file.")
                        .fixedSize(horizontal: false, vertical: true)
                    BackupForm(
                        action: "Save", isBusy: setup.isSavingBackup, problem: setup.backupProblem
                    ) { password, place in
                        Task { if await setup.protectOldCopies(with: password, at: place) { asksForPassword = false } }
                    }
                }
            } buttons: {
                Button("Cancel") { asksForPassword = false }
                    .buttonStyle(SetupButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .disabled(setup.isSavingBackup)
            }
            .font(look.type.body)
            .foregroundStyle(look.palette.text)
            // Always the same, see `RestoreSheet`.
            .frame(width: 460, height: 380)
            .background(look.palette.card)
        }
    }
}
