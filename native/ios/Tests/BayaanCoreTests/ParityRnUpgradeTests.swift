// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SQLite3
import XCTest

@MainActor
final class ParityRnUpgradeTests: XCTestCase {
    private static let tasbeehKey = "widgets.pendingTasbeeh"

    private struct Sandbox {
        let engine: UniFfiBayaanEngine
        let coordinator: RnUpgradeCoordinator
        let defaults: UserDefaults
    }

    private func makeSandbox(
        withLegacyData: Bool = true,
        analyticsChoice: Bool? = nil,
        engine: UniFfiBayaanEngine? = nil
    ) throws -> Sandbox {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_rn_parity_\(UUID().uuidString)", isDirectory: true)
        let documentsDir = root.appendingPathComponent("Documents", isDirectory: true)
        let appSupportDir = root.appendingPathComponent("Library/Application Support", isDirectory: true)
        let asyncDir = appSupportDir
            .appendingPathComponent("com.bayaan.app/RCTAsyncLocalStorage_V1", isDirectory: true)
        let appGroupDir = root.appendingPathComponent("AppGroup", isDirectory: true)
        try FileManager.default.createDirectory(at: asyncDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appGroupDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: documentsDir, withIntermediateDirectories: true)
        if withLegacyData {
            var manifest = ["tafseer-store": #"{"state":{"selectedTafseerId":null},"version":3}"#]
            if let analyticsChoice {
                manifest["analytics-consent-store"] = #"{"state":{"analyticsEnabled":\#(analyticsChoice)},"version":0}"#
            }
            try JSONSerialization.data(withJSONObject: manifest)
                .write(to: asyncDir.appendingPathComponent("manifest.json"))
        }
        let suiteName = "group.com.bayaan.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        let coordinator = RnUpgradeCoordinator(
            containerPaths: RnUpgradeContainerPaths(
                documentsDir: documentsDir,
                applicationSupportDir: appSupportDir,
                cachesDir: root.appendingPathComponent("Library/Caches", isDirectory: true),
                appGroupDir: appGroupDir
            ),
            appGroupDefaults: defaults,
            appleLanguagesProvider: { ["en-US"] }
        )
        return Sandbox(engine: try engine ?? UniFfiBayaanEngine.inMemory(), coordinator: coordinator, defaults: defaults)
    }

    private func taps(_ count: Int, dhikrId: String = "1", day: String = LocalTimeContext.now().localYmd) -> String {
        #"[{"dhikrId":"\#(dhikrId)","count":\#(count),"day":"\#(day)"}]"#
    }

    private func todayTaps(_ engine: UniFfiBayaanEngine) throws -> UInt32 {
        try engine.getAdhkarDailySummary(time: .now()).todayTotalTaps
    }

    private func requiredPaths(_ sandbox: Sandbox) throws -> IosMigrationPathsModel {
        guard case let .required(paths) = try sandbox.coordinator.evaluateRequirement(engine: sandbox.engine) else {
            throw NSError(domain: "ParityRnUpgradeTests", code: 1)
        }
        return paths
    }

    // MARK: - Widget tasbeeh queue

    func testUpgradeThatSkipsTheCommittedWidgetStageStillClearsTheCountedTaps() async throws {
        let sandbox = try makeSandbox()
        sandbox.defaults.set(taps(5), forKey: Self.tasbeehKey)
        let paths = try requiredPaths(sandbox)
        // The first run committed everything, then the app was killed before the queue was cleared.
        _ = try sandbox.engine.migrateIosRnV2(paths: paths, cancel: nil)
        XCTAssertEqual(try todayTaps(sandbox.engine), 5)

        guard case let .success(outcome) = await sandbox.coordinator.runMigration(
            engine: sandbox.engine,
            paths: paths
        ) else { return XCTFail("Expected the second run to succeed") }
        XCTAssertEqual(outcome.report.widgetPendingTasbeehDrained, 0)
        XCTAssertNil(sandbox.defaults.object(forKey: Self.tasbeehKey))
        XCTAssertEqual(try todayTaps(sandbox.engine), 5)
    }

    func testCompletedUpgradeRemovesOnlyTheTapsItCounted() throws {
        let sandbox = try makeSandbox()
        sandbox.defaults.set(taps(5), forKey: Self.tasbeehKey)
        _ = try sandbox.engine.migrateIosRnV2(paths: try requiredPaths(sandbox), cancel: nil)
        sandbox.defaults.set(taps(5), forKey: RnUpgradeCoordinator.migratingTasbeehKey)
        sandbox.defaults.set(taps(7), forKey: Self.tasbeehKey)

        XCTAssertEqual(try sandbox.coordinator.evaluateRequirement(engine: sandbox.engine), .notNeeded)
        XCTAssertNil(sandbox.defaults.object(forKey: RnUpgradeCoordinator.migratingTasbeehKey))
        let left = try XCTUnwrap(sandbox.defaults.string(forKey: Self.tasbeehKey))
        XCTAssertEqual(try sandbox.engine.drainPendingWidgetTasbeeh(pendingJson: left, time: .now()), 2)

        // Later taps can look exactly like the migrated ones and must be kept.
        sandbox.defaults.set(taps(5), forKey: Self.tasbeehKey)
        XCTAssertEqual(try sandbox.coordinator.evaluateRequirement(engine: sandbox.engine), .notNeeded)
        XCTAssertEqual(sandbox.defaults.string(forKey: Self.tasbeehKey), taps(5))
    }

    func testTapsAndSharesQueuedDuringTheUpgradeAreKept() async throws {
        let sandbox = try makeSandbox()
        let firstShare = #"[{"path":"/tmp/a.mp3","mimeType":"audio/mpeg","fileName":"a.mp3"}]"#
        let secondShare = #"[{"path":"/tmp/b.mp3","mimeType":"audio/mpeg","fileName":"b.mp3"}]"#
        sandbox.defaults.set(taps(5), forKey: Self.tasbeehKey)
        sandbox.defaults.set(Data(firstShare.utf8), forKey: "bayaanShareKey")
        let paths = try requiredPaths(sandbox)
        sandbox.defaults.set(taps(15), forKey: Self.tasbeehKey)
        sandbox.defaults.set(Data(secondShare.utf8), forKey: "bayaanShareKey")

        guard case let .success(outcome) = await sandbox.coordinator.runMigration(
            engine: sandbox.engine,
            paths: paths
        ) else { return XCTFail("Expected the upgrade to succeed") }
        XCTAssertEqual(outcome.report.shareHandoffsImported, 1)
        XCTAssertEqual(sandbox.defaults.data(forKey: "bayaanShareKey"), Data(secondShare.utf8))
        let left = try XCTUnwrap(sandbox.defaults.string(forKey: Self.tasbeehKey))
        XCTAssertEqual(try sandbox.engine.drainPendingWidgetTasbeeh(pendingJson: left, time: .now()), 10)
        XCTAssertEqual(try todayTaps(sandbox.engine), 15)
    }

    func testRemovingMigratedTasbeehHandlesGrownResetAndUnrelatedQueues() throws {
        func remaining(_ migrated: String, _ live: String) -> String? {
            RnUpgradeCoordinator.removingMigratedTasbeeh(migrated, from: live)
        }
        func entries(_ json: String?) throws -> [WidgetTap] {
            try JSONDecoder().decode([WidgetTap].self, from: Data(XCTUnwrap(json).utf8))
        }
        let day = "2026-12-24"
        let migrated = taps(5, day: day)

        XCTAssertNil(remaining(migrated, migrated))
        XCTAssertNil(remaining(migrated, #"[{"day":"2026-12-24","dhikrId":"1","count":5,"reset":false}]"#))

        let grown = #"[{"dhikrId":"1","count":8,"day":"2026-12-24"},{"dhikrId":"2","count":1,"day":"2026-12-24"}]"#
        XCTAssertEqual(try entries(remaining(migrated, grown)), [
            WidgetTap(dhikrId: "1", count: 3, day: day, reset: nil),
            WidgetTap(dhikrId: "2", count: 1, day: day, reset: nil),
        ])

        let afterReset = #"[{"dhikrId":"1","count":5,"day":"2026-12-24"},{"dhikrId":"1","count":0,"day":"2026-12-24","reset":true}]"#
        XCTAssertEqual(try entries(remaining(migrated, afterReset)), [
            WidgetTap(dhikrId: "1", count: 0, day: day, reset: true),
        ])

        for unrelated in [taps(5, day: "2026-12-25"), taps(5, dhikrId: "9", day: day), taps(4, day: day), "not json"] {
            XCTAssertEqual(remaining(migrated, unrelated), unrelated)
        }
    }

    private struct WidgetTap: Codable, Equatable {
        let dhikrId: String
        let count: Int
        let day: String
        let reset: Bool?
    }

    // MARK: - Failed import

    private func cleanupIsDueNextMonth(_ engine: UniFfiBayaanEngine) throws -> Bool {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return try engine.shouldRunUploadOrphanCheck(nowMs: nowMs + 30 * 24 * 3_600_000)
    }

    func testFailedImportCanBeLeftOutWithoutLosingRecordings() throws {
        let sandbox = try makeSandbox()
        _ = try requiredPaths(sandbox)
        XCTAssertFalse(sandbox.coordinator.continueWithoutImport(engine: sandbox.engine), "No import failed yet")

        sandbox.coordinator.importDidFail(.migrationFailed("broken file"), engine: sandbox.engine)
        XCTAssertFalse(try cleanupIsDueNextMonth(sandbox.engine), "The clean-up would delete the old recordings")
        // Without a choice, the next launch tries the import again.
        guard case .required = try sandbox.coordinator.evaluateRequirement(engine: sandbox.engine) else {
            return XCTFail("Expected the import to be tried again")
        }

        sandbox.coordinator.importDidFail(.migrationFailed("broken file"), engine: sandbox.engine)
        XCTAssertTrue(sandbox.coordinator.continueWithoutImport(engine: sandbox.engine))
        XCTAssertEqual(sandbox.coordinator.state, .notNeeded)
        XCTAssertFalse(try cleanupIsDueNextMonth(sandbox.engine))
        XCTAssertEqual(
            try sandbox.coordinator.evaluateRequirement(engine: sandbox.engine),
            .notNeeded,
            "The next launch opens directly"
        )
    }

    // MARK: Analytics after a failed import

    /// What the app starts with after the upgrade: the switch in Settings, and whether anything may be sent.
    private func analytics(_ engine: UniFfiBayaanEngine) -> (isSwitchOn: Bool, sends: Bool) {
        let store = AppSettingsStore(engine: engine)
        let status = store.analyticsPolicyStatus(buildAnalyticsEnabled: true, posthogAttached: true)
        return (store.analyticsConsent, status.canCapturePosthog || status.isSentryEnabled)
    }

    func testAnalyticsStaysOffWhenTheOldChoiceWasNotImported() async throws {
        let sandbox = try makeSandbox(analyticsChoice: false)
        _ = try requiredPaths(sandbox)
        sandbox.coordinator.importDidFail(.migrationFailed("broken file"), engine: sandbox.engine)
        XCTAssertTrue(sandbox.coordinator.continueWithoutImport(engine: sandbox.engine))
        XCTAssertFalse(analytics(sandbox.engine).isSwitchOn)
        XCTAssertFalse(analytics(sandbox.engine).sends)

        // The user turns it on. A later import that fails brings the same screen back.
        AppSettingsStore(engine: sandbox.engine).analyticsConsent = true
        XCTAssertTrue(analytics(sandbox.engine).sends)
        sandbox.coordinator.importDidFail(.migrationFailed("broken file"), engine: sandbox.engine)
        XCTAssertTrue(sandbox.coordinator.continueWithoutImport(engine: sandbox.engine))
        XCTAssertTrue(analytics(sandbox.engine).isSwitchOn, "The choice made since stays")

        // Nor does an import that succeeds replace it.
        await sandbox.coordinator.runLaterImport(engine: sandbox.engine)
        XCTAssertTrue(sandbox.coordinator.state.isCompleted)
        XCTAssertTrue(analytics(sandbox.engine).isSwitchOn)
    }

    func testAnImportedAnalyticsChoiceIsKeptWhenTheImportFailsAfterIt() throws {
        for choice in [true, false] {
            let sandbox = try makeSandbox(analyticsChoice: choice)
            _ = try sandbox.engine.migrateIosRnV2(paths: try requiredPaths(sandbox), cancel: nil)
            sandbox.coordinator.importDidFail(.verificationFailed(mismatches: []), engine: sandbox.engine)
            XCTAssertTrue(sandbox.coordinator.continueWithoutImport(engine: sandbox.engine))
            XCTAssertEqual(analytics(sandbox.engine).isSwitchOn, choice)
        }
    }

    func testTheAppStaysClosedWhenAnalyticsCannotBeSettled() throws {
        let dataDir = URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let userDb = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_rn_parity_\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: userDb) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: userDb.path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        let sandbox = try makeSandbox(engine: engine)
        sandbox.coordinator.importDidFail(.migrationFailed("broken file"), engine: engine)

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(userDb.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, "DROP TABLE user_preferences", nil, nil, nil), SQLITE_OK)

        XCTAssertFalse(sandbox.coordinator.continueWithoutImport(engine: engine))
        XCTAssertNotNil(sandbox.coordinator.state.errorMessage)
    }

    func testSettingsImportsTheLeftOutDataLater() async throws {
        let sandbox = try makeSandbox()
        func hasEntry() -> Bool {
            SettingsHubCatalog.sections(engine: sandbox.engine).flatMap(\.items)
                .contains { $0.route == .dataMigration }
        }
        XCTAssertFalse(hasEntry())
        _ = try requiredPaths(sandbox)
        sandbox.coordinator.importDidFail(.migrationFailed("broken file"), engine: sandbox.engine)
        XCTAssertTrue(sandbox.coordinator.continueWithoutImport(engine: sandbox.engine))
        XCTAssertTrue(hasEntry())

        // Taps on the native widget since then are not the old app's.
        sandbox.defaults.set(taps(4), forKey: Self.tasbeehKey)
        await sandbox.coordinator.runLaterImport(engine: sandbox.engine)
        XCTAssertTrue(sandbox.coordinator.state.isCompleted)
        XCTAssertNil(sandbox.coordinator.laterImportError)
        XCTAssertEqual(sandbox.defaults.string(forKey: Self.tasbeehKey), taps(4))
        XCTAssertFalse(hasEntry())
        XCTAssertTrue(try cleanupIsDueNextMonth(sandbox.engine))
    }

    func testVerifiedImportAfterAFailedOneAllowsTheCleanupAgain() async throws {
        let sandbox = try makeSandbox()
        let paths = try requiredPaths(sandbox)
        sandbox.coordinator.importDidFail(.cancelled, engine: sandbox.engine)
        XCTAssertFalse(try cleanupIsDueNextMonth(sandbox.engine))

        guard case .success = await sandbox.coordinator.runMigration(engine: sandbox.engine, paths: paths) else {
            return XCTFail("Expected the second import to succeed")
        }
        XCTAssertTrue(try cleanupIsDueNextMonth(sandbox.engine))
    }

    func testFailedImportSaysWhatTheUserCanDo() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        XCTAssertTrue(
            RnUpgradeError.migrationFailed("database or disk is full").userMessage(engine: engine)
                .contains("free storage")
        )
        XCTAssertTrue(
            RnUpgradeError.verificationFailed(mismatches: ["bookmarks: 1 != 2"]).userMessage(engine: engine)
                .contains("previous data is safe")
        )
    }

    // MARK: - New installs

    func testWidgetAndShareKeysAloneDoNotStartTheUpgrade() throws {
        let sandbox = try makeSandbox(withLegacyData: false)
        sandbox.defaults.set(taps(3), forKey: Self.tasbeehKey)
        sandbox.defaults.set(#"{"period":"morning"}"#, forKey: "widgets.adhkarSession")
        XCTAssertEqual(try sandbox.coordinator.evaluateRequirement(engine: sandbox.engine), .notNeeded)
        XCTAssertEqual(sandbox.defaults.string(forKey: Self.tasbeehKey), taps(3))
    }

    // MARK: - Upgrade and error screens

    func testUpgradeScreenUsesTheAppLanguageAndItsDigits() {
        XCTAssertEqual(RnUpgradeProgressView.counterText(completed: 3, total: 10, language: .ar), "٣ / ١٠")
        XCTAssertEqual(RnUpgradeProgressView.counterText(completed: 12, total: 10, language: .en), "10 / 10")
        XCTAssertEqual(RnUpgradeProgressView.language(preferredLanguages: ["fr-FR", "ar-SA", "en-US"]), .ar)
        XCTAssertEqual(RnUpgradeProgressView.language(preferredLanguages: ["en_GB", "ar"]), .en)
        XCTAssertEqual(RnUpgradeProgressView.language(preferredLanguages: ["fr-FR"]), .en)
    }

    func testFailedStartupCanAlwaysBeRetriedButScreenCrashesAreLimited() {
        let state = AppErrorBoundaryState()
        var attempts = 0
        for _ in 0 ..< 5 {
            state.captureBootstrapFailure(message: "disk full")
            XCTAssertTrue(state.canRetry)
            state.consumeRetry { attempts += 1 }
            XCTAssertNil(state.activeErrorMessage)
        }
        XCTAssertEqual(attempts, 5)
        XCTAssertEqual(state.retryCount, 0)

        for _ in 0 ..< 5 {
            state.captureFailure()
            state.consumeRetry { attempts += 1 }
        }
        XCTAssertEqual(attempts, 5 + AppErrorBoundaryState.maxRetries)
        XCTAssertFalse(state.canRetry)
    }
}
