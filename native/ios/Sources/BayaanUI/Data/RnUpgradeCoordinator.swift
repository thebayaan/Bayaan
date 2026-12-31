import BayaanCoreModels
import Foundation
import Observation
import SwiftUI
#if os(iOS) && canImport(UIKit)
import UIKit
#endif

// MARK: - M10 React Native v2.x -> Bayaan 4.0 Thin Swift Startup Upgrade Coordinator

/// Fatal upgrade errors surfaced cleanly to `AppErrorScreen` (never `fatalError`, never deletes legacy RN files).
public enum RnUpgradeError: Error, LocalizedError, Equatable, Sendable {
    case migrationFailed(String)
    case verificationFailed(mismatches: [String])
    case cancelled

    public var errorDescription: String? {
        switch self {
        case let .migrationFailed(message):
            return message
        case let .verificationFailed(mismatches):
            let summary = mismatches.prefix(3).joined(separator: "; ")
            return summary.isEmpty
                ? "Upgrade verification failed."
                : "Upgrade verification failed: \(summary)"
        case .cancelled:
            return "Upgrade migration was cancelled."
        }
    }

    /// SQLite, Rust and iOS each word a full disk in their own way.
    var isDiskFull: Bool {
        guard case let .migrationFailed(message) = self else { return false }
        let text = message.lowercased()
        return ["disk is full", "disk full", "no space left", "enospc"].contains { text.contains($0) }
    }

    /// What the error screen says. The technical reason would not help the user.
    public func userMessage(engine: any BayaanEngineProtocol) -> String {
        let isArabic = engine.currentLanguage() == .ar
        let key = isDiskFull ? "native:upgrade.diskFull" : "native:upgrade.failed"
        let fallback = isDiskFull
            ? (isArabic
                ? "لا توجد مساحة تخزين كافية لتحديث مكتبتك. أخلِ بعض المساحة ثم أعد المحاولة."
                : "There isn't enough free storage to update your library. Free up some space, then try again.")
            : (isArabic
                ? "تعذّر إكمال نقل البيانات. بياناتك السابقة محفوظة بأمان، يُرجى إعادة المحاولة."
                : "Couldn't finish updating your library. Your previous data is safe. Please try again.")
        return AppErrorScreen.safeText({ engine.translate(key) }, key: key, fallback: fallback)
    }
}

/// Completed upgrade payload returned after Rust migration and verification both pass.
public struct RnUpgradeOutcome: Equatable, Sendable {
    public let report: RnV2FullMigrationReportModel
    public let verification: MigrationVerificationReportModel
    public let paths: IosMigrationPathsModel

    public init(
        report: RnV2FullMigrationReportModel,
        verification: MigrationVerificationReportModel,
        paths: IosMigrationPathsModel
    ) {
        self.report = report
        self.verification = verification
        self.paths = paths
    }
}

/// Observable startup upgrade lifecycle state driven strictly by Rust `BayaanEngineProtocol` events & results.
public enum RnUpgradeState: Equatable, Sendable {
    case idle
    case notNeeded
    case migrating(stage: String, completedStages: UInt32, totalStages: UInt32)
    case completed(RnUpgradeOutcome)
    case failed(String)

    public var isMigrating: Bool {
        if case .migrating = self { return true }
        return false
    }

    public var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    public var errorMessage: String? {
        if case let .failed(message) = self { return message }
        return nil
    }

    public var progressFraction: Double {
        switch self {
        case .idle, .notNeeded, .failed:
            return 0
        case let .migrating(_, completed, total):
            guard total > 0 else { return 0 }
            return min(1.0, max(0.0, Double(completed) / Double(total)))
        case .completed:
            return 1.0
        }
    }
}

/// Result of the sub-millisecond cold-launch migration probe via Rust journal & read-only stat check.
public enum RnUpgradeRequirement: Equatable, Sendable {
    case notNeeded
    case required(IosMigrationPathsModel)
}

/// iOS app & App Group container roots gathered by Swift and forwarded verbatim to Rust.
public struct RnUpgradeContainerPaths: Equatable, Sendable {
    public let documentsDir: URL
    public let applicationSupportDir: URL
    public let cachesDir: URL
    public let appGroupDir: URL?
    public let bundleIdentifier: String

    public init(
        documentsDir: URL,
        applicationSupportDir: URL,
        cachesDir: URL,
        appGroupDir: URL?,
        bundleIdentifier: String = "com.bayaan.app"
    ) {
        self.documentsDir = documentsDir
        self.applicationSupportDir = applicationSupportDir
        self.cachesDir = cachesDir
        self.appGroupDir = appGroupDir
        self.bundleIdentifier = bundleIdentifier
    }

    /// Resolves the live iOS container paths (`Documents`, `Library/Application Support`,
    /// `Library/Caches`, and App Group container `group.com.bayaan.app`).
    public static func current(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        appGroupIdentifier: String = RnUpgradeCoordinator.appGroupSuiteName,
        fileManager: FileManager = .default
    ) -> RnUpgradeContainerPaths {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let appGroup = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
        let resolvedBundleId: String
        if let candidate = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           !candidate.isEmpty
        {
            resolvedBundleId = candidate
        } else {
            resolvedBundleId = "com.bayaan.app"
        }
        return RnUpgradeContainerPaths(
            documentsDir: docs,
            applicationSupportDir: appSupport,
            cachesDir: caches,
            appGroupDir: appGroup,
            bundleIdentifier: resolvedBundleId
        )
    }
}

/// Thread-safe cancellation box so `RnUpgradeCoordinator.deinit` cancels safely under Swift 6 strict concurrency.
private final class UpgradeCancellationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var token: (any EngineCancellationToken)?
    private var task: Task<Result<RnUpgradeOutcome, RnUpgradeError>, Never>?

    func start(
        token: any EngineCancellationToken,
        task: Task<Result<RnUpgradeOutcome, RnUpgradeError>, Never>
    ) {
        lock.lock()
        let prevToken = self.token
        let prevTask = self.task
        self.token = token
        self.task = task
        lock.unlock()
        prevToken?.cancel()
        prevTask?.cancel()
    }

    func clear() {
        lock.lock()
        self.token = nil
        self.task = nil
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        let curToken = self.token
        let curTask = self.task
        self.token = nil
        self.task = nil
        lock.unlock()
        curToken?.cancel()
        curTask?.cancel()
    }
}

/// Thin Swift coordinator for M10 React Native v2.x -> Bayaan 4.0 in-place upgrades.
///
/// Architectural contract:
/// - **Zero duplicated migration logic in Swift**: Swift ONLY gathers iOS container paths,
///   serializes the 9 App Group `UserDefaults` keys + `Locale.preferredLanguages`, invokes Rust
///   `migrateIosRnV2` & `verifyIosRnV2Migration` off the main thread before UI stores hydrate,
///   and forwards `MigrationProgress` updates.
/// - **Sub-millisecond fast-path** on fresh installs and already-migrated launches via Rust
///   `isRnV2MigrationCompleted()` and `hasIosRnV2LegacyData(paths:)`.
/// - **Non-destructive**: NEVER deletes or mutates legacy RN SQLite DBs, MMKV files,
///   `RCTAsyncLocalStorage_V1` files, or downloaded media artifacts, and NEVER calls `fatalError`.
@MainActor
@Observable
public final class RnUpgradeCoordinator {
    public nonisolated static let appGroupSuiteName = "group.com.bayaan.app"

    /// Exact 9 iOS App Group `UserDefaults` keys defined in `user_migration_contract_reference.json`.
    public nonisolated static let appGroupDefaultsKeys: [String] = [
        "widgets.pendingTasbeeh",
        "widgets.adhkarSession",
        "widgets.pendingEvents",
        "widgets.artworkRequests",
        "widgets.commandsHandledThrough",
        "widgets.adhkarPlaybackOverride",
        "widgets.playbackOverride",
        "widgets.commandQueue",
        "bayaanShareKey",
    ]

    nonisolated static let shareExtensionKey = "bayaanShareKey"

    /// Exact `widgets.pendingTasbeeh` payload the latest migration run handed to Rust, kept until those taps
    /// are taken out of the live queue so an interrupted upgrade cannot count them twice.
    nonisolated static let migratingTasbeehKey = "rnUpgrade.migratingPendingTasbeeh"

    private nonisolated static let widgetJournalStage = "widgets_and_app_group"
    /// The stage that imports the analytics choice.
    private nonisolated static let preferencesJournalStage = "key_value_and_mmkv"

    /// Set once analytics was switched off for a missing import. The same key as on Android.
    nonisolated static let analyticsChoiceSettledKey = "migration.analytics_choice_settled"

    /// How the last import ended when it did not simply succeed.
    nonisolated static let importStateKey = "migration.ios_v2_import_state"
    nonisolated static let importFailed = "failed"
    nonisolated static let importSkipped = "skipped"
    nonisolated static let importVerified = "verified"

    public private(set) var state: RnUpgradeState = .idle
    public private(set) var lastReport: RnV2FullMigrationReportModel?
    public private(set) var lastVerification: MigrationVerificationReportModel?
    /// Why the last import started from Settings failed.
    public private(set) var laterImportError: RnUpgradeError?
    public let containerPaths: RnUpgradeContainerPaths

    @ObservationIgnored private let appGroupDefaults: UserDefaults?
    @ObservationIgnored private let appleLanguagesProvider: () -> [String]
    @ObservationIgnored private let cancellationBox = UpgradeCancellationBox()

    public init(
        containerPaths: RnUpgradeContainerPaths = .current(),
        appGroupDefaults: UserDefaults? = UserDefaults(suiteName: RnUpgradeCoordinator.appGroupSuiteName),
        appleLanguagesProvider: @escaping () -> [String] = { Locale.preferredLanguages }
    ) {
        self.containerPaths = containerPaths
        self.appGroupDefaults = appGroupDefaults
        self.appleLanguagesProvider = appleLanguagesProvider
    }

    deinit {
        cancellationBox.cancelAll()
    }

    /// Builds `IosMigrationPathsModel` strictly by gathering iOS container directories,
    /// serializing the 9 App Group `UserDefaults` keys as JSON, and reading `Locale.preferredLanguages`.
    public func buildIosMigrationPaths() -> IosMigrationPathsModel {
        migrationPaths(appGroupDefaultsJson: Self.serializeAppGroupDefaults(appGroupDefaults))
    }

    private func migrationPaths(appGroupDefaultsJson: String?) -> IosMigrationPathsModel {
        let sqliteDir = containerPaths.documentsDir
            .appendingPathComponent("SQLite", isDirectory: true)
            .path
        let asyncStorageDir = containerPaths.applicationSupportDir
            .appendingPathComponent(containerPaths.bundleIdentifier, isDirectory: true)
            .appendingPathComponent("RCTAsyncLocalStorage_V1", isDirectory: true)
            .path
        let legacyDocumentsMmkvDir = containerPaths.documentsDir
            .appendingPathComponent("mmkv", isDirectory: true)
            .path

        return IosMigrationPathsModel(
            documentsDir: containerPaths.documentsDir.path,
            sqliteDir: sqliteDir,
            asyncStorageDir: asyncStorageDir,
            appGroupDir: containerPaths.appGroupDir?.path ?? "",
            legacyDocumentsMmkvDir: legacyDocumentsMmkvDir,
            appGroupDefaultsJson: appGroupDefaultsJson,
            currentAppleLanguages: appleLanguagesProvider()
        )
    }

    /// Read-only serialization of the 9 contract App Group `UserDefaults` keys into canonical JSON.
    /// Returns `nil` when none of the 9 keys exist so fresh installs stay zero-allocation.
    public nonisolated static func serializeAppGroupDefaults(
        _ defaults: UserDefaults?,
        excluding excludedKeys: Set<String> = []
    ) -> String? {
        guard let defaults else { return nil }
        var payload: [String: Any] = [:]

        for key in appGroupDefaultsKeys where !excludedKeys.contains(key) {
            guard let raw = defaults.object(forKey: key) else { continue }
            if let str = raw as? String {
                payload[key] = str
            } else if let data = raw as? Data {
                if let utf8 = String(data: data, encoding: .utf8) {
                    payload[key] = utf8
                }
            } else if let num = raw as? NSNumber {
                payload[key] = num
            } else if JSONSerialization.isValidJSONObject(raw) {
                payload[key] = raw
            }
        }

        guard !payload.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return json
    }

    /// Fast-path probe executed before hydrating UI stores:
    /// - Returns `.notNeeded` in <1ms when Rust's migration journal already reports completed.
    /// - Returns `.notNeeded` in <1ms on fresh installs when Rust's read-only probe detects no legacy RN data.
    /// - Returns `.required(paths)` only when migratable legacy RN v2.x storage exists and has not finished migrating,
    ///   synchronously transitioning `state` to `.migrating` BEFORE returning so SwiftUI frame 0 renders
    ///   `RnUpgradeProgressView` immediately rather than flashing `AppErrorScreen`.
    public func evaluateRequirement(engine: any BayaanEngineProtocol) throws -> RnUpgradeRequirement {
        // A failure of an earlier attempt must not offer to continue if this check itself fails.
        if case .failed = state { state = .idle }
        if try engine.isRnV2MigrationCompleted() {
            settleMigratedTasbeehQueue()
            state = .notNeeded
            return .notNeeded
        }
        if Self.importState(engine) == Self.importSkipped {
            state = .notNeeded
            return .notNeeded
        }
        // The native widgets and ShareExtension write the same App Group keys, so those keys alone do not
        // prove that React Native was ever installed.
        if !engine.hasIosRnV2LegacyData(paths: migrationPaths(appGroupDefaultsJson: nil)) {
            state = .notNeeded
            return .notNeeded
        }
        let paths: IosMigrationPathsModel
        if try Self.hasCommittedWidgetStage(engine) {
            // An earlier run already counted its taps; later ones belong to the normal widget drain.
            settleMigratedTasbeehQueue()
            paths = migrationPaths(appGroupDefaultsJson: Self.serializeAppGroupDefaults(
                appGroupDefaults,
                excluding: [BayaanWidgetAppGroup.pendingTasbeehKey]
            ))
        } else {
            paths = buildIosMigrationPaths()
        }
        prepareForMigration()
        return .required(paths)
    }

    /// Synchronously transitions `state` into `.migrating(stage: "prepare", ...)` prior to spawning
    /// the asynchronous migration `Task` so the initial SwiftUI frame never observes `.idle`.
    public func prepareForMigration() {
        if !state.isMigrating {
            state = .migrating(stage: "prepare", completedStages: 0, totalStages: 10)
        }
    }

    /// Receives lock-free `EngineEvent.migrationProgress` callbacks forwarded from `BayaanAppCoordinator`.
    public func handleMigrationProgress(
        stage: String,
        completedStages: UInt32,
        totalStages: UInt32
    ) {
        guard state.isMigrating else { return }
        state = .migrating(
            stage: stage,
            completedStages: completedStages,
            totalStages: totalStages
        )
    }

    /// Executes Rust `migrateIosRnV2` and `verifyIosRnV2Migration` off the main thread.
    /// Never calls `fatalError` and never deletes legacy RN files on disk.
    @discardableResult
    public func runMigration(
        engine: any BayaanEngineProtocol,
        paths: IosMigrationPathsModel
    ) async -> Result<RnUpgradeOutcome, RnUpgradeError> {
        state = .migrating(stage: "prepare", completedStages: 0, totalStages: 10)
        rememberMigratingTasbeeh(paths)
        let cancelToken = engine.createCancellationToken()

        let task = Task.detached(priority: .userInitiated) { () -> Result<RnUpgradeOutcome, RnUpgradeError> in
            do {
                let report = try engine.migrateIosRnV2(paths: paths, cancel: cancelToken)
                let verification = try engine.verifyIosRnV2Migration(paths: paths)
                guard verification.passed else {
                    return .failure(.verificationFailed(mismatches: verification.mismatches))
                }
                return .success(RnUpgradeOutcome(report: report, verification: verification, paths: paths))
            } catch let error as BayaanCoreModels.BayaanError where error == .cancelled {
                return .failure(.cancelled)
            } catch {
                return .failure(.migrationFailed(error.localizedDescription))
            }
        }
        cancellationBox.start(token: cancelToken, task: task)

        let result = await task.value
        cancellationBox.clear()

        switch result {
        case let .success(outcome):
            clearDrainedTransientAppGroupQueues(after: outcome)
            lastReport = outcome.report
            lastVerification = outcome.verification
            releaseUploadCleanup(engine)
            state = .completed(outcome)
            return .success(outcome)

        case let .failure(error):
            importDidFail(error, engine: engine)
            return .failure(error)
        }
    }

    func importDidFail(_ error: RnUpgradeError, engine: any BayaanEngineProtocol) {
        if (try? Self.hasCommittedWidgetStage(engine)) == true {
            settleMigratedTasbeehQueue()
        }
        // The next launch may open the app although recordings are missing from the library.
        Self.saveImportState(Self.importFailed, engine)
        try? holdUploadCleanup(engine)
        state = .failed(error.localizedDescription)
    }

    /// Opens the app after a failed import without the data that is missing. What was imported stays and
    /// no old file is touched. Returns `false`, and the app stays closed, when no import failed, when the
    /// clean-up of unknown recordings cannot be put on hold, because it would delete the old recordings, or
    /// when analytics cannot be switched off for a choice that is unknown.
    public func continueWithoutImport(engine: any BayaanEngineProtocol) -> Bool {
        guard case .failed = state else { return false }
        do {
            try holdUploadCleanup(engine)
            try settleAnalyticsChoiceWithoutImport(engine)
        } catch {
            state = .failed(error.localizedDescription)
            return false
        }
        Self.saveImportState(Self.importSkipped, engine)
        state = .notNeeded
        return true
    }

    /// Whether opening without the old data leaves an import for Settings to offer: none when everything
    /// was carried over and only the check of it failed.
    public nonisolated static func leavesImportForLater(engine: any BayaanEngineProtocol) -> Bool {
        (try? engine.isRnV2MigrationCompleted()) != true
    }

    /// Whether Settings offers to import the data of the old app.
    public nonisolated static func canImportLater(engine: any BayaanEngineProtocol) -> Bool {
        let state = importState(engine)
        guard state == importSkipped || state == importFailed else { return false }
        return leavesImportForLater(engine: engine)
    }

    /// Imports while the app is in use, so nothing covers the screen. It goes on when Settings is left.
    public func importLater(
        engine: any BayaanEngineProtocol,
        onImported: @escaping @MainActor () -> Void
    ) {
        guard !state.isMigrating else { return }
        Task { @MainActor in
            await self.runLaterImport(engine: engine)
            if self.state.isCompleted { onImported() }
        }
    }

    func runLaterImport(engine: any BayaanEngineProtocol) async {
        laterImportError = nil
        // The widget keys belong to the native widgets and share extension by now.
        let result = await runMigration(engine: engine, paths: migrationPaths(appGroupDefaultsJson: nil))
        guard case let .failure(error) = result else {
            // The old app's reminder choices came with it.
            BayaanReminders.current?.sync()
            return
        }
        // The app was opened without this data before, so the next launch must not wait for it either.
        Self.saveImportState(Self.importSkipped, engine)
        laterImportError = error
        state = .notNeeded
    }

    /// The clean-up runs a week after the last one, so a date that never comes stops it.
    private func holdUploadCleanup(_ engine: any BayaanEngineProtocol) throws {
        try engine.markUploadOrphanCheckRan(nowMs: .max)
    }

    /// Without a saved choice Rust takes consent for given, but the old app's choice, which may be a no, was
    /// not imported. Only once: this can run again after a later import fails, and by then the choice in
    /// Settings is the user's own.
    private func settleAnalyticsChoiceWithoutImport(_ engine: any BayaanEngineProtocol) throws {
        guard try !Self.hasCompletedStage(Self.preferencesJournalStage, engine),
              try engine.getPreference(key: Self.analyticsChoiceSettledKey) == nil
        else { return }
        try engine.analyticsSetConsent(false)
        try engine.setPreference(key: Self.analyticsChoiceSettledKey, value: "true", updatedAtMs: Self.nowMs())
    }

    private func releaseUploadCleanup(_ engine: any BayaanEngineProtocol) {
        guard let saved = Self.importState(engine), saved != Self.importVerified else { return }
        guard (try? engine.markUploadOrphanCheckRan(nowMs: Self.nowMs())) != nil else { return }
        Self.saveImportState(Self.importVerified, engine)
    }

    private nonisolated static func importState(_ engine: any BayaanEngineProtocol) -> String? {
        (try? engine.getPreference(key: importStateKey)) ?? nil
    }

    private nonisolated static func saveImportState(_ value: String, _ engine: any BayaanEngineProtocol) {
        try? engine.setPreference(key: importStateKey, value: value, updatedAtMs: nowMs())
    }

    private nonisolated static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// Cancels any in-flight upgrade task cooperatively via Rust `EngineCancellationToken`.
    public func cancel() {
        cancellationBox.cancelAll()
    }

    /// Takes out of the live App Group `UserDefaults` only what Rust has durably imported and verified, so
    /// `BayaanWidgetSyncBridge` and the ShareExtension pickup do not apply it again. Anything queued while the
    /// upgrade was running stays, and so does `widgets.pendingEvents`, which the bridge sends to analytics.
    private func clearDrainedTransientAppGroupQueues(after outcome: RnUpgradeOutcome) {
        settleMigratedTasbeehQueue()
        guard let defaults = appGroupDefaults, outcome.report.shareHandoffsImported > 0 else { return }
        let migrated = Self.queuedText(Self.shareExtensionKey, inSerializedDefaults: outcome.paths.appGroupDefaultsJson)
        if let migrated, migrated == Self.queuedText(Self.shareExtensionKey, in: defaults) {
            defaults.removeObject(forKey: Self.shareExtensionKey)
        }
    }

    // MARK: - Widget Tasbeeh Queue

    private nonisolated static func hasCommittedWidgetStage(_ engine: any BayaanEngineProtocol) throws -> Bool {
        try hasCompletedStage(widgetJournalStage, engine)
    }

    private nonisolated static func hasCompletedStage(
        _ stage: String,
        _ engine: any BayaanEngineProtocol
    ) throws -> Bool {
        try engine.listMigrationJournal().contains { $0.stage == stage && $0.status == "completed" }
    }

    private func rememberMigratingTasbeeh(_ paths: IosMigrationPathsModel) {
        guard let defaults = appGroupDefaults else { return }
        let payload = Self.queuedText(
            BayaanWidgetAppGroup.pendingTasbeehKey,
            inSerializedDefaults: paths.appGroupDefaultsJson
        )
        if let payload, !payload.isEmpty {
            defaults.set(payload, forKey: Self.migratingTasbeehKey)
        } else {
            defaults.removeObject(forKey: Self.migratingTasbeehKey)
        }
    }

    /// Removes the taps Rust has already counted from the live queue. Call only once the widget stage is committed.
    private func settleMigratedTasbeehQueue() {
        guard let defaults = appGroupDefaults,
              let migrated = defaults.string(forKey: Self.migratingTasbeehKey)
        else { return }
        Self.withWidgetQueueLock(appGroupDir: containerPaths.appGroupDir) {
            let key = BayaanWidgetAppGroup.pendingTasbeehKey
            if let live = Self.queuedText(key, in: defaults) {
                let remaining = Self.removingMigratedTasbeeh(migrated, from: live)
                if remaining == nil {
                    defaults.removeObject(forKey: key)
                } else if remaining != live {
                    defaults.set(remaining, forKey: key)
                }
            }
            defaults.removeObject(forKey: Self.migratingTasbeehKey)
        }
    }

    private struct QueuedTasbeeh: Codable {
        let dhikrId: String
        let count: Int
        let day: String
        let reset: Bool?
    }

    /// Returns what is left of `live` after dropping the `migrated` entries, or nil when nothing is left.
    /// The widget only appends, raises the count of its last entry, or drops earlier days, so the migrated
    /// entries must be a prefix; any other queue is a new one and is returned unchanged.
    nonisolated static func removingMigratedTasbeeh(_ migrated: String, from live: String) -> String? {
        if live == migrated { return nil }
        let decoder = JSONDecoder()
        guard let migratedEntries = try? decoder.decode([QueuedTasbeeh].self, from: Data(migrated.utf8)),
              let liveEntries = try? decoder.decode([QueuedTasbeeh].self, from: Data(live.utf8))
        else { return live }

        let liveDays = Set(liveEntries.map(\.day))
        let counted = migratedEntries.filter { liveDays.contains($0.day) }
        guard !counted.isEmpty, counted.count <= liveEntries.count else { return live }

        var remaining = Array(liveEntries.dropFirst(counted.count))
        for index in counted.indices {
            let old = counted[index]
            let new = liveEntries[index]
            let isReset = old.reset == true
            guard old.dhikrId == new.dhikrId, old.day == new.day, isReset == (new.reset == true) else { return live }
            if old.count == new.count { continue }
            guard index == counted.count - 1, !isReset, new.count > old.count else { return live }
            remaining.insert(
                QueuedTasbeeh(dhikrId: new.dhikrId, count: new.count - old.count, day: new.day, reset: nil),
                at: 0
            )
        }
        guard !remaining.isEmpty else { return nil }
        guard let data = try? JSONEncoder().encode(remaining) else { return live }
        return String(decoding: data, as: UTF8.self)
    }

    private nonisolated static func queuedText(_ key: String, in defaults: UserDefaults) -> String? {
        if let data = defaults.data(forKey: key) {
            return String(data: data, encoding: .utf8)
        }
        return defaults.string(forKey: key)
    }

    private nonisolated static func queuedText(_ key: String, inSerializedDefaults json: String?) -> String? {
        guard let json,
              let payload = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        else { return nil }
        return payload[key] as? String
    }

    /// Holds the lock file shared with the widget extension and `BayaanWidgetSyncBridge`. The wait is bounded
    /// because a suspended extension may still hold the lock; `body` then runs without it, since leaving
    /// counted taps in the queue would count them again.
    private nonisolated static func withWidgetQueueLock(appGroupDir: URL?, _ body: () -> Void) {
        guard let appGroupDir else { return body() }
        let dir = appGroupDir.appendingPathComponent(BayaanWidgetAppGroup.widgetsSubdirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(dir.appendingPathComponent(BayaanWidgetAppGroup.lockFilename).path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return body() }
        defer { close(fd) }
        for _ in 0 ..< 20 {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 {
                defer { flock(fd, LOCK_UN) }
                return body()
            }
            usleep(5_000)
        }
        body()
    }
}

// MARK: - Provider-Free Upgrade Splash Surface (Exact `ROOT_COLORS` Parity)

/// Provider-free lightweight splash shown only during the brief off-main-thread upgrade window
/// before UI stores hydrate (`ROOT_COLORS`: `#f4f3ec` light / `#07121a` dark).
public struct RnUpgradeProgressView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let progressFraction: Double
    public let completedStages: UInt32
    public let totalStages: UInt32

    public init(
        progressFraction: Double = 0,
        completedStages: UInt32 = 0,
        totalStages: UInt32 = 10
    ) {
        self.progressFraction = progressFraction
        self.completedStages = completedStages
        self.totalStages = totalStages
    }

    /// The language the engine opens in (`BayaanAppMain.resolveColdLaunchPreferredLanguage`).
    nonisolated static func language(preferredLanguages: [String] = Locale.preferredLanguages) -> LanguageCode {
        for tag in preferredLanguages {
            switch tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first {
            case "ar": return .ar
            case "en": return .en
            default: continue
            }
        }
        return .en
    }

    nonisolated static func title(language: LanguageCode) -> String {
        language == .ar ? "جارٍ تحديث مكتبتك…" : "Updating your library…"
    }

    nonisolated static func counterText(completed: UInt32, total: UInt32, language: LanguageCode) -> String {
        ListeningFormatting.localizeDigits("\(min(completed, total)) / \(total)", language: language)
    }

    public var body: some View {
        let language = Self.language()
        let title = Self.title(language: language)
        let isDark = colorScheme == .dark
        let bgColor = Color(bayaanHex: isDark ? "#07121a" : "#f4f3ec")
        let textColor = Color(bayaanHex: isDark ? "#f2f2f7" : "#1c1c1e")
        let secondaryColor = Color(bayaanHex: isDark ? "#a1a1a6" : "#5a5a5f")

        VStack(spacing: 16) {
            ProgressView(value: progressFraction, total: 1.0)
                .progressViewStyle(.linear)
                .tint(textColor)
                .frame(maxWidth: 220)
                .accessibilityLabel(title)

            Text(title)
                .font(BayaanFont.ui(size: 16, weight: .semibold, language: language))
                .foregroundStyle(textColor)
                .accessibilityHidden(true)

            if totalStages > 0 {
                Text(Self.counterText(completed: completedStages, total: totalStages, language: language))
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(secondaryColor)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(bgColor.ignoresSafeArea())
        .environment(\.layoutDirection, language == .ar ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rn-upgrade-progress-screen")
        .onAppear { announce(title) }
    }

    private func announce(_ message: String) {
        #if os(iOS) && canImport(UIKit)
        UIAccessibility.post(notification: .announcement, argument: message)
        #endif
    }
}
