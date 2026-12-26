import Foundation

/// Storage categories, sizes and cache clearing.
public protocol BayaanStorageBridge: AnyObject, Sendable {
    func downloadPlanOrphanSweepWithBundledAssets(
        docsDir: String,
        cachesDir: String?,
        bundledAssetsDir: String?
    ) throws -> OrphanSweepPlanModel

    func planClearCacheDirectoryWithExclusions(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> [String]

    @discardableResult
    func clearCacheDirectoryResilient(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> ClearCacheReportModel

    func storageCategories() -> [StorageCategorySpecModel]

    func storageClearPlayerCacheKeys() -> [String]

    func formatStorageBytes(bytes: UInt64, language: LanguageCode?) -> FormattedStorageBytesModel

    func storageUsageSummaryForDevice(
        paths: StoragePathsModel,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64
    ) -> StorageUsageSummaryModel
}
