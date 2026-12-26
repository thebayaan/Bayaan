import Foundation

public enum QcfFontVariantKind: String, CaseIterable, Hashable, Codable, Sendable {
    case v4 = "v4"
    case v4Dark = "v4-dark"
    case v4Mono = "v4-mono"

    public static func resolved(tajweedEnabled: Bool, isDarkTextLight: Bool) -> QcfFontVariantKind {
        guard tajweedEnabled else { return .v4Mono }
        return isDarkTextLight ? .v4Dark : .v4
    }
}

public struct QcfWordModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let surah: UInt16
    public let ayah: UInt16
    public let position: UInt16
    public let glyph: String
    public let isAyahEnd: Bool

    public var verseKey: VerseKey { VerseKey(surah: surah, ayah: ayah) }

    public init(id: UInt32, surah: UInt16, ayah: UInt16, position: UInt16, glyph: String, isAyahEnd: Bool) {
        self.id = id
        self.surah = surah
        self.ayah = ayah
        self.position = position
        self.glyph = glyph
        self.isAyahEnd = isAyahEnd
    }
}

public struct QcfLineModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { lineNumber }
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let isCentered: Bool
    public let surahNumber: UInt16?
    public let words: [QcfWordModel]

    public init(
        lineNumber: UInt8,
        lineType: MushafLineType,
        isCentered: Bool,
        surahNumber: UInt16?,
        words: [QcfWordModel]
    ) {
        self.lineNumber = lineNumber
        self.lineType = lineType
        self.isCentered = isCentered
        self.surahNumber = surahNumber
        self.words = words
    }
}

public struct QcfPageModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { pageNumber }
    public let pageNumber: UInt16
    public let lines: [QcfLineModel]

    public init(pageNumber: UInt16, lines: [QcfLineModel]) {
        self.pageNumber = pageNumber
        self.lines = lines
    }
}

public struct QcfPlacedLineModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt32 { lineIndex }
    public let lineIndex: UInt32
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let isCentered: Bool
    public let surahNumber: UInt16?
    public let yTop: Float
    public let height: Float
    public let baseline: Float
    public let fontSize: Float
    public let gap: Float
    public let wordXs: [Float]
    public let wordWidths: [Float]

    public init(
        lineIndex: UInt32,
        lineNumber: UInt8,
        lineType: MushafLineType,
        isCentered: Bool,
        surahNumber: UInt16?,
        yTop: Float,
        height: Float,
        baseline: Float,
        fontSize: Float,
        gap: Float,
        wordXs: [Float],
        wordWidths: [Float]
    ) {
        self.lineIndex = lineIndex
        self.lineNumber = lineNumber
        self.lineType = lineType
        self.isCentered = isCentered
        self.surahNumber = surahNumber
        self.yTop = yTop
        self.height = height
        self.baseline = baseline
        self.fontSize = fontSize
        self.gap = gap
        self.wordXs = wordXs
        self.wordWidths = wordWidths
    }
}

public struct QcfWordHitModel: Hashable, Codable, Sendable {
    public let lineIndex: UInt32
    public let lineNumber: UInt8
    public let wordIndex: UInt32
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let glyph: String
    public let isAyahEnd: Bool
    public let x: Float
    public let yTop: Float
    public let width: Float
    public let height: Float

    public init(
        lineIndex: UInt32,
        lineNumber: UInt8,
        wordIndex: UInt32,
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        glyph: String,
        isAyahEnd: Bool,
        x: Float,
        yTop: Float,
        width: Float,
        height: Float
    ) {
        self.lineIndex = lineIndex
        self.lineNumber = lineNumber
        self.wordIndex = wordIndex
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.glyph = glyph
        self.isAyahEnd = isAyahEnd
        self.x = x
        self.yTop = yTop
        self.width = width
        self.height = height
    }
}

public struct QcfCacheStatsModel: Hashable, Codable, Sendable {
    public let loadedTypefaces: UInt32
    public let capacity: UInt32
    public let hits: UInt64
    public let misses: UInt64
    public let evictions: UInt64
    public let estimatedMemoryBytes: UInt64
    public let downloadedPagesOnDisk: UInt32
    public let diskBytes: UInt64
    public let activeFamilies: [String]

    public init(
        loadedTypefaces: UInt32 = 0,
        capacity: UInt32 = 24,
        hits: UInt64 = 0,
        misses: UInt64 = 0,
        evictions: UInt64 = 0,
        estimatedMemoryBytes: UInt64 = 0,
        downloadedPagesOnDisk: UInt32 = 0,
        diskBytes: UInt64 = 0,
        activeFamilies: [String] = []
    ) {
        self.loadedTypefaces = loadedTypefaces
        self.capacity = capacity
        self.hits = hits
        self.misses = misses
        self.evictions = evictions
        self.estimatedMemoryBytes = estimatedMemoryBytes
        self.downloadedPagesOnDisk = downloadedPagesOnDisk
        self.diskBytes = diskBytes
        self.activeFamilies = activeFamilies
    }
}

public struct QcfTypefaceInsertResultModel: Hashable, Codable, Sendable {
    public let evictedPage: UInt16?
    public let evictedVariant: String?
    public let liveCount: UInt32
    public let capacity: UInt32

    public init(evictedPage: UInt16?, evictedVariant: String?, liveCount: UInt32, capacity: UInt32) {
        self.evictedPage = evictedPage
        self.evictedVariant = evictedVariant
        self.liveCount = liveCount
        self.capacity = capacity
    }
}

public struct QcfLegacyCleanupReportModel: Hashable, Codable, Sendable {
    public let removedLegacyFiles: UInt32
    public let removedStaleParts: UInt32
    public let freedBytes: UInt64

    public init(removedLegacyFiles: UInt32 = 0, removedStaleParts: UInt32 = 0, freedBytes: UInt64 = 0) {
        self.removedLegacyFiles = removedLegacyFiles
        self.removedStaleParts = removedStaleParts
        self.freedBytes = freedBytes
    }
}
