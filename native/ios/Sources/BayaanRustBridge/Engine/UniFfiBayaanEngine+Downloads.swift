import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func downloadPlanQcfFont(page: UInt16, documentsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanQcfFont(page: page, documentsDir: documentsDir).toCoreModel()
        }
    }

    public func downloadPlanQcfFontBatch(pages: [UInt16], documentsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanQcfFontBatch(pages: pages, documentsDir: documentsDir).toCoreModel()
        }
    }

    public func downloadPlanTilawaModel(modelId: String, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanTilawaModel(modelId: modelId, docsDir: docsDir).toCoreModel()
        }
    }

    public func downloadPlanTilawaV1Bundle(docsDir: String, includeSecondLook: Bool) -> BayaanCoreModels.DownloadPlanModel {
        engine.downloadPlanTilawaV1Bundle(docsDir: docsDir, includeSecondLook: includeSecondLook).toCoreModel()
    }

    public func downloadPlanSurah(reciterId: String, rewayatId: String?, surah: UInt16, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanSurah(reciterId: reciterId, rewayatId: rewayatId, surah: surah, docsDir: docsDir).toCoreModel()
        }
    }

    public func downloadPlanSurahWithServer(
        serverUrl: String,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        docsDir: String
    ) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanSurahWithServer(
                serverUrl: serverUrl,
                reciterId: reciterId,
                rewayatId: rewayatId,
                surah: surah,
                docsDir: docsDir
            ).toCoreModel()
        }
    }

    public func downloadPlanTranslation(editionId: String, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanTranslation(editionId: editionId, docsDir: docsDir).toCoreModel()
        }
    }

    public func downloadPlanTafseerChapter(editionId: String, surah: UInt16, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanTafseerChapter(editionId: editionId, surah: surah, docsDir: docsDir).toCoreModel()
        }
    }

    @discardableResult
    public func downloadEnqueue(spec: BayaanCoreModels.DownloadSpecModel) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadEnqueue(spec: spec.toFfi()).toCoreModel()
        }
    }

    @discardableResult
    public func downloadEnqueuePlan(plan: BayaanCoreModels.DownloadPlanModel) throws -> [BayaanCoreModels.DownloadStatusModel] {
        try mapError {
            try engine.downloadEnqueuePlan(plan: plan.toFfi()).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func downloadMarkStarted(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadMarkStarted(taskId: taskId).toCoreModel()
        }
    }

    @discardableResult
    public func downloadOnProgress(taskId: String, bytesDone: UInt64, bytesTotal: UInt64?) throws -> BayaanCoreModels.DownloadStatusModel? {
        try mapError {
            try engine.downloadOnProgress(taskId: taskId, bytesDone: bytesDone, bytesTotal: bytesTotal)?.toCoreModel()
        }
    }

    public func downloadOnCompleted(taskId: String, headerExpectedBytes: UInt64?) throws -> BayaanCoreModels.DownloadCommitActionModel {
        try mapError {
            try engine.downloadOnCompleted(taskId: taskId, headerExpectedBytes: headerExpectedBytes).toCoreModel()
        }
    }

    public func downloadOnFailed(
        taskId: String,
        errorCode: String,
        errorMessage: String,
        httpStatus: UInt16?
    ) throws -> BayaanCoreModels.DownloadRetryDecisionModel {
        try mapError {
            try engine.downloadOnFailed(
                taskId: taskId,
                errorCode: errorCode,
                errorMessage: errorMessage,
                httpStatus: httpStatus
            ).toCoreModel()
        }
    }

    @discardableResult
    public func downloadPause(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadPause(taskId: taskId).toCoreModel()
        }
    }

    @discardableResult
    public func downloadResume(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadResume(taskId: taskId).toCoreModel()
        }
    }

    @discardableResult
    public func downloadCancel(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadCancel(taskId: taskId).toCoreModel()
        }
    }

    public func downloadListTasks() throws -> [BayaanCoreModels.DownloadStatusModel] {
        try mapError {
            try engine.downloadListTasks().map { $0.toCoreModel() }
        }
    }

    public func downloadPlanOrphanSweep(docsDir: String, cachesDir: String?) throws -> BayaanCoreModels.OrphanSweepPlanModel {
        try mapError {
            try engine.downloadPlanOrphanSweep(docsDir: docsDir, cachesDir: cachesDir).toCoreModel()
        }
    }

    public func storageUsageBreakdown(paths: BayaanCoreModels.StoragePathsModel) throws -> BayaanCoreModels.StorageBreakdownModel {
        try mapError {
            try engine.storageUsageBreakdown(paths: paths.toFfi()).toCoreModel()
        }
    }

    public func storageProtectedCacheExclusions() -> [String] {
        engine.storageProtectedCacheExclusions()
    }

    public func tilawaAssetManifest(docsDir: String) -> BayaanFFI.FfiTilawaAssetManifest {
        engine.tilawaAssetManifest(docsDir: docsDir)
    }
}
