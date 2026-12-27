import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func reminderPreferences() throws -> ReminderPreferencesModel {
        lock.withLock { reminderChoices }
    }

    @discardableResult
    public func setReminderEnabled(_ kind: ReminderKindModel, enabled: Bool) throws -> ReminderPreferencesModel {
        lock.withLock {
            if kind == .daily {
                reminderChoices.dailyEnabled = enabled
            } else {
                reminderChoices.kahfEnabled = enabled
            }
            return reminderChoices
        }
    }

    @discardableResult
    public func setReminderMinutes(_ kind: ReminderKindModel, minutes: UInt16) throws -> ReminderPreferencesModel {
        lock.withLock {
            guard minutes < 24 * 60 else { return reminderChoices }
            if kind == .daily {
                reminderChoices.dailyMinutes = minutes
            } else {
                reminderChoices.kahfMinutes = minutes
            }
            return reminderChoices
        }
    }

    public func recordReminderActivity(time _: LocalTimeContext) throws {}

    public func hasReadToday(time _: LocalTimeContext) throws -> Bool { false }

    /// Previews schedule nothing.
    public func plannedReminders(
        now _: LocalTimeContext,
        timeZoneId _: String,
        notificationsAllowed _: Bool
    ) throws -> [ReminderNotificationModel] {
        []
    }

    public func reminderLink(kind: ReminderKindModel) -> String {
        kind == .kahf ? "bayaan://mushaf?surah=18" : "bayaan://mushaf?surah=1"
    }

    public func reminderKindOf(identifier _: String) -> ReminderKindModel? { nil }
}
#endif
