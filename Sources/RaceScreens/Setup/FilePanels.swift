import AppKit
import RaceCore
import UniformTypeIdentifiers

/// The Mac's own windows to choose a file. They hang on the window that asks for
/// them, so they cannot get lost behind it, and the rest of the app goes on.
@MainActor
enum FilePanels {
    static func askForNewBackup() async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = BackupName.suggested(at: .now)
        // `.diskImage` stands for every kind, so it adds no ending to the name.
        panel.allowedContentTypes = [UTType(filenameExtension: "dmg") ?? .diskImage]
        panel.isExtensionHidden = false
        panel.directoryURL = .documentsDirectory
        panel.message = "Choose a place that you will find again. The Documents folder can be in iCloud."
        return await show(panel)
    }

    static func askForBackup() async -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dmg") ?? .diskImage]
        panel.directoryURL = .documentsDirectory
        panel.message = "Choose a backup that \(AppIdentity.displayName) made."
        return await show(panel)
    }

    private static func show(_ panel: NSSavePanel) async -> URL? {
        // The app has no icon in the Dock, so another app can be in front.
        NSApp.activate()
        let answer = if let window = NSApp.keyWindow {
            await panel.beginSheetModal(for: window)
        } else {
            await panel.begin()
        }
        return answer == .OK ? panel.url : nil
    }
}
