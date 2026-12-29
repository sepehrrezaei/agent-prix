import AppKit
import RaceCore

/// The menu that makes the usual keys work in our windows. Without its Edit part,
/// Command-V does nothing in a text field.
@MainActor
public enum AppMenu {
    public static func make() -> NSMenu {
        let app = NSMenu()
        app.addItem(
            withTitle: "Quit \(AppIdentity.displayName)", action: #selector(NSApplication.terminate),
            keyEquivalent: "q")
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let edit = NSMenu(title: "Edit")
        // Only the undo manager of a window knows these two, and Swift has no name for them.
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let menu = NSMenu()
        for submenu in [app, file, edit] {
            // The menu bar shows the title of the submenu.
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }
}
