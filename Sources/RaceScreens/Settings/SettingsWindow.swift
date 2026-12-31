import AppKit
import RaceCore
import SwiftUI

/// The Settings window.
@MainActor
public final class SettingsWindow: NSObject, NSWindowDelegate {
    private let settings: SettingsStore
    private let setups: @Sendable () -> [any ServiceSetup]
    private let backup: any SettingsBackup
    private let connect: ([ServiceID]) -> Void
    private let onLook: () -> Void
    private let notificationsAreOff: () async -> Bool
    private let localServers: LocalServerInfo
    private let canOpenAtLogin: Bool
    private var window: NSWindow?
    private(set) var model: SetupModel?

    /// - Parameters:
    ///   - setups: Asked for each time the window looks at the Mac.
    ///   - connect: Opens the window that connects agents, with only these switched on.
    ///   - onLook: Called when the connections may have changed.
    ///   - notificationsAreOff: Whether the user switched them off for this app in System Settings.
    ///   - canOpenAtLogin: False in a demo. The Mac keeps this setting, so it would outlive the demo.
    public init(
        settings: SettingsStore, setups: @autoclosure @escaping @Sendable () -> [any ServiceSetup],
        backup: any SettingsBackup, connect: @escaping ([ServiceID]) -> Void,
        onLook: @escaping () -> Void = {},
        notificationsAreOff: @escaping () async -> Bool,
        localServers: LocalServerInfo, canOpenAtLogin: Bool = true
    ) {
        self.settings = settings
        self.setups = setups
        self.backup = backup
        self.connect = connect
        self.onLook = onLook
        self.notificationsAreOff = notificationsAreOff
        self.localServers = localServers
        self.canOpenAtLogin = canOpenAtLogin
    }

    /// Opens the window on General, or brings it to the front.
    public func show() { show(startingOn: .general) }

    public func returnFromConnect() { show(startingOn: .teams) }

    private func show(startingOn page: SettingsPage) {
        // A new one looks by itself.
        look()
        let window = window ?? makeWindow(startingOn: page)
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Looks at the connections again, if the window is open. By itself it does so only
    /// when it comes to the front, and another window or the panel can stay there.
    public func look() {
        Task { [model] in await model?.look() }
    }

    func makeWindow(startingOn page: SettingsPage = .general) -> NSWindow {
        // The model keeps this, and not the window.
        let setups = setups
        let model = SetupModel(setups: setups(), backup: backup)
        model.onLook = onLook
        self.model = model
        // Always the calm look, whatever the panel uses.
        let view = SettingsView(
            settings: settings, setup: model,
            login: canOpenAtLogin ? LoginItemModel(.system) : nil, connect: connect,
            notificationsAreOff: notificationsAreOff, localServers: localServers, page: page)
            .environment(\.look, .calm)
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "\(AppIdentity.displayName) Settings"
        // The list of pages goes up to the top edge, around the window's buttons.
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(SettingsView.size)
        window.center()
        return window
    }

    public func windowWillClose(_ notification: Notification) {
        window = nil
        model = nil
    }
}
