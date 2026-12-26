import Foundation

#if DEBUG
extension PreviewBayaanEngine {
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
