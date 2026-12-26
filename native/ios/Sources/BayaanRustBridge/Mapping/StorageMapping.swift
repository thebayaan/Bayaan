import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.StoragePathsModel {
    func toFfi() -> BayaanFFI.FfiStoragePaths {
        BayaanFFI.FfiStoragePaths(
            documentsDir: documentsDir,
            cachesDir: cachesDir,
            sqliteDir: sqliteDir,
            bundledAssetsDir: bundledAssetsDir
        )
    }
}

extension BayaanFFI.FfiStorageBreakdown {
    func toCoreModel() -> BayaanCoreModels.StorageBreakdownModel {
        BayaanCoreModels.StorageBreakdownModel(
            totalBytes: totalBytes,
            qcfFontsBytes: qcfFontsBytes,
            qcfFontsCount: qcfFontsCount,
            tilawaModelsBytes: tilawaModelsBytes,
            surahAudioBytes: surahAudioBytes,
            surahAudioCount: surahAudioCount,
            uploadsBytes: uploadsBytes,
            uploadsCount: uploadsCount,
            databasesBytes: databasesBytes,
            cachesBytes: cachesBytes,
            otherBytes: otherBytes
        )
    }
}

extension BayaanCoreModels.StorageUsageBreakdownInputModel {
    func toFfi() -> BayaanFFI.FfiStorageUsageBreakdownInput {
        BayaanFFI.FfiStorageUsageBreakdownInput(
            downloadsBytes: downloadsBytes,
            uploadsBytes: uploadsBytes,
            cacheBytes: cacheBytes,
            deviceTotalBytes: deviceTotalBytes,
            deviceFreeBytes: deviceFreeBytes,
            otherAppsBytes: otherAppsBytes
        )
    }
}

extension BayaanFFI.FfiStorageCategorySpec {
    func toCoreModel() -> BayaanCoreModels.StorageCategorySpecModel {
        let mappedId: BayaanCoreModels.StorageCategoryIdKind = switch id {
        case .downloads: .downloads
        case .uploads: .uploads
        case .cache: .cache
        case .otherApps: .otherApps
        case .free: .free
        }
        return BayaanCoreModels.StorageCategorySpecModel(
            id: mappedId,
            key: key,
            labelI18nKey: labelI18nKey,
            colorHex: colorHex,
            isAppControlled: isAppControlled
        )
    }
}

extension BayaanFFI.FfiFormattedStorageBytes {
    func toCoreModel() -> BayaanCoreModels.FormattedStorageBytesModel {
        let mappedUnit: BayaanCoreModels.StorageByteUnitKind = switch unit {
        case .bytes: .bytes
        case .kb: .kb
        case .mb: .mb
        case .gb: .gb
        }
        return BayaanCoreModels.FormattedStorageBytesModel(
            value: value,
            unit: mappedUnit,
            unitI18nKey: unitI18nKey
        )
    }
}

extension BayaanFFI.FfiClearCacheReport {
    func toCoreModel() -> BayaanCoreModels.ClearCacheReportModel {
        BayaanCoreModels.ClearCacheReportModel(
            deletedEntries: deletedEntries,
            reclaimedBytes: reclaimedBytes,
            errors: errors
        )
    }
}

extension BayaanFFI.FfiStorageUsageSummary {
    func toCoreModel() -> BayaanCoreModels.StorageUsageSummaryModel {
        let diskModel = BayaanCoreModels.StorageBreakdownModel(
            totalBytes: disk.totalBytes,
            qcfFontsBytes: disk.qcfFontsBytes,
            qcfFontsCount: disk.qcfFontsCount,
            tilawaModelsBytes: disk.tilawaModelsBytes,
            surahAudioBytes: disk.surahAudioBytes,
            surahAudioCount: disk.surahAudioCount,
            uploadsBytes: disk.uploadsBytes,
            uploadsCount: disk.uploadsCount,
            databasesBytes: disk.databasesBytes,
            cachesBytes: disk.cachesBytes,
            otherBytes: disk.otherBytes
        )
        let usageModel = BayaanCoreModels.StorageUsageBreakdownInputModel(
            downloadsBytes: usage.downloadsBytes,
            uploadsBytes: usage.uploadsBytes,
            cacheBytes: usage.cacheBytes,
            deviceTotalBytes: usage.deviceTotalBytes,
            deviceFreeBytes: usage.deviceFreeBytes,
            otherAppsBytes: usage.otherAppsBytes
        )
        let segmentsModel = BayaanCoreModels.StorageBarSegmentsModel(
            otherAppsPct: segments.otherAppsPct,
            downloadsPct: segments.downloadsPct,
            uploadsPct: segments.uploadsPct,
            cachePct: segments.cachePct,
            freePct: segments.freePct
        )
        return BayaanCoreModels.StorageUsageSummaryModel(
            disk: diskModel,
            usage: usageModel,
            segments: segmentsModel,
            tilawaModelsSubdir: tilawaModelsSubdir,
            legacyTilawaModelsSubdir: legacyTilawaModelsSubdir
        )
    }
}
