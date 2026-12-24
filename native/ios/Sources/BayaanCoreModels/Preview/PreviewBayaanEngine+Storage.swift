import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func downloadPlanOrphanSweepWithBundledAssets(
        docsDir _: String,
        cachesDir _: String?,
        bundledAssetsDir _: String?
    ) throws -> OrphanSweepPlanModel {
        OrphanSweepPlanModel(pathsToDelete: [], protectedCacheEntries: storageProtectedCacheExclusions())
    }

    public func planClearCacheDirectoryWithExclusions(
        cachesDir _: String,
        bundledAssetsDir _: String?
    ) -> [String] { [] }

    public func clearCacheDirectoryResilient(
        cachesDir _: String,
        bundledAssetsDir _: String?
    ) -> ClearCacheReportModel {
        ClearCacheReportModel()
    }

    public func storageCategories() -> [StorageCategorySpecModel] {
        [
            StorageCategorySpecModel(id: .downloads, key: "downloads", labelI18nKey: "settings:storage.downloads", colorHex: "#007AFF", isAppControlled: true),
            StorageCategorySpecModel(id: .uploads, key: "uploads", labelI18nKey: "common:terms.uploads", colorHex: "#34C759", isAppControlled: true),
            StorageCategorySpecModel(id: .cache, key: "cache", labelI18nKey: "settings:storage.cache", colorHex: "#FF9500", isAppControlled: true),
            StorageCategorySpecModel(id: .otherApps, key: "otherApps", labelI18nKey: "settings:storage.otherApps", colorHex: "#8E8E93", isAppControlled: false),
            StorageCategorySpecModel(id: .free, key: "free", labelI18nKey: "settings:storage.free", colorHex: "#E5E5EA", isAppControlled: false),
        ]
    }

    public func storageClearPlayerCacheKeys() -> [String] { [] }

    public func formatStorageBytes(bytes: UInt64, language _: LanguageCode?) -> FormattedStorageBytesModel {
        FormattedStorageBytesModel(value: "\(bytes)", unit: .bytes, unitI18nKey: "content:units.bytes")
    }

    public func storageUsageSummaryForDevice(
        paths _: StoragePathsModel,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64
    ) -> StorageUsageSummaryModel {
        let disk = StorageBreakdownModel()
        let otherApps = deviceTotalBytes >= deviceFreeBytes ? deviceTotalBytes - deviceFreeBytes : 0
        let usage = StorageUsageBreakdownInputModel(
            downloadsBytes: 0,
            uploadsBytes: 0,
            cacheBytes: 0,
            deviceTotalBytes: deviceTotalBytes,
            deviceFreeBytes: deviceFreeBytes,
            otherAppsBytes: otherApps
        )
        let segments = computeStorageBarSegments(usage)
        return StorageUsageSummaryModel(
            disk: disk,
            usage: usage,
            segments: segments,
            tilawaModelsSubdir: "recitation",
            legacyTilawaModelsSubdir: "tilawa-models"
        )
    }
}
#endif
