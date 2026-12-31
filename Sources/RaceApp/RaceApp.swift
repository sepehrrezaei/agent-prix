import AppKit
import RaceConnectors
import RaceCore
import RaceScreens

/// Built with AppKit and not as a SwiftUI `App`: that one quits when people
/// drag its icon out of the menu bar, and we go on to send notifications.
@main
enum RaceApp {
    @MainActor private static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        // Menu bar only: no Dock icon.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine: RaceEngine
    /// Set when the app was started with `--demo`. Real agents are then ignored.
    private let demo: DemoRace?
    /// None in a demo, so that no window of it can read or change the settings
    /// of a real agent.
    private nonisolated static var setups: [any ServiceSetup] {
        DemoSituation(arguments: CommandLine.arguments) == nil ? RaceConnectors.setups : []
    }
    private let settings: SettingsStore
    // The two windows mention each other, so Swift needs their types.
    private lazy var settingsWindow: SettingsWindow = SettingsWindow(
        settings: settings, setups: Self.setups, backup: RaceConnectors.backup,
        connect: { [weak self] services in
            self?.setupWindow.showConnect(only: services) { [weak self] in
                self?.settingsWindow.returnFromConnect()
            }
        },
        onLook: { [weak self] in self?.lookForConnections() },
        notificationsAreOff: { [weak self] in await self?.notifier?.isSwitchedOff() ?? false },
        localServers: LocalServerInfo(
            status: { [localModels] in localModels.status(of: $0) }, isInstalled: LocalModels.isInstalled),
        canOpenAtLogin: demo == nil)
    private let localModels = LocalModels()
    /// Only for real agents, so the demo sends nothing.
    private var notifier: Notifier?
    private var alertPermission: AlertPermission?
    private var menuBarItem: MenuBarItem?
    /// Only for real agents: a demo has nothing to connect.
    private let panelStart: PanelStart?
    /// The demo that people start from a button, while the panel shows it. Real
    /// agents go on beside it.
    private var watchedDemo: DemoRace?
    private lazy var setupWindow: SetupWindow = SetupWindow(
        setups: Self.setups, backup: RaceConnectors.backup, watchDemo: { [weak self] in self?.watchDemo() },
        openPanel: { [weak self] in self?.showConnected() },
        // Someone who connects it again wants to see it, also if it was hidden before.
        onConnect: { [weak self] in
            self?.settings.settings.hiddenServices.remove($0)
            self?.lookForConnections()
            // It can be open behind this window.
            self?.settingsWindow.look()
        },
        onClose: { [settings, panelStart] in
            settings.settings.hasSeenWelcome = true
            // The panel then knows at once what was connected.
            if let panelStart { Task { await panelStart.look() } }
        })

    override init() {
        demo = DemoSituation(arguments: CommandLine.arguments).map { DemoRace($0) }
        if demo != nil {
            // Each demo starts with fresh settings and leaves the real ones alone.
            // A hidden service would change what measure-cpu.sh measures.
            var fresh = Settings()
            if CommandLine.arguments.contains("--colourful") { fresh.look = .colourful }
            settings = SettingsStore(unsaved: fresh)
        } else {
            settings = SettingsStore()
        }
        engine = demo?.engine ?? RaceEngine(
            workLogFile: SavedFiles.workLog, alertLogFile: SavedFiles.alertLog,
            startupProcesses: RunningProcess.agentsAtLaunch())
        panelStart = demo == nil ? PanelStart(setups: Self.setups) : nil
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let startedAtLogin = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        NSApp.mainMenu = AppMenu.make()
        startRace()
        finishLaunching(startedAtLogin: startedAtLogin)
        guard demo == nil else { return }
        Task {
            await RaceConnectors.findSettingsFolders()
            guard !Task.isCancelled else { return }
            engine.addLimitReaders(RaceConnectors.poll)
            settingsWindow.look()
            setupWindow.look()
            await panelStart?.look()
        }
    }

    private func finishLaunching(startedAtLogin: Bool) {
        Task.detached(priority: .background) { DiskImageBackup().cleanUp() }
        menuBarItem = MenuBarItem(engine: engine, settings: settings) { [settingsWindow] in settingsWindow.show() }
        menuBarItem?.start = panelStart
        menuBarItem?.connect = { [weak self] in self?.setupWindow.showConnect() }
        menuBarItem?.watchDemo = { [weak self] in self?.watchDemo() }
        menuBarItem?.showStep = { [weak self] in self?.setupWindow.showStepsLeft() }
        if demo != nil, CommandLine.arguments.contains("--open-panel") {
            // The icon needs a moment to find its place in the menu bar.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [menuBarItem] in menuBarItem?.openPanel() }
        }
        // Without its icon, this window is the only way to reach the app.
        if !settings.settings.showsInMenuBar, !startedAtLogin { settingsWindow.show() }
        menuBarItem?.moreMenuItems = { [weak self] in self?.menuItems ?? [] }
        if demo == nil, !startedAtLogin, !settings.settings.hasSeenWelcome { setupWindow.show() }
    }

    private var menuItems: [(title: String, action: () -> Void)] {
        demo != nil ? [] : [("Connect Agents…", { [weak self] in self?.setupWindow.show() })]
    }

    private func watchDemo() {
        let demo = DemoRace(.race)
        demo.engine.use(settings.settings)
        demo.run()
        watchedDemo = demo
        menuBarItem?.showDemo(demo.engine) { [weak self] in
            demo.stop()
            // Another one may have started already.
            if self?.watchedDemo === demo { self?.watchedDemo = nil }
        }
    }

    /// Someone opened the app again, from Finder or Spotlight.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !settings.settings.showsInMenuBar { settingsWindow.show() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Saves the time worked since the last minute.
        engine.stop()
    }

    private func startRace() {
        engine.use(settings.settings)
        localModels.use(settings.settings.localServers)
        settings.onChange = { [engine, localModels, weak self] in
            engine.use($0)
            localModels.use($0.localServers)
            self?.watchedDemo?.engine.use($0)
            self?.alertPermission?.use($0)
        }
        if let demo {
            demo.run()
            return
        }
        notifier = Notifier { [weak self] in self?.showRace() }
        engine.onAlert = { [weak self] in
            guard let self else { return }
            notifier?.send($0, withSound: settings.settings.alertsPlaySound)
        }
        if let notifier {
            alertPermission = AlertPermission(engine: engine) { await notifier.askForPermission() }
            alertPermission?.use(settings.settings)
        }
        HelperLink.standard.refresh(to: HelperLink.bundled)
        // Nothing is asked before we know what is connected, which takes a moment.
        engine.use(connected: [])
        panelStart?.onLook = { [engine] in engine.use(connected: $0) }
        do {
            try engine.start(connectors: [localModels, JobFiles()])
        } catch {
            // Most likely another copy already runs. The panel then says so.
            panelStart?.cannotListen(error)
            NSLog("Cannot receive events: \(error)")
        }
    }

    private func lookForConnections() {
        Task { await panelStart?.lookForConnections() }
    }

    /// After connecting, so the panel must not say that nothing is connected.
    private func showConnected() {
        Task {
            await panelStart?.lookForConnections()
            menuBarItem?.showRace()
        }
    }

    private func showRace() {
        if settings.settings.showsInMenuBar { menuBarItem?.showRace() } else { settingsWindow.show() }
    }
}
