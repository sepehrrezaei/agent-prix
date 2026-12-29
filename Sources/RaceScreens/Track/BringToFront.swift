import AppKit
import RaceCore

@MainActor
extension HostApp {
    /// The copy that runs now, or else the one that macOS would open.
    var location: URL? {
        guard let bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    /// Opening is what a click in the Dock does: an app that runs comes to the
    /// front, also when its windows are hidden or closed.
    /// False if the app is not on this Mac any more.
    func bringToFront() -> Bool {
        guard let location else { return false }
        NSWorkspace.shared.openApplication(at: location, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
