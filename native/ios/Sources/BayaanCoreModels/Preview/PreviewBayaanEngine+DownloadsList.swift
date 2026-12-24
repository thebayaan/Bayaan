import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func listDownloadedSurahs() throws -> [DownloadedSurahModel] { [] }

    public func upsertDownloadedSurah(_ download: DownloadedSurahModel) throws {}

    public func removeDownloadedSurah(reciterId: String, rewayatId: String, surahNumber: UInt16) throws -> Bool { false }

    public func groupDownloadsForView() throws -> [DownloadsListRowModel] { [] }

    public func downloadsForReciterSorted(reciterId: String) throws -> [DownloadedSurahModel] { [] }

    public func buildDownloadsPlayAllQueue(documentsDir: String) throws -> [DownloadQueueItemModel] { [] }

    public func buildReciterDownloadsPlayAllQueue(reciterId: String, documentsDir: String) throws -> [DownloadQueueItemModel] { [] }

    public func buildReciterDownloadsQueueFromTrack(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String,
        documentsDir: String
    ) throws -> [DownloadQueueItemModel] { [] }

    public func buildDownloadsShuffleQueue(
        reciterId: String?,
        documentsDir: String,
        seed: UInt64
    ) throws -> [DownloadQueueItemModel] { [] }

    public func deleteDownloadedSurahAndFiles(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        documentsDir: String
    ) throws -> DownloadDeleteReportModel { DownloadDeleteReportModel() }

    public func deleteReciterDownloadsAndFiles(reciterId: String, documentsDir: String) throws -> DownloadDeleteReportModel { DownloadDeleteReportModel() }

    public func deleteAllDownloadsAndFiles(documentsDir: String) throws -> DownloadDeleteReportModel { DownloadDeleteReportModel() }

    public func computeDownloadsStorageBytes(documentsDir: String) throws -> UInt64 { 0 }

    public func computeCacheStorageBytes(cachesDir: String) -> UInt64 { 0 }

    public func clearCacheDirectorySafe(cachesDir: String) throws -> UInt64 { 0 }

    public func computeStorageBarSegments(_ breakdown: StorageUsageBreakdownInputModel) -> StorageBarSegmentsModel { StorageBarSegmentsModel() }
}
#endif
