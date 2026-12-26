import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.DownloadAssetKind {
    func toFfi() -> BayaanFFI.DownloadKind {
        switch self {
        case .qcfFont: return .qcfFont
        case .tilawaModel: return .tilawaModel
        case .tilawaReference: return .tilawaReference
        case .tilawaSecondLookModel: return .tilawaSecondLookModel
        case .surahAudio: return .surahAudio
        case .translation: return .translation
        case .tafseerChapter: return .tafseerChapter
        case .wbwOverlay: return .wbwOverlay
        case .timestamps: return .timestamps
        case .mushafDb: return .mushafDb
        case .adhkarAudio: return .adhkarAudio
        }
    }
}

extension BayaanFFI.DownloadKind {
    func toCoreModel() -> BayaanCoreModels.DownloadAssetKind {
        switch self {
        case .qcfFont: return .qcfFont
        case .tilawaModel: return .tilawaModel
        case .tilawaReference: return .tilawaReference
        case .tilawaSecondLookModel: return .tilawaSecondLookModel
        case .surahAudio: return .surahAudio
        case .translation: return .translation
        case .tafseerChapter: return .tafseerChapter
        case .wbwOverlay: return .wbwOverlay
        case .timestamps: return .timestamps
        case .mushafDb: return .mushafDb
        case .adhkarAudio: return .adhkarAudio
        }
    }
}

extension BayaanFFI.DownloadState {
    func toCoreModel() -> BayaanCoreModels.DownloadTaskState {
        switch self {
        case .pending: return .pending
        case .downloading: return .downloading
        case .paused: return .paused
        case .verifying: return .verifying
        case .completed: return .completed
        case .failed: return .failed
        case .cancelled: return .cancelled
        }
    }
}

extension BayaanCoreModels.DownloadSpecModel {
    func toFfi() -> BayaanFFI.DownloadSpec {
        BayaanFFI.DownloadSpec(
            taskId: taskId,
            kind: kind.toFfi(),
            url: url,
            partPath: partPath,
            finalPath: finalPath,
            relativePath: relativePath,
            expectedBytes: expectedBytes,
            expectedSha256: expectedSha256,
            allowCellular: allowCellular,
            metadataJson: metadataJson
        )
    }
}

extension BayaanFFI.DownloadSpec {
    func toCoreModel() -> BayaanCoreModels.DownloadSpecModel {
        BayaanCoreModels.DownloadSpecModel(
            taskId: taskId,
            kind: kind.toCoreModel(),
            url: url,
            partPath: partPath,
            finalPath: finalPath,
            relativePath: relativePath,
            expectedBytes: expectedBytes,
            expectedSha256: expectedSha256,
            allowCellular: allowCellular,
            metadataJson: metadataJson
        )
    }
}

extension BayaanCoreModels.DownloadPlanModel {
    func toFfi() -> BayaanFFI.DownloadPlan {
        BayaanFFI.DownloadPlan(
            planId: planId,
            kind: kind.toFfi(),
            specs: specs.map { $0.toFfi() },
            totalExpectedBytes: totalExpectedBytes,
            legacyCleanupPatterns: legacyCleanupPatterns
        )
    }
}

extension BayaanFFI.DownloadPlan {
    func toCoreModel() -> BayaanCoreModels.DownloadPlanModel {
        BayaanCoreModels.DownloadPlanModel(
            planId: planId,
            kind: kind.toCoreModel(),
            specs: specs.map { $0.toCoreModel() },
            totalExpectedBytes: totalExpectedBytes,
            legacyCleanupPatterns: legacyCleanupPatterns
        )
    }
}

extension BayaanFFI.DownloadStatus {
    func toCoreModel() -> BayaanCoreModels.DownloadStatusModel {
        BayaanCoreModels.DownloadStatusModel(
            taskId: taskId,
            kind: kind.toCoreModel(),
            state: state.toCoreModel(),
            bytesDone: bytesDone,
            bytesTotal: bytesTotal,
            attempt: attempt,
            retryAfterMs: retryAfterMs,
            errorCode: errorCode,
            errorMessage: errorMessage,
            finalPath: finalPath,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.DownloadCommitAction {
    func toCoreModel() -> BayaanCoreModels.DownloadCommitActionModel {
        switch self {
        case let .commitAtomicRename(partPath, finalPath, verifiedBytes, sha256Hex):
            return .commitAtomicRename(partPath: partPath, finalPath: finalPath, verifiedBytes: verifiedBytes, sha256Hex: sha256Hex)
        case let .alreadyComplete(finalPath, verifiedBytes):
            return .alreadyComplete(finalPath: finalPath, verifiedBytes: verifiedBytes)
        case let .deleteCorruptAndFail(partPath, reason):
            return .deleteCorruptAndFail(partPath: partPath, reason: reason)
        }
    }
}

extension BayaanFFI.DownloadRetryDecision {
    func toCoreModel() -> BayaanCoreModels.DownloadRetryDecisionModel {
        switch self {
        case let .retry(delayMs, nextAttempt): return .retry(delayMs: delayMs, nextAttempt: nextAttempt)
        case let .giveUp(reason): return .giveUp(reason: reason)
        }
    }
}

extension BayaanFFI.OrphanSweepPlan {
    func toCoreModel() -> BayaanCoreModels.OrphanSweepPlanModel {
        BayaanCoreModels.OrphanSweepPlanModel(
            pathsToDelete: pathsToDelete,
            protectedCacheEntries: protectedCacheEntries
        )
    }
}

extension BayaanCoreModels.DownloadedSurahModel {
    func toFfi() -> BayaanFFI.FfiDownloadedSurah {
        BayaanFFI.FfiDownloadedSurah(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            localPath: localPath,
            fileSizeBytes: fileSizeBytes,
            downloadedAtMs: downloadedAtMs
        )
    }
}

extension BayaanFFI.FfiDownloadedSurah {
    func toCoreModel() -> BayaanCoreModels.DownloadedSurahModel {
        BayaanCoreModels.DownloadedSurahModel(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            localPath: localPath,
            fileSizeBytes: fileSizeBytes,
            downloadedAtMs: downloadedAtMs
        )
    }
}

extension BayaanFFI.FfiDownloadsListRow {
    func toCoreModel() -> BayaanCoreModels.DownloadsListRowModel {
        switch self {
        case let .singleTrack(reciterId, download):
            return .singleTrack(reciterId: reciterId, download: download.toCoreModel())
        case let .reciterGroup(group):
            return .reciterGroup(
                group: BayaanCoreModels.ReciterDownloadsGroupModel(
                    reciterId: group.reciterId,
                    downloadCount: group.downloadCount,
                    totalSizeBytes: group.totalSizeBytes,
                    downloads: group.downloads.map { $0.toCoreModel() }
                )
            )
        }
    }
}

extension BayaanFFI.FfiDownloadQueueItem {
    func toCoreModel() -> BayaanCoreModels.DownloadQueueItemModel {
        BayaanCoreModels.DownloadQueueItemModel(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            relativePath: relativePath,
            resolvedLocalPath: resolvedLocalPath,
            fileSizeBytes: fileSizeBytes
        )
    }
}

extension BayaanFFI.FfiDownloadDeleteReport {
    func toCoreModel() -> BayaanCoreModels.DownloadDeleteReportModel {
        BayaanCoreModels.DownloadDeleteReportModel(
            deletedFiles: deletedFiles,
            missingFiles: missingFiles,
            reclaimedBytes: reclaimedBytes,
            errors: errors
        )
    }
}
