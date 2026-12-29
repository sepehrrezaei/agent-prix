import RaceCore

/// Every connector in the app. Add a new one here.
public enum RaceConnectors {
    /// Used by the helper.
    public static let push: [any PushConnector] = [
        ClaudeCodeActivity(), CodexActivity(), AntigravityActivity(),
    ]
    /// Used by the app.
    public static let poll: [any PollConnector] = [ClaudeCodeLimits(), CodexLimits(), AntigravityLimits()]
    /// The services that people connect in the first start. Made anew each time,
    /// because a service may have been installed since.
    public static var setups: [any ServiceSetup] {
        ServiceID.agentServices.compactMap { HookSetup(service: $0) }
    }
    public static let backup: any SettingsBackup = DiskImageBackup()
}
