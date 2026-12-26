import BayaanCoreModels
import SwiftUI

/// All 14 production Bayaan reading themes (7 Light + 7 Dark paired positionally)
/// matching `docs/UI_DESIGN_SPEC.md` §1.3 and `MushafReadingThemes.kt`.
public enum ReadingThemeId: String, CaseIterable, Codable, Sendable, Identifiable {
    // Light themes (exact order from Bayaan LIGHT_READING_THEMES)
    case cream = "default"
    case parchment = "parchment"
    case white = "white"
    case sage = "sage"
    case rose = "rose"
    case coolGray = "cool"
    case sand = "sand"

    // Dark themes (exact order from Bayaan DARK_READING_THEMES)
    case darkNavy = "dark-default"
    case darkSepia = "dark-sepia"
    case trueBlackOled = "oled"
    case darkSage = "dark-sage"
    case charcoal = "charcoal"
    case indigo = "indigo"
    case darkAmber = "dark-amber"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cream: return "Cream"
        case .parchment: return "Parchment"
        case .white: return "White"
        case .sage: return "Sage"
        case .rose: return "Rose"
        case .coolGray: return "Cool"
        case .sand: return "Sand"
        case .darkNavy: return "Navy"
        case .darkSepia: return "Sepia"
        case .trueBlackOled: return "Black (OLED)"
        case .darkSage: return "Sage"
        case .charcoal: return "Charcoal"
        case .indigo: return "Indigo"
        case .darkAmber: return "Amber"
        }
    }

    public var isDark: Bool {
        switch self {
        case .cream, .parchment, .white, .sage, .rose, .coolGray, .sand:
            return false
        case .darkNavy, .darkSepia, .trueBlackOled, .darkSage, .charcoal, .indigo, .darkAmber:
            return true
        }
    }

    public var mappedThemeMode: BayaanThemeMode {
        switch self {
        case .cream, .white, .sage, .rose, .coolGray:
            return .light
        case .parchment, .sand:
            return .parchment
        case .darkNavy, .darkSepia, .trueBlackOled, .darkSage, .charcoal, .indigo, .darkAmber:
            return .dark
        }
    }

    public static var lightThemes: [ReadingThemeId] {
        allCases.filter { !$0.isDark }
    }

    public static var darkThemes: [ReadingThemeId] {
        allCases.filter(\.isDark)
    }

    public static func defaultFor(_ mode: BayaanThemeMode) -> ReadingThemeId {
        switch mode {
        case .light: return .cream
        case .parchment: return .parchment
        case .sepia: return .darkSepia
        case .dark: return .darkNavy
        }
    }

    public static func fromId(_ id: String) -> ReadingThemeId? {
        allCases.first { $0.rawValue == id }
    }
}

/// Complete color specification for one Bayaan Mushaf reading theme,
/// matching production Bayaan's exact hex colors and subtle alpha surfaces.
public struct MushafReadingThemeSpec: Sendable, Equatable {
    public let id: ReadingThemeId
    public let background: Color
    public let backgroundSecondary: Color
    public let text: Color
    public let textSecondary: Color
    public let card: Color
    public let border: Color
    public let edgeBackground: Color
    public let accent: Color
    public let surahBannerFill: Color
    public let surahBannerBorder: Color
    public let ayahOrnament: Color
    public let basmalaColor: Color
    public let activeVerseFill: Color
    public let activeWordFill: Color
    public let selectedVerseFill: Color
    public let bookmarkRibbon: Color

    public let backgroundHex: UInt32
    public let textHex: UInt32
    public let accentHex: UInt32

    public var isDark: Bool { id.isDark }

    /// The colours of sheets over the reader: the app's own light or dark, never the tint of the reading
    /// paper (RN sheets use `theme.colors.background`).
    public var chrome: MushafReadingThemeSpec {
        .spec(for: isDark ? .darkNavy : .cream)
    }

    /// Bayaan sheet grouped-card surface (`MushafSettingsContent.tsx:1882`: `Color(text).alpha(0.04)` light & dark).
    public var sheetCardBackground: Color {
        text.opacity(0.04)
    }

    /// Bayaan sheet grouped-card hairline border (`Color(text).alpha(0.06)`).
    public var sheetCardBorder: Color {
        text.opacity(0.06)
    }

    /// Bayaan grouped-card inner hairline divider (`Color(text).alpha(0.06)`).
    public var groupedDividerColor: Color {
        text.opacity(0.06)
    }

    /// Bayaan pill / CTA surface (`text @ 8%`).
    public var pillBackground: Color {
        text.opacity(0.08)
    }

    /// Exact `styles/colorSchemes.ts` `textTertiary` (`#48646b` light / `#888888` dark).
    public var textTertiary: Color {
        Color(bayaanHex: isDark ? "#888888" : "#48646b")
    }

    /// Bayaan section header muted label (`textSecondary @ 55%`).
    public var sectionLabelColor: Color {
        textSecondary.opacity(0.55)
    }

    /// Bayaan sheet drag handle (`text @ 30%`).
    public var dragHandleColor: Color {
        text.opacity(0.30)
    }

    /// Dedicated Bookmark Teal canvas highlight (`0x5740BEBE` = `rgba(64, 190, 190, 0.34)`).
    public var bookmarkHighlightFill: Color {
        Color(argb: 0x5740BEBE)
    }

    /// Rewayah whole-word diff background (`rgba(255, 107, 53, 0.30)` = `0x4DFF6B35`).
    public var rewayahDiffFill: Color {
        Color(argb: 0x4DFF6B35)
    }

    /// Theme zebra stripe fill (`Color(text).alpha(0.12)`).
    public var themeZebraFill: Color {
        text.opacity(0.12)
    }

    /// The band of a verse on a mushaf page.
    func pageFill(_ tint: MushafVerseTint) -> Color {
        switch tint {
        case .selected: selectedVerseFill
        case .playing: activeVerseFill
        case .highlight(let color): BayaanHighlightPalette.resolveCanvasColor(hexOrKey: color, isDark: isDark)
        case .bookmark: bookmarkHighlightFill
        case .zebra: themeZebraFill
        }
    }

    /// A word already recited in a take.
    var recitedWordFill: Color {
        text.opacity(isDark ? 0.05 : 0.06)
    }

    /// The words a Quran search matched (`useWordFlashHighlights.ts`): `Color(text).alpha(isDark ? 0.22 : 0.25)`,
    /// never the accent. The flashed verse under them takes `selectedVerseFill`, as RN flashes it by selecting it.
    public var searchFlashFill: Color {
        text.opacity(isDark ? 0.22 : 0.25)
    }

    /// Exact `origin/develop` book-edge border stroke (`main.tsx:728-730`):
    /// `isDark ? Color('#332f38').darken(0.3) : Color('#a4a4a4').lighten(0.3)`.
    public var edgeBorderColor: Color {
        if isDark {
            return BayaanRGBA(hex: "#332f38").darkened(by: 0.3).color
        }
        return BayaanRGBA(hex: "#a4a4a4").lightened(by: 0.3).color
    }

    /// Exact `origin/develop` outer page-edge strip fill (`PageEdgeDecoration.tsx:86`):
    /// `Color(pageColor).darken(0.08)`.
    public var bookEdgeOuterStripColor: Color {
        let rgba = BayaanRGBA(
            r: Double((backgroundHex >> 16) & 0xFF) / 255.0,
            g: Double((backgroundHex >> 8) & 0xFF) / 255.0,
            b: Double(backgroundHex & 0xFF) / 255.0
        )
        return rgba.darkened(by: 0.08).color
    }

    /// Exact `origin/develop` inner page-edge strip fill (`PageEdgeDecoration.tsx:87`):
    /// `Color(pageColor).darken(0.04)`.
    public var bookEdgeInnerStripColor: Color {
        let rgba = BayaanRGBA(
            r: Double((backgroundHex >> 16) & 0xFF) / 255.0,
            g: Double((backgroundHex >> 8) & 0xFF) / 255.0,
            b: Double(backgroundHex & 0xFF) / 255.0
        )
        return rgba.darkened(by: 0.04).color
    }

    /// Populates a `MushafReadingThemeSpec` directly from a Rust `ReadingThemeDefinition`
    /// (`engine.readingThemeDefinitions()`).
    public static func from(definition: ReadingThemeDefinition) -> MushafReadingThemeSpec {
        let themeId = ReadingThemeId.fromId(definition.id) ?? (definition.isDark ? .darkNavy : .cream)
        let base = spec(for: themeId)
        let textColor = Color(argb: definition.textArgb)
        return MushafReadingThemeSpec(
            id: themeId,
            background: Color(argb: definition.backgroundArgb),
            backgroundSecondary: Color(argb: definition.backgroundSecondaryArgb),
            text: textColor,
            textSecondary: Color(argb: definition.textSecondaryArgb),
            card: Color(argb: definition.cardArgb),
            border: base.border,
            // Exact `origin/develop` (`main.tsx:727`): `edgeBg = isDarkMode ? '#000000' : readingColors.card`
            edgeBackground: definition.isDark ? Color.black : Color(argb: definition.cardArgb),
            accent: Color(argb: definition.accentArgb),
            surahBannerFill: base.surahBannerFill,
            surahBannerBorder: base.surahBannerBorder,
            ayahOrnament: base.ayahOrnament,
            basmalaColor: textColor,
            activeVerseFill: textColor.opacity(definition.isDark ? 0.10 : 0.12),
            activeWordFill: Color(argb: definition.accentArgb).opacity(definition.isDark ? 0.32 : 0.24),
            selectedVerseFill: textColor.opacity(definition.isDark ? 0.15 : 0.18),
            bookmarkRibbon: Color(argb: 0xFF40BEBE),
            backgroundHex: definition.backgroundArgb,
            textHex: definition.textArgb,
            accentHex: definition.accentArgb
        )
    }

    /// Effective page background for book mode vs fullscreen mode (`main.tsx:726`):
    /// `pageBg = isDarkMode ? readingColors.card : readingColors.background`.
    public func pageSurface(isBookLayout: Bool) -> Color {
        (isBookLayout && isDark) ? card : background
    }

    public static func spec(for themeId: ReadingThemeId) -> MushafReadingThemeSpec {
        switch themeId {
        case .cream:
            return buildLightSpec(
                id: themeId, bg: 0xFFF4F3EC, bgSec: 0xFFEDEBE3, text: 0xFF06151C,
                textSec: 0xFF052C39, card: 0xFFDCDEDA, border: 0xFFC4C2B8,
                accent: 0xFF0E5A46, ornament: 0xFF0E5A46
            )
        case .parchment:
            return buildLightSpec(
                id: themeId, bg: 0xFFF5E6C8, bgSec: 0xFFEDDCBA, text: 0xFF2C1810,
                textSec: 0xFF5A3A28, card: 0xFFE5D4B2, border: 0xFFD0BA90,
                accent: 0xFF7C5527, ornament: 0xFF8C6230
            )
        case .white:
            return buildLightSpec(
                id: themeId, bg: 0xFFFFFFFF, bgSec: 0xFFF5F5F5, text: 0xFF1A1A1A,
                textSec: 0xFF666666, card: 0xFFEEEEEE, border: 0xFFD6D6D6,
                accent: 0xFF0E5A46, ornament: 0xFF0E5A46
            )
        case .sage:
            return buildLightSpec(
                id: themeId, bg: 0xFFE8EBE4, bgSec: 0xFFDFE3DB, text: 0xFF1C2B1E,
                textSec: 0xFF4A5C4E, card: 0xFFD5D9D0, border: 0xFFBEC5B8,
                accent: 0xFF0E5A46, ornament: 0xFF2D5F3D
            )
        case .rose:
            return buildLightSpec(
                id: themeId, bg: 0xFFF5ECE8, bgSec: 0xFFEDE2DD, text: 0xFF241A18,
                textSec: 0xFF6B4F47, card: 0xFFE3D8D3, border: 0xFFD1C0B8,
                accent: 0xFF8C4A3B, ornament: 0xFF8C4A3B
            )
        case .coolGray:
            return buildLightSpec(
                id: themeId, bg: 0xFFEEF0F2, bgSec: 0xFFE4E7EA, text: 0xFF1A1D21,
                textSec: 0xFF5A5F66, card: 0xFFD9DCE0, border: 0xFFC2C7CE,
                accent: 0xFF2E5B7C, ornament: 0xFF2E5B7C
            )
        case .sand:
            return buildLightSpec(
                id: themeId, bg: 0xFFF0D59A, bgSec: 0xFFE8C888, text: 0xFF1A0800,
                textSec: 0xFF5C3418, card: 0xFFE0C07A, border: 0xFFC7A45E,
                accent: 0xFF7C4E19, ornament: 0xFF7C4E19
            )
        case .darkNavy:
            return buildDarkSpec(
                id: themeId, bg: 0xFF050B10, bgSec: 0xFF06151C, text: 0xFFFFFFFF,
                textSec: 0xFFB0B0B0, card: 0xFF050B10, border: 0xFF23323D,
                accent: 0xFF5AD5B2, ornament: 0xFFD9B669
            )
        case .darkSepia:
            return buildDarkSpec(
                id: themeId, bg: 0xFF140F0A, bgSec: 0xFF1C1610, text: 0xFFD4C4A8,
                textSec: 0xFF8A7A60, card: 0xFF140F0A, border: 0xFF33291E,
                accent: 0xFFD9B669, ornament: 0xFFD9B669
            )
        case .trueBlackOled:
            return buildDarkSpec(
                id: themeId, bg: 0xFF000000, bgSec: 0xFF0A0A0A, text: 0xFFE8E8E8,
                textSec: 0xFF808080, card: 0xFF000000, border: 0xFF242424,
                accent: 0xFF5AD5B2, ornament: 0xFFD9B669
            )
        case .darkSage:
            return buildDarkSpec(
                id: themeId, bg: 0xFF141A16, bgSec: 0xFF1A221C, text: 0xFFC0CCC2,
                textSec: 0xFF6E7E70, card: 0xFF141A16, border: 0xFF2A362D,
                accent: 0xFF68D391, ornament: 0xFF8FD1A4
            )
        case .charcoal:
            return buildDarkSpec(
                id: themeId, bg: 0xFF1A1A1A, bgSec: 0xFF222222, text: 0xFFE0E0E0,
                textSec: 0xFF888888, card: 0xFF1A1A1A, border: 0xFF333333,
                accent: 0xFF5AD5B2, ornament: 0xFFD9B669
            )
        case .indigo:
            return buildDarkSpec(
                id: themeId, bg: 0xFF0E0C18, bgSec: 0xFF141120, text: 0xFFD8D4E8,
                textSec: 0xFF7A74A0, card: 0xFF0E0C18, border: 0xFF29243D,
                accent: 0xFF9F8FEF, ornament: 0xFFC0B3F8
            )
        case .darkAmber:
            return buildDarkSpec(
                id: themeId, bg: 0xFF150E04, bgSec: 0xFF1E1508, text: 0xFFE8D4A8,
                textSec: 0xFF8A6E48, card: 0xFF150E04, border: 0xFF362712,
                accent: 0xFFF6C453, ornament: 0xFFF6C453
            )
        }
    }

    private static func buildLightSpec(
        id: ReadingThemeId,
        bg: UInt32,
        bgSec: UInt32,
        text: UInt32,
        textSec: UInt32,
        card: UInt32,
        border: UInt32,
        accent: UInt32,
        ornament: UInt32
    ) -> MushafReadingThemeSpec {
        let accentColor = Color(argb: accent)
        let ornamentColor = Color(argb: ornament)
        let textColor = Color(argb: text)
        return MushafReadingThemeSpec(
            id: id,
            background: Color(argb: bg),
            backgroundSecondary: Color(argb: bgSec),
            text: textColor,
            textSecondary: Color(argb: textSec),
            card: Color(argb: card),
            border: Color(argb: border),
            edgeBackground: Color(argb: card),
            accent: accentColor,
            surahBannerFill: ornamentColor.opacity(0.09),
            surahBannerBorder: ornamentColor.opacity(0.45),
            ayahOrnament: ornamentColor,
            basmalaColor: textColor,
            // Exact `origin/develop` formulas (`usePageHighlightColors.ts:14-28`):
            // playback_band = Color(text).alpha(0.12), selection_band = Color(text).alpha(0.18).
            activeVerseFill: textColor.opacity(0.12),
            activeWordFill: accentColor.opacity(0.26),
            selectedVerseFill: textColor.opacity(0.18),
            bookmarkRibbon: Color(argb: 0xFF40BEBE),
            backgroundHex: bg,
            textHex: text,
            accentHex: accent
        )
    }

    private static func buildDarkSpec(
        id: ReadingThemeId,
        bg: UInt32,
        bgSec: UInt32,
        text: UInt32,
        textSec: UInt32,
        card: UInt32,
        border: UInt32,
        accent: UInt32,
        ornament: UInt32
    ) -> MushafReadingThemeSpec {
        let accentColor = Color(argb: accent)
        let ornamentColor = Color(argb: ornament)
        let textColor = Color(argb: text)
        return MushafReadingThemeSpec(
            id: id,
            background: Color(argb: bg),
            backgroundSecondary: Color(argb: bgSec),
            text: textColor,
            textSecondary: Color(argb: textSec),
            card: Color(argb: card),
            border: Color(argb: border),
            edgeBackground: Color.black,
            accent: accentColor,
            surahBannerFill: ornamentColor.opacity(0.13),
            surahBannerBorder: ornamentColor.opacity(0.45),
            ayahOrnament: ornamentColor,
            basmalaColor: textColor,
            // Exact `origin/develop` formulas (`usePageHighlightColors.ts:14-28`):
            // playback_band = Color(text).alpha(0.10), selection_band = Color(text).alpha(0.15).
            activeVerseFill: textColor.opacity(0.10),
            activeWordFill: accentColor.opacity(0.34),
            selectedVerseFill: textColor.opacity(0.15),
            bookmarkRibbon: Color(argb: 0xFF40BEBE),
            backgroundHex: bg,
            textHex: text,
            accentHex: accent
        )
    }
}

/// Exact production Bayaan 4 Allah-Name highlight palettes (`constants/mushafAllahHighlight.ts`).
public enum AllahNameHighlightPalette: String, CaseIterable, Codable, Sendable, Identifiable {
    case gold
    case emerald
    case blue
    case rose

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gold: return "Gold"
        case .emerald: return "Emerald"
        case .blue: return "Blue"
        case .rose: return "Rose"
        }
    }

    public var lightHex: UInt32 {
        switch self {
        case .gold: return 0xFFA86A00
        case .emerald: return 0xFF1F7A52
        case .blue: return 0xFF2B6CB0
        case .rose: return 0xFFC05669
        }
    }

    public var darkHex: UInt32 {
        switch self {
        case .gold: return 0xFFF6C453
        case .emerald: return 0xFF68D391
        case .blue: return 0xFF63B3ED
        case .rose: return 0xFFFC8181
        }
    }

    public func color(isDark: Bool) -> Color {
        Color(argb: isDark ? darkHex : lightHex)
    }
}

/// Exact production Bayaan 5-color pastel highlight palette (`types/verse-annotations.ts`).
public struct HighlightSwatch: Identifiable, Hashable, Sendable {
    public var id: String { key }
    public let key: String
    public let displayName: String
    public let hex: String
    public let argb: UInt32

    public var swatchColor: Color { Color(argb: argb) }
    public var canvasOverlay: Color { Color(argb: argb).opacity(0.30) }

    public init(key: String, displayName: String, hex: String, argb: UInt32) {
        self.key = key
        self.displayName = displayName
        self.hex = hex
        self.argb = argb
    }
}

public enum BayaanHighlightPalette {
    /// Dedicated Bookmark Teal (`0x5740BEBE` = `rgba(64, 190, 190, 0.34)`).
    public static let bookmarkTealArgb: UInt32 = 0x5740BEBE

    public static let swatches: [HighlightSwatch] = [
        HighlightSwatch(key: "yellow", displayName: "Yellow", hex: "#FFF3B0", argb: 0xFFFFF3B0),
        HighlightSwatch(key: "green", displayName: "Green", hex: "#B8F0C0", argb: 0xFFB8F0C0),
        HighlightSwatch(key: "blue", displayName: "Blue", hex: "#B0D4FF", argb: 0xFFB0D4FF),
        HighlightSwatch(key: "orange", displayName: "Orange", hex: "#FFD4B0", argb: 0xFFFFD4B0),
        HighlightSwatch(key: "purple", displayName: "Purple", hex: "#D4B0FF", argb: 0xFFD4B0FF),
    ]

    public static func resolveCanvasColor(hexOrKey: String, isDark: Bool) -> Color {
        let cleaned = hexOrKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = swatches.first(where: {
            $0.hex.caseInsensitiveCompare(cleaned) == .orderedSame
                || $0.key.caseInsensitiveCompare(cleaned) == .orderedSame
        }) {
            if match.key == "yellow" && !isDark {
                // Warm amber-yellow keeps stored hex `#FFF3B0` intact while giving clear visibility on Cream paper (`RE-05`).
                return Color(argb: 0xFFFDE047).opacity(0.45)
            }
            return match.swatchColor.opacity(0.30)
        }
        let raw = cleaned.hasPrefix("#") ? String(cleaned.dropFirst()) : cleaned
        guard let parsed = UInt32(raw, radix: 16) else {
            return swatches[0].canvasOverlay
        }
        if raw.count == 6 {
            return Color(argb: 0xFF000000 | parsed).opacity(0.30)
        } else if raw.count == 8 {
            return Color(argb: parsed)
        }
        return swatches[0].canvasOverlay
    }
}

public extension Color {
    init(argb: UInt32) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    init?(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard let parsed = UInt32(cleaned, radix: 16) else { return nil }
        if cleaned.count == 6 {
            self.init(argb: 0xFF000000 | parsed)
        } else if cleaned.count == 8 {
            self.init(argb: parsed)
        } else {
            return nil
        }
    }
}
