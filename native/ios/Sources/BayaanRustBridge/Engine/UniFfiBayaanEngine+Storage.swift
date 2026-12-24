import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func downloadPlanOrphanSweepWithBundledAssets(
        docsDir: String,
        cachesDir: String?,
        bundledAssetsDir: String?
    ) throws -> BayaanCoreModels.OrphanSweepPlanModel {
        try mapError {
            try rawEngine.downloadPlanOrphanSweepWithBundledAssets(
                docsDir: docsDir,
                cachesDir: cachesDir,
                bundledAssetsDir: bundledAssetsDir
            ).toCoreModel()
        }
    }

    public func planClearCacheDirectoryWithExclusions(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> [String] {
        rawEngine.planClearCacheDirectoryWithExclusions(
            cachesDir: cachesDir,
            bundledAssetsDir: bundledAssetsDir
        )
    }

    @discardableResult
    public func clearCacheDirectoryResilient(
        cachesDir: String,
        bundledAssetsDir: String?
    ) -> BayaanCoreModels.ClearCacheReportModel {
        rawEngine.clearCacheDirectoryResilient(
            cachesDir: cachesDir,
            bundledAssetsDir: bundledAssetsDir
        ).toCoreModel()
    }

    public func storageCategories() -> [BayaanCoreModels.StorageCategorySpecModel] {
        rawEngine.storageCategories().map { $0.toCoreModel() }
    }

    public func storageClearPlayerCacheKeys() -> [String] {
        rawEngine.storageClearPlayerCacheKeys()
    }

    public func formatStorageBytes(
        bytes: UInt64,
        language: BayaanCoreModels.LanguageCode?
    ) -> BayaanCoreModels.FormattedStorageBytesModel {
        rawEngine.formatStorageBytes(bytes: bytes, language: language?.toFfi()).toCoreModel()
    }

    public func storageUsageSummaryForDevice(
        paths: BayaanCoreModels.StoragePathsModel,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64
    ) -> BayaanCoreModels.StorageUsageSummaryModel {
        let ffiPaths = BayaanFFI.FfiStoragePaths(
            documentsDir: paths.documentsDir,
            cachesDir: paths.cachesDir,
            sqliteDir: paths.sqliteDir,
            bundledAssetsDir: paths.bundledAssetsDir
        )
        return rawEngine.storageUsageSummaryForDevice(
            paths: ffiPaths,
            deviceTotalBytes: deviceTotalBytes,
            deviceFreeBytes: deviceFreeBytes
        ).toCoreModel()
    }
}
