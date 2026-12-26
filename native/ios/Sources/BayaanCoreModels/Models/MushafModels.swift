import Foundation

/// Supported Mushaf script/layout editions (mirrors `bayaan_models::MushafScript`).
public enum MushafScript: String, CaseIterable, Codable, Sendable, Identifiable {
    case madani1405
    case madani1421
    case madani1441
    case indoPak
    case qcfV1
    case qcfV2

    public var id: String { rawValue }

    public var totalPages: UInt16 {
        604
    }

    public var displayName: String {
        switch self {
        case .madani1405: return "Madani 1405"
        case .madani1421: return "Madani 1421"
        case .madani1441: return "Madani 1441"
        case .indoPak: return "IndoPak"
        case .qcfV1: return "QCF v1"
        case .qcfV2: return "QCF v2"
        }
    }
}

public enum MushafLineType: String, Codable, Sendable {
    case surahName
    case basmallah
    case ayah
}

public enum LineAlignment: String, Codable, Sendable {
    case justifiedRtl
    case centeredRtl
    case rightAlignedRtl
}

public struct MushafWord: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let text: String
    public let isAyahEnd: Bool

    public init(id: UInt32, verseKey: VerseKey, position: UInt16, text: String, isAyahEnd: Bool) {
        self.id = id
        self.verseKey = verseKey
        self.position = position
        self.text = text
        self.isAyahEnd = isAyahEnd
    }
}

public struct MushafLine: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { lineNumber }
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let isCentered: Bool
    public let surahNumber: UInt16?
    public let words: [MushafWord]

    public init(
        lineNumber: UInt8,
        lineType: MushafLineType,
        isCentered: Bool,
        surahNumber: UInt16? = nil,
        words: [MushafWord] = []
    ) {
        self.lineNumber = lineNumber
        self.lineType = lineType
        self.isCentered = isCentered
        self.surahNumber = surahNumber
        self.words = words
    }
}

public struct PageLayout: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { pageNumber }
    public let pageNumber: UInt16
    public let script: MushafScript
    public let rewayah: RewayahId
    public let juzNumber: UInt8
    public let hizbNumber: UInt8
    public let lines: [MushafLine]

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        juzNumber: UInt8,
        hizbNumber: UInt8,
        lines: [MushafLine]
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.rewayah = rewayah
        self.juzNumber = juzNumber
        self.hizbNumber = hizbNumber
        self.lines = lines
    }
}

public struct MushafRect: Hashable, Codable, Sendable {
    public let x: Float
    public let y: Float
    public let width: Float
    public let height: Float

    public init(x: Float, y: Float, width: Float, height: Float) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(x px: Float, y py: Float) -> Bool {
        px >= x && px <= (x + width) && py >= y && py <= (y + height)
    }
}

public struct WordHit: Hashable, Codable, Sendable {
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let lineNumber: UInt8
    public let isAyahEnd: Bool
    public let rect: MushafRect

    public init(
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        lineNumber: UInt8,
        isAyahEnd: Bool,
        rect: MushafRect
    ) {
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.lineNumber = lineNumber
        self.isAyahEnd = isAyahEnd
        self.rect = rect
    }
}

public struct MushafCacheStats: Hashable, Codable, Sendable {
    public let hits: UInt64
    public let misses: UInt64
    public let evictions: UInt64
    public let livePages: UInt32
    public let capacity: UInt32
    public let estimatedBytes: UInt64

    public init(
        hits: UInt64,
        misses: UInt64,
        evictions: UInt64,
        livePages: UInt32,
        capacity: UInt32,
        estimatedBytes: UInt64
    ) {
        self.hits = hits
        self.misses = misses
        self.evictions = evictions
        self.livePages = livePages
        self.capacity = capacity
        self.estimatedBytes = estimatedBytes
    }
}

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

public struct MushafSessionStateModel: Hashable, Codable, Sendable {
    public let script: MushafScript
    public let rewayah: RewayahId
    public let page: UInt16
    public let viewMode: String
    public let lastVerseKey: VerseKey?
    public let updatedAtMs: Int64

    public init(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        viewMode: String = "mushaf",
        lastVerseKey: VerseKey? = nil,
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.script = script
        self.rewayah = rewayah
        self.page = page
        self.viewMode = viewMode
        self.lastVerseKey = lastVerseKey
        self.updatedAtMs = updatedAtMs
    }
}

public struct ReadingProgressModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let lastPage: UInt16
    public let lastVerseKey: VerseKey?
    public let rewayah: RewayahId
    public let scrollOffset: Double
    public let pagesRead: [UInt16]
    public let khatmCount: UInt32
    public let updatedAtMs: Int64

    public init(
        id: String = "default",
        lastPage: UInt16 = 1,
        lastVerseKey: VerseKey? = nil,
        rewayah: RewayahId = .hafs,
        scrollOffset: Double = 0,
        pagesRead: [UInt16] = [],
        khatmCount: UInt32 = 0,
        updatedAtMs: Int64 = 0
    ) {
        self.id = id
        self.lastPage = lastPage
        self.lastVerseKey = lastVerseKey
        self.rewayah = rewayah
        self.scrollOffset = scrollOffset
        self.pagesRead = pagesRead
        self.khatmCount = khatmCount
        self.updatedAtMs = updatedAtMs
    }
}
