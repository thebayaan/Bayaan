import BayaanCoreModels
import Foundation

/// Canvas aspect ratio of an exported Share Card PNG.
public enum ShareAspect: String, CaseIterable, Codable, Sendable, Identifiable {
    case square1x1
    case story9x16
    case landscape16x9

    public var id: String { rawValue }

    public var width: Int {
        switch self {
        case .square1x1: return 1080
        case .story9x16: return 1080
        case .landscape16x9: return 1920
        }
    }

    public var height: Int {
        switch self {
        case .square1x1: return 1080
        case .story9x16: return 1920
        case .landscape16x9: return 1080
        }
    }

    public var label: String {
        switch self {
        case .square1x1: return "1:1"
        case .story9x16: return "9:16"
        case .landscape16x9: return "16:9"
        }
    }
}

public enum ShareThemeMode: String, Codable, Sendable {
    case light
    case dark
}

public struct ShareRect: Hashable, Codable, Sendable {
    public let x: Float
    public let y: Float
    public let width: Float
    public let height: Float

    public var right: Float { x + width }
    public var bottom: Float { y + height }

    public init(x: Float, y: Float, width: Float, height: Float) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct ShareLineBreak: Hashable, Codable, Sendable {
    public let start: Int
    public let end: Int
    public let width: Float

    public init(start: Int, end: Int, width: Float) {
        self.start = start
        self.end = end
        self.width = width
    }
}

public struct ShareTextMeasure: Hashable, Codable, Sendable {
    public let wordWidths: [Float]
    public let spaceWidth: Float

    public init(wordWidths: [Float], spaceWidth: Float) {
        self.wordWidths = wordWidths
        self.spaceWidth = spaceWidth
    }
}

public struct ShareReadingTheme: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let mode: ShareThemeMode
    public let backgroundARGB: UInt32
    public let backgroundSecondaryARGB: UInt32
    public let textARGB: UInt32
    public let textSecondaryARGB: UInt32
    public let cardARGB: UInt32

    public init(
        id: String,
        name: String,
        mode: ShareThemeMode,
        backgroundARGB: UInt32,
        backgroundSecondaryARGB: UInt32,
        textARGB: UInt32,
        textSecondaryARGB: UInt32,
        cardARGB: UInt32
    ) {
        self.id = id
        self.name = name
        self.mode = mode
        self.backgroundARGB = backgroundARGB
        self.backgroundSecondaryARGB = backgroundSecondaryARGB
        self.textARGB = textARGB
        self.textSecondaryARGB = textSecondaryARGB
        self.cardARGB = cardARGB
    }
}

public struct ShareCardPalette: Hashable, Codable, Sendable {
    public let mode: ShareThemeMode
    public let textARGB: UInt32
    public let secondaryARGB: UInt32
    public let dividerARGB: UInt32

    public init(mode: ShareThemeMode, textARGB: UInt32, secondaryARGB: UInt32, dividerARGB: UInt32) {
        self.mode = mode
        self.textARGB = textARGB
        self.secondaryARGB = secondaryARGB
        self.dividerARGB = dividerARGB
    }
}

public enum ShareCardBackground: Hashable, Codable, Sendable {
    case solid(argb: UInt32)
    case linear(fromARGB: UInt32, toARGB: UInt32, angleDeg: Float)
}

public enum ShareCardTheme: Hashable, Codable, Sendable {
    case classic(mode: ShareThemeMode)
    case reading(themeId: String)
    case customGradient(fromARGB: UInt32, toARGB: UInt32, angleDeg: Float)
}

public struct ResolvedShareTheme: Hashable, Codable, Sendable {
    public let background: ShareCardBackground
    public let palette: ShareCardPalette

    public init(background: ShareCardBackground, palette: ShareCardPalette) {
        self.background = background
        self.palette = palette
    }
}

public struct ShareStarburstPlacement: Hashable, Codable, Sendable {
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

public struct ShareCardRequest: Hashable, Codable, Sendable {
    public let aspect: ShareAspect
    public let theme: ShareCardTheme
    public let surahNumber: UInt16
    public let surahName: String
    public let ayahStart: UInt16
    public let ayahEnd: UInt16
    public let verse: ShareTextMeasure
    public let translations: [ShareTextMeasure]
    public let basmallahWidth: Float
    public let surahNameWidth: Float
    public let showWatermark: Bool
    public let watermarkTextWidth: Float

    public init(
        aspect: ShareAspect,
        theme: ShareCardTheme,
        surahNumber: UInt16,
        surahName: String,
        ayahStart: UInt16,
        ayahEnd: UInt16,
        verse: ShareTextMeasure,
        translations: [ShareTextMeasure],
        basmallahWidth: Float,
        surahNameWidth: Float,
        showWatermark: Bool,
        watermarkTextWidth: Float
    ) {
        self.aspect = aspect
        self.theme = theme
        self.surahNumber = surahNumber
        self.surahName = surahName
        self.ayahStart = ayahStart
        self.ayahEnd = ayahEnd
        self.verse = verse
        self.translations = translations
        self.basmallahWidth = basmallahWidth
        self.surahNameWidth = surahNameWidth
        self.showWatermark = showWatermark
        self.watermarkTextWidth = watermarkTextWidth
    }
}

public struct ShareTextBlockPlan: Hashable, Codable, Sendable {
    public let fontSize: Float
    public let lineHeight: Float
    public let rect: ShareRect
    public let lines: [ShareLineBreak]

    public init(fontSize: Float, lineHeight: Float, rect: ShareRect, lines: [ShareLineBreak]) {
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.rect = rect
        self.lines = lines
    }
}

public struct ShareHeaderPlan: Hashable, Codable, Sendable {
    public let citationFontSize: Float
    public let citationRect: ShareRect
    public let ruleRect: ShareRect

    public init(citationFontSize: Float, citationRect: ShareRect, ruleRect: ShareRect) {
        self.citationFontSize = citationFontSize
        self.citationRect = citationRect
        self.ruleRect = ruleRect
    }
}

public struct ShareBasmallahPlan: Hashable, Codable, Sendable {
    public let fontSize: Float
    public let rect: ShareRect

    public init(fontSize: Float, rect: ShareRect) {
        self.fontSize = fontSize
        self.rect = rect
    }
}

public struct ShareWatermarkPlan: Hashable, Codable, Sendable {
    public let icon: ShareStarburstPlacement
    public let textFontSize: Float
    public let textRect: ShareRect

    public init(icon: ShareStarburstPlacement, textFontSize: Float, textRect: ShareRect) {
        self.icon = icon
        self.textFontSize = textFontSize
        self.textRect = textRect
    }
}

public struct ShareCardPlan: Hashable, Codable, Sendable {
    public let width: Int
    public let height: Int
    public let padding: Float
    public let contentRect: ShareRect
    public let background: ShareCardBackground
    public let palette: ShareCardPalette
    public let citation: String
    public let header: ShareHeaderPlan
    public let basmallah: ShareBasmallahPlan?
    public let verse: ShareTextBlockPlan
    public let translations: [ShareTextBlockPlan]
    public let watermark: ShareWatermarkPlan?
    public let backdrop: ShareStarburstPlacement
    public let backdropAlpha: Float
    public let overflow: Bool

    public init(
        width: Int,
        height: Int,
        padding: Float,
        contentRect: ShareRect,
        background: ShareCardBackground,
        palette: ShareCardPalette,
        citation: String,
        header: ShareHeaderPlan,
        basmallah: ShareBasmallahPlan?,
        verse: ShareTextBlockPlan,
        translations: [ShareTextBlockPlan],
        watermark: ShareWatermarkPlan?,
        backdrop: ShareStarburstPlacement,
        backdropAlpha: Float,
        overflow: Bool
    ) {
        self.width = width
        self.height = height
        self.padding = padding
        self.contentRect = contentRect
        self.background = background
        self.palette = palette
        self.citation = citation
        self.header = header
        self.basmallah = basmallah
        self.verse = verse
        self.translations = translations
        self.watermark = watermark
        self.backdrop = backdrop
        self.backdropAlpha = backdropAlpha
        self.overflow = overflow
    }
}

public struct ShareTranslation: Hashable, Codable, Sendable {
    public let text: String
    public let label: String?

    public init(text: String, label: String? = nil) {
        self.text = text
        self.label = label
    }
}

public struct ShareCardContent: Hashable, Codable, Sendable {
    public let surahNumber: UInt16
    public let surahName: String
    public let ayahStart: UInt16
    public let ayahEnd: UInt16
    public let arabicText: String
    public let translations: [ShareTranslation]
    public let basmallahText: String?

    public init(
        surahNumber: UInt16,
        surahName: String,
        ayahStart: UInt16,
        ayahEnd: UInt16,
        arabicText: String,
        translations: [ShareTranslation] = [],
        basmallahText: String? = nil
    ) {
        self.surahNumber = surahNumber
        self.surahName = surahName
        self.ayahStart = ayahStart
        self.ayahEnd = ayahEnd
        self.arabicText = arabicText
        self.translations = translations
        self.basmallahText = basmallahText
    }
}

public struct ShareCardOptions: Hashable, Sendable {
    public let aspect: ShareAspect
    public let theme: ShareCardTheme
    public let showTranslations: Bool
    public let showWatermark: Bool
    public let watermarkText: String
    public let arabicFontName: String?
    public let arabicFontURL: URL?
    public let latinFontName: String?
    public let outputScale: Float

    public init(
        aspect: ShareAspect = .square1x1,
        theme: ShareCardTheme = .classic(mode: .dark),
        showTranslations: Bool = true,
        showWatermark: Bool = true,
        watermarkText: String = "made with Bayaan",
        arabicFontName: String? = nil,
        arabicFontURL: URL? = nil,
        latinFontName: String? = nil,
        outputScale: Float = 1.0
    ) {
        self.aspect = aspect
        self.theme = theme
        self.showTranslations = showTranslations
        self.showWatermark = showWatermark
        self.watermarkText = watermarkText
        self.arabicFontName = arabicFontName
        self.arabicFontURL = arabicFontURL
        self.latinFontName = latinFontName
        self.outputScale = outputScale
    }
}

/// Layout tokens matching Rust `crates/bayaan-hifz/src/share/plan.rs` and `UI_DESIGN_SPEC.md` §1.7.
public enum ShareCardMetrics {
    public static let measureRefSize: Float = 100
    public static let verseLineHeight: Float = 1.8
    public static let basmallahFontRatio: Float = 0.85
    public static let basmallahBottomGap: Float = 12
    public static let headerBottomGap: Float = 40
    public static let verseBottomGap: Float = 30
    public static let watermarkFontSize: Float = 22
    public static let watermarkIconSize: Float = 28
    public static let watermarkGap: Float = 8
    public static let translationLineHeight: Float = 1.45
    public static let translationGap: Float = 16
    public static let minVerseFontSize: Float = 18
    public static let fontStep: Float = 2
    public static let citationFontSize: Float = 34
    public static let citationLineHeight: Float = 1.4
    public static let headerRuleGap: Float = 16
    public static let headerRuleThickness: Float = 2
    public static let headerRuleWidth: Float = 96
    public static let backdropAlpha: Float = 0.06
    public static let footerHeight: Float = 36
    public static let footerGap: Float = 24
    public static let watermarkTextLineHeight: Float = 1.3
    public static let lightBackgroundLuminance: Float = 0.18

    public static let starburstViewBoxW: Float = 1023
    public static let starburstViewBoxH: Float = 872

    public static let starburstPathData: String =
        "M1023 480.093H671.123L996.615 346.416L972.669 288.1L641.861 423.97L892.693 169.029L847.815 124.853" +
        "L604.737 371.902L739.646 52.616L681.644 28.0892L543.008 356.172V0H479.992V351.951L346.343 26.3902" +
        "L288.039 50.314L423.88 381.219L168.993 130.307L124.827 175.222L371.823 418.352L52.6049 283.414" +
        "L28.0833 341.428L356.096 480.093H0V543.123H436.346L381.139 599.247L238.064 748.133L282.943 792.309" +
        "L418.263 651.314L418.291 651.287L479.992 588.531V667.044V872H543.008V586.778L599.12 641.997" +
        "L747.975 785.101L792.141 740.213L651.177 604.864L651.149 604.837L588.407 543.123H666.903H1023V480.093Z"
}

/// 14 reading themes & gradient presets matching `UI_DESIGN_SPEC.md` §1.3 & §1.7.
public enum ShareThemes {
    private static func argb(_ rgb: UInt32) -> UInt32 { 0xFF00_0000 | rgb }

    private static func theme(
        id: String,
        name: String,
        mode: ShareThemeMode,
        bg: UInt32,
        bg2: UInt32,
        text: UInt32,
        text2: UInt32,
        card: UInt32
    ) -> ShareReadingTheme {
        ShareReadingTheme(
            id: id,
            name: name,
            mode: mode,
            backgroundARGB: argb(bg),
            backgroundSecondaryARGB: argb(bg2),
            textARGB: argb(text),
            textSecondaryARGB: argb(text2),
            cardARGB: argb(card)
        )
    }

    public static let reading: [ShareReadingTheme] = [
        theme(id: "default", name: "Cream", mode: .light, bg: 0xF4F3EC, bg2: 0xEDEBE3, text: 0x06151C, text2: 0x052C39, card: 0xDCDEDA),
        theme(id: "dark-default", name: "Navy", mode: .dark, bg: 0x050B10, bg2: 0x06151C, text: 0xFFFFFF, text2: 0xB0B0B0, card: 0x050B10),
        theme(id: "parchment", name: "Parchment", mode: .light, bg: 0xF5E6C8, bg2: 0xEDDCBA, text: 0x2C1810, text2: 0x5A3A28, card: 0xE5D4B2),
        theme(id: "dark-sepia", name: "Sepia", mode: .dark, bg: 0x140F0A, bg2: 0x1C1610, text: 0xD4C4A8, text2: 0x8A7A60, card: 0x140F0A),
        theme(id: "white", name: "White", mode: .light, bg: 0xFFFFFF, bg2: 0xF5F5F5, text: 0x1A1A1A, text2: 0x666666, card: 0xEEEEEE),
        theme(id: "oled", name: "Black", mode: .dark, bg: 0x000000, bg2: 0x0A0A0A, text: 0xE8E8E8, text2: 0x808080, card: 0x000000),
        theme(id: "sage", name: "Sage", mode: .light, bg: 0xE8EBE4, bg2: 0xDFE3DB, text: 0x1C2B1E, text2: 0x4A5C4E, card: 0xD5D9D0),
        theme(id: "dark-sage", name: "Dark Sage", mode: .dark, bg: 0x141A16, bg2: 0x1A221C, text: 0xC0CCC2, text2: 0x6E7E70, card: 0x141A16),
        theme(id: "rose", name: "Rose", mode: .light, bg: 0xF5ECE8, bg2: 0xEDE2DD, text: 0x241A18, text2: 0x6B4F47, card: 0xE3D8D3),
        theme(id: "charcoal", name: "Charcoal", mode: .dark, bg: 0x1A1A1A, bg2: 0x222222, text: 0xE0E0E0, text2: 0x888888, card: 0x1A1A1A),
        theme(id: "cool", name: "Cool", mode: .light, bg: 0xEEF0F2, bg2: 0xE4E7EA, text: 0x1A1D21, text2: 0x5A5F66, card: 0xD9DCE0),
        theme(id: "indigo", name: "Indigo", mode: .dark, bg: 0x0E0C18, bg2: 0x141120, text: 0xD8D4E8, text2: 0x7A74A0, card: 0x0E0C18),
        theme(id: "sand", name: "Sand", mode: .light, bg: 0xF0D59A, bg2: 0xE8C888, text: 0x1A0800, text2: 0x5C3418, card: 0xE0C07A),
        theme(id: "dark-amber", name: "Amber", mode: .dark, bg: 0x150E04, bg2: 0x1E1508, text: 0xE8D4A8, text2: 0x8A6E48, card: 0x150E04),
    ]

    public static let classicLightBackground: UInt32 = argb(0xF4F3EC)
    public static let classicDarkBackground: UInt32 = argb(0x050B10)

    public static let classicLightPalette = ShareCardPalette(
        mode: .light,
        textARGB: argb(0x06151C),
        secondaryARGB: argb(0x052C39),
        dividerARGB: argb(0x052C39)
    )

    public static let classicDarkPalette = ShareCardPalette(
        mode: .dark,
        textARGB: argb(0xE8E8E8),
        secondaryARGB: argb(0xB0B0B0),
        dividerARGB: argb(0xB0B0B0)
    )

    public static let gradientPresets: [(name: String, theme: ShareCardTheme)] = [
        ("Dusk", .customGradient(fromARGB: argb(0x1A1030), toARGB: argb(0x0E3B43), angleDeg: 135)),
        ("Dawn", .customGradient(fromARGB: argb(0xF5E6C8), toARGB: argb(0xF0B7A4), angleDeg: 135)),
        ("Forest", .customGradient(fromARGB: argb(0x0B2B22), toARGB: argb(0x1F5C46), angleDeg: 90)),
    ]

    public static func readingById(_ id: String) -> ShareReadingTheme? {
        reading.first { $0.id == id }
    }

    public static func luminance(_ argbValue: UInt32) -> Float {
        func channel(_ c: UInt32) -> Float {
            let v = Float(c & 0xFF) / 255.0
            return v <= 0.03928 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(argbValue >> 16)
            + 0.7152 * channel(argbValue >> 8)
            + 0.0722 * channel(argbValue)
    }

    public static func resolve(_ theme: ShareCardTheme) -> ResolvedShareTheme {
        switch theme {
        case let .classic(mode):
            let bg = mode == .light ? classicLightBackground : classicDarkBackground
            let pal = mode == .light ? classicLightPalette : classicDarkPalette
            return ResolvedShareTheme(background: .solid(argb: bg), palette: pal)
        case let .reading(themeId):
            guard let t = readingById(themeId) else {
                return resolve(.classic(mode: .light))
            }
            return ResolvedShareTheme(
                background: .solid(argb: t.backgroundARGB),
                palette: ShareCardPalette(
                    mode: t.mode,
                    textARGB: t.textARGB,
                    secondaryARGB: t.textSecondaryARGB,
                    dividerARGB: t.textSecondaryARGB
                )
            )
        case let .customGradient(fromARGB, toARGB, angleDeg):
            let from = fromARGB | 0xFF00_0000
            let to = toARGB | 0xFF00_0000
            let mean = (luminance(from) + luminance(to)) * 0.5
            let pal = mean > ShareCardMetrics.lightBackgroundLuminance ? classicLightPalette : classicDarkPalette
            return ResolvedShareTheme(
                background: .linear(fromARGB: from, toARGB: to, angleDeg: angleDeg.isFinite ? angleDeg : 0),
                palette: pal
            )
        }
    }
}

/// Planner interface satisfied by `RustShareCardPlanner` (via `BayaanFFI.planShareCard`)
/// in the app and tests. Zero Swift duplicate layout planner.
public protocol ShareCardPlanning: Sendable {
    func planCard(_ request: ShareCardRequest) -> ShareCardPlan
    func wrapWords(advanceWidths: [Float], spaceWidth: Float, maxWidth: Float) -> [ShareLineBreak]
    func readingThemes() -> [ShareReadingTheme]
    func starburstPathData() -> String
}

// MARK: - Inline Share Card Studio Models (`origin/develop` 2-Theme Dynamic-Height 1080px)

/// Input payload for the inline Share Card Studio (`components/sheets/verse-actions/ShareContent.tsx`).
/// Supports single-verse, multi-verse, and cross-surah selections in any of the 8 Mushaf rewayat.
public struct StudioShareCardInput: Hashable, Sendable {
    public let verses: [StudioVerseEntryModel]
    public let rewayah: RewayahId
    public let rewayahShortLabel: String?
    public let translation: String?
    public let verseRefText: String
    public let linkRefText: String
    public let anchorKey: String?
    public let linkSurah: UInt16
    public let linkAyah: UInt16
    public let digitalKhattFontFilename: String?

    public init(
        verses: [StudioVerseEntryModel],
        rewayah: RewayahId = .hafs,
        rewayahShortLabel: String? = nil,
        translation: String? = nil,
        verseRefText: String,
        linkRefText: String? = nil,
        anchorKey: String? = nil,
        linkSurah: UInt16? = nil,
        linkAyah: UInt16? = nil,
        digitalKhattFontFilename: String? = nil
    ) {
        self.verses = verses
        self.rewayah = rewayah
        self.rewayahShortLabel = rewayahShortLabel ?? (rewayah == .hafs ? nil : Self.defaultShortLabel(for: rewayah))
        self.translation = translation
        self.verseRefText = verseRefText
        self.linkRefText = linkRefText ?? verseRefText
        self.anchorKey = anchorKey ?? verses.first?.verseKey
        self.digitalKhattFontFilename = digitalKhattFontFilename
        let first = verses.first
        let parsedFirstAyah: UInt16 = {
            if let key = first?.verseKey {
                let parts = key.split(separator: ":")
                if parts.count >= 2, let a = UInt16(parts[1]) {
                    return a
                }
            }
            return 1
        }()
        self.linkSurah = linkSurah ?? first?.surahNumber ?? 1
        self.linkAyah = linkAyah ?? parsedFirstAyah
    }

    /// Converts a legacy [`ShareCardContent`] into a [`StudioShareCardInput`] for 1:1 Studio rendering.
    public init(from legacy: ShareCardContent, rewayah: RewayahId = .hafs, digitalKhattFontFilename: String? = nil) {
        let verseKey = "\(legacy.surahNumber):\(legacy.ayahStart)"
        let entry = StudioVerseEntryModel(
            surahNumber: legacy.surahNumber,
            verseKey: verseKey,
            text: legacy.arabicText,
            // Pass `nil` unless caller explicitly provided one so Rust applies rewayah-accurate Basmala.
            basmallahText: (legacy.surahNumber == 1 || legacy.surahNumber == 9) ? nil : legacy.basmallahText
        )
        let trimmedName = legacy.surahName.trimmingCharacters(in: .whitespacesAndNewlines)
        let rangeRef = legacy.ayahEnd > legacy.ayahStart
            ? "\(legacy.surahNumber):\(legacy.ayahStart)\u{2013}\(legacy.ayahEnd)"
            : "\(legacy.surahNumber):\(legacy.ayahStart)"
        let singleRef = "\(legacy.surahNumber):\(legacy.ayahStart)"
        let ref = trimmedName.isEmpty ? rangeRef : "\(trimmedName) \(rangeRef)"
        let linkRef = trimmedName.isEmpty ? singleRef : "\(trimmedName) \(singleRef)"
        let translationJoined = legacy.translations
            .map(\.text)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
        self.init(
            verses: [entry],
            rewayah: rewayah,
            translation: translationJoined.isEmpty ? nil : translationJoined,
            verseRefText: ref,
            linkRefText: linkRef,
            anchorKey: verseKey,
            linkSurah: legacy.surahNumber,
            linkAyah: legacy.ayahStart,
            digitalKhattFontFilename: digitalKhattFontFilename
        )
    }

    public static func defaultShortLabel(for rewayah: RewayahId) -> String {
        BayaanPlayerStudyL10n.shortRewayah(rewayah, language: .en)
    }

    /// Copy whose rewayah disclosure label is in the app language (RN `getShortLabel`).
    func localizedRewayahLabel(
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> StudioShareCardInput {
        guard rewayah != .hafs else { return self }
        return StudioShareCardInput(
            verses: verses,
            rewayah: rewayah,
            rewayahShortLabel: BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language),
            translation: translation,
            verseRefText: verseRefText,
            linkRefText: linkRefText,
            anchorKey: anchorKey,
            linkSurah: linkSurah,
            linkAyah: linkAyah,
            digitalKhattFontFilename: digitalKhattFontFilename
        )
    }

    /// Rewayah id used in share links (RN `RewayahId`, Rust `RewayahId::canonical_slug`).
    static func linkRewayahSlug(for rewayah: RewayahId) -> String {
        switch rewayah {
        case .duri: return "al-duri-abi-amr"
        case .susi: return "al-susi"
        case .bazzi: return "al-bazzi"
        case .hafs, .warsh, .qalun, .shubah, .qunbul: return rewayah.rawValue
        }
    }

    func shareLink(engine: any BayaanEngineProtocol, isLightTheme: Bool) -> String {
        let slug = Self.linkRewayahSlug(for: rewayah)
        if let anchorKey,
           let url = engine.shareAnchorUrl(anchorKey: anchorKey, isLightTheme: isLightTheme, rewayah: slug)
        {
            return url
        }
        return engine.shareVerseUrl(
            surah: linkSurah,
            ayah: linkAyah,
            isLightTheme: isLightTheme,
            rewayah: slug
        )
    }
}

/// Render options for the 2-theme dynamic-height Share Card Studio (`#f4f3ec` light / `#050b10` dark).
public struct StudioShareCardRenderOptions: Hashable, Sendable {
    public static let exportCanvasWidth: Float = 1080

    /// Canvas pixel width (`1080` for PNG export, or preview width × screen scale for live preview).
    public let canvasWidth: Float
    /// Strictly follows app `isDarkMode`: `#f4f3ec` light or `#050b10` dark.
    public let isDarkMode: Bool
    /// Defaults to `false` matching `ShareContent.tsx:110`.
    public let showBasmallah: Bool
    /// Defaults to `true` matching `ShareContent.tsx:109`.
    public let showWatermark: Bool
    /// Localized watermark label (`"made with Bayaan"`).
    public let watermarkText: String
    /// DigitalKhatt bundled font filename (`DigitalKhattFont.otf`, `DigitalKhattQuranicV1.otf`, or `DigitalKhattIndoPak.otf`).
    public let digitalKhattFontFilename: String
    /// Optional explicit font URL override (for unit tests).
    public let arabicFontURL: URL?

    public init(
        canvasWidth: Float = StudioShareCardRenderOptions.exportCanvasWidth,
        isDarkMode: Bool,
        showBasmallah: Bool = false,
        showWatermark: Bool = true,
        watermarkText: String = "made with Bayaan",
        digitalKhattFontFilename: String = "DigitalKhattFont.otf",
        arabicFontURL: URL? = nil
    ) {
        self.canvasWidth = canvasWidth
        self.isDarkMode = isDarkMode
        self.showBasmallah = showBasmallah
        self.showWatermark = showWatermark
        self.watermarkText = watermarkText
        self.digitalKhattFontFilename = digitalKhattFontFilename
        self.arabicFontURL = arabicFontURL
    }
}
