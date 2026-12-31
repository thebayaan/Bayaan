import BayaanCoreModels
import Foundation
import UserNotifications

/// Whether this device lets the app show notifications (`notificationPermission.ts`).
public enum ReminderPermission: Hashable, Sendable {
    case granted
    /// Never asked: asking shows the system prompt.
    case undetermined
    /// Refused: only the phone's Settings can turn them back on.
    case blocked
}

/// What the reminders need of `UNUserNotificationCenter`, so that tests can stand in for it.
public protocol ReminderNotificationCenter: Sendable {
    func permission() async -> ReminderPermission
    /// Shows the system prompt.
    func requestPermission() async
    func pendingIdentifiers() async -> [String]
    func removePending(_ identifiers: [String]) async
    func add(_ reminder: ReminderNotificationModel) async throws
}

/// The system's notification center. The handlers are `@Sendable` because it calls them on a background
/// queue, where Swift 6 traps an isolated closure.
public struct SystemReminderNotificationCenter: ReminderNotificationCenter {
    public init() {}

    public func permission() async -> ReminderPermission {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { @Sendable settings in
                continuation.resume(returning: Self.permission(for: settings.authorizationStatus))
            }
        }
    }

    public func requestPermission() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in
                continuation.resume()
            }
        }
    }

    public func pendingIdentifiers() async -> [String] {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getPendingNotificationRequests { @Sendable requests in
                continuation.resume(returning: requests.map(\.identifier))
            }
        }
    }

    public func removePending(_ identifiers: [String]) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    public func add(_ reminder: ReminderNotificationModel) async throws {
        let request = Self.request(for: reminder)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            UNUserNotificationCenter.current().add(request) { @Sendable error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    static func permission(for status: UNAuthorizationStatus) -> ReminderPermission {
        switch status {
        case .notDetermined: return .undetermined
        case .authorized, .provisional: return .granted
        #if os(iOS)
        case .ephemeral: return .granted
        #endif
        case .denied: return .blocked
        @unknown default: return .blocked
        }
    }

    static func request(for reminder: ReminderNotificationModel) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default

        var time = DateComponents()
        // A phone set to another calendar, such as an Islamic one, would read the year in that one.
        time.calendar = Calendar(identifier: .gregorian)
        time.year = reminder.year
        time.month = reminder.month
        time.day = reminder.day
        time.hour = reminder.hour
        time.minute = reminder.minute

        return UNNotificationRequest(
            identifier: reminder.identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false)
        )
    }
}
