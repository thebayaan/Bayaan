import Foundation

public struct StoragePathsModel: Hashable, Codable, Sendable {
    public let documentsDir: String
    public let cachesDir: String?
    public let sqliteDir: String?
    public let bundledAssetsDir: String?

    public init(
        documentsDir: String,
        cachesDir: String? = nil,
        sqliteDir: String? = nil,
        bundledAssetsDir: String? = nil
    ) {
        self.documentsDir = documentsDir
        self.cachesDir = cachesDir
        self.sqliteDir = sqliteDir
        self.bundledAssetsDir = bundledAssetsDir
    }
}

public struct StorageBreakdownModel: Hashable, Codable, Sendable {
    public let totalBytes: UInt64
    public let qcfFontsBytes: UInt64
    public let qcfFontsCount: UInt32
    public let tilawaModelsBytes: UInt64
    public let surahAudioBytes: UInt64
    public let surahAudioCount: UInt32
    public let uploadsBytes: UInt64
    public let uploadsCount: UInt32
    public let databasesBytes: UInt64
    public let cachesBytes: UInt64
    public let otherBytes: UInt64

    public init(
        totalBytes: UInt64 = 0,
        qcfFontsBytes: UInt64 = 0,
        qcfFontsCount: UInt32 = 0,
        tilawaModelsBytes: UInt64 = 0,
        surahAudioBytes: UInt64 = 0,
        surahAudioCount: UInt32 = 0,
        uploadsBytes: UInt64 = 0,
        uploadsCount: UInt32 = 0,
        databasesBytes: UInt64 = 0,
        cachesBytes: UInt64 = 0,
        otherBytes: UInt64 = 0
    ) {
        self.totalBytes = totalBytes
        self.qcfFontsBytes = qcfFontsBytes
        self.qcfFontsCount = qcfFontsCount
        self.tilawaModelsBytes = tilawaModelsBytes
        self.surahAudioBytes = surahAudioBytes
        self.surahAudioCount = surahAudioCount
        self.uploadsBytes = uploadsBytes
        self.uploadsCount = uploadsCount
        self.databasesBytes = databasesBytes
        self.cachesBytes = cachesBytes
        self.otherBytes = otherBytes
    }

    public static func formatBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }
}

public struct StorageUsageBreakdownInputModel: Hashable, Codable, Sendable {
    public let downloadsBytes: UInt64
    public let uploadsBytes: UInt64
    public let cacheBytes: UInt64
    public let deviceTotalBytes: UInt64
    public let deviceFreeBytes: UInt64
    public let otherAppsBytes: UInt64

    public init(
        downloadsBytes: UInt64,
        uploadsBytes: UInt64,
        cacheBytes: UInt64,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64,
        otherAppsBytes: UInt64
    ) {
        self.downloadsBytes = downloadsBytes
        self.uploadsBytes = uploadsBytes
        self.cacheBytes = cacheBytes
        self.deviceTotalBytes = deviceTotalBytes
        self.deviceFreeBytes = deviceFreeBytes
        self.otherAppsBytes = otherAppsBytes
    }
}

public struct StorageBarSegmentsModel: Hashable, Codable, Sendable {
    public let otherAppsPct: Double
    public let downloadsPct: Double
    public let uploadsPct: Double
    public let cachePct: Double
    public let freePct: Double

    public init(
        otherAppsPct: Double = 0,
        downloadsPct: Double = 0,
        uploadsPct: Double = 0,
        cachePct: Double = 0,
        freePct: Double = 100
    ) {
        self.otherAppsPct = otherAppsPct
        self.downloadsPct = downloadsPct
        self.uploadsPct = uploadsPct
        self.cachePct = cachePct
        self.freePct = freePct
    }
}

public enum StorageCategoryIdKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case downloads
    case uploads
    case cache
    case otherApps
    case free

    public var id: String { rawValue }
}

public struct StorageCategorySpecModel: Hashable, Codable, Sendable, Identifiable {
    public let id: StorageCategoryIdKind
    public let key: String
    public let labelI18nKey: String
    public let colorHex: String
    public let isAppControlled: Bool

    public init(
        id: StorageCategoryIdKind,
        key: String,
        labelI18nKey: String,
        colorHex: String,
        isAppControlled: Bool
    ) {
        self.id = id
        self.key = key
        self.labelI18nKey = labelI18nKey
        self.colorHex = colorHex
        self.isAppControlled = isAppControlled
    }
}

public enum StorageByteUnitKind: String, Hashable, Codable, Sendable {
    case bytes
    case kb
    case mb
    case gb
}

public struct FormattedStorageBytesModel: Hashable, Codable, Sendable {
    public let value: String
    public let unit: StorageByteUnitKind
    public let unitI18nKey: String

    public init(value: String, unit: StorageByteUnitKind, unitI18nKey: String) {
        self.value = value
        self.unit = unit
        self.unitI18nKey = unitI18nKey
    }
}

public struct ClearCacheReportModel: Hashable, Codable, Sendable {
    public let deletedEntries: UInt32
    public let reclaimedBytes: UInt64
    public let errors: [String]

    public init(deletedEntries: UInt32 = 0, reclaimedBytes: UInt64 = 0, errors: [String] = []) {
        self.deletedEntries = deletedEntries
        self.reclaimedBytes = reclaimedBytes
        self.errors = errors
    }
}

public struct StorageUsageSummaryModel: Hashable, Codable, Sendable {
    public let disk: StorageBreakdownModel
    public let usage: StorageUsageBreakdownInputModel
    public let segments: StorageBarSegmentsModel
    public let tilawaModelsSubdir: String
    public let legacyTilawaModelsSubdir: String

    public init(
        disk: StorageBreakdownModel,
        usage: StorageUsageBreakdownInputModel,
        segments: StorageBarSegmentsModel,
        tilawaModelsSubdir: String,
        legacyTilawaModelsSubdir: String
    ) {
        self.disk = disk
        self.usage = usage
        self.segments = segments
        self.tilawaModelsSubdir = tilawaModelsSubdir
        self.legacyTilawaModelsSubdir = legacyTilawaModelsSubdir
    }
}
