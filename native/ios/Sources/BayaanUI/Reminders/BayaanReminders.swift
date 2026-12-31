import BayaanCoreModels
import Foundation
import Observation

/// The app's reminders (`ReminderNotificationsBridge.tsx`, `reminderScheduler.ts`): the choices, the
/// notification permission and the pending notifications that follow from them.
@MainActor
@Observable
public final class BayaanReminders {
    /// The app's instance, set at launch. The settings page and the reading and listening trackers
    /// reach it here.
    public static var current: BayaanReminders?

    public private(set) var preferences = ReminderPreferencesModel()
    /// `nil` until first read.
    public private(set) var permission: ReminderPermission?

    @ObservationIgnored private let engine: any BayaanRemindersBridge
    @ObservationIgnored private let center: any ReminderNotificationCenter
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let timeZone: @Sendable () -> TimeZone
    @ObservationIgnored private let oldDataIsLeftOut: @Sendable () -> Bool
    @ObservationIgnored private var choseSinceLaunch = false
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var syncAgain = false

    public init(
        engine: any BayaanRemindersBridge,
        center: any ReminderNotificationCenter = SystemReminderNotificationCenter(),
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: @escaping @Sendable () -> TimeZone = { TimeZone.current },
        oldDataIsLeftOut: @escaping @Sendable () -> Bool = { false }
    ) {
        self.engine = engine
        self.center = center
        self.now = now
        self.timeZone = timeZone
        self.oldDataIsLeftOut = oldDataIsLeftOut
        preferences = (try? engine.reminderPreferences()) ?? ReminderPreferencesModel()
    }

    /// A reminder is on and the phone will not show it.
    public var showsPermissionNotice: Bool {
        preferences.anyEnabled && permission != nil && permission != .granted
    }

    /// Turning a reminder on is the only thing that asks for the permission. A refusal keeps the choice.
    @discardableResult
    public func setEnabled(_ enabled: Bool, for kind: ReminderKindModel) -> Task<Void, Never> {
        choseSinceLaunch = true
        preferences = (try? engine.setReminderEnabled(kind, enabled: enabled)) ?? preferences
        guard enabled, permission != .granted else { return sync() }
        return Task { await askForPermission() }
    }

    @discardableResult
    public func setMinutes(_ minutes: UInt16, for kind: ReminderKindModel) -> Task<Void, Never> {
        choseSinceLaunch = true
        preferences = (try? engine.setReminderMinutes(kind, minutes: minutes)) ?? preferences
        return sync()
    }

    /// Shows the system prompt when the person was never asked, then plans with the answer.
    public func askForPermission() async {
        if await center.permission() == .undetermined {
            await center.requestPermission()
        }
        await refresh()
        await sync().value
    }

    /// Reads the choices and the permission again: either may have changed outside the settings page.
    public func refresh() async {
        preferences = (try? engine.reminderPreferences()) ?? preferences
        permission = await center.permission()
    }

    /// Makes the pending notifications match the choices. Never asks for the permission. Calls made
    /// during a run become one more run.
    @discardableResult
    public func sync() -> Task<Void, Never> {
        if let running = syncTask {
            syncAgain = true
            return running
        }
        let task = Task {
            repeat {
                syncAgain = false
                await syncOnce()
            } while syncAgain
            syncTask = nil
        }
        syncTask = task
        return task
    }

    /// A page was read or a surah listened to: today's daily reminder goes. Only the day's first one
    /// changes anything.
    @discardableResult
    public func noteActivity() -> Task<Void, Never>? {
        let time = localTime(in: timeZone())
        guard (try? engine.hasReadToday(time: time)) != true,
              (try? engine.recordReminderActivity(time: time)) != nil
        else { return nil }
        return sync()
    }

    /// Where a tap on the notification goes, or nil when it is not a reminder.
    public func link(forReminder identifier: String) -> URL? {
        engine.reminderKindOf(identifier: identifier)
            .flatMap { URL(string: engine.reminderLink(kind: $0)) }
    }

    private static func date(of reminder: ReminderNotificationModel, in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(
            year: reminder.year,
            month: reminder.month,
            day: reminder.day,
            hour: reminder.hour,
            minute: reminder.minute
        ))
    }

    private func localTime(in zone: TimeZone) -> LocalTimeContext {
        LocalTimeContext.now(date: now(), timeZone: zone)
    }

    private func syncOnce() async {
        permission = await center.permission()
        // The old app's data was left out of this one, so its choices are unknown here and all read as off.
        // What it left scheduled stays until a reminder is chosen here.
        let chosen = (try? engine.reminderPreferences()) ?? preferences
        if !chosen.anyEnabled, !choseSinceLaunch, oldDataIsLeftOut() {
            return
        }
        let zone = timeZone()
        let instant = now()
        guard let wanted = try? engine.plannedReminders(
            now: localTime(in: zone),
            timeZoneId: zone.identifier,
            notificationsAllowed: permission == .granted
        ) else { return }
        // Every pending reminder goes first, also the ones that the React Native app left scheduled.
        let pending = await center.pendingIdentifiers()
        await center.removePending(pending.filter { $0.hasPrefix(ReminderNotificationModel.identifierPrefix) })
        // On the night the clocks go back an hour comes twice: a time that passed in the first is not set again.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        for reminder in wanted where Self.date(of: reminder, in: calendar).map({ $0 > instant }) ?? true {
            try? await center.add(reminder)
        }
    }
}
