import SwiftUI

// MARK: - 26 Tajweed Rules & Rewayah Diffs (`constants/tajweedColors.ts`)

/// All 26 production Tajweed rule keys + exact light hex + dark mode transform (+30% L, +10% S).
public enum BayaanTajweedRule: String, CaseIterable, Codable, Sendable, Identifiable {
    // Red - Necessary Prolongation (Madd: 6)
    case maddaNecessary = "madda_necessary"

    // Pink - Obligatory Prolongation (Madd: 4 or 5)
    case maddaObligatoryMottasel = "madda_obligatory_mottasel"
    case maddaObligatoryMonfasel = "madda_obligatory_monfasel"

    // Orange - Permissible Prolongation (Madd: 2, 4, or 6)
    case maddaPermissible = "madda_permissible"

    // Gold/Yellow - Normal Prolongation (Madd: 2)
    case maddaNormal = "madda_normal"
    case customAlefMaksora = "custom-alef-maksora"

    // Green - Nasalization (Ghunnah)
    case ghunnah = "ghunnah"
    case idghamGhunnah = "idgham_ghunnah"
    case idghamShafawi = "idgham_shafawi"
    case ikhafa = "ikhafa"
    case ikhafaShafawi = "ikhafa_shafawi"
    case iqlab = "iqlab"

    // Light Blue - Qalqala (Echoing Sound)
    case qalaqah = "qalaqah"

    // Dark Blue - Tafkhim / Idgham w/o Ghunnah
    case tafkhim = "tafkhim"
    case idghamMutajanisayn = "idgham_mutajanisayn"
    case idghamMutaqaribayn = "idgham_mutaqaribayn"
    case idghamWoGhunnah = "idgham_wo_ghunnah"

    // Gray - Silent
    case slnt = "slnt"
    case hamWasl = "ham_wasl"
    case laamShamsiyah = "laam_shamsiyah"

    // Purple - Silah (Bazzi/Qunbul pronoun lengthening)
    case silah = "silah"

    // Extended QUL/Digital Khatt sub-rules mapped cleanly onto production groups
    case idgham = "idgham"
    case ikhfaMeem = "ikhfa_meem"
    case idghamMeem = "idgham_meem"
    case madd246 = "madd_246"
    case madd6 = "madd_6"

    public var id: String { rawValue }

    public var lightHex: String {
        switch self {
        case .maddaNecessary, .madd6:
            return "#BF0100"
        case .maddaObligatoryMottasel, .maddaObligatoryMonfasel:
            return "#FF3EAE"
        case .maddaPermissible, .madd246:
            return "#F47215"
        case .maddaNormal, .customAlefMaksora:
            return "#C38A07"
        case .ghunnah, .idghamGhunnah, .idghamShafawi, .ikhafa, .ikhafaShafawi, .iqlab,
             .idgham, .ikhfaMeem, .idghamMeem:
            return "#0CBF71"
        case .qalaqah:
            return "#57CFFF"
        case .tafkhim, .idghamMutajanisayn, .idghamMutaqaribayn, .idghamWoGhunnah:
            return "#0088C7"
        case .slnt, .hamWasl, .laamShamsiyah:
            return "#AAAAAA"
        case .silah:
            return "#8A4FFF"
        }
    }

    public func rgba(isDark: Bool) -> BayaanRGBA {
        let base = BayaanRGBA(hex: lightHex)
        return isDark ? base.adjustedHSL(saturationDelta: 0.10, lightnessDelta: 0.30) : base
    }

    public func color(isDark: Bool) -> Color {
        rgba(isDark: isDark).color
    }
}

public enum BayaanTajweedColors {
    /// Whole-word Rewayah diff background (`rgba(255, 107, 53, 0.3)`), preserving foreground channel for `silah`.
    public static let rewayahDiffBackgroundRGBA = BayaanRGBA(r: 1.0, g: 107.0 / 255.0, b: 53.0 / 255.0, a: 0.30)
    public static let rewayahDiffBackground = rewayahDiffBackgroundRGBA.color

    public static let lookup: [String: String] = Dictionary(
        uniqueKeysWithValues: BayaanTajweedRule.allCases.map { ($0.rawValue, $0.lightHex) }
    )

    public static func color(forRuleKey key: String, isDark: Bool) -> Color? {
        guard let rule = BayaanTajweedRule(rawValue: key) else { return nil }
        return rule.color(isDark: isDark)
    }

    public static func rgba(forRuleKey key: String, isDark: Bool) -> BayaanRGBA? {
        guard let rule = BayaanTajweedRule(rawValue: key) else { return nil }
        return rule.rgba(isDark: isDark)
    }
}

// MARK: - 4 Allah-Name Highlight Palettes (`constants/mushafAllahHighlight.ts`)

public enum BayaanAllahHighlightPalette: String, CaseIterable, Codable, Sendable, Identifiable {
    case gold
    case emerald
    case blue
    case rose

    public var id: String { rawValue }
    public static let `default`: BayaanAllahHighlightPalette = .gold

    public var displayName: String {
        switch self {
        case .gold: return "Gold"
        case .emerald: return "Emerald"
        case .blue: return "Blue"
        case .rose: return "Rose"
        }
    }

    public var lightHex: String {
        switch self {
        case .gold: return "#A86A00"
        case .emerald: return "#1F7A52"
        case .blue: return "#2B6CB0"
        case .rose: return "#C05669"
        }
    }

    public var darkHex: String {
        switch self {
        case .gold: return "#F6C453"
        case .emerald: return "#68D391"
        case .blue: return "#63B3ED"
        case .rose: return "#FC8181"
        }
    }

    public func hex(isDark: Bool) -> String {
        isDark ? darkHex : lightHex
    }

    public func rgba(isDark: Bool) -> BayaanRGBA {
        BayaanRGBA(hex: hex(isDark: isDark))
    }

    public func color(isDark: Bool) -> Color {
        rgba(isDark: isDark).color
    }
}

// MARK: - 5 Pastel Verse Highlight Swatches & Bookmark Teal (`types/verse-annotations.ts`)

public enum BayaanHighlightSwatch: String, CaseIterable, Codable, Sendable, Identifiable {
    case yellow
    case green
    case blue
    case orange
    case purple

    public var id: String { rawValue }

    public var displayName: String {
        rawValue.capitalized
    }

    public var rgba: BayaanRGBA {
        switch self {
        case .yellow: return BayaanRGBA(r: 1.0, g: 243.0 / 255.0, b: 176.0 / 255.0, a: 0.30)
        case .green: return BayaanRGBA(r: 184.0 / 255.0, g: 240.0 / 255.0, b: 192.0 / 255.0, a: 0.30)
        case .blue: return BayaanRGBA(r: 176.0 / 255.0, g: 212.0 / 255.0, b: 1.0, a: 0.30)
        case .orange: return BayaanRGBA(r: 1.0, g: 212.0 / 255.0, b: 176.0 / 255.0, a: 0.30)
        case .purple: return BayaanRGBA(r: 212.0 / 255.0, g: 176.0 / 255.0, b: 1.0, a: 0.30)
        }
    }

    public var color: Color { rgba.color }

    /// Solid swatch dot hex for picker UI.
    public var swatchHex: String {
        switch self {
        case .yellow: return "#FFF3B0"
        case .green: return "#B8F0C0"
        case .blue: return "#B0D4FF"
        case .orange: return "#FFD4B0"
        case .purple: return "#D4B0FF"
        }
    }
}

public enum BayaanVerseAnnotationTokens {
    /// Dedicated Bookmark Teal (`rgba(64, 190, 190, 0.34)`). Explicit verse highlight overrides it.
    public static let bookmarkHighlightRGBA = BayaanRGBA(
        r: 64.0 / 255.0,
        g: 190.0 / 255.0,
        b: 190.0 / 255.0,
        a: 0.34
    )
    public static let bookmarkHighlightColor = bookmarkHighlightRGBA.color
}

// MARK: - Hifz 4-Tier Heat & Studio Monochrome Tokens (`constants/hifzColors.ts`)

public enum BayaanHifzHeatTier: String, CaseIterable, Codable, Sendable {
    case red
    case orange
    case yellow
    case green

    public func foregroundHex(isDark: Bool) -> String {
        switch self {
        case .red: return isDark ? "#FF6B6B" : "#B91C1C"
        case .orange: return isDark ? "#F59E0B" : "#9A4407"
        case .yellow: return isDark ? "#EAB308" : "#785600"
        case .green: return isDark ? "#34D399" : "#0D6B47"
        }
    }

    public func mushafInkHex(isDark: Bool) -> String {
        switch self {
        case .red: return isDark ? "#FF6B6B" : "#D32F2F"
        case .orange: return isDark ? "#F59E0B" : "#C2590A"
        case .yellow: return isDark ? "#EAB308" : "#9A7200"
        case .green: return isDark ? "#34D399" : "#158056"
        }
    }

    public func bandAlpha(isDark: Bool) -> Double {
        switch self {
        case .red: return isDark ? 0.26 : 0.20
        case .orange: return isDark ? 0.24 : 0.18
        case .yellow: return isDark ? 0.22 : 0.18
        case .green: return isDark ? 0.18 : 0.14
        }
    }

    public static let accentTealHex = "#0D9488"
}

// MARK: - Adhkar Broad Tag & Super-Category Colors (`UI_DESIGN_SPEC.md` §1.5)

public enum BayaanAdhkarTokens {
    public static let broadTagHexes: [String: String] = [
        "daily": "#4F46E5",
        "prayer": "#059669",
        "protection": "#7C3AED",
        "health": "#10B981",
        "travel": "#F59E0B",
        "food": "#EF4444",
        "social": "#EC4899",
        "nature": "#06B6D4",
        "spiritual": "#8B5CF6",
        "home": "#F97316",
        "clothing": "#6366F1",
        "general": "#6B7280",
    ]

    public static let superCategoryHexes: [String: String] = [
        // Main 13
        "morning-adhkar": "#F59E0B",
        "evening-adhkar": "#4F46E5",
        "salah": "#059669",
        "before-sleep": "#6366F1",
        "after-salah": "#10B981",
        "waking-up": "#F97316",
        "salawat": "#EC4899",
        "praises-of-allah": "#8B5CF6",
        "istighfar": "#06B6D4",
        "nightmares": "#7C3AED",
        "protection-of-iman": "#7C3AED",
        "difficulties-happiness": "#F59E0B",
        "quranic-duas": "#0D9488",
        // Other 14
        "names-of-allah": "#8B5CF6",
        "clothes": "#6366F1",
        "lavatory-wudu": "#6B7280",
        "adhan-masjid": "#059669",
        "home": "#F97316",
        "istikharah": "#8B5CF6",
        "gatherings": "#EC4899",
        "food-drink": "#EF4444",
        "travel": "#F59E0B",
        "nature": "#06B6D4",
        "social-interactions": "#EC4899",
        "hajj-umrah": "#F59E0B",
        "marriage-children": "#EC4899",
        "death": "#6B7280",
    ]

    public static func color(forSuperCategoryId id: String) -> Color {
        let hex = superCategoryHexes[id] ?? "#4F46E5"
        return Color(bayaanHex: hex)
    }
}

// MARK: - 24pt Grouped Card & Floating Chrome Layout Metrics (`UI_DESIGN_SPEC.md` §3)

public enum BayaanLayoutMetrics {
    // Grouped Cards
    public static let groupedCardRadius: CGFloat = 24
    public static let groupedHorizontalMargin: CGFloat = 16
    public static let groupedHeaderGap: CGFloat = 8
    public static let groupedSectionGap: CGFloat = 22
    public static let groupedRowMinHeight: CGFloat = 56
    public static let groupedRowHorizontalPadding: CGFloat = 16
    public static let groupedRowVerticalPadding: CGFloat = 10
    public static let groupedRowGap: CGFloat = 16
    public static let groupedIconSize: CGFloat = 21
    public static let groupedChevronSize: CGFloat = 18

    // Panel Artwork Rows (`CollectionPanel`)
    public static let panelArtSize: CGFloat = 48
    public static let panelArtRadius: CGFloat = 8 // Concentric: 24 - 16 = 8
    public static let panelArtGap: CGFloat = 12
    public static let panelRowVerticalPadding: CGFloat = 8

    // Floating Tab Bar & Capsule Mini-Player
    public static let tabBarHeight: CGFloat = 55
    public static let tabBarHorizontalMargin: CGFloat = 10
    public static let tabBarIconSize: CGFloat = 22
    public static let miniPlayerHeight: CGFloat = 50
    public static let miniPlayerAvatarSize: CGFloat = 36
    public static let miniPlayerAvatarInset: CGFloat = 7 // Concentric: 25 - 7 = 18 = 36/2
    public static let miniPlayerGapAboveTabBar: CGFloat = 8

    // Tablet Breakpoints
    public static let tabletMinWidth: CGFloat = 600 // `TABLET_BREAKPOINT`, `utils/responsive.ts`
    public static let tabletLabelledRailMinWidth: CGFloat = 900

    // Full Player Floating Cards
    public static let playerCardRadius: CGFloat = 38
    public static let playerPillButtonSize: CGFloat = 44
    public static let playerCardHorizontalMargin: CGFloat = 16

    // Modal Sheet
    public static let sheetTopRadius: CGFloat = 20
    public static let sheetHandleWidth: CGFloat = 40
    public static let sheetHandleHeight: CGFloat = 2.5
}
