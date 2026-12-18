import Foundation

// MARK: - M10 React Native v2.x -> Bayaan 4.0 Upgrade Migration Domain Models

/// Filesystem paths supplied by iOS to `migrateIosRnV2`, `verifyIosRnV2Migration`, and
/// `hasIosRnV2LegacyData` (`FFI_SPEC.md` §3.8).
public struct IosMigrationPathsModel: Hashable, Codable, Sendable {
    public let documentsDir: String
    public let sqliteDir: String
    public let asyncStorageDir: String
    public let appGroupDir: String
    public let legacyDocumentsMmkvDir: String?
    public let appGroupDefaultsJson: String?
    public let currentAppleLanguages: [String]

    public init(
        documentsDir: String,
        sqliteDir: String,
        asyncStorageDir: String,
        appGroupDir: String,
        legacyDocumentsMmkvDir: String? = nil,
        appGroupDefaultsJson: String? = nil,
        currentAppleLanguages: [String] = []
    ) {
        self.documentsDir = documentsDir
        self.sqliteDir = sqliteDir
        self.asyncStorageDir = asyncStorageDir
        self.appGroupDir = appGroupDir
        self.legacyDocumentsMmkvDir = legacyDocumentsMmkvDir
        self.appGroupDefaultsJson = appGroupDefaultsJson
        self.currentAppleLanguages = currentAppleLanguages
    }
}

/// Complete summary of every data category imported during an RN v2.x -> Bayaan 4.0 migration.
public struct RnV2FullMigrationReportModel: Hashable, Codable, Sendable {
    public let bookmarksImported: UInt32
    public let notesImported: UInt32
    public let highlightsImported: UInt32
    public let playlistsImported: UInt32
    public let playlistItemsImported: UInt32
    public let readingProgressImported: UInt32
    public let listeningHistoryImported: UInt32
    public let favoriteRecitersImported: UInt32
    public let favoriteSurahsImported: UInt32
    public let favoriteAdhkarImported: UInt32
    public let tasbihCountsImported: UInt32
    public let khatmahPlansImported: UInt32
    public let customRecitersImported: UInt32
    public let userUploadsImported: UInt32
    public let downloadsImported: UInt32
    public let preferencesImported: UInt32
    public let skippedInvalid: UInt32
    public let recitationTakesImported: UInt32
    public let recitationTakeAyatImported: UInt32
    public let recitationWordResultsImported: UInt32
    public let recitationDismissedFlagsImported: UInt32
    public let timestampsCachedSurahsImported: UInt32
    public let timestampsAyahsImported: UInt32
    public let tafaseerEditionsImported: UInt32
    public let tafaseerVersesImported: UInt32
    public let translationEditionsImported: UInt32
    public let translationVersesImported: UInt32
    public let searchHistoryImported: UInt32
    public let shareHandoffsImported: UInt32
    public let widgetPendingTasbeehDrained: UInt32
    public let widgetPendingEventsDrained: UInt32
    public let reciterMergesApplied: UInt32
    public let downloadSizesRecomputed: UInt32

    public var totalImportedCount: UInt32 {
        bookmarksImported
            + notesImported
            + highlightsImported
            + playlistsImported
            + playlistItemsImported
            + readingProgressImported
            + listeningHistoryImported
            + favoriteRecitersImported
            + favoriteSurahsImported
            + favoriteAdhkarImported
            + tasbihCountsImported
            + khatmahPlansImported
            + customRecitersImported
            + userUploadsImported
            + downloadsImported
            + preferencesImported
            + recitationTakesImported
            + recitationTakeAyatImported
            + recitationWordResultsImported
            + recitationDismissedFlagsImported
            + timestampsCachedSurahsImported
            + timestampsAyahsImported
            + tafaseerEditionsImported
            + tafaseerVersesImported
            + translationEditionsImported
            + translationVersesImported
            + searchHistoryImported
            + shareHandoffsImported
            + widgetPendingTasbeehDrained
            + widgetPendingEventsDrained
    }

    public init(
        bookmarksImported: UInt32 = 0,
        notesImported: UInt32 = 0,
        highlightsImported: UInt32 = 0,
        playlistsImported: UInt32 = 0,
        playlistItemsImported: UInt32 = 0,
        readingProgressImported: UInt32 = 0,
        listeningHistoryImported: UInt32 = 0,
        favoriteRecitersImported: UInt32 = 0,
        favoriteSurahsImported: UInt32 = 0,
        favoriteAdhkarImported: UInt32 = 0,
        tasbihCountsImported: UInt32 = 0,
        khatmahPlansImported: UInt32 = 0,
        customRecitersImported: UInt32 = 0,
        userUploadsImported: UInt32 = 0,
        downloadsImported: UInt32 = 0,
        preferencesImported: UInt32 = 0,
        skippedInvalid: UInt32 = 0,
        recitationTakesImported: UInt32 = 0,
        recitationTakeAyatImported: UInt32 = 0,
        recitationWordResultsImported: UInt32 = 0,
        recitationDismissedFlagsImported: UInt32 = 0,
        timestampsCachedSurahsImported: UInt32 = 0,
        timestampsAyahsImported: UInt32 = 0,
        tafaseerEditionsImported: UInt32 = 0,
        tafaseerVersesImported: UInt32 = 0,
        translationEditionsImported: UInt32 = 0,
        translationVersesImported: UInt32 = 0,
        searchHistoryImported: UInt32 = 0,
        shareHandoffsImported: UInt32 = 0,
        widgetPendingTasbeehDrained: UInt32 = 0,
        widgetPendingEventsDrained: UInt32 = 0,
        reciterMergesApplied: UInt32 = 0,
        downloadSizesRecomputed: UInt32 = 0
    ) {
        self.bookmarksImported = bookmarksImported
        self.notesImported = notesImported
        self.highlightsImported = highlightsImported
        self.playlistsImported = playlistsImported
        self.playlistItemsImported = playlistItemsImported
        self.readingProgressImported = readingProgressImported
        self.listeningHistoryImported = listeningHistoryImported
        self.favoriteRecitersImported = favoriteRecitersImported
        self.favoriteSurahsImported = favoriteSurahsImported
        self.favoriteAdhkarImported = favoriteAdhkarImported
        self.tasbihCountsImported = tasbihCountsImported
        self.khatmahPlansImported = khatmahPlansImported
        self.customRecitersImported = customRecitersImported
        self.userUploadsImported = userUploadsImported
        self.downloadsImported = downloadsImported
        self.preferencesImported = preferencesImported
        self.skippedInvalid = skippedInvalid
        self.recitationTakesImported = recitationTakesImported
        self.recitationTakeAyatImported = recitationTakeAyatImported
        self.recitationWordResultsImported = recitationWordResultsImported
        self.recitationDismissedFlagsImported = recitationDismissedFlagsImported
        self.timestampsCachedSurahsImported = timestampsCachedSurahsImported
        self.timestampsAyahsImported = timestampsAyahsImported
        self.tafaseerEditionsImported = tafaseerEditionsImported
        self.tafaseerVersesImported = tafaseerVersesImported
        self.translationEditionsImported = translationEditionsImported
        self.translationVersesImported = translationVersesImported
        self.searchHistoryImported = searchHistoryImported
        self.shareHandoffsImported = shareHandoffsImported
        self.widgetPendingTasbeehDrained = widgetPendingTasbeehDrained
        self.widgetPendingEventsDrained = widgetPendingEventsDrained
        self.reciterMergesApplied = reciterMergesApplied
        self.downloadSizesRecomputed = downloadSizesRecomputed
    }
}

/// Per-category source vs migrated row-count check inside `MigrationVerificationReportModel`.
public struct CategoryVerificationModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { category }
    public let category: String
    public let sourceCount: UInt32
    public let migratedCount: UInt32
    public let passed: Bool
    public let note: String?

    public init(
        category: String,
        sourceCount: UInt32,
        migratedCount: UInt32,
        passed: Bool,
        note: String? = nil
    ) {
        self.category = category
        self.sourceCount = sourceCount
        self.migratedCount = migratedCount
        self.passed = passed
        self.note = note
    }
}

/// Read-only on-disk continuity audit of user media artifacts preserved untouched across upgrade.
public struct MediaContinuityReportModel: Hashable, Codable, Sendable {
    public let downloadedMp3FilesFound: UInt32
    public let downloadedMp3TotalBytes: UInt64
    public let stalePartFilesDetected: UInt32
    public let qcfV4FontsPreserved: UInt32
    public let legacyQcfV2FontsDetected: UInt32
    public let userRecitationFilesFound: UInt32
    public let tilawaOnnxModelsFound: UInt32
    public let missingTrackedUploadFiles: [String]

    public init(
        downloadedMp3FilesFound: UInt32 = 0,
        downloadedMp3TotalBytes: UInt64 = 0,
        stalePartFilesDetected: UInt32 = 0,
        qcfV4FontsPreserved: UInt32 = 0,
        legacyQcfV2FontsDetected: UInt32 = 0,
        userRecitationFilesFound: UInt32 = 0,
        tilawaOnnxModelsFound: UInt32 = 0,
        missingTrackedUploadFiles: [String] = []
    ) {
        self.downloadedMp3FilesFound = downloadedMp3FilesFound
        self.downloadedMp3TotalBytes = downloadedMp3TotalBytes
        self.stalePartFilesDetected = stalePartFilesDetected
        self.qcfV4FontsPreserved = qcfV4FontsPreserved
        self.legacyQcfV2FontsDetected = legacyQcfV2FontsDetected
        self.userRecitationFilesFound = userRecitationFilesFound
        self.tilawaOnnxModelsFound = tilawaOnnxModelsFound
        self.missingTrackedUploadFiles = missingTrackedUploadFiles
    }
}

/// Complete verification result returned by `verifyIosRnV2Migration`.
public struct MigrationVerificationReportModel: Hashable, Codable, Sendable {
    public let passed: Bool
    public let migrationCompleted: Bool
    public let journalStagesCompleted: UInt32
    public let journalStagesTotal: UInt32
    public let categories: [CategoryVerificationModel]
    public let mediaContinuity: MediaContinuityReportModel
    public let verificationChecksum: String
    public let mismatches: [String]

    public init(
        passed: Bool = false,
        migrationCompleted: Bool = false,
        journalStagesCompleted: UInt32 = 0,
        journalStagesTotal: UInt32 = 10,
        categories: [CategoryVerificationModel] = [],
        mediaContinuity: MediaContinuityReportModel = MediaContinuityReportModel(),
        verificationChecksum: String = "",
        mismatches: [String] = []
    ) {
        self.passed = passed
        self.migrationCompleted = migrationCompleted
        self.journalStagesCompleted = journalStagesCompleted
        self.journalStagesTotal = journalStagesTotal
        self.categories = categories
        self.mediaContinuity = mediaContinuity
        self.verificationChecksum = verificationChecksum
        self.mismatches = mismatches
    }
}

/// One durable row inside `UserDb`'s `migration_journal` table.
public struct MigrationJournalEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { stage }
    public let stage: String
    public let status: String
    public let schemaVersion: UInt32
    public let checksum: String
    public let rowsImported: UInt32
    public let updatedAtMs: Int64

    public init(
        stage: String,
        status: String,
        schemaVersion: UInt32,
        checksum: String,
        rowsImported: UInt32,
        updatedAtMs: Int64
    ) {
        self.stage = stage
        self.status = status
        self.schemaVersion = schemaVersion
        self.checksum = checksum
        self.rowsImported = rowsImported
        self.updatedAtMs = updatedAtMs
    }
}

/// Key classification returned by `classifyWidgetPrefsKeys` separating drainable transient widget
/// keys from preserved `config.<appWidgetId>` instance configurations.
public struct WidgetPrefsKeyClassificationModel: Hashable, Codable, Sendable {
    public let drainableKeys: [String]
    public let preservedConfigKeys: [String]

    public init(
        drainableKeys: [String] = [],
        preservedConfigKeys: [String] = []
    ) {
        self.drainableKeys = drainableKeys
        self.preservedConfigKeys = preservedConfigKeys
    }
}
