// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
final class ParityRnUpgradeTests: XCTestCase {
    private static let tasbeehKey = "widgets.pendingTasbeeh"

    private struct Sandbox {
        let engine: UniFfiBayaanEngine
        let coordinator: RnUpgradeCoordinator
        let defaults: UserDefaults
    }

    private func makeSandbox(withLegacyData: Bool = true) throws -> Sandbox {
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
            let manifest = ["tafseer-store": #"{"state":{"selectedTafseerId":null},"version":3}"#]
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
        return Sandbox(engine: try UniFfiBayaanEngine.inMemory(), coordinator: coordinator, defaults: defaults)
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
