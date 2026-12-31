import BayaanCoreModels
import Foundation
import UserNotifications

/// The tap on a reminder, kept until the app can open it. A tap can start the app, and the first start
/// after an update imports the old app's data before anything can open.
@MainActor
public final class ReminderTapInbox {
    public static let shared = ReminderTapInbox()

    private var waiting: String?
    private var opener: ((String) -> Void)?

    public init() {}

    public func receive(_ identifier: String) {
        if let opener {
            opener(identifier)
        } else {
            waiting = identifier
        }
    }

    /// Opens what was tapped before now, and everything tapped from now on.
    public func attach(_ opener: @escaping (String) -> Void) {
        self.opener = opener
        guard let identifier = waiting else { return }
        waiting = nil
        opener(identifier)
    }
}

/// Hands the system's notification events to the app (`ReminderNotificationsBridge.tsx`).
public final class ReminderNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    public static let shared = ReminderNotificationDelegate()

    /// Call before the app has finished launching, or the tap that started it is lost.
    public static func install() {
        UNUserNotificationCenter.current().delegate = shared
    }

    /// Whether a response is a tap on a reminder itself, not its dismissal.
    public static func isReminderTap(identifier: String, actionIdentifier: String) -> Bool {
        actionIdentifier == UNNotificationDefaultActionIdentifier
            && identifier.hasPrefix(ReminderNotificationModel.identifierPrefix)
    }

    /// A reminder that arrives while the app is open isn't shown: the person is already here.
    static func presentation(for identifier: String) -> UNNotificationPresentationOptions {
        identifier.hasPrefix(ReminderNotificationModel.identifierPrefix) ? [] : [.banner, .list, .sound]
    }

    public func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler(Self.presentation(for: notification.request.identifier))
    }

    public func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identifier = response.notification.request.identifier
        if Self.isReminderTap(identifier: identifier, actionIdentifier: response.actionIdentifier) {
            Task { @MainActor in
                ReminderTapInbox.shared.receive(identifier)
            }
        }
        completionHandler()
    }
}
