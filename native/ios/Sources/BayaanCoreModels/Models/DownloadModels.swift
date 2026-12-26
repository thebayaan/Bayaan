import Foundation

public enum DownloadAssetKind: String, Hashable, Codable, Sendable {
    case qcfFont
    case tilawaModel
    case tilawaReference
    case tilawaSecondLookModel
    case surahAudio
    case translation
    case tafseerChapter
    case wbwOverlay
    case timestamps
    case mushafDb
    case adhkarAudio
}

public enum DownloadTaskState: String, Hashable, Codable, Sendable {
    case pending
    case downloading
    case paused
    case verifying
    case completed
    case failed
    case cancelled

    public var isTerminal: Bool {
        self == .completed || self == .failed || self == .cancelled
    }
}

public struct DownloadSpecModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { taskId }
    public let taskId: String
    public let kind: DownloadAssetKind
    public let url: String
    public let partPath: String
    public let finalPath: String
    public let relativePath: String
    public let expectedBytes: UInt64?
    public let expectedSha256: String?
    public let allowCellular: Bool
    public let metadataJson: String

    public init(
        taskId: String,
        kind: DownloadAssetKind,
        url: String,
        partPath: String,
        finalPath: String,
        relativePath: String,
        expectedBytes: UInt64?,
        expectedSha256: String?,
        allowCellular: Bool,
        metadataJson: String
    ) {
        self.taskId = taskId
        self.kind = kind
        self.url = url
        self.partPath = partPath
        self.finalPath = finalPath
        self.relativePath = relativePath
        self.expectedBytes = expectedBytes
        self.expectedSha256 = expectedSha256
        self.allowCellular = allowCellular
        self.metadataJson = metadataJson
    }
}

public struct DownloadPlanModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { planId }
    public let planId: String
    public let kind: DownloadAssetKind
    public let specs: [DownloadSpecModel]
    public let totalExpectedBytes: UInt64?
    public let legacyCleanupPatterns: [String]

    public init(
        planId: String,
        kind: DownloadAssetKind,
        specs: [DownloadSpecModel],
        totalExpectedBytes: UInt64?,
        legacyCleanupPatterns: [String]
    ) {
        self.planId = planId
        self.kind = kind
        self.specs = specs
        self.totalExpectedBytes = totalExpectedBytes
        self.legacyCleanupPatterns = legacyCleanupPatterns
    }
}

public struct DownloadStatusModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { taskId }
    public let taskId: String
    public let kind: DownloadAssetKind
    public let state: DownloadTaskState
    public let bytesDone: UInt64
    public let bytesTotal: UInt64?
    public let attempt: UInt32
    public let retryAfterMs: UInt64?
    public let errorCode: String?
    public let errorMessage: String?
    public let finalPath: String
    public let updatedAtMs: Int64

    public var progress: Double {
        if state == .completed { return 1.0 }
        guard let total = bytesTotal, total > 0 else { return 0.0 }
        return min(1.0, max(0.0, Double(bytesDone) / Double(total)))
    }

    public init(
        taskId: String,
        kind: DownloadAssetKind,
        state: DownloadTaskState,
        bytesDone: UInt64,
        bytesTotal: UInt64?,
        attempt: UInt32,
        retryAfterMs: UInt64?,
        errorCode: String?,
        errorMessage: String?,
        finalPath: String,
        updatedAtMs: Int64
    ) {
        self.taskId = taskId
        self.kind = kind
        self.state = state
        self.bytesDone = bytesDone
        self.bytesTotal = bytesTotal
        self.attempt = attempt
        self.retryAfterMs = retryAfterMs
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.finalPath = finalPath
        self.updatedAtMs = updatedAtMs
    }
}

public enum DownloadCommitActionModel: Hashable, Sendable {
    case commitAtomicRename(partPath: String, finalPath: String, verifiedBytes: UInt64, sha256Hex: String)
    case alreadyComplete(finalPath: String, verifiedBytes: UInt64)
    case deleteCorruptAndFail(partPath: String, reason: String)
}

public enum DownloadRetryDecisionModel: Hashable, Sendable {
    case retry(delayMs: UInt64, nextAttempt: UInt32)
    case giveUp(reason: String)
}

public struct OrphanSweepPlanModel: Hashable, Codable, Sendable {
    public let pathsToDelete: [String]
    public let protectedCacheEntries: [String]

    public init(pathsToDelete: [String], protectedCacheEntries: [String]) {
        self.pathsToDelete = pathsToDelete
        self.protectedCacheEntries = protectedCacheEntries
    }
}

public struct DownloadedSurahModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(reciterId):\(rewayatId):\(surahNumber)" }
    public let reciterId: String
    public let rewayatId: String
    public let surahNumber: UInt16
    public let localPath: String
    public let fileSizeBytes: UInt64
    public let downloadedAtMs: Int64

    public init(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        localPath: String,
        fileSizeBytes: UInt64,
        downloadedAtMs: Int64
    ) {
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.surahNumber = surahNumber
        self.localPath = localPath
        self.fileSizeBytes = fileSizeBytes
        self.downloadedAtMs = downloadedAtMs
    }
}

public struct ReciterDownloadsGroupModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { reciterId }
    public let reciterId: String
    public let downloadCount: UInt32
    public let totalSizeBytes: UInt64
    public let downloads: [DownloadedSurahModel]

    public init(
        reciterId: String,
        downloadCount: UInt32,
        totalSizeBytes: UInt64,
        downloads: [DownloadedSurahModel]
    ) {
        self.reciterId = reciterId
        self.downloadCount = downloadCount
        self.totalSizeBytes = totalSizeBytes
        self.downloads = downloads
    }
}

public enum DownloadsListRowModel: Hashable, Codable, Sendable, Identifiable {
    case singleTrack(reciterId: String, download: DownloadedSurahModel)
    case reciterGroup(group: ReciterDownloadsGroupModel)

    public var id: String {
        switch self {
        case let .singleTrack(_, dl): return "single:\(dl.id)"
        case let .reciterGroup(group): return "group:\(group.reciterId)"
        }
    }
}

public struct DownloadQueueItemModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(reciterId):\(rewayatId):\(surahNumber)" }
    public let reciterId: String
    public let rewayatId: String
    public let surahNumber: UInt16
    public let relativePath: String
    public let resolvedLocalPath: String
    public let fileSizeBytes: UInt64

    public init(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        relativePath: String,
        resolvedLocalPath: String,
        fileSizeBytes: UInt64
    ) {
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.surahNumber = surahNumber
        self.relativePath = relativePath
        self.resolvedLocalPath = resolvedLocalPath
        self.fileSizeBytes = fileSizeBytes
    }
}

public struct DownloadDeleteReportModel: Hashable, Codable, Sendable {
    public let deletedFiles: UInt32
    public let missingFiles: UInt32
    public let reclaimedBytes: UInt64
    public let errors: [String]

    public init(
        deletedFiles: UInt32 = 0,
        missingFiles: UInt32 = 0,
        reclaimedBytes: UInt64 = 0,
        errors: [String] = []
    ) {
        self.deletedFiles = deletedFiles
        self.missingFiles = missingFiles
        self.reclaimedBytes = reclaimedBytes
        self.errors = errors
    }
}
