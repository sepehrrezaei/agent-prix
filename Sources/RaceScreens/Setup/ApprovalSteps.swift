import AppKit
import RaceCore
import SwiftUI

/// How to approve our hooks in Codex, for someone who has never done it. We
/// never do it for them. The words of the terminal are those of Codex 0.180.0.
/// The rest is from https://learn.chatgpt.com/docs/hooks.md and not tried yet.
struct ApprovalSteps: View {
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                heading("In the terminal")
                Text("1. Open the Terminal app.")
                Text("2. Type codex and press Return.")
                Text("3. Codex says “Hooks need review”. Press the down arrow once, to choose "
                    + "“Trust all and continue”, and press Return.")
                HStack(spacing: 8) {
                    if let terminal = Self.terminal {
                        Button("Open Terminal") {
                            NSWorkspace.shared.openApplication(at: terminal, configuration: .init())
                        }
                    }
                    Button("Copy “codex”") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("codex", forType: .string)
                    }
                }
                .buttonStyle(SetupButtonStyle(isSmall: true))
                note("If Codex first asks about the folder, answer that, and then go on here.")
                note("“Trust all” also covers other new or changed hooks of your own. To see them first, choose "
                    + "“Review hooks”. If Codex does not ask, type /hooks in it and press Return.")
            }
            VStack(alignment: .leading, spacing: 8) {
                heading("If you only use the ChatGPT app")
                Text("Look for “Review hooks” near the message box, or open its Settings and choose Hooks.")
                note("This is from the guide of Codex. We have not tried it yet.")
            }
        }
        .font(look.type.body)
        .foregroundStyle(look.palette.text)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(look.type.strong).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(look.type.small).foregroundStyle(look.palette.secondaryText)
    }

    private static var terminal: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
    }
}
