import BayaanCoreModels
import BayaanFFI
import Foundation

// MARK: - UniFfiBayaanEngine: BayaanM10MigrationBridge

extension UniFfiBayaanEngine {
    public func isRnV2MigrationCompleted() throws -> Bool {
        try mapError {
            try rawEngine.isRnV2MigrationCompleted()
        }
    }

    public func hasIosRnV2LegacyData(paths: BayaanCoreModels.IosMigrationPathsModel) -> Bool {
        rawEngine.hasIosRnV2LegacyData(request: paths.toFfi())
    }

    @discardableResult
    public func migrateIosRnV2(
        paths: BayaanCoreModels.IosMigrationPathsModel,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> BayaanCoreModels.RnV2FullMigrationReportModel {
        try mapError {
            try rawEngine.migrateIosRnV2(
                request: paths.toFfi(),
                cancel: unwrapFfiCancelToken(cancel)
            ).toCoreModel()
        }
    }

    public func verifyIosRnV2Migration(
        paths: BayaanCoreModels.IosMigrationPathsModel
    ) throws -> BayaanCoreModels.MigrationVerificationReportModel {
        try mapError {
            try rawEngine.verifyIosRnV2Migration(request: paths.toFfi()).toCoreModel()
        }
    }

    public func listMigrationJournal() throws -> [BayaanCoreModels.MigrationJournalEntryModel] {
        try mapError {
            try rawEngine.listMigrationJournal().map { $0.toCoreModel() }
        }
    }

    public func classifyWidgetPrefsKeys(
        _ rawJson: String
    ) -> BayaanCoreModels.WidgetPrefsKeyClassificationModel {
        rawEngine.classifyWidgetPrefsKeys(rawJson: rawJson).toCoreModel()
    }
}

// MARK: - FFI Conversion Helpers

private extension BayaanCoreModels.IosMigrationPathsModel {
    func toFfi() -> BayaanFFI.FfiIosMigrationPaths {
        BayaanFFI.FfiIosMigrationPaths(
            documentsDir: documentsDir,
            sqliteDir: sqliteDir,
            asyncStorageDir: asyncStorageDir,
            appGroupDir: appGroupDir,
            legacyDocumentsMmkvDir: legacyDocumentsMmkvDir,
            appGroupDefaultsJson: appGroupDefaultsJson,
            currentAppleLanguages: currentAppleLanguages
        )
    }
}

private extension BayaanFFI.FfiRnV2FullMigrationReport {
    func toCoreModel() -> BayaanCoreModels.RnV2FullMigrationReportModel {
        BayaanCoreModels.RnV2FullMigrationReportModel(
            bookmarksImported: bookmarksImported,
            notesImported: notesImported,
            highlightsImported: highlightsImported,
            playlistsImported: playlistsImported,
            playlistItemsImported: playlistItemsImported,
            readingProgressImported: readingProgressImported,
            listeningHistoryImported: listeningHistoryImported,
            favoriteRecitersImported: favoriteRecitersImported,
            favoriteSurahsImported: favoriteSurahsImported,
            favoriteAdhkarImported: favoriteAdhkarImported,
            tasbihCountsImported: tasbihCountsImported,
            khatmahPlansImported: khatmahPlansImported,
            customRecitersImported: customRecitersImported,
            userUploadsImported: userUploadsImported,
            downloadsImported: downloadsImported,
            preferencesImported: preferencesImported,
            skippedInvalid: skippedInvalid,
            recitationTakesImported: recitationTakesImported,
            recitationTakeAyatImported: recitationTakeAyatImported,
            recitationWordResultsImported: recitationWordResultsImported,
            recitationDismissedFlagsImported: recitationDismissedFlagsImported,
            timestampsCachedSurahsImported: timestampsCachedSurahsImported,
            timestampsAyahsImported: timestampsAyahsImported,
            tafaseerEditionsImported: tafaseerEditionsImported,
            tafaseerVersesImported: tafaseerVersesImported,
            translationEditionsImported: translationEditionsImported,
            translationVersesImported: translationVersesImported,
            searchHistoryImported: searchHistoryImported,
            shareHandoffsImported: shareHandoffsImported,
            widgetPendingTasbeehDrained: widgetPendingTasbeehDrained,
            widgetPendingEventsDrained: widgetPendingEventsDrained,
            reciterMergesApplied: reciterMergesApplied,
            downloadSizesRecomputed: downloadSizesRecomputed
        )
    }
}

private extension BayaanFFI.FfiCategoryVerification {
    func toCoreModel() -> BayaanCoreModels.CategoryVerificationModel {
        BayaanCoreModels.CategoryVerificationModel(
            category: category,
            sourceCount: sourceCount,
            migratedCount: migratedCount,
            passed: passed,
            note: note
        )
    }
}

private extension BayaanFFI.FfiMediaContinuityReport {
    func toCoreModel() -> BayaanCoreModels.MediaContinuityReportModel {
        BayaanCoreModels.MediaContinuityReportModel(
            downloadedMp3FilesFound: downloadedMp3FilesFound,
            downloadedMp3TotalBytes: downloadedMp3TotalBytes,
            stalePartFilesDetected: stalePartFilesDetected,
            qcfV4FontsPreserved: qcfV4FontsPreserved,
            legacyQcfV2FontsDetected: legacyQcfV2FontsDetected,
            userRecitationFilesFound: userRecitationFilesFound,
            tilawaOnnxModelsFound: tilawaOnnxModelsFound,
            missingTrackedUploadFiles: missingTrackedUploadFiles
        )
    }
}

private extension BayaanFFI.FfiMigrationVerificationReport {
    func toCoreModel() -> BayaanCoreModels.MigrationVerificationReportModel {
        BayaanCoreModels.MigrationVerificationReportModel(
            passed: passed,
            migrationCompleted: migrationCompleted,
            journalStagesCompleted: journalStagesCompleted,
            journalStagesTotal: journalStagesTotal,
            categories: categories.map { $0.toCoreModel() },
            mediaContinuity: mediaContinuity.toCoreModel(),
            verificationChecksum: verificationChecksum,
            mismatches: mismatches
        )
    }
}

private extension BayaanFFI.FfiMigrationJournalEntry {
    func toCoreModel() -> BayaanCoreModels.MigrationJournalEntryModel {
        BayaanCoreModels.MigrationJournalEntryModel(
            stage: stage,
            status: status,
            schemaVersion: schemaVersion,
            checksum: checksum,
            rowsImported: rowsImported,
            updatedAtMs: updatedAtMs
        )
    }
}

private extension BayaanFFI.FfiWidgetPrefsKeyClassification {
    func toCoreModel() -> BayaanCoreModels.WidgetPrefsKeyClassificationModel {
        BayaanCoreModels.WidgetPrefsKeyClassificationModel(
            drainableKeys: drainableKeys,
            preservedConfigKeys: preservedConfigKeys
        )
    }
}
