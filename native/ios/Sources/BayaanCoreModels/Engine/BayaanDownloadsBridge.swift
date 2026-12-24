import Foundation

/// Downloaded surahs, the download queue and the storage bar.
public protocol BayaanDownloadsBridge: AnyObject, Sendable {
    func listDownloadedSurahs() throws -> [DownloadedSurahModel]

    func upsertDownloadedSurah(_ download: DownloadedSurahModel) throws

    /// The download that plays this recitation, or nil when it has to be streamed.
    /// `rewayatId` may be a stream id or slug. Play the returned row's own `localPath`.
    func findDownloadForPlayback(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String?
    ) throws -> DownloadedSurahModel?

    @discardableResult
    func removeDownloadedSurah(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16
    ) throws -> Bool

    func groupDownloadsForView() throws -> [DownloadsListRowModel]

    func downloadsForReciterSorted(reciterId: String) throws -> [DownloadedSurahModel]

    func buildDownloadsPlayAllQueue(documentsDir: String) throws -> [DownloadQueueItemModel]

    func buildReciterDownloadsPlayAllQueue(
        reciterId: String,
        documentsDir: String
    ) throws -> [DownloadQueueItemModel]

    func buildReciterDownloadsQueueFromTrack(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String,
        documentsDir: String
    ) throws -> [DownloadQueueItemModel]

    func buildDownloadsShuffleQueue(
        reciterId: String?,
        documentsDir: String,
        seed: UInt64
    ) throws -> [DownloadQueueItemModel]

    @discardableResult
    func deleteDownloadedSurahAndFiles(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        documentsDir: String
    ) throws -> DownloadDeleteReportModel

    @discardableResult
    func deleteReciterDownloadsAndFiles(
        reciterId: String,
        documentsDir: String
    ) throws -> DownloadDeleteReportModel

    @discardableResult
    func deleteAllDownloadsAndFiles(documentsDir: String) throws -> DownloadDeleteReportModel

    func computeDownloadsStorageBytes(documentsDir: String) throws -> UInt64

    func computeCacheStorageBytes(cachesDir: String) -> UInt64

    @discardableResult
    func clearCacheDirectorySafe(cachesDir: String) throws -> UInt64

    func computeStorageBarSegments(
        _ breakdown: StorageUsageBreakdownInputModel
    ) -> StorageBarSegmentsModel
}
