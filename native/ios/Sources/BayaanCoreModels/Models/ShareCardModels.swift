import Foundation

public enum StudioThemeModeKind: String, Hashable, Codable, Sendable {
    case light
    case dark
}

public struct StudioCardColorsModel: Hashable, Codable, Sendable {
    public let mode: StudioThemeModeKind
    public let isDarkMode: Bool
    public let background: UInt32
    public let text: UInt32
    public let secondary: UInt32
    public let divider: UInt32
    public let backgroundHex: String
    public let textHex: String
    public let secondaryHex: String
    public let dividerHex: String

    public init(
        mode: StudioThemeModeKind,
        isDarkMode: Bool,
        background: UInt32,
        text: UInt32,
        secondary: UInt32,
        divider: UInt32,
        backgroundHex: String,
        textHex: String,
        secondaryHex: String,
        dividerHex: String
    ) {
        self.mode = mode
        self.isDarkMode = isDarkMode
        self.background = background
        self.text = text
        self.secondary = secondary
        self.divider = divider
        self.backgroundHex = backgroundHex
        self.textHex = textHex
        self.secondaryHex = secondaryHex
        self.dividerHex = dividerHex
    }
}

public struct StudioVerseTextRunModel: Hashable, Codable, Sendable {
    public let text: String
    public let letterSpacing: Float
    public let isAyahSpace: Bool

    public init(text: String, letterSpacing: Float, isAyahSpace: Bool) {
        self.text = text
        self.letterSpacing = letterSpacing
        self.isAyahSpace = isAyahSpace
    }
}

public struct StudioVerseEntryModel: Hashable, Codable, Sendable {
    public let surahNumber: UInt16
    public let verseKey: String
    public let text: String
    public let basmallahText: String?

    public init(
        surahNumber: UInt16,
        verseKey: String,
        text: String,
        basmallahText: String? = nil
    ) {
        self.surahNumber = surahNumber
        self.verseKey = verseKey
        self.text = text
        self.basmallahText = basmallahText
    }
}

public struct StudioTextMeasureModel: Hashable, Codable, Sendable {
    public let wordWidths: [Float]
    public let spaceWidth: Float

    public init(wordWidths: [Float] = [], spaceWidth: Float = 0) {
        self.wordWidths = wordWidths
        self.spaceWidth = spaceWidth
    }
}

public struct StudioHostMetricsModel: Hashable, Codable, Sendable {
    public var dividerGlyphWidthAt100: Float
    public var dividerHeight: Float
    public var nameHeight: Float
    public var sectionBasmallahHeights: [Float]
    public var sectionVerseHeights: [Float]
    public var sectionVerseMeasures: [StudioTextMeasureModel]
    public var rewayahLabelHeight: Float
    public var watermarkTextWidth: Float
    public var watermarkTextHeight: Float

    public init(
        dividerGlyphWidthAt100: Float = 0,
        dividerHeight: Float = 0,
        nameHeight: Float = 0,
        sectionBasmallahHeights: [Float] = [],
        sectionVerseHeights: [Float] = [],
        sectionVerseMeasures: [StudioTextMeasureModel] = [],
        rewayahLabelHeight: Float = 0,
        watermarkTextWidth: Float = 0,
        watermarkTextHeight: Float = 0
    ) {
        self.dividerGlyphWidthAt100 = dividerGlyphWidthAt100
        self.dividerHeight = dividerHeight
        self.nameHeight = nameHeight
        self.sectionBasmallahHeights = sectionBasmallahHeights
        self.sectionVerseHeights = sectionVerseHeights
        self.sectionVerseMeasures = sectionVerseMeasures
        self.rewayahLabelHeight = rewayahLabelHeight
        self.watermarkTextWidth = watermarkTextWidth
        self.watermarkTextHeight = watermarkTextHeight
    }
}

public struct StudioShareCardRequestModel: Hashable, Codable, Sendable {
    public var verses: [StudioVerseEntryModel]
    public var canvasWidth: Float
    public var isDarkMode: Bool
    public var showWatermark: Bool
    public var showBasmallah: Bool
    public var rewayahSlug: String
    public var rewayahShortLabel: String?
    public var watermarkText: String
    public var metrics: StudioHostMetricsModel

    public init(
        verses: [StudioVerseEntryModel],
        canvasWidth: Float = 1080,
        isDarkMode: Bool,
        showWatermark: Bool = true,
        showBasmallah: Bool = true,
        rewayahSlug: String = "hafs",
        rewayahShortLabel: String? = nil,
        watermarkText: String = "Bayaan",
        metrics: StudioHostMetricsModel = StudioHostMetricsModel()
    ) {
        self.verses = verses
        self.canvasWidth = canvasWidth
        self.isDarkMode = isDarkMode
        self.showWatermark = showWatermark
        self.showBasmallah = showBasmallah
        self.rewayahSlug = rewayahSlug
        self.rewayahShortLabel = rewayahShortLabel
        self.watermarkText = watermarkText
        self.metrics = metrics
    }
}

public struct StudioLineBreakModel: Hashable, Codable, Sendable {
    public let start: UInt32
    public let end: UInt32
    public let width: Float

    public init(start: UInt32, end: UInt32, width: Float) {
        self.start = start
        self.end = end
        self.width = width
    }
}

public struct StudioBasmallahPlanModel: Hashable, Codable, Sendable {
    public let text: String
    public let fontSize: Float
    public let opentypeBasmFeature: Bool
    public let rect: MushafRect

    public init(text: String, fontSize: Float, opentypeBasmFeature: Bool, rect: MushafRect) {
        self.text = text
        self.fontSize = fontSize
        self.opentypeBasmFeature = opentypeBasmFeature
        self.rect = rect
    }
}

public struct StudioSurahSectionPlanModel: Hashable, Codable, Sendable {
    public let surahNumber: UInt16
    public let verseKeys: [String]
    public let dividerChar: String
    public let dividerFontSize: Float
    public let dividerRect: MushafRect
    public let qcfSurahChar: String
    public let nameFontSize: Float
    public let nameRect: MushafRect
    public let nameRecolorSrcIn: Bool
    public let basmallah: StudioBasmallahPlanModel?
    public let verseText: String
    public let verseRuns: [StudioVerseTextRunModel]
    public let verseFontSize: Float
    public let verseLineHeight: Float
    public let verseRect: MushafRect
    public let verseLines: [StudioLineBreakModel]

    public init(
        surahNumber: UInt16,
        verseKeys: [String],
        dividerChar: String,
        dividerFontSize: Float,
        dividerRect: MushafRect,
        qcfSurahChar: String,
        nameFontSize: Float,
        nameRect: MushafRect,
        nameRecolorSrcIn: Bool,
        basmallah: StudioBasmallahPlanModel?,
        verseText: String,
        verseRuns: [StudioVerseTextRunModel],
        verseFontSize: Float,
        verseLineHeight: Float,
        verseRect: MushafRect,
        verseLines: [StudioLineBreakModel]
    ) {
        self.surahNumber = surahNumber
        self.verseKeys = verseKeys
        self.dividerChar = dividerChar
        self.dividerFontSize = dividerFontSize
        self.dividerRect = dividerRect
        self.qcfSurahChar = qcfSurahChar
        self.nameFontSize = nameFontSize
        self.nameRect = nameRect
        self.nameRecolorSrcIn = nameRecolorSrcIn
        self.basmallah = basmallah
        self.verseText = verseText
        self.verseRuns = verseRuns
        self.verseFontSize = verseFontSize
        self.verseLineHeight = verseLineHeight
        self.verseRect = verseRect
        self.verseLines = verseLines
    }
}

public struct StudioRewayahLabelPlanModel: Hashable, Codable, Sendable {
    public let text: String
    public let fontSize: Float
    public let rect: MushafRect

    public init(text: String, fontSize: Float, rect: MushafRect) {
        self.text = text
        self.fontSize = fontSize
        self.rect = rect
    }
}

public struct StudioStarburstPlacementModel: Hashable, Codable, Sendable {
    public let x: Float
    public let y: Float
    public let scale: Float
    public let width: Float
    public let height: Float

    public init(x: Float, y: Float, scale: Float, width: Float, height: Float) {
        self.x = x
        self.y = y
        self.scale = scale
        self.width = width
        self.height = height
    }
}

public struct StudioWatermarkPlanModel: Hashable, Codable, Sendable {
    public let icon: StudioStarburstPlacementModel
    public let text: String
    public let textFontSize: Float
    public let textRect: MushafRect
    public let blockHeight: Float
    public let gap: Float

    public init(
        icon: StudioStarburstPlacementModel,
        text: String,
        textFontSize: Float,
        textRect: MushafRect,
        blockHeight: Float,
        gap: Float
    ) {
        self.icon = icon
        self.text = text
        self.textFontSize = textFontSize
        self.textRect = textRect
        self.blockHeight = blockHeight
        self.gap = gap
    }
}

public struct StudioShareCardPlanModel: Hashable, Codable, Sendable {
    public let width: Float
    public let totalHeight: Float
    public let padding: Float
    public let contentWidth: Float
    public let scale: Float
    public let isDarkMode: Bool
    public let colors: StudioCardColorsModel
    public let sections: [StudioSurahSectionPlanModel]
    public let rewayahLabel: StudioRewayahLabelPlanModel?
    public let watermark: StudioWatermarkPlanModel?

    public init(
        width: Float,
        totalHeight: Float,
        padding: Float,
        contentWidth: Float,
        scale: Float,
        isDarkMode: Bool,
        colors: StudioCardColorsModel,
        sections: [StudioSurahSectionPlanModel],
        rewayahLabel: StudioRewayahLabelPlanModel?,
        watermark: StudioWatermarkPlanModel?
    ) {
        self.width = width
        self.totalHeight = totalHeight
        self.padding = padding
        self.contentWidth = contentWidth
        self.scale = scale
        self.isDarkMode = isDarkMode
        self.colors = colors
        self.sections = sections
        self.rewayahLabel = rewayahLabel
        self.watermark = watermark
    }
}

public enum ShareUrlContentTypeKind: String, Hashable, Codable, Sendable {
    case verse
    case surah
    case mushaf
    case reciter
    case adhkar
}
