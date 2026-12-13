import Foundation

/// M10 React Native v2.x -> Bayaan 4.0 upgrade migration bridge implemented directly on
/// `UniFfiBayaanEngine` (`BayaanRustBridge/UniFfiBayaanEngine+M10Migration.swift`).
///
/// Zero silent protocol fallback defaults: every concrete `BayaanEngineProtocol` implementation
/// satisfies every requirement explicitly.
public protocol BayaanM10MigrationBridge: AnyObject, Sendable {
    /// Returns `true` if the full RN v2.x -> Bayaan 4.0 migration has completed on `UserDb`.
    func isRnV2MigrationCompleted() throws -> Bool

    /// Lightweight, read-only filesystem probe returning `true` if any migratable legacy iOS
    /// RN v2.x storage source exists (ignoring bundled/retired SQLite DBs and MMKV caches).
    func hasIosRnV2LegacyData(paths: IosMigrationPathsModel) -> Bool

    /// Executes the non-destructive, transactional, 10-stage journaled iOS RN v2.x -> Bayaan 4.0
    /// migration in pure Rust, emitting `EngineEvent.migrationProgress` & `.userDataChanged`.
    @discardableResult
    func migrateIosRnV2(
        paths: IosMigrationPathsModel,
        cancel: (any EngineCancellationToken)?
    ) throws -> RnV2FullMigrationReportModel

    /// Verifies source vs migrated counts, `RECITER_MERGES`, `rewayah_id` canonicalization,
    /// `migration_journal` completeness, and read-only on-disk media continuity.
    func verifyIosRnV2Migration(
        paths: IosMigrationPathsModel
    ) throws -> MigrationVerificationReportModel

    /// Lists all committed rows from `UserDb`'s `migration_journal` table ordered by stage.
    func listMigrationJournal() throws -> [MigrationJournalEntryModel]

    /// Classifies keys inside a widget `UserDefaults` / `SharedPreferences` JSON payload into
    /// drainable transient keys vs preserved `config.<appWidgetId>` widget configs.
    func classifyWidgetPrefsKeys(_ rawJson: String) -> WidgetPrefsKeyClassificationModel
}

public extension BayaanM10MigrationBridge {
    /// Convenience overload calling `migrateIosRnV2(paths:cancel:)` without a cancellation token.
    @discardableResult
    func migrateIosRnV2(paths: IosMigrationPathsModel) throws -> RnV2FullMigrationReportModel {
        try migrateIosRnV2(paths: paths, cancel: nil)
    }
}

// MARK: - DEBUG Preview-Only Conformance (`#Preview` Blocks Only)

#if DEBUG
extension PreviewBayaanEngine: BayaanM10MigrationBridge {
    public func isRnV2MigrationCompleted() throws -> Bool {
        false
    }

    public func hasIosRnV2LegacyData(paths _: IosMigrationPathsModel) -> Bool {
        false
    }

    @discardableResult
    public func migrateIosRnV2(
        paths _: IosMigrationPathsModel,
        cancel _: (any EngineCancellationToken)?
    ) throws -> RnV2FullMigrationReportModel {
        RnV2FullMigrationReportModel()
    }

    public func verifyIosRnV2Migration(
        paths _: IosMigrationPathsModel
    ) throws -> MigrationVerificationReportModel {
        MigrationVerificationReportModel(
            passed: true,
            migrationCompleted: true,
            journalStagesCompleted: 10,
            journalStagesTotal: 10
        )
    }

    public func listMigrationJournal() throws -> [MigrationJournalEntryModel] {
        []
    }

    public func classifyWidgetPrefsKeys(_: String) -> WidgetPrefsKeyClassificationModel {
        WidgetPrefsKeyClassificationModel()
    }
}
#endif
