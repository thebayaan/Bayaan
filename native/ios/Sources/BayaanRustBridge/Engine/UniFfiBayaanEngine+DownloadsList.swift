import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func listDownloadedSurahs() throws -> [BayaanCoreModels.DownloadedSurahModel] {
        try mapError {
            try rawEngine.listDownloadedSurahs().map { $0.toCoreModel() }
        }
    }

    public func upsertDownloadedSurah(_ download: BayaanCoreModels.DownloadedSurahModel) throws {
        try mapError {
            try rawEngine.upsertDownloadedSurah(download: download.toFfi())
        }
    }

    public func findDownloadForPlayback(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String?
    ) throws -> BayaanCoreModels.DownloadedSurahModel? {
        try mapError {
            try rawEngine.findDownloadForPlayback(
                reciterId: reciterId,
                surahNumber: surahNumber,
                rewayatId: rewayatId
            )?.toCoreModel()
        }
    }

    @discardableResult
    public func removeDownloadedSurah(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16
    ) throws -> Bool {
        try mapError {
            try rawEngine.removeDownloadedSurah(
                reciterId: reciterId,
                rewayatId: rewayatId,
                surahNumber: surahNumber
            )
        }
    }

    public func groupDownloadsForView() throws -> [BayaanCoreModels.DownloadsListRowModel] {
        try mapError {
            try rawEngine.groupDownloadsForView().map { $0.toCoreModel() }
        }
    }

    public func downloadsForReciterSorted(
        reciterId: String
    ) throws -> [BayaanCoreModels.DownloadedSurahModel] {
        try mapError {
            try rawEngine.downloadsForReciterSorted(reciterId: reciterId).map { $0.toCoreModel() }
        }
    }

    public func buildDownloadsPlayAllQueue(
        documentsDir: String
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildDownloadsPlayAllQueue(documentsDir: documentsDir).map { $0.toCoreModel() }
        }
    }

    public func buildReciterDownloadsPlayAllQueue(
        reciterId: String,
        documentsDir: String
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildReciterDownloadsPlayAllQueue(
                reciterId: reciterId,
                documentsDir: documentsDir
            ).map { $0.toCoreModel() }
        }
    }

    public func buildReciterDownloadsQueueFromTrack(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String,
        documentsDir: String
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildReciterDownloadsQueueFromTrack(
                reciterId: reciterId,
                surahNumber: surahNumber,
                rewayatId: rewayatId,
                documentsDir: documentsDir
            ).map { $0.toCoreModel() }
        }
    }

    public func buildDownloadsShuffleQueue(
        reciterId: String?,
        documentsDir: String,
        seed: UInt64
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildDownloadsShuffleQueue(
                reciterId: reciterId,
                documentsDir: documentsDir,
                seed: seed
            ).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func deleteDownloadedSurahAndFiles(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        documentsDir: String
    ) throws -> BayaanCoreModels.DownloadDeleteReportModel {
        try mapError {
            try rawEngine.deleteDownloadedSurahAndFiles(
                reciterId: reciterId,
                rewayatId: rewayatId,
                surahNumber: surahNumber,
                documentsDir: documentsDir
            ).toCoreModel()
        }
    }

    @discardableResult
    public func deleteReciterDownloadsAndFiles(
        reciterId: String,
        documentsDir: String
    ) throws -> BayaanCoreModels.DownloadDeleteReportModel {
        try mapError {
            try rawEngine.deleteReciterDownloadsAndFiles(
                reciterId: reciterId,
                documentsDir: documentsDir
            ).toCoreModel()
        }
    }

    @discardableResult
    public func deleteAllDownloadsAndFiles(
        documentsDir: String
    ) throws -> BayaanCoreModels.DownloadDeleteReportModel {
        try mapError {
            try rawEngine.deleteAllDownloadsAndFiles(documentsDir: documentsDir).toCoreModel()
        }
    }

    public func computeDownloadsStorageBytes(documentsDir: String) throws -> UInt64 {
        try mapError {
            try rawEngine.computeDownloadsStorageBytes(documentsDir: documentsDir)
        }
    }

    public func computeCacheStorageBytes(cachesDir: String) -> UInt64 {
        rawEngine.computeCacheStorageBytes(cachesDir: cachesDir)
    }

    @discardableResult
    public func clearCacheDirectorySafe(cachesDir: String) throws -> UInt64 {
        try mapError {
            try rawEngine.clearCacheDirectorySafe(cachesDir: cachesDir)
        }
    }

    public func computeStorageBarSegments(
        _ breakdown: BayaanCoreModels.StorageUsageBreakdownInputModel
    ) -> BayaanCoreModels.StorageBarSegmentsModel {
        let s = rawEngine.computeStorageBarSegments(breakdown: breakdown.toFfi())
        return BayaanCoreModels.StorageBarSegmentsModel(
            otherAppsPct: s.otherAppsPct,
            downloadsPct: s.downloadsPct,
            uploadsPct: s.uploadsPct,
            cachePct: s.cachePct,
            freePct: s.freePct
        )
    }
}
