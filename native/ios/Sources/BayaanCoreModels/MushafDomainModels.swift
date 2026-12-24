import Foundation

// MARK: - Canonical 4-Renderer Contract (`origin/develop` `mushafSettingsStore.ts:40-94`)

/// Authoritative `origin/develop` Mushaf renderer identifier.
///
/// All 4 renderers operate strictly on **604 pages**:
/// - `dkV1` (`"dk_v1"`): Madani 1405 (DigitalKhatt V1), all 8 bundled rewayat
/// - `dkV2` (`"dk_v2"`): Madani 1421 (DigitalKhatt V2), all 8 bundled rewayat
/// - `dkIndopak` (`"dk_indopak"`): IndoPak 604p (DigitalKhattIndoPak), **strictly Hafs-only gated**
/// - `qcfV2` (`"qcf_v2"`): Mushaf 1440 (`COLR`/`CPAL`) 604p, Hafs draws QCF V4 glyphs & non-Hafs auto-falls back to DK Madani 1421
public enum MushafRenderer: String, CaseIterable, Codable, Sendable, Identifiable {
    case dkV1 = "dk_v1"
    case dkV2 = "dk_v2"
    case dkIndopak = "dk_indopak"
    case qcfV2 = "qcf_v2"

    public static let totalPagesAllRenderers: UInt16 = 604
    public static let rewayahFallback: MushafRenderer = .dkV2

    public var id: String { rawValue }
    public var totalPages: UInt16 { Self.totalPagesAllRenderers }

    public var displayNameEn: String {
        switch self {
        case .dkV1: return "Madani 1405"
        case .dkV2: return "Madani 1421"
        case .dkIndopak: return "IndoPak"
        case .qcfV2: return "Mushaf 1440"
        }
    }

    public var descriptionEn: String {
        switch self {
        case .dkV1: return "Classic King Fahd Complex"
        case .dkV2: return "Modern King Fahd Complex"
        case .dkIndopak: return "Subcontinent Nastaliq style"
        case .qcfV2: return "The 1441H Madinah print, glyph for glyph"
        }
    }

    public var isHafsOnly: Bool { self == .dkIndopak }

    public func isCompatible(with rewayah: RewayahId) -> Bool {
        rewayah == .hafs || self != .dkIndopak
    }

    public func effective(for rewayah: RewayahId) -> MushafRenderer {
        (self == .dkIndopak && rewayah != .hafs) ? Self.rewayahFallback : self
    }

    public func usesQcfGlyphs(for rewayah: RewayahId) -> Bool {
        self == .qcfV2 && rewayah == .hafs
    }

    public func usesDkFallback(for rewayah: RewayahId) -> Bool {
        self == .qcfV2 && rewayah != .hafs
    }

    public func dkFontFamily(for rewayah: RewayahId) -> String {
        switch self {
        case .dkV1: return "DigitalKhattV1"
        case .dkIndopak where rewayah == .hafs: return "DigitalKhattIndoPak"
        case .dkV2, .dkIndopak, .qcfV2: return "DigitalKhattV2"
        }
    }

    public func layoutScript(for rewayah: RewayahId) -> MushafScript {
        switch self {
        case .dkV1: return .madani1405
        case .dkV2, .dkIndopak: return .madani1421
        case .qcfV2: return rewayah == .hafs ? .qcfV2 : .madani1421
        }
    }

    /// Canonical persisted `MushafScript` preserving all 4 `origin/develop` renderers
    /// (`dk_v1 -> .madani1405`, `dk_v2 -> .madani1421`, `dk_indopak -> .indoPak`, `qcf_v2 -> .qcfV2`)
    /// without collapsing IndoPak into `.madani1421` (unlike `layoutScript(for:)` for 604p page lookup).
    public var settingsScript: MushafScript {
        switch self {
        case .dkV1: return .madani1405
        case .dkV2: return .madani1421
        case .dkIndopak: return .indoPak
        case .qcfV2: return .qcfV2
        }
    }

    public static func from(script: MushafScript) -> MushafRenderer {
        switch script {
        case .madani1405: return .dkV1
        case .madani1421, .madani1441: return .dkV2
        case .indoPak: return .dkIndopak
        case .qcfV1, .qcfV2: return .qcfV2
        }
    }
}

/// Complete Rust renderer & Hafs-only gating resolution (`FfiRendererResolution` mirror).
public struct RendererResolutionModel: Hashable, Codable, Sendable {
    public let requestedRenderer: MushafRenderer
    public let effectiveRenderer: MushafRenderer
    public let rewayah: RewayahId
    public let totalPages: UInt16
    public let isCompatible: Bool
    public let hafsOnlyGated: Bool
    public let usesQcfGlyphs: Bool
    public let usesDkFallback: Bool
    public let dkFontFamily: String
    public let layoutScript: MushafScript
    public let tajweedAllowed: Bool
    public let countsFatihahBasmala: Bool
    public let fallbackReason: String?

    public init(
        requestedRenderer: MushafRenderer,
        effectiveRenderer: MushafRenderer,
        rewayah: RewayahId,
        totalPages: UInt16 = 604,
        isCompatible: Bool,
        hafsOnlyGated: Bool,
        usesQcfGlyphs: Bool,
        usesDkFallback: Bool,
        dkFontFamily: String,
        layoutScript: MushafScript,
        tajweedAllowed: Bool,
        countsFatihahBasmala: Bool,
        fallbackReason: String? = nil
    ) {
        self.requestedRenderer = requestedRenderer
        self.effectiveRenderer = effectiveRenderer
        self.rewayah = rewayah
        self.totalPages = totalPages
        self.isCompatible = isCompatible
        self.hafsOnlyGated = hafsOnlyGated
        self.usesQcfGlyphs = usesQcfGlyphs
        self.usesDkFallback = usesDkFallback
        self.dkFontFamily = dkFontFamily
        self.layoutScript = layoutScript
        self.tajweedAllowed = tajweedAllowed
        self.countsFatihahBasmala = countsFatihahBasmala
        self.fallbackReason = fallbackReason
    }

    public static func localDefault(renderer: MushafRenderer, rewayah: RewayahId) -> RendererResolutionModel {
        let effective = renderer.effective(for: rewayah)
        let compatible = renderer.isCompatible(with: rewayah)
        let countsBasmala: Bool = {
            switch rewayah {
            case .warsh, .qalun, .duri, .susi: return false
            case .hafs, .shubah, .bazzi, .qunbul: return true
            }
        }()
        return RendererResolutionModel(
            requestedRenderer: renderer,
            effectiveRenderer: effective,
            rewayah: rewayah,
            totalPages: 604,
            isCompatible: compatible,
            hafsOnlyGated: !compatible,
            usesQcfGlyphs: effective.usesQcfGlyphs(for: rewayah),
            usesDkFallback: effective.usesDkFallback(for: rewayah),
            dkFontFamily: effective.dkFontFamily(for: rewayah),
            layoutScript: effective.layoutScript(for: rewayah),
            tajweedAllowed: rewayah == .hafs,
            countsFatihahBasmala: countsBasmala,
            fallbackReason: compatible ? nil : "IndoPak is Hafs-only; switched to Madani 1421."
        )
    }
}

/// Complete 20-rewayah taxonomy entry (8 bundled + 12 taxonomy-only, `FfiRewayahTaxonomyEntry` mirror).
public struct RewayahTaxonomyEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { slug }
    public let slug: String
    public let bundledId: RewayahId?
    public let qariId: String
    public let hasTextData: Bool
    public let hasDiffData: Bool
    public let shortNameEn: String
    public let longNameEn: String
    public let shortNameArabic: String
    public let longNameArabic: String

    public init(
        slug: String,
        bundledId: RewayahId?,
        qariId: String,
        hasTextData: Bool,
        hasDiffData: Bool,
        shortNameEn: String,
        longNameEn: String,
        shortNameArabic: String,
        longNameArabic: String
    ) {
        self.slug = slug
        self.bundledId = bundledId
        self.qariId = qariId
        self.hasTextData = hasTextData
        self.hasDiffData = hasDiffData
        self.shortNameEn = shortNameEn
        self.longNameEn = longNameEn
        self.shortNameArabic = shortNameArabic
        self.longNameArabic = longNameArabic
    }
}

// MARK: - Rewayah Diffs, Silah, Allah/Rabb Spans & Palettes

public struct RewayahWordDiffSpanModel: Hashable, Codable, Sendable {
    public let lineNumber: UInt8
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let startChar: UInt32
    public let endChar: UInt32
    public let colorArgb: UInt32

    public init(
        lineNumber: UInt8,
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        startChar: UInt32,
        endChar: UInt32,
        colorArgb: UInt32
    ) {
        self.lineNumber = lineNumber
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.startChar = startChar
        self.endChar = endChar
        self.colorArgb = colorArgb
    }
}

public struct RewayahSilahSpanModel: Hashable, Codable, Sendable {
    public let lineNumber: UInt8
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let startChar: UInt32
    public let endChar: UInt32
    public let colorArgb: UInt32

    public init(
        lineNumber: UInt8,
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        startChar: UInt32,
        endChar: UInt32,
        colorArgb: UInt32
    ) {
        self.lineNumber = lineNumber
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.startChar = startChar
        self.endChar = endChar
        self.colorArgb = colorArgb
    }
}

public struct PageRewayahDiffsModel: Hashable, Codable, Sendable {
    public let pageNumber: UInt16
    public let script: MushafScript
    public let rewayah: RewayahId
    public let diffBackgroundArgb: UInt32
    public let silahColorArgb: UInt32
    public let wordDiffs: [RewayahWordDiffSpanModel]
    public let silahSpans: [RewayahSilahSpanModel]

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        diffBackgroundArgb: UInt32 = 0x4DFF_6B35,
        silahColorArgb: UInt32 = 0xFF8A_4FFF,
        wordDiffs: [RewayahWordDiffSpanModel] = [],
        silahSpans: [RewayahSilahSpanModel] = []
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.rewayah = rewayah
        self.diffBackgroundArgb = diffBackgroundArgb
        self.silahColorArgb = silahColorArgb
        self.wordDiffs = wordDiffs
        self.silahSpans = silahSpans
    }
}

public struct AllahNameSpanModel: Hashable, Codable, Sendable {
    public let startByte: UInt32
    public let endByte: UInt32
    public let startChar: UInt32
    public let endChar: UInt32

    public init(startByte: UInt32, endByte: UInt32, startChar: UInt32, endChar: UInt32) {
        self.startByte = startByte
        self.endByte = endByte
        self.startChar = startChar
        self.endChar = endChar
    }
}

public struct LineAllahNameSpansModel: Hashable, Codable, Sendable {
    public let lineNumber: UInt8
    public let colorHex: String
    public let spans: [AllahNameSpanModel]

    public init(lineNumber: UInt8, colorHex: String, spans: [AllahNameSpanModel]) {
        self.lineNumber = lineNumber
        self.colorHex = colorHex
        self.spans = spans
    }
}

public struct AllahNameHighlightOptionModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let label: String
    public let lightHex: String
    public let darkHex: String
    public let lightArgb: UInt32
    public let darkArgb: UInt32

    public init(key: String, label: String, lightHex: String, darkHex: String, lightArgb: UInt32, darkArgb: UInt32) {
        self.key = key
        self.label = label
        self.lightHex = lightHex
        self.darkHex = darkHex
        self.lightArgb = lightArgb
        self.darkArgb = darkArgb
    }
}

public struct VerseHighlightColorSpecModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let rgbaCss: String
    public let rgbHex: String
    public let argb: UInt32
    public let isBookmarkTint: Bool

    public init(id: String, rgbaCss: String, rgbHex: String, argb: UInt32, isBookmarkTint: Bool) {
        self.id = id
        self.rgbaCss = rgbaCss
        self.rgbHex = rgbHex
        self.argb = argb
        self.isBookmarkTint = isBookmarkTint
    }
}

// MARK: - Detailed O(1) Hit-Testing & Rewayah Verse-Unit Drag Selection

public struct MushafTapHitModel: Hashable, Codable, Sendable {
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let lineIndex: UInt32
    public let lineNumber: UInt8
    public let wordIndexInLine: UInt32
    public let charStart: UInt32
    public let charEnd: UInt32
    public let charIndex: UInt32
    public let isAyahEnd: Bool
    public let isUnnumberedFatihaBasmala: Bool
    public let unitKey: String?
    public let rect: MushafRect

    public init(
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        lineIndex: UInt32,
        lineNumber: UInt8,
        wordIndexInLine: UInt32,
        charStart: UInt32,
        charEnd: UInt32,
        charIndex: UInt32,
        isAyahEnd: Bool,
        isUnnumberedFatihaBasmala: Bool,
        unitKey: String?,
        rect: MushafRect
    ) {
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.lineIndex = lineIndex
        self.lineNumber = lineNumber
        self.wordIndexInLine = wordIndexInLine
        self.charStart = charStart
        self.charEnd = charEnd
        self.charIndex = charIndex
        self.isAyahEnd = isAyahEnd
        self.isUnnumberedFatihaBasmala = isUnnumberedFatihaBasmala
        self.unitKey = unitKey
        self.rect = rect
    }
}

public struct VerseUnitModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(rewayah.rawValue):\(key)" }
    public let rewayah: RewayahId
    public let surah: UInt16
    public let ayah: UInt16
    public let key: String
    public let index: UInt32
    public let firstWordId: UInt32
    public let lastWordId: UInt32
    public let hafsKeys: [String]
    public let anchorKey: String

    public init(
        rewayah: RewayahId,
        surah: UInt16,
        ayah: UInt16,
        key: String,
        index: UInt32,
        firstWordId: UInt32,
        lastWordId: UInt32,
        hafsKeys: [String],
        anchorKey: String
    ) {
        self.rewayah = rewayah
        self.surah = surah
        self.ayah = ayah
        self.key = key
        self.index = index
        self.firstWordId = firstWordId
        self.lastWordId = lastWordId
        self.hafsKeys = hafsKeys
        self.anchorKey = anchorKey
    }
}

public extension Array where Element == VerseUnitModel {
    /// The verses that a stored bookmark, highlight or note marks, where `self` is its surah in the
    /// rewayah on screen (Rust `units_for_stored_verse`, RN `unitsForStoredVerse`). `"S:A"` marks every
    /// verse holding words of Hafs `S:A`; `"S:A:W"` marks the one verse it was saved on.
    func marked(byAnchor anchor: String, savedIn savedRewayah: RewayahId) -> [VerseUnitModel] {
        let parts = anchor.split(separator: ":")
        let hafsKey = parts.prefix(2).joined(separator: ":")
        let holding = filter { $0.hafsKeys.contains(hafsKey) }
        guard parts.count == 3, let word = UInt16(parts[2]), let shownRewayah = holding.first?.rewayah else {
            return holding
        }
        // Hafs has no verse for a part of `S:A`, so its page does not paint the mark (`HAFS_SHOWN_UNITS`).
        guard shownRewayah != .hafs else { return [] }
        guard savedRewayah != .hafs else { return holding }
        // Every verse after the first starts inside `S:A`, at the word of its own anchor.
        let saved = holding.lastIndex { unit in
            let start = unit.anchorKey.split(separator: ":")
            return start.count == 3 && start.prefix(2).joined(separator: ":") == hafsKey
                && (UInt16(start[2]) ?? 0) <= word
        } ?? 0
        // Where another rewayah's verse ends is not known here, so its mark runs on from `W`.
        return savedRewayah == shownRewayah ? [holding[saved]] : Array(holding[saved...])
    }
}

public struct VerseUnitSelectionModel: Hashable, Codable, Sendable {
    public let rewayah: RewayahId
    public let pageNumber: UInt16
    public let units: [VerseUnitModel]
    public let hafsKeys: [String]
    public let rangeLabel: String
    public let isUnnumberedFatihaBasmala: Bool
    public let orderedPageUnitKeys: [String]

    public var isEmpty: Bool { units.isEmpty }

    public var parsedHafsVerseKeys: [VerseKey] {
        hafsKeys.compactMap { try? VerseKey.parse($0) }
    }

    public init(
        rewayah: RewayahId,
        pageNumber: UInt16,
        units: [VerseUnitModel],
        hafsKeys: [String],
        rangeLabel: String,
        isUnnumberedFatihaBasmala: Bool,
        orderedPageUnitKeys: [String]
    ) {
        self.rewayah = rewayah
        self.pageNumber = pageNumber
        self.units = units
        self.hafsKeys = hafsKeys
        self.rangeLabel = rangeLabel
        self.isUnnumberedFatihaBasmala = isUnnumberedFatihaBasmala
        self.orderedPageUnitKeys = orderedPageUnitKeys
    }
}

// MARK: - QCF 1440 (`qcf_v2`) Models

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

// MARK: - Cross-Rewayah Word Readings, Roots & Classical I'rab Book Metadata

public enum WordReadingGroupKindModel: String, Hashable, Codable, Sendable {
    case asHafs
    case differs
    case omitted
}

public struct WordReadingGroupModel: Hashable, Codable, Sendable {
    public let kind: WordReadingGroupKindModel
    public let text: String
    public let members: [RewayahId]

    public init(kind: WordReadingGroupKindModel, text: String, members: [RewayahId]) {
        self.kind = kind
        self.text = text
        self.members = members
    }
}

public struct MemberReadingOverrideModel: Hashable, Codable, Sendable {
    public let rewayah: RewayahId
    public let ownText: String?
    public let silahIndices: [UInt16]
    public let verseEndOverride: Int32?
    public let wordCountOverride: UInt16?

    public init(
        rewayah: RewayahId,
        ownText: String?,
        silahIndices: [UInt16],
        verseEndOverride: Int32?,
        wordCountOverride: UInt16?
    ) {
        self.rewayah = rewayah
        self.ownText = ownText
        self.silahIndices = silahIndices
        self.verseEndOverride = verseEndOverride
        self.wordCountOverride = wordCountOverride
    }
}

public struct WordReadingSlotModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(verseKey.keyString):\(position)" }
    public let verseKey: VerseKey
    public let position: UInt16
    public let wordId: UInt32
    public let texts: [String]
    public let groups: [WordReadingGroupModel]
    public let memberOverrides: [MemberReadingOverrideModel]
    public let unnumberedBasmalaMembers: [RewayahId]

    public init(
        verseKey: VerseKey,
        position: UInt16,
        wordId: UInt32,
        texts: [String],
        groups: [WordReadingGroupModel],
        memberOverrides: [MemberReadingOverrideModel],
        unnumberedBasmalaMembers: [RewayahId]
    ) {
        self.verseKey = verseKey
        self.position = position
        self.wordId = wordId
        self.texts = texts
        self.groups = groups
        self.memberOverrides = memberOverrides
        self.unnumberedBasmalaMembers = unnumberedBasmalaMembers
    }
}

public struct IrabBookInfoModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let nameAr: String
    public let authorAr: String

    public init(id: UInt32, nameAr: String, authorAr: String) {
        self.id = id
        self.nameAr = nameAr
        self.authorAr = authorAr
    }
}

public struct QuranRootModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let root: String
    public let words: UInt32
    public let ayahs: UInt32

    public init(id: UInt32, root: String, words: UInt32, ayahs: UInt32) {
        self.id = id
        self.root = root
        self.words = words
        self.ayahs = ayahs
    }
}

public struct QuranRootLemmaModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let rootId: UInt32
    public let lemma: String?
    public let words: UInt32
    public let ayahs: UInt32
    public let postings: String

    public init(id: UInt32, rootId: UInt32, lemma: String?, words: UInt32, ayahs: UInt32, postings: String) {
        self.id = id
        self.rootId = rootId
        self.lemma = lemma
        self.words = words
        self.ayahs = ayahs
        self.postings = postings
    }
}

// MARK: - Verse Actions & Recitation Mistake Sheet Payloads (Shared With Worker C & M3)

/// Target initial screen when opening `VerseActionsSheetView` (`origin/develop` `VerseActionsSheet.tsx`).
public enum VerseActionsInitialScreen: String, Hashable, Codable, Sendable {
    case hub
    case words
    case books
    case wbw
    case translation
    case tafseer
    case theme
    case similar
    case phrases
    case highlight
    case note
    case share
    case root
}

/// Complete payload opening `VerseActionsSheetView` from Mushaf long-press+drag (`.hub`)
/// or Reading List word tap/long-press (`.words`, with `wordStudyOnly: true` on unnumbered Fatiha `1:0`).
public struct VerseSelectionPayload: Identifiable, Hashable, Codable, Sendable {
    public var id: String {
        let units = unitKeys.isEmpty ? verseKey.keyString : unitKeys.joined(separator: ",")
        return "\(rewayah.rawValue):\(units):\(wordPosition ?? 0):\(initialScreen.rawValue):\(wordStudyOnly)"
    }

    public let verseKey: VerseKey
    public let wordPosition: UInt16?
    public let rewayah: RewayahId
    public let unitKeys: [String]
    public let hafsKeys: [VerseKey]
    public let rangeLabel: String
    public let initialScreen: VerseActionsInitialScreen
    public let wordStudyOnly: Bool

    public init(
        verseKey: VerseKey,
        wordPosition: UInt16? = nil,
        rewayah: RewayahId = .hafs,
        unitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil,
        initialScreen: VerseActionsInitialScreen = .hub,
        wordStudyOnly: Bool = false
    ) {
        self.verseKey = verseKey
        self.wordPosition = wordPosition
        self.rewayah = rewayah
        self.unitKeys = unitKeys.isEmpty && !wordStudyOnly ? [verseKey.keyString] : unitKeys
        self.hafsKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        self.rangeLabel = rangeLabel ?? verseKey.keyString
        self.initialScreen = initialScreen
        self.wordStudyOnly = wordStudyOnly
    }
}

/// Canonical kind for a live recitation canvas mistake mark (`recitationTap.ts` / `useRecitationMarkAnnouncements.ts`).
public enum RecitationMarkKind: String, Hashable, Codable, Sendable {
    case missed
    case wrong
    case added
}

/// Selection payload when tapping a marked recitation mistake on a Mushaf page (`markAtChar`).
public struct RecitationMistakeSelection: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(surah):\(ayah):\(wordPosition):\(kind.rawValue)" }
    public let surah: UInt16
    public let ayah: UInt16
    /// 1-based Hafs word position within `(surah, ayah)`.
    public let wordPosition: UInt16
    public let arabicText: String
    public let kind: RecitationMarkKind
    public let status: RecitationWordMarkStatusKind
    public let confidence: Float
    /// Optional 0-based passage word index for live follow-along dismissal.
    public let wordIndex: Int?
    /// Optional total words in the ayah (for Tilawa/Hafs position parity).
    public let totalWords: UInt16?
    /// Optional persisted `RecitationLog` v4 `take_id` for post-take dismissal.
    public let takeId: String?

    public var verseKey: VerseKey { VerseKey(surah: surah, ayah: ayah) }
    public var isAddedMark: Bool { kind == .added }

    public init(
        surah: UInt16,
        ayah: UInt16,
        wordPosition: UInt16,
        arabicText: String,
        kind: RecitationMarkKind,
        confidence: Float = 1.0,
        status: RecitationWordMarkStatusKind = .mistake,
        wordIndex: Int? = nil,
        totalWords: UInt16? = nil,
        takeId: String? = nil
    ) {
        self.surah = surah
        self.ayah = ayah
        self.wordPosition = wordPosition
        self.arabicText = arabicText
        self.kind = kind
        self.confidence = confidence
        self.status = status
        self.wordIndex = wordIndex
        self.totalWords = totalWords
        self.takeId = takeId
    }
}
