import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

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

    public private(set) var state: RnUpgradeState = .idle
    public private(set) var lastReport: RnV2FullMigrationReportModel?
    public private(set) var lastVerification: MigrationVerificationReportModel?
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
            appGroupDefaultsJson: Self.serializeAppGroupDefaults(appGroupDefaults),
            currentAppleLanguages: appleLanguagesProvider()
        )
    }

    /// Read-only serialization of the 9 contract App Group `UserDefaults` keys into canonical JSON.
    /// Returns `nil` when none of the 9 keys exist so fresh installs stay zero-allocation.
    public nonisolated static func serializeAppGroupDefaults(_ defaults: UserDefaults?) -> String? {
        guard let defaults else { return nil }
        var payload: [String: Any] = [:]

        for key in appGroupDefaultsKeys {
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
        if try engine.isRnV2MigrationCompleted() {
            state = .notNeeded
            return .notNeeded
        }
        let paths = buildIosMigrationPaths()
        if !engine.hasIosRnV2LegacyData(paths: paths) {
            state = .notNeeded
            return .notNeeded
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
            clearDrainedTransientAppGroupQueues(after: outcome.report)
            lastReport = outcome.report
            lastVerification = outcome.verification
            state = .completed(outcome)
            return .success(outcome)

        case let .failure(error):
            state = .failed(error.localizedDescription)
            return .failure(error)
        }
    }

    /// Cancels any in-flight upgrade task cooperatively via Rust `EngineCancellationToken`.
    public func cancel() {
        cancellationBox.cancelAll()
    }

    /// Clears only the transient IPC queues in live App Group `UserDefaults` that Rust has already
    /// durably imported and verified, preventing double-counting by `BayaanWidgetSyncBridge` or
    /// duplicate ShareExtension pickup while keeping preserved widget state (`widgets.adhkarSession`,
    /// `widgets.artworkRequests`, `widgets.commandsHandledThrough`, etc.) and all legacy RN files untouched.
    private func clearDrainedTransientAppGroupQueues(after report: RnV2FullMigrationReportModel) {
        guard let defaults = appGroupDefaults else { return }
        if report.widgetPendingTasbeehDrained > 0 {
            defaults.removeObject(forKey: "widgets.pendingTasbeeh")
        }
        if report.widgetPendingEventsDrained > 0 {
            defaults.removeObject(forKey: "widgets.pendingEvents")
        }
        if report.shareHandoffsImported > 0 {
            defaults.removeObject(forKey: "bayaanShareKey")
        }
    }
}

// MARK: - Provider-Free Upgrade Splash Surface (Exact `ROOT_COLORS` Parity)

/// Provider-free lightweight splash shown only during the brief off-main-thread upgrade window
/// before UI stores hydrate (`ROOT_COLORS`: `#f4f3ec` light / `#07121a` dark).
public struct RnUpgradeProgressView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.bayaanLanguage) private var language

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

    public var body: some View {
        let isDark = colorScheme == .dark
        let isArabic = language == .ar || (Locale.preferredLanguages.first?.lowercased().hasPrefix("ar") == true)
        let bgColor = Color(bayaanHex: isDark ? "#07121a" : "#f4f3ec")
        let textColor = Color(bayaanHex: isDark ? "#f2f2f7" : "#1c1c1e")
        let secondaryColor = Color(bayaanHex: isDark ? "#a1a1a6" : "#5a5a5f")

        VStack(spacing: 16) {
            ProgressView(value: progressFraction, total: 1.0)
                .progressViewStyle(.linear)
                .tint(textColor)
                .frame(maxWidth: 220)

            Text(isArabic ? "جارٍ تحديث مكتبتك…" : "Updating your library…")
                .font(BayaanFont.ui(size: 16, weight: .semibold, language: isArabic ? .ar : .en))
                .foregroundStyle(textColor)

            if totalStages > 0 {
                Text("\(min(completedStages, totalStages)) / \(totalStages)")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(secondaryColor)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(bgColor.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rn-upgrade-progress-screen")
    }
}
