import Foundation

/// Reading reminders: the saved choices, the notifications to have pending, what counts as read
/// today and where a tap goes. The app asks for the permission and schedules.
public protocol BayaanRemindersBridge: AnyObject, Sendable {
    func reminderPreferences() throws -> ReminderPreferencesModel

    @discardableResult
    func setReminderEnabled(_ kind: ReminderKindModel, enabled: Bool) throws -> ReminderPreferencesModel

    /// A value past the end of the day changes nothing.
    @discardableResult
    func setReminderMinutes(_ kind: ReminderKindModel, minutes: UInt16) throws -> ReminderPreferencesModel

    /// A page read or a meaningful listen. It stays on the device, whatever the analytics consent.
    func recordReminderActivity(time: LocalTimeContext) throws

    func hasReadToday(time: LocalTimeContext) throws -> Bool

    /// Every reminder to have pending at `now`; none without the permission.
    func plannedReminders(
        now: LocalTimeContext,
        timeZoneId: String,
        notificationsAllowed: Bool
    ) throws -> [ReminderNotificationModel]

    /// The `bayaan://` link a tap opens. Ask at the time of the tap: the daily one goes to the page
    /// last read by then.
    func reminderLink(kind: ReminderKindModel) -> String

    /// `nil` for a notification that is not a reminder.
    func reminderKindOf(identifier: String) -> ReminderKindModel?
}
