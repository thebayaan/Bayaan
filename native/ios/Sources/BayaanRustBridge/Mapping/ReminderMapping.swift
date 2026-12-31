import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.ReminderKindModel {
    func toFfi() -> BayaanFFI.FfiReminderKind {
        switch self {
        case .daily: return .daily
        case .kahf: return .kahf
        }
    }
}

extension BayaanFFI.FfiReminderKind {
    func toCoreModel() -> BayaanCoreModels.ReminderKindModel {
        switch self {
        case .daily: return .daily
        case .kahf: return .kahf
        }
    }
}

extension BayaanFFI.FfiReminderPreferences {
    func toCoreModel() -> BayaanCoreModels.ReminderPreferencesModel {
        BayaanCoreModels.ReminderPreferencesModel(
            dailyEnabled: dailyEnabled,
            dailyMinutes: dailyMinutes,
            kahfEnabled: kahfEnabled,
            kahfMinutes: kahfMinutes
        )
    }
}

extension BayaanFFI.FfiReminderNotification {
    func toCoreModel() -> BayaanCoreModels.ReminderNotificationModel {
        BayaanCoreModels.ReminderNotificationModel(
            kind: kind.toCoreModel(),
            identifier: identifier,
            year: Int(year),
            month: Int(month),
            day: Int(day),
            hour: Int(hour),
            minute: Int(minute),
            title: title,
            body: body
        )
    }
}
