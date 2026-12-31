import Foundation

/// The daily reading reminder and Surat Al-Kahf on Fridays (`services/notifications/reminderPlan.ts`).
public enum ReminderKindModel: String, CaseIterable, Hashable, Sendable {
    case daily
    case kahf
}

/// The reminder choices (`store/remindersStore.ts`). Times are local clock times in minutes after
/// midnight.
public struct ReminderPreferencesModel: Hashable, Sendable {
    public var dailyEnabled: Bool
    public var dailyMinutes: UInt16
    public var kahfEnabled: Bool
    public var kahfMinutes: UInt16

    public init(
        dailyEnabled: Bool = false,
        dailyMinutes: UInt16 = 20 * 60,
        kahfEnabled: Bool = false,
        kahfMinutes: UInt16 = 10 * 60
    ) {
        self.dailyEnabled = dailyEnabled
        self.dailyMinutes = dailyMinutes
        self.kahfEnabled = kahfEnabled
        self.kahfMinutes = kahfMinutes
    }

    public var anyEnabled: Bool { dailyEnabled || kahfEnabled }

    public func isEnabled(_ kind: ReminderKindModel) -> Bool {
        kind == .daily ? dailyEnabled : kahfEnabled
    }

    public func minutes(_ kind: ReminderKindModel) -> UInt16 {
        kind == .daily ? dailyMinutes : kahfMinutes
    }
}

/// One notification to have pending, at a local date and time of the device.
public struct ReminderNotificationModel: Hashable, Sendable {
    /// Every identifier the apps schedule starts with this, also the React Native app's.
    public static let identifierPrefix = "bayaan-reminder:"

    public let kind: ReminderKindModel
    public let identifier: String
    public let year: Int
    public let month: Int
    public let day: Int
    public let hour: Int
    public let minute: Int
    public let title: String
    public let body: String

    public init(
        kind: ReminderKindModel,
        identifier: String,
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        title: String,
        body: String
    ) {
        self.kind = kind
        self.identifier = identifier
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.title = title
        self.body = body
    }
}
