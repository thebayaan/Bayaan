import BayaanUI
import Foundation

#if os(iOS)
import BackgroundTasks
import CarPlay
import Intents
import Observation
import UIKit
import UserNotifications

/// Objective-C visible CarPlay scene delegate matching `Info.plist`'s
/// `CPTemplateApplicationSceneSessionRoleApplication` -> `CarPlaySceneDelegate`.
///
/// Forwards all CarPlay template lifecycle events to `BayaanUI.BayaanCarPlaySceneDelegate`.
@MainActor
@objc(CarPlaySceneDelegate)
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private let delegate = BayaanCarPlaySceneDelegate()

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        delegate.templateApplicationScene(templateApplicationScene, didConnect: interfaceController)
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        delegate.templateApplicationScene(templateApplicationScene, didDisconnectInterfaceController: interfaceController)
    }

    func contentStyleDidChange(_ contentStyle: UIUserInterfaceStyle) {
        delegate.contentStyleDidChange(contentStyle)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        delegate.sceneDidBecomeActive(scene)
    }
}

/// Pre-`UIApplicationMain` scene-session migration for in-place upgrades from shipped RN v2.2.1 (`build 940`)
/// to Native Swift (`build 941`, `ADR-008`).
///
/// Why this must run before `BayaanApp.main()` (`UIApplicationMain`):
/// - Shipped RN v2.2.1 persisted a `UIWindowSceneSessionRoleApplication` session named `"Phone"`
///   inside the app sandbox's `Library/Saved Application State/<bundleID>.savedState/KnownSceneSessions/data.data`.
/// - When UIKit restores that known `"Phone"` session during `UIApplicationMain`, it bypasses
///   `application(_:configurationForConnecting:options:)` and resolves `delegateClass == nil`
///   (since Native Swift's `Info.plist` intentionally omits `UIWindowSceneSessionRoleApplication`
///   so SwiftUI's `AppSceneDelegate` owns `WindowGroup`).
/// - On iPhone (`supportsMultipleScenes == false`), UIKit ignores post-launch
///   `requestSceneSessionDestruction` / `activateSceneSession` calls, trapping the upgraded app on a
///   black screen with 0 windows.
/// - Purging only legacy `"Phone"` entries from `KnownSceneSessions/data.data` before `UIApplicationMain`
///   lets UIKit route SpringBoard's reconnected `sceneID` through `configurationForConnecting` directly
///   to SwiftUI's `AppSceneDelegate` on the very first post-upgrade launch (both iPhone and iPad).
enum LegacyReactNativeSceneMigration {
    static let legacyConfigurationName = "Phone"
    static let windowApplicationRole = "UIWindowSceneSessionRoleApplication"

    @discardableResult
    static func purgeStalePhoneSceneSessionsIfNeeded(
        libraryDirectory: URL? = nil,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        fileManager: FileManager = .default
    ) -> Int {
        guard let bundleId = bundleIdentifier, !bundleId.isEmpty else { return 0 }
        guard let libraryURL = libraryDirectory
            ?? fileManager.urls(for: .libraryDirectory, in: .userDomainMask).first
        else {
            return 0
        }

        let dataURL = libraryURL
            .appendingPathComponent("Saved Application State", isDirectory: true)
            .appendingPathComponent("\(bundleId).savedState", isDirectory: true)
            .appendingPathComponent("KnownSceneSessions", isDirectory: true)
            .appendingPathComponent("data.data", isDirectory: false)

        return purgeStalePhoneSceneSessions(at: dataURL, fileManager: fileManager)
    }

    @discardableResult
    static func purgeStalePhoneSceneSessions(
        at dataURL: URL,
        fileManager: FileManager = .default
    ) -> Int {
        guard fileManager.fileExists(atPath: dataURL.path),
              let rawData = try? Data(contentsOf: dataURL),
              let plist = try? PropertyListSerialization.propertyList(
                  from: rawData,
                  options: [],
                  format: nil
              ) as? [String: Data]
        else {
            return 0
        }

        var retained: [String: Data] = [:]
        var removedCount = 0

        for (sessionId, archivedSessionData) in plist {
            if isArchivedLegacyPhoneSession(archivedSessionData) {
                removedCount += 1
            } else {
                retained[sessionId] = archivedSessionData
            }
        }

        guard removedCount > 0 else { return 0 }

        if retained.isEmpty {
            try? fileManager.removeItem(at: dataURL)
        } else if let updatedData = try? PropertyListSerialization.data(
            fromPropertyList: retained,
            format: .binary,
            options: 0
        ) {
            try? updatedData.write(to: dataURL, options: .atomic)
        }
        return removedCount
    }

    static func isArchivedLegacyPhoneSession(_ archivedSessionData: Data) -> Bool {
        guard let archive = try? PropertyListSerialization.propertyList(
            from: archivedSessionData,
            options: [],
            format: nil
        ) as? [String: Any],
              let objects = archive["$objects"] as? [Any]
        else {
            return false
        }

        let hasSceneConfigDict = objects.contains { element in
            guard let dict = element as? [String: Any] else { return false }
            return dict["_UISceneConfigurationName"] != nil
                && dict["_UISceneConfigurationSessionRole"] != nil
        }
        guard hasSceneConfigDict else { return false }

        let stringObjects = Set(objects.compactMap { $0 as? String })
        return stringObjects.contains(legacyConfigurationName)
            && stringObjects.contains(windowApplicationRole)
    }
}

/// Lightweight legacy migration shim for in-place upgrades from shipped RN v2.2.1 (`build 940`),
/// whose persisted `"Phone"` `UISceneSession` references `Bayaan.SceneDelegate`.
///
/// Intentionally omitted from `Info.plist` (`UIWindowSceneSessionRoleApplication`):
/// - Fresh installs never instantiate `SceneDelegate`; SwiftUI's `AppSceneDelegate` owns `WindowGroup`.
/// - In-place upgrades where SpringBoard reconnects a persisted `"Phone"` session self-heal by
///   destroying the stale RN session and activating a fresh default SwiftUI scene.
@MainActor
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var hasMigratedSession = false

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard session.role == .windowApplication, !hasMigratedSession else { return }
        hasMigratedSession = true

        let forwardedActivity = connectionOptions.userActivities.first
        BayaanAppDelegate.replaceLegacyReactNativeSession(
            session,
            in: UIApplication.shared,
            userActivity: forwardedActivity
        )
    }
}

/// The app has one window, as in RN (`plugins/bayaan-car/SceneDelegate.swift`): a second one is closed
/// as it opens, and the link it carried goes to the window already there. Playback, sheets, links and
/// keyboard shortcuts are shared state that two windows would take from each other.
/// `@Observable` puts it in the environment of its window's views.
@MainActor
@Observable
final class ExtraWindowSceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        UIApplication.shared.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
        for context in connectionOptions.urlContexts {
            BayaanAppCoordinator.shared.handleIncomingURL(context.url)
        }
        for activity in connectionOptions.userActivities {
            BayaanAppCoordinator.shared.handleUserActivity(activity)
        }
    }
}

/// Ensures `BGTask.setTaskCompleted(success:)` is called at most once across work completion
/// and iOS expiration callbacks under Swift 6 strict concurrency.
private final class BackgroundRefreshCompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private nonisolated(unsafe) let bgTask: BGTask
    private var completed = false
    private var workTask: Task<Void, Never>?

    init(bgTask: BGTask) {
        self.bgTask = bgTask
    }

    func bind(task: Task<Void, Never>) {
        lock.lock()
        let alreadyCompleted = completed
        if !alreadyCompleted {
            workTask = task
        }
        lock.unlock()
        if alreadyCompleted {
            task.cancel()
        }
    }

    func complete(success: Bool) {
        lock.lock()
        guard !completed else {
            lock.unlock()
            return
        }
        completed = true
        let taskToCancel = success ? nil : workTask
        workTask = nil
        lock.unlock()
        taskToCancel?.cancel()
        bgTask.setTaskCompleted(success: success)
    }
}

/// SwiftUI-safe `UIApplicationDelegate` attached via `@UIApplicationDelegateAdaptor` (`ADR-008`).
///
/// Architectural invariant (`B-4`):
/// - Inherits `UIResponder` so `buildMenu(with:)`, `canPerformAction(_:withSender:)`, and
///   `@objc func bayaanKeyCommand(_:)` participate directly in UIKit's responder chain for iPad
///   hardware keyboard shortcuts (`develop-ref/ios/Bayaan/AppDelegate.swift`).
/// - Returns a `CarPlay` `UISceneConfiguration` ONLY when `connectingSceneSession.role == .carTemplateApplication`.
/// - Leaves the app's one `UIWindowSceneSessionRoleApplication` scene with `delegateClass == nil` so SwiftUI's
///   native `AppSceneDelegate` owns `WindowGroup`, `.onOpenURL`, `.onContinueUserActivity`. A second window
///   gets `ExtraWindowSceneDelegate`, which closes it.
/// - Self-heals persisted RN v2.2.1 `"Phone"` scene sessions during in-place upgrades (`build 940 -> 941`).
@MainActor
final class BayaanAppDelegate: UIResponder, UIApplicationDelegate {
    static let audioBackgroundTaskIdentifier = "com.bayaan.app.audio"
    static let widgetRefreshBackgroundTaskIdentifier = "com.bayaan.app.widget-refresh"
    static let legacyReactNativeSceneConfigurationName = "Phone"

    /// Hook set by `BayaanAppCoordinator` so background `BGAppRefreshTask` refreshes Rust widget snapshots.
    static var onWidgetBackgroundRefresh: (@MainActor () -> Void)?
    /// Optional async background refresh hook cooperating with `BGAppRefreshTask` cancellation on expiration.
    static var onWidgetBackgroundRefreshAsync: (@MainActor () async -> Void)?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if launchOptions?[.url] != nil || launchOptions?[.userActivityDictionary] != nil {
            BayaanLaunchLinkTracker.markColdLaunchLinkDetected()
        }
        registerBackgroundTasks()
        // Before this returns, or the tap on a reminder that started the app is lost.
        ReminderNotificationDelegate.install()
        // A background launch may never create a scene, and widget and Siri commands need the runtime.
        _ = BayaanAppCoordinator.shared
        cleanupLegacyReactNativeSessions(in: application)
        // Defer App Shortcuts parameter donation off synchronous didFinishLaunching so Frame 1 commits immediately.
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(600))
            BayaanAppShortcutsRefresher.refresh()
        }
        return true
    }

    // MARK: - Orientation Policy (`M9-M5`: iPhone Portrait Lock Outside Mushaf; iPad Always Free)

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        BayaanOrientationPolicy.shared.supportedInterfaceOrientations
    }

    // MARK: - iPad Hardware Keyboard Shortcuts (`KeyCommandCenter.swift` 1:1)

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        BayaanKeyCommandCenter.shared.buildMenu(with: builder)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == BayaanKeyCommandCenter.action {
            return BayaanKeyCommandCenter.shared.canPerform(sender)
        }
        return super.canPerformAction(action, withSender: sender)
    }

    @objc func bayaanKeyCommand(_ sender: UIKeyCommand) {
        BayaanKeyCommandCenter.shared.perform(sender)
    }

    // MARK: - Siri INPlayMediaIntent (`CarSiri.swift` Backed by Rust `carVoiceSearch`)

    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        if intent is INPlayMediaIntent {
            return BayaanCarSiriHandler.shared
        }
        return nil
    }

    func application(
        _ application: UIApplication,
        handle intent: INIntent,
        completionHandler: @escaping (INIntentResponse) -> Void
    ) {
        if let playIntent = intent as? INPlayMediaIntent {
            BayaanCarSiriHandler.shared.handle(intent: playIntent, completion: completionHandler)
            return
        }
        completionHandler(INPlayMediaIntentResponse(code: .failure, userActivity: nil))
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        // Before the link check: a link carried by a second window is never a cold launch.
        if connectingSceneSession.role == .windowApplication,
           Self.hasConnectedWindow(in: application, besides: connectingSceneSession)
        {
            let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
            config.delegateClass = ExtraWindowSceneDelegate.self
            return config
        }
        // A tap on a reminder is a link too: the last reader must not be restored over its page.
        let tappedReminder = options.notificationResponse.map { response in
            ReminderNotificationDelegate.isReminderTap(
                identifier: response.notification.request.identifier,
                actionIdentifier: response.actionIdentifier
            )
        } ?? false
        if tappedReminder || !options.urlContexts.isEmpty || options.userActivities.contains(where: { activity in
            activity.activityType == NSUserActivityTypeBrowsingWeb
                || activity.webpageURL != nil
                || activity.userInfo?["url"] != nil
                || activity.activityType == "com.apple.corespotlightitem"
        }) {
            BayaanLaunchLinkTracker.markColdLaunchLinkDetected()
        }
        if connectingSceneSession.role == .carTemplateApplication {
            let config = UISceneConfiguration(
                name: "CarPlay",
                sessionRole: connectingSceneSession.role
            )
            config.sceneClass = CPTemplateApplicationScene.self
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }
        // Explicitly leave phone/iPad UIWindowSceneSessionRoleApplication under SwiftUI's AppSceneDelegate.
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = nil
        return config
    }

    static func scheduleWidgetBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: widgetRefreshBackgroundTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        final class CompletionBox: @unchecked Sendable {
            let handler: () -> Void
            init(_ handler: @escaping () -> Void) { self.handler = handler }
        }
        let box = CompletionBox(completionHandler)
        BayaanDownloadExecutor.registerBackgroundCompletionHandler(
            { box.handler() },
            forIdentifier: identifier
        )
    }

    /// The RN session being replaced after an upgrade does not count: its replacement connects beside it.
    private static func hasConnectedWindow(in application: UIApplication, besides session: UISceneSession) -> Bool {
        application.connectedScenes.contains { scene in
            scene.session.role == .windowApplication
                && scene.session !== session
                && scene.activationState != .unattached
                && !isLegacyReactNativeSession(scene.session)
        }
    }

    static func isLegacyReactNativeSession(_ session: UISceneSession) -> Bool {
        guard session.role == .windowApplication else { return false }
        return session.configuration.name == legacyReactNativeSceneConfigurationName
            || session.configuration.delegateClass == SceneDelegate.self
    }

    static func replaceLegacyReactNativeSession(
        _ session: UISceneSession,
        in application: UIApplication,
        userActivity: NSUserActivity? = nil
    ) {
        var activationRequest = UISceneSessionActivationRequest(role: .windowApplication)
        activationRequest.userActivity = userActivity
        application.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
        application.activateSceneSession(for: activationRequest, errorHandler: nil)
    }

    private func cleanupLegacyReactNativeSessions(in application: UIApplication) {
        let legacySessions = application.openSessions.filter { Self.isLegacyReactNativeSession($0) }
        guard !legacySessions.isEmpty else { return }

        for session in legacySessions {
            application.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
        }
        let activationRequest = UISceneSessionActivationRequest(role: .windowApplication)
        application.activateSceneSession(for: activationRequest, errorHandler: nil)
    }

    /// The handlers are `@Sendable` so that they do not inherit this class's `@MainActor` isolation:
    /// `BGTaskScheduler` calls them on a background queue, where Swift 6 traps an isolated closure.
    private func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.audioBackgroundTaskIdentifier,
            using: nil
        ) { @Sendable task in
            let gate = BackgroundRefreshCompletionGate(bgTask: task)
            task.expirationHandler = { @Sendable in
                gate.complete(success: false)
            }
            gate.complete(success: true)
        }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.widgetRefreshBackgroundTaskIdentifier,
            using: nil
        ) { @Sendable task in
            let gate = BackgroundRefreshCompletionGate(bgTask: task)
            task.expirationHandler = { @Sendable in
                gate.complete(success: false)
            }
            let work = Task { @MainActor in
                Self.scheduleWidgetBackgroundRefresh()
                guard !Task.isCancelled else {
                    gate.complete(success: false)
                    return
                }
                if let asyncRefresh = Self.onWidgetBackgroundRefreshAsync {
                    await asyncRefresh()
                } else {
                    Self.onWidgetBackgroundRefresh?()
                }
                gate.complete(success: !Task.isCancelled)
            }
            gate.bind(task: work)
        }
    }
}
#endif
