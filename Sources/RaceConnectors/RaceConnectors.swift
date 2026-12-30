import Foundation
import RaceCore
import os

/// Every connector in the app. Add a new one here.
public enum RaceConnectors {
    /// Used by the helper.
    public static let push: [any PushConnector] = [
        ClaudeCodeActivity(), CodexActivity(), AntigravityActivity(),
    ]
    /// Shared by setup and polling so a Finder launch uses the same folders
    /// throughout. The helper uses only its own inherited environment.
    private static let folders = OSAllocatedUnfairLock(initialState: [String: String]())

    public static func findSettingsFolders() async {
        let paths = await LoginShell.settingsFolders(environment: ProcessInfo.processInfo.environment)
        folders.withLock { $0 = paths }
    }

    private static var environment: [String: String] {
        ProcessInfo.processInfo.environment.merging(folders.withLock { $0 }) { inherited, _ in inherited }
    }

    public static var poll: [any PollConnector] {
        let environment = environment
        return [ClaudeCodeLimits(home: .homeDirectory, environment: environment),
                CodexLimits(environment: environment), AntigravityLimits()]
    }
    /// The services that people connect in the first start. Made anew each time,
    /// because a service may have been installed since.
    public static var setups: [any ServiceSetup] {
        ServiceID.agentServices.compactMap { HookSetup(service: $0, environment: environment) }
    }
    public static let backup: any SettingsBackup = DiskImageBackup()
}
