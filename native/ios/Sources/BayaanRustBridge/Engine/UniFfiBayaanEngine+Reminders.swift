import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func reminderPreferences() throws -> BayaanCoreModels.ReminderPreferencesModel {
        try mapError { try rawEngine.reminderPreferences().toCoreModel() }
    }

    @discardableResult
    public func setReminderEnabled(
        _ kind: BayaanCoreModels.ReminderKindModel,
        enabled: Bool
    ) throws -> BayaanCoreModels.ReminderPreferencesModel {
        try mapError { try rawEngine.setReminderEnabled(kind: kind.toFfi(), enabled: enabled).toCoreModel() }
    }

    @discardableResult
    public func setReminderMinutes(
        _ kind: BayaanCoreModels.ReminderKindModel,
        minutes: UInt16
    ) throws -> BayaanCoreModels.ReminderPreferencesModel {
        try mapError { try rawEngine.setReminderMinutes(kind: kind.toFfi(), minutes: minutes).toCoreModel() }
    }

    public func recordReminderActivity(time: BayaanCoreModels.LocalTimeContext) throws {
        try mapError { try rawEngine.recordReminderActivity(time: time.toFfi()) }
    }

    public func hasReadToday(time: BayaanCoreModels.LocalTimeContext) throws -> Bool {
        try mapError { try rawEngine.hasReadToday(time: time.toFfi()) }
    }

    public func plannedReminders(
        now: BayaanCoreModels.LocalTimeContext,
        timeZoneId: String,
        notificationsAllowed: Bool
    ) throws -> [BayaanCoreModels.ReminderNotificationModel] {
        // With nothing named as pending, the plan is every reminder wanted.
        try mapError {
            try rawEngine.reminderSyncPlan(
                now: now.toFfi(),
                timeZoneId: timeZoneId,
                notificationsAllowed: notificationsAllowed,
                scheduled: []
            ).schedule.map { $0.toCoreModel() }
        }
    }

    public func reminderLink(kind: BayaanCoreModels.ReminderKindModel) -> String {
        rawEngine.reminderLink(kind: kind.toFfi())
    }

    public func reminderKindOf(identifier: String) -> BayaanCoreModels.ReminderKindModel? {
        rawEngine.reminderKindOf(identifier: identifier)?.toCoreModel()
    }
}
