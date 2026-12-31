import AppKit
import RaceCore
import SwiftUI

/// The window of the first start. People can open it again from the menu.
@MainActor
public final class SetupWindow: NSObject, NSWindowDelegate {
    private let setups: @Sendable () -> [any ServiceSetup]
    private let backup: any SettingsBackup
    private let watchDemo: () -> Void
    private let openPanel: () -> Void
    private let onConnect: (ServiceID) -> Void
    private let onClose: () -> Void
    private(set) var window: NSWindow?
    private(set) var model: SetupModel?

    /// `setups` is asked for each time the window looks at the Mac.
    public init(
        setups: @autoclosure @escaping @Sendable () -> [any ServiceSetup], backup: any SettingsBackup,
        watchDemo: @escaping () -> Void, openPanel: @escaping () -> Void = {},
        onConnect: @escaping (ServiceID) -> Void = { _ in }, onClose: @escaping () -> Void
    ) {
        self.setups = setups
        self.backup = backup
        self.watchDemo = watchDemo
        self.openPanel = openPanel
        self.onConnect = onConnect
        self.onClose = onClose
    }

    public var isOpen: Bool { window != nil }

    public func look() {
        Task { [model] in await model?.look() }
    }

    public func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// For someone who knows the app already. With `services`, exactly these are
    /// switched on.
    public func showConnect(only services: [ServiceID] = [], returnToSettings: (() -> Void)? = nil) {
        let wasOpen = isOpen
        show()
        model?.returnToSettings = returnToSettings.map { showSettings in
            { [weak self] in
                self?.close()
                showSettings()
            }
        }
        model?.page = .connect
        if !services.isEmpty { model?.choose(only: services) }
        // The page looks only when it appears. It can be there already, with what
        // was true before a restore.
        if wasOpen { Task { [model] in await model?.look() } }
    }

    /// What the user still has to do in an agent that is connected.
    public func showStepsLeft() {
        showConnect()
        Task { [model] in await model?.showStepsLeft() }
    }

    public func close() { window?.close() }

    /// So that people see where the app lives.
    func finish() {
        close()
        openPanel()
    }

    private func makeWindow() -> NSWindow {
        // The model keeps this, and not the window.
        let setups = setups
        // Always the calm look, whatever the panel uses.
        let model = SetupModel(setups: setups(), backup: backup)
        model.onConnect = onConnect
        self.model = model
        let view = SetupView(
            model: model, watchDemo: watchDemo, finish: { [weak self] in self?.finish() },
            close: { [weak self] in self?.close() }, maxHeight: Self.roomOnScreen
        ).environment(\.look, .calm)
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = AppIdentity.displayName
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(
            CGSize(width: Look.calm.sizes.setupWidth, height: min(SetupView.height, Self.roomOnScreen)))
        window.center()
        return window
    }

    /// Without the title bar. It fits on each screen, because the window can move.
    static var roomOnScreen: CGFloat {
        let screens = NSScreen.screens.map { screen in
            NSWindow.contentRect(forFrameRect: screen.visibleFrame, styleMask: [.titled, .closable]).height
        }
        return screens.min() ?? .infinity
    }

    public func windowWillClose(_ notification: Notification) {
        window = nil
        model = nil
        onClose()
    }
}
