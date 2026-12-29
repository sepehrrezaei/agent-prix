import AppKit
import RaceCore
import SwiftUI
import UserNotifications

/// Sends alerts as notifications of the Mac.
@MainActor
public final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter
    private let openPanel: () -> Void

    private nonisolated static let hostApp = "hostApp"
    private static let withOpenButton = "withOpenButton"

    /// Nil outside a built app, such as with `swift run`: the Mac then has no
    /// notifications for us, and asking for them would end the app.
    public init?(openPanel: @escaping () -> Void) {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        center = .current()
        self.openPanel = openPanel
        super.init()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.withOpenButton,
                actions: [UNNotificationAction(identifier: "open", title: "Open")],
                intentIdentifiers: [])
        ])
    }

    /// Ends when the user has answered. The Mac asks only once, so later calls
    /// end at once.
    public func askForPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    public func isSwitchedOff() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    /// Does nothing without permission.
    public func send(_ alert: RaceAlert, withSound: Bool) {
        let request = Self.request(for: alert, withSound: withSound, now: Date())
        center.add(request) { error in
            if let error { NSLog("Cannot send a notification: \(error)") }
        }
    }

    static func request(for alert: RaceAlert, withSound: Bool, now: Date) -> UNNotificationRequest {
        let words = AlertWords(alert, now: now)
        let content = UNMutableNotificationContent()
        content.title = words.title
        content.body = words.text
        if withSound { content.sound = .default }
        if let app = alert.hostApp?.bundleIdentifier {
            content.userInfo = [hostApp: app]
            content.categoryIdentifier = withOpenButton
        }
        if let picture = picture(of: alert.service) { content.attachments = [picture] }
        return UNNotificationRequest(identifier: alert.identifier, content: content, trigger: nil)
    }

    /// Always in the calm style. A notification without it still says everything.
    private static func picture(of service: ServiceID) -> UNNotificationAttachment? {
        let view = CarView(service: service, size: CGSize(width: 92, height: 40))
            .frame(width: 120, height: 96)
            .background(Look.calm.palette.gauge)
            .environment(\.look, .calm)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return nil }
        // The Mac moves the file away when the notification is sent.
        let file = FileManager.default.temporaryDirectory.appending(path: "car-\(UUID().uuidString).png")
        do {
            try png.write(to: file)
            return try UNNotificationAttachment(identifier: "car", url: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
    }

    // MARK: Answers

    /// Also while one of our windows is in front.
    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// The "Open" button, or a click on the notification itself.
    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let app = response.notification.request.content.userInfo[Self.hostApp] as? String
        Task { @MainActor in
            if let app, HostApp(name: "", bundleIdentifier: app).bringToFront() { return }
            openPanel()
        }
        completionHandler()
    }
}

private extension RaceAlert {
    var hostApp: HostApp? {
        switch self {
        case .waiting(let agent), .finished(let agent): agent.hostApp
        case .low, .empty, .refuelled: nil
        }
    }

    /// News about the same agent or limit replaces the older notification.
    var identifier: String {
        switch self {
        case .waiting(let agent), .finished(let agent):
            "agent/\(agent.service.rawValue)/\(agent.id.session)"
        case .low(let tank, let limit), .empty(let tank, let limit), .refuelled(let tank, let limit):
            "limit/\(tank.account.service.rawValue)/\(tank.account.key)/\(limit.group ?? "")/\(limit.name)"
        }
    }
}
