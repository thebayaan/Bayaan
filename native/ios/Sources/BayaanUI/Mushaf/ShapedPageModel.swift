import BayaanCoreModels
import Foundation

// MARK: - Rust bayaan-mushaf Wave 1 Pure Swift Mirrors

public struct LineTajweedSpanModel: Hashable, Sendable {
    public let ruleKey: String
    public let colorHex: String
    public let colorArgb: UInt32
    public let startChar: UInt32
    public let endChar: UInt32

    public init(ruleKey: String, colorHex: String, colorArgb: UInt32, startChar: UInt32, endChar: UInt32) {
        self.ruleKey = ruleKey
        self.colorHex = colorHex
        self.colorArgb = colorArgb
        self.startChar = startChar
        self.endChar = endChar
    }
}

public struct LineTajweedSpansModel: Hashable, Sendable {
    public let lineNumber: UInt8
    public let spans: [LineTajweedSpanModel]

    public init(lineNumber: UInt8, spans: [LineTajweedSpanModel]) {
        self.lineNumber = lineNumber
        self.spans = spans
    }
}

public struct ShapedWordRunModel: Identifiable, Hashable, Sendable {
    public var id: UInt32 { wordId }
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let text: String
    public let isAyahEnd: Bool
    public let x: Float
    public let width: Float
    public let glyphStart: UInt32
    public let glyphLen: UInt16

    public init(
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        text: String,
        isAyahEnd: Bool,
        x: Float,
        width: Float,
        glyphStart: UInt32 = 0,
        glyphLen: UInt16 = 0
    ) {
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.text = text
        self.isAyahEnd = isAyahEnd
        self.x = x
        self.width = width
        self.glyphStart = glyphStart
        self.glyphLen = glyphLen
    }
}

public struct PositionedGlyphModel: Hashable, Sendable {
    public let glyphId: UInt16
    public let cluster: UInt32
    public let xAdvance: Float
    public let yAdvance: Float
    public let xOffset: Float
    public let yOffset: Float
    public let x: Float
    public let y: Float
    public let wordId: UInt32?

    public init(
        glyphId: UInt16,
        cluster: UInt32,
        xAdvance: Float,
        yAdvance: Float,
        xOffset: Float,
        yOffset: Float,
        x: Float,
        y: Float,
        wordId: UInt32? = nil
    ) {
        self.glyphId = glyphId
        self.cluster = cluster
        self.xAdvance = xAdvance
        self.yAdvance = yAdvance
        self.xOffset = xOffset
        self.yOffset = yOffset
        self.x = x
        self.y = y
        self.wordId = wordId
    }
}

public struct ShapedLineModel: Identifiable, Hashable, Sendable {
    public var id: UInt8 { lineNumber }
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let alignment: LineAlignment
    public let surahNumber: UInt16?
    public let isShaped: Bool
    public let text: String
    public let fontFamily: String?
    public let fontSize: Float
    public let effectiveFontSize: Float
    public let ascent: Float
    public let descent: Float
    public let xOffset: Float
    public let y: Float
    public let width: Float
    public let height: Float
    public let basmFeatureEnabled: Bool
    public let words: [ShapedWordRunModel]
    public let glyphs: [PositionedGlyphModel]
    public let tajweedSpans: [LineTajweedSpanModel]
    /// Marks that `fontFamily` has no glyph for, positioned like `glyphs`. Their ids belong to
    /// `fallbackFontFamily`, and they are drawn after `glyphs` at `effectiveFontSize`.
    public let fallbackGlyphs: [PositionedGlyphModel]
    public let fallbackFontFamily: String?

    public init(
        lineNumber: UInt8,
        lineType: MushafLineType,
        alignment: LineAlignment,
        surahNumber: UInt16? = nil,
        isShaped: Bool,
        text: String,
        fontFamily: String? = nil,
        fontSize: Float = 22,
        effectiveFontSize: Float? = nil,
        ascent: Float? = nil,
        descent: Float? = nil,
        xOffset: Float = 0,
        y: Float = 0,
        width: Float = 0,
        height: Float = 0,
        basmFeatureEnabled: Bool = false,
        words: [ShapedWordRunModel],
        glyphs: [PositionedGlyphModel] = [],
        tajweedSpans: [LineTajweedSpanModel] = [],
        fallbackGlyphs: [PositionedGlyphModel] = [],
        fallbackFontFamily: String? = nil
    ) {
        self.lineNumber = lineNumber
        self.lineType = lineType
        self.alignment = alignment
        self.surahNumber = surahNumber
        self.isShaped = isShaped
        self.text = text
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        let eff = effectiveFontSize ?? fontSize
        self.effectiveFontSize = eff
        self.ascent = ascent ?? (eff * 0.8)
        self.descent = descent ?? (eff * 0.2)
        self.xOffset = xOffset
        self.y = y
        self.width = width
        self.height = height
        self.basmFeatureEnabled = basmFeatureEnabled
        self.words = words
        self.glyphs = glyphs
        self.tajweedSpans = tajweedSpans
        self.fallbackGlyphs = fallbackGlyphs
        self.fallbackFontFamily = fallbackFontFamily
    }
}

public struct ShapedPageModel: Hashable, Sendable {
    public let pageNumber: UInt16
    public let script: MushafScript
    public let rewayah: RewayahId
    public let isShaped: Bool
    public let viewportWidth: Float
    public let viewportHeight: Float
    public let lines: [ShapedLineModel]

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        isShaped: Bool,
        viewportWidth: Float = 390,
        viewportHeight: Float = 620,
        lines: [ShapedLineModel]
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.rewayah = rewayah
        self.isShaped = isShaped
        self.viewportWidth = viewportWidth
        self.viewportHeight = viewportHeight
        self.lines = lines
    }
}
