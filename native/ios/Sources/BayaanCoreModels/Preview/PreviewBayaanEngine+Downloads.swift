import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func findDownloadForPlayback(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String?
    ) throws -> DownloadedSurahModel? {
        nil
    }

    public func downloadPlanQcfFont(page: UInt16, documentsDir: String) throws -> DownloadPlanModel {
        let finalPath = "\(documentsDir)/qcf-fonts/p\(page)-v4.ttf"
        let spec = DownloadSpecModel(
            taskId: "qcf-v4-p\(page)",
            kind: .qcfFont,
            url: "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p\(page).ttf",
            partPath: "\(finalPath).part",
            finalPath: finalPath,
            relativePath: "qcf-fonts/p\(page)-v4.ttf",
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
        return DownloadPlanModel(
            planId: "plan-qcf-v4-p\(page)",
            kind: .qcfFont,
            specs: [spec],
            totalExpectedBytes: nil,
            legacyCleanupPatterns: ["^QCF2\\d{3}\\.ttf(\\.download)?$"]
        )
    }

    public func downloadPlanQcfFontBatch(pages: [UInt16], documentsDir: String) throws -> DownloadPlanModel {
        let specs = try pages.flatMap { try downloadPlanQcfFont(page: $0, documentsDir: documentsDir).specs }
        return DownloadPlanModel(planId: "plan-qcf-batch", kind: .qcfFont, specs: specs, totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTilawaModel(modelId: String, docsDir: String) throws -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-tilawa-\(modelId)", kind: .tilawaModel, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTilawaV1Bundle(docsDir: String, includeSecondLook: Bool) -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-tilawa-v1", kind: .tilawaModel, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanSurah(reciterId: String, rewayatId: String?, surah: UInt16, docsDir: String) throws -> DownloadPlanModel {
        throw BayaanError.notFound(entity: "reciter", key: reciterId)
    }

    public func downloadPlanSurahWithServer(
        serverUrl: String,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        docsDir: String
    ) throws -> DownloadPlanModel {
        let url = try buildSurahAudioUrlFromServer(serverUrl: serverUrl, rewayatId: rewayatId ?? "hafs", surah: surah)
        let suffix = rewayatId.map { "_\($0)" } ?? ""
        let rel = "\(String(format: "%03d", surah))_\(reciterId)\(suffix).mp3"
        let finalPath = "\(docsDir)/\(rel)"
        let spec = DownloadSpecModel(
            taskId: "surah-\(reciterId)-\(surah)",
            kind: .surahAudio,
            url: url,
            partPath: "\(finalPath).part",
            finalPath: finalPath,
            relativePath: rel,
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
        return DownloadPlanModel(planId: spec.taskId, kind: .surahAudio, specs: [spec], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTranslation(editionId: String, docsDir: String) throws -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-tr-\(editionId)", kind: .translation, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTafseerChapter(editionId: String, surah: UInt16, docsDir: String) throws -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-taf-\(editionId)-\(surah)", kind: .tafseerChapter, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    @discardableResult
    public func downloadEnqueue(spec: DownloadSpecModel) throws -> DownloadStatusModel {
        let status = DownloadStatusModel(
            taskId: spec.taskId,
            kind: spec.kind,
            state: .pending,
            bytesDone: 0,
            bytesTotal: spec.expectedBytes,
            attempt: 0,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: spec.finalPath,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        lock.withLock { downloadTasks[spec.taskId] = status }
        return status
    }

    @discardableResult
    public func downloadEnqueuePlan(plan: DownloadPlanModel) throws -> [DownloadStatusModel] {
        try plan.specs.map { try downloadEnqueue(spec: $0) }
    }

    @discardableResult
    public func downloadMarkStarted(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId,
                kind: cur.kind,
                state: .downloading,
                bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal,
                attempt: cur.attempt + 1,
                retryAfterMs: nil,
                errorCode: nil,
                errorMessage: nil,
                finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    @discardableResult
    public func downloadOnProgress(taskId: String, bytesDone: UInt64, bytesTotal: UInt64?) throws -> DownloadStatusModel? {
        lock.withLock {
            guard let cur = downloadTasks[taskId] else { return nil }
            let updated = DownloadStatusModel(
                taskId: cur.taskId,
                kind: cur.kind,
                state: .downloading,
                bytesDone: bytesDone,
                bytesTotal: bytesTotal ?? cur.bytesTotal,
                attempt: cur.attempt,
                retryAfterMs: nil,
                errorCode: nil,
                errorMessage: nil,
                finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    public func downloadOnCompleted(taskId: String, headerExpectedBytes: UInt64?) throws -> DownloadCommitActionModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            return .commitAtomicRename(
                partPath: "\(cur.finalPath).part",
                finalPath: cur.finalPath,
                verifiedBytes: headerExpectedBytes ?? cur.bytesDone,
                sha256Hex: ""
            )
        }
    }

    public func downloadOnFailed(taskId: String, errorCode: String, errorMessage: String, httpStatus: UInt16?) throws -> DownloadRetryDecisionModel {
        .giveUp(reason: errorMessage)
    }

    @discardableResult
    public func downloadPause(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId, kind: cur.kind, state: .paused, bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal, attempt: cur.attempt, retryAfterMs: nil,
                errorCode: nil, errorMessage: nil, finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    @discardableResult
    public func downloadResume(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId, kind: cur.kind, state: .pending, bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal, attempt: cur.attempt, retryAfterMs: nil,
                errorCode: nil, errorMessage: nil, finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    @discardableResult
    public func downloadCancel(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId, kind: cur.kind, state: .cancelled, bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal, attempt: cur.attempt, retryAfterMs: nil,
                errorCode: nil, errorMessage: nil, finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    public func downloadListTasks() throws -> [DownloadStatusModel] {
        lock.withLock { Array(downloadTasks.values) }
    }

    public func downloadPlanOrphanSweep(docsDir: String, cachesDir: String?) throws -> OrphanSweepPlanModel {
        OrphanSweepPlanModel(pathsToDelete: [], protectedCacheEntries: storageProtectedCacheExclusions())
    }

    public func storageUsageBreakdown(paths: StoragePathsModel) throws -> StorageBreakdownModel {
        StorageBreakdownModel()
    }

    public func storageProtectedCacheExclusions() -> [String] {
        ["com.apple.nsurlsessiond", "io.sentry", "sentry", "bayaan-car", "code_cache", "androidx.work"]
    }
}
#endif
