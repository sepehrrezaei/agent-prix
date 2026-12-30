import AppKit
import RaceCore
import SwiftUI

/// The app's icon in the menu bar. A click opens the panel, and a second one
/// closes it.
@MainActor
public final class MenuBarItem: NSObject {
    /// Observed, so that the icon follows a change to another race.
    @Observable final class Shown {
        var engine: RaceEngine
        init(_ engine: RaceEngine) { self.engine = engine }
    }

    private let shown: Shown
    private let settings: SettingsStore
    private let openSettings: () -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let panel = MenuBarPanel()
    private var shownIcon: MenuBarIcon?
    private var visibility: NSKeyValueObservation?
    /// Set while we change the icon, which macOS reports at once like a drag.
    private var hidesItself = false
    private var temporaryIcon = false

    /// The race that the icon and the panel show.
    var engine: RaceEngine { shown.engine }
    /// Goes back to the real race. Nil while that is the one on show.
    private var endDemo: (() -> Void)?

    /// More lines for the menu of a right click, asked for each time.
    public var moreMenuItems: () -> [(title: String, action: () -> Void)] = { [] }

    /// What the panel says while nothing is connected. Nil in a demo.
    public var start: PanelStart?
    /// What the two buttons there do.
    public var connect: () -> Void = {}
    public var watchDemo: () -> Void = {}
    /// Explains what is left to do in an agent that is connected.
    public var showStep: () -> Void = {}

    public init(engine: RaceEngine, settings: SettingsStore, openSettings: @escaping () -> Void) {
        shown = Shown(engine)
        self.settings = settings
        self.openSettings = openSettings
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        // The menu waits for the end of a right click. If it opened before that, the
        // menu bar of macOS 27 would lose the next click.
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
        // People can also drag the icon out of the menu bar.
        item.behavior = .removalAllowed
        update()
        visibility = item.observe(\.isVisible) { [weak self] _, _ in
            // macOS tells this on the main thread, where all of its windows live.
            MainActor.assumeIsolated {
                if let self, !self.hidesItself { self.visibilityChanged() }
            }
        }
        panel.onClose = { [weak self] in
            self?.item.button?.highlight(false)
            self?.leaveDemo()
            if let self, self.temporaryIcon {
                self.temporaryIcon = false
                self.setVisible(self.settings.settings.showsInMenuBar)
            }
        }
    }

    /// Opens the panel with a made-up race. It ends when the panel closes, so
    /// that nobody takes it for their own agents later. `onEnd` then stops it.
    public func showDemo(_ demo: RaceEngine, onEnd: @escaping () -> Void) {
        // This also ends an earlier demo.
        panel.close()
        let race = engine
        endDemo = { [shown] in
            shown.engine = race
            onEnd()
        }
        shown.engine = demo
        openPanel()
        if !panel.isVisible { leaveDemo() }
    }

    private func leaveDemo() {
        let end = endDemo
        endDemo = nil
        end?()
    }

    var isVisible: Bool { item.isVisible }
    var isPanelOpen: Bool { panel.isVisible }
    var icon: MenuBarIcon? { shownIcon }

    /// Shows the race and the settings as they are now, and again after a change.
    private func update() {
        let (icon, isShown) = withObservationTracking {
            (MenuBarIcon(for: engine.snapshot), settings.settings.showsInMenuBar)
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
        if icon != shownIcon {
            shownIcon = icon
            item.button?.image = icon.image
        }
        if isShown { temporaryIcon = false }
        setVisible(isShown || temporaryIcon)
    }

    private func setVisible(_ isShown: Bool) {
        if item.isVisible != isShown {
            if !isShown, panel.isVisible { panel.close() }
            hidesItself = true
            item.isVisible = isShown
            hidesItself = false
        }
    }

    private func visibilityChanged() {
        // Only a drag gets here with something new: `update` reads the setting.
        if !item.isVisible { settings.settings.showsInMenuBar = false }
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            iconClicked()
        }
    }

    func iconClicked() {
        // The same click has closed the panel already.
        if !panel.isVisible, panel.wasJustClosedByAClick { return }
        togglePanel()
    }

    public func openPanel() {
        if !panel.isVisible { togglePanel() }
    }

    /// Never the demo: a notification is about a real agent.
    public func showRace() {
        if endDemo != nil { panel.close() }
        // A setup window can offer the race even when the icon is hidden.
        if !item.isVisible {
            temporaryIcon = true
            setVisible(true)
            Task { [weak self] in
                // The new status window can start at the origin, far from the menu bar.
                for _ in 0..<100 {
                    do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
                    guard let self, temporaryIcon, !panel.isVisible else { return }
                    if let window = item.button?.window, let screen = window.screen,
                        window.frame.intersects(screen.frame), window.frame.maxY >= screen.frame.maxY - 1
                    {
                        openPanel()
                        return
                    }
                }
                guard let self, temporaryIcon, !panel.isVisible else { return }
                temporaryIcon = false
                setVisible(settings.settings.showsInMenuBar)
            }
        } else if !temporaryIcon {
            openPanel()
        }
    }

    func togglePanel() {
        if panel.isVisible {
            panel.close()
        } else if let button = item.button {
            let isDemo = endDemo != nil
            let start = isDemo ? nil : start
            panel.open(below: button) { [weak self, engine, settings] maxHeight in
                PanelView(
                    engine: engine, settings: settings, maxHeight: maxHeight, isDemo: isDemo, start: start
                ) { app in
                    if app.bringToFront() { self?.panel.close() }
                } openSettings: {
                    self?.panel.close()
                    self?.openSettings()
                } connect: {
                    self?.panel.close()
                    self?.connect()
                } watchDemo: {
                    self?.panel.close()
                    self?.watchDemo()
                } endDemo: {
                    self?.panel.close()
                    self?.openPanel()
                } showStep: {
                    self?.panel.close()
                    self?.showStep()
                }
            }
            button.highlight(true)
        }
    }

    /// The panel has no Quit button, so a right click offers it.
    private func showMenu() {
        panel.close()
        let menu = NSMenu()
        for item in moreMenuItems() { menu.addItem(ActionItem(item.title, item.action)) }
        menu.addItem(withTitle: "Settings…", action: #selector(settingsChosen), keyEquivalent: "").target = self
        menu.addItem(
            withTitle: "Quit \(AppIdentity.displayName)", action: #selector(NSApplication.terminate), keyEquivalent: "")
        // Set only for this click, because an item with a menu sends no clicks.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func settingsChosen() { openSettings() }
}

private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(chosen), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    @objc private func chosen() { run() }
}

/// Holds the panel below the icon. The content exists only while it is open, so
/// nothing can move or use the processor while it is closed.
@MainActor
final class MenuBarPanel: NSPanel {
    var onClose: (() -> Void)?
    private var clicksElsewhere: [Any] = []
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []
    private weak var anchor: NSView?
    var iconWindow: NSWindow? { anchor?.window }
    /// Off only in tests, where other tests click and other apps are in use.
    private let closesByItself: Bool

    init(closesByItself: Bool = true) {
        self.closesByItself = closesByItself
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.transient, .fullScreenAuxiliary]
    }

    // A window without a title bar cannot take the keyboard by itself.
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { close() }

    /// Before the content gets it: a view with the keyboard's focus keeps the
    /// Escape key for itself.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { return cancelOperation(nil) }
        super.sendEvent(event)
    }

    /// `content` gets the height that fits on the screen below the icon.
    func open(below button: NSView, _ content: (_ maxHeight: CGFloat) -> some View) {
        anchor = button
        let controller = NSHostingController(rootView: content(roomBelowIcon))
        controller.sizingOptions = .preferredContentSize
        contentViewController = controller
        // AppKit asks for the size only later. Without it, the panel would open
        // with its left edge below the icon, and jump at the first change.
        controller.view.layoutSubtreeIfNeeded()
        setContentSize(controller.view.fittingSize)
        place()
        observe(NSWindow.didResizeNotification, from: .default, object: self) { $0.place() }
        makeKeyAndOrderFront(nil)
        guard closesByItself else { return }

        // Clicks in other apps, and then in our own windows, such as Settings.
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        clicksElsewhere = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] event in
                // Without a window of ours, this is the place on the screen.
                self?.clickedInAnotherApp(at: event.locationInWindow, isRight: event.type == .rightMouseDown)
            },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                if let self, isElsewhere(event.window) { close() }
                // The click still does what it was meant to do.
                return event
            },
        ].compactMap { $0 }
        let workspace = NSWorkspace.shared
        observe(NSWorkspace.activeSpaceDidChangeNotification, from: workspace.notificationCenter) { $0.close() }
        observe(NSWorkspace.didActivateApplicationNotification, from: workspace.notificationCenter) { $0.close() }
    }

    /// Since macOS 27, another process draws the icons of the menu bar. A click on
    /// our own one then comes here first, and to the icon about 0.1 seconds later.
    /// If it closed the panel here, the icon would open it again.
    /// A right click never opens the panel, so it can close it at once.
    func clickedInAnotherApp(at point: CGPoint, isRight: Bool = false) {
        let top = iconWindow?.screen?.frame.maxY ?? 0
        if !isRight, let icon = iconFrame, Self.isOnIcon(point, icon: icon, screenTop: top) { return }
        close()
        lastClosingClick = ContinuousClock.now
    }

    /// Up to the edge of the screen, where the pointer stops.
    static func isOnIcon(_ point: CGPoint, icon: CGRect, screenTop: CGFloat) -> Bool {
        (icon.minX...icon.maxX).contains(point.x) && (icon.minY...max(icon.maxY, screenTop)).contains(point.y)
    }

    /// For a click beside `iconFrame` that still counts for the icon, such as at its
    /// rounded edge or on another screen.
    var wasJustClosedByAClick: Bool {
        lastClosingClick.map { ContinuousClock.now - $0 < .milliseconds(300) } ?? false
    }
    private var lastClosingClick: ContinuousClock.Instant?

    /// A click on our icon is not elsewhere: the icon closes the panel itself.
    func isElsewhere(_ window: NSWindow?) -> Bool {
        window !== self && window !== iconWindow
    }

    override func close() {
        guard anchor != nil else { return }
        anchor = nil
        corner = nil
        clicksElsewhere.forEach(NSEvent.removeMonitor)
        clicksElsewhere = []
        observers.forEach { $0.center.removeObserver($0.token) }
        observers = []
        // First the content: it must not look for the keyboard's focus while the
        // focus goes back to the window behind.
        contentViewController = nil
        super.close()
        onClose?()
    }

    private func observe(
        _ name: Notification.Name, from center: NotificationCenter, object: AnyObject? = nil,
        _ react: @escaping @MainActor (MenuBarPanel) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { react(self) } }
        }
        observers.append((center, token))
    }

    /// Stays where it opened while only its height changes, also when the icon
    /// moves because another one came or left.
    private func place() {
        if corner?.width != frame.width, let icon = iconFrame {
            let screen = iconWindow?.screen?.visibleFrame
            corner = (Self.topLeft(below: icon, width: frame.width, on: screen), frame.width)
        }
        if let corner { setFrameTopLeftPoint(corner.point) }
    }

    /// Centred below the icon, and moved only as far as the edge of the screen asks.
    static func topLeft(below icon: CGRect, width: CGFloat, on screen: CGRect?) -> CGPoint {
        var left = icon.midX - width / 2
        if let screen { left = max(min(left, screen.maxX - width - margin), screen.minX + margin) }
        return CGPoint(x: left, y: icon.minY - gap)
    }

    /// Where the panel opened, and how wide it was then.
    private var corner: (point: CGPoint, width: CGFloat)?
    private static let gap: CGFloat = 4
    private static let margin: CGFloat = 8

    var iconFrame: CGRect? {
        guard let anchor, let window = anchor.window else { return nil }
        return window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
    }

    private var roomBelowIcon: CGFloat {
        guard let icon = iconFrame, let screen = iconWindow?.screen?.visibleFrame else { return .infinity }
        return max(icon.minY - Self.gap - screen.minY - 8, 200)
    }
}
