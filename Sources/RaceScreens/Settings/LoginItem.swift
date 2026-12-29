import ServiceManagement

/// Whether the Mac opens the app at login. The Mac keeps this, and people can
/// change it in System Settings too, so we always ask it.
@MainActor
struct LoginItem {
    enum Status { case on, off, needsApproval }

    var status: () -> Status
    var set: (Bool) throws -> Void

    static let system = LoginItem(
        status: {
            switch SMAppService.mainApp.status {
            case .enabled: .on
            case .requiresApproval: .needsApproval
            default: .off
            }
        },
        set: { try $0 ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() })
}

@MainActor
@Observable
final class LoginItemModel {
    private let item: LoginItem
    private(set) var status = LoginItem.Status.off
    private(set) var hasFailed = false

    init(_ item: LoginItem) {
        self.item = item
        look()
    }

    func look() { status = item.status() }

    var isOn: Bool {
        // Waiting for approval is on: the user asked for it.
        get { status != .off }
        set {
            do {
                try item.set(newValue)
                hasFailed = false
            } catch {
                NSLog("Cannot change open at login: \(error)")
                hasFailed = true
            }
            look()
        }
    }

    var note: String? {
        if status == .needsApproval { return "Allow it in System Settings, under Login Items" }
        return hasFailed ? "The Mac did not allow this change" : nil
    }
}
