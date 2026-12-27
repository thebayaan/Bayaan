import BayaanCoreModels
import BayaanUI
import Foundation

#if os(iOS)
import UIKit
#endif

extension BayaanAppCoordinator {
    /// Call once the runtime is up, which is after any import of the old app's data: before that the choices
    /// are all off, and planning with them would cancel every reminder.
    func startReminders(engine: any BayaanCoreModels.BayaanEngineProtocol) {
        let reminders = BayaanReminders(engine: engine, oldDataIsLeftOut: {
            RnUpgradeCoordinator.canImportLater(engine: engine)
        })
        BayaanReminders.current = reminders
        reminders.sync()
        ReminderTapInbox.shared.attach { [weak self] identifier in
            guard let url = BayaanReminders.current?.link(forReminder: identifier) else { return }
            self?.handleIncomingURL(url, isInitial: BayaanLaunchLinkTracker.consumeColdLaunchLink())
        }
    }

    /// Plans once more on the way out, so that a day just read loses its reminder.
    func syncRemindersLeavingTheApp() {
        guard let reminders = BayaanReminders.current else { return }
        #if os(iOS)
        let hold = ReminderBackgroundHold()
        Task { @MainActor in
            await reminders.sync().value
            hold.end()
        }
        #else
        reminders.sync()
        #endif
    }
}

#if os(iOS)
/// The time iOS gives an app that leaves the screen, given back exactly once.
@MainActor
private final class ReminderBackgroundHold {
    private var task = UIBackgroundTaskIdentifier.invalid

    init() {
        // The system keeps the handler, and with it this object, until the task ends.
        task = UIApplication.shared.beginBackgroundTask(withName: "BayaanReminders") {
            MainActor.assumeIsolated {
                self.end()
            }
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
#endif
