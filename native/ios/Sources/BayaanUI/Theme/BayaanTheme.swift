import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Deterministic sRGB Color Math (WCAG 2.1 + Theme Mixing)

/// Platform-independent sRGB color value for exact hex parsing, WCAG contrast, and mixing.
public struct BayaanRGBA: Hashable, Codable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = min(1.0, max(0.0, r))
        self.g = min(1.0, max(0.0, g))
        self.b = min(1.0, max(0.0, b))
        self.a = min(1.0, max(0.0, a))
    }

    public init(hex: String, alpha: Double = 1.0) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: Double
        var parsedAlpha = alpha
        switch cleaned.count {
        case 6:
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        case 8:
            r = Double((value >> 24) & 0xFF) / 255.0
            g = Double((value >> 16) & 0xFF) / 255.0
            b = Double((value >> 8) & 0xFF) / 255.0
            parsedAlpha = Double(value & 0xFF) / 255.0
        default:
            r = 0; g = 0; b = 0
        }
        self.init(r: r, g: g, b: b, a: parsedAlpha)
    }

    public var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    public var hexString: String {
        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    public func withAlpha(_ alpha: Double) -> BayaanRGBA {
        BayaanRGBA(r: r, g: g, b: b, a: alpha)
    }

    /// Linear interpolation toward `other` by `weight` in `0...1`.
    public func mixed(with other: BayaanRGBA, weight: Double) -> BayaanRGBA {
        let w = min(1.0, max(0.0, weight))
        return BayaanRGBA(
            r: r + (other.r - r) * w,
            g: g + (other.g - g) * w,
            b: b + (other.b - b) * w,
            a: a + (other.a - a) * w
        )
    }

    /// WCAG 2.1 relative luminance.
    public var relativeLuminance: Double {
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    /// WCAG 2.1 contrast ratio against `other` (`1.0...21.0`).
    public func contrastRatio(against other: BayaanRGBA) -> Double {
        let l1 = relativeLuminance
        let l2 = other.relativeLuminance
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Converts RGB -> HSL, shifts lightness/saturation, and converts back (used for dark Tajweed).
    public func adjustedHSL(saturationDelta: Double, lightnessDelta: Double) -> BayaanRGBA {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC
        var l = (maxC + minC) / 2.0
        var s = 0.0
        var h = 0.0
        if delta > 1e-6 {
            s = l > 0.5 ? delta / (2.0 - maxC - minC) : delta / (maxC + minC)
            if maxC == r {
                h = ((g - b) / delta) + (g < b ? 6.0 : 0.0)
            } else if maxC == g {
                h = ((b - r) / delta) + 2.0
            } else {
                h = ((r - g) / delta) + 4.0
            }
            h /= 6.0
        }
        s = min(1.0, max(0.0, s + saturationDelta))
        l = min(1.0, max(0.0, l + lightnessDelta))

        if s <= 1e-6 {
            return BayaanRGBA(r: l, g: l, b: l, a: a)
        }
        func hue2rgb(_ p: Double, _ q: Double, _ tInput: Double) -> Double {
            var t = tInput
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6.0 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6.0 }
            return p
        }
        let q = l < 0.5 ? l * (1.0 + s) : l + s - l * s
        let p = 2.0 * l - q
        return BayaanRGBA(
            r: hue2rgb(p, q, h + 1.0 / 3.0),
            g: hue2rgb(p, q, h),
            b: hue2rgb(p, q, h - 1.0 / 3.0),
            a: a
        )
    }

    /// Exact port of npm `color`'s `.darken(ratio)` (multiplies HSL lightness by `1 - ratio`).
    public func darkened(by ratio: Double) -> BayaanRGBA {
        scaledHSLLightness(multiplier: 1.0 - ratio)
    }

    /// Exact port of npm `color`'s `.lighten(ratio)` (multiplies HSL lightness by `1 + ratio`).
    public func lightened(by ratio: Double) -> BayaanRGBA {
        scaledHSLLightness(multiplier: 1.0 + ratio)
    }

    private func scaledHSLLightness(multiplier: Double) -> BayaanRGBA {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC
        var l = (maxC + minC) / 2.0
        var s = 0.0
        var h = 0.0
        if delta > 1e-6 {
            s = l > 0.5 ? delta / (2.0 - maxC - minC) : delta / (maxC + minC)
            if maxC == r {
                h = ((g - b) / delta) + (g < b ? 6.0 : 0.0)
            } else if maxC == g {
                h = ((b - r) / delta) + 2.0
            } else {
                h = ((r - g) / delta) + 4.0
            }
            h /= 6.0
        }
        l = min(1.0, max(0.0, l * multiplier))

        if s <= 1e-6 {
            return BayaanRGBA(r: l, g: l, b: l, a: a)
        }
        func hue2rgb(_ p: Double, _ q: Double, _ tInput: Double) -> Double {
            var t = tInput
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6.0 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6.0 }
            return p
        }
        let q = l < 0.5 ? l * (1.0 + s) : l + s - l * s
        let p = 2.0 * l - q
        return BayaanRGBA(
            r: hue2rgb(p, q, h + 1.0 / 3.0),
            g: hue2rgb(p, q, h),
            b: hue2rgb(p, q, h - 1.0 / 3.0),
            a: a
        )
    }
}

public extension Color {
    init(bayaanHex hex: String, alpha: Double = 1.0) {
        self = BayaanRGBA(hex: hex, alpha: alpha).color
    }
}

// MARK: - 14 Production Reading Themes (7 Light <-> 7 Dark Positional Pairs)

/// All 14 production Bayaan reading themes applied app-wide (`constants/readingThemes.ts`).
public enum BayaanReadingThemeID: String, CaseIterable, Codable, Sendable, Identifiable {
    // 7 Light themes
    case `default` = "default"
    case parchment = "parchment"
    case white = "white"
    case sage = "sage"
    case rose = "rose"
    case cool = "cool"
    case sand = "sand"

    // 7 Dark themes (paired positionally with the 7 light themes above)
    case darkDefault = "dark-default"
    case darkSepia = "dark-sepia"
    case oled = "oled"
    case darkSage = "dark-sage"
    case charcoal = "charcoal"
    case indigo = "indigo"
    case darkAmber = "dark-amber"

    public var id: String { rawValue }

    public var isDark: Bool {
        switch self {
        case .default, .parchment, .white, .sage, .rose, .cool, .sand:
            return false
        case .darkDefault, .darkSepia, .oled, .darkSage, .charcoal, .indigo, .darkAmber:
            return true
        }
    }

    public var displayName: String {
        switch self {
        case .default: return "Cream"
        case .parchment: return "Parchment"
        case .white: return "White"
        case .sage: return "Sage"
        case .rose: return "Rose"
        case .cool: return "Cool Gray"
        case .sand: return "Sand"
        case .darkDefault: return "Dark Navy"
        case .darkSepia: return "Dark Sepia"
        case .oled: return "True Black"
        case .darkSage: return "Dark Sage"
        case .charcoal: return "Charcoal"
        case .indigo: return "Indigo"
        case .darkAmber: return "Dark Amber"
        }
    }

    public static let lightThemes: [BayaanReadingThemeID] = [
        .default, .parchment, .white, .sage, .rose, .cool, .sand,
    ]

    public static let darkThemes: [BayaanReadingThemeID] = [
        .darkDefault, .darkSepia, .oled, .darkSage, .charcoal, .indigo, .darkAmber,
    ]

    /// Positional Light <-> Dark counterpart (`Cream <-> Navy`, `Parchment <-> Sepia`, ...).
    public var pairedCounterpart: BayaanReadingThemeID {
        switch self {
        case .default: return .darkDefault
        case .parchment: return .darkSepia
        case .white: return .oled
        case .sage: return .darkSage
        case .rose: return .charcoal
        case .cool: return .indigo
        case .sand: return .darkAmber
        case .darkDefault: return .default
        case .darkSepia: return .parchment
        case .oled: return .white
        case .darkSage: return .sage
        case .charcoal: return .rose
        case .indigo: return .cool
        case .darkAmber: return .sand
        }
    }

    public var paletteSpec: BayaanReadingThemeSpec {
        switch self {
        case .default:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#f4f3ec",
                backgroundSecondaryHex: "#edebe3",
                textHex: "#06151C",
                textSecondaryHex: "#052c39",
                cardHex: "#dcdeda"
            )
        case .darkDefault:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#050b10",
                backgroundSecondaryHex: "#06151C",
                textHex: "#ffffff",
                textSecondaryHex: "#B0B0B0",
                cardHex: "#050b10"
            )
        case .parchment:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#f5e6c8",
                backgroundSecondaryHex: "#eddcba",
                textHex: "#2c1810",
                textSecondaryHex: "#5a3a28",
                cardHex: "#e5d4b2"
            )
        case .darkSepia:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#140f0a",
                backgroundSecondaryHex: "#1c1610",
                textHex: "#d4c4a8",
                textSecondaryHex: "#8a7a60",
                cardHex: "#140f0a"
            )
        case .white:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#ffffff",
                backgroundSecondaryHex: "#f5f5f5",
                textHex: "#1a1a1a",
                textSecondaryHex: "#666666",
                cardHex: "#eeeeee"
            )
        case .oled:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#000000",
                backgroundSecondaryHex: "#0a0a0a",
                textHex: "#e8e8e8",
                textSecondaryHex: "#808080",
                cardHex: "#000000"
            )
        case .sage:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#e8ebe4",
                backgroundSecondaryHex: "#dfe3db",
                textHex: "#1c2b1e",
                textSecondaryHex: "#4a5c4e",
                cardHex: "#d5d9d0"
            )
        case .darkSage:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#141a16",
                backgroundSecondaryHex: "#1a221c",
                textHex: "#c0ccc2",
                textSecondaryHex: "#6e7e70",
                cardHex: "#141a16"
            )
        case .rose:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#f5ece8",
                backgroundSecondaryHex: "#ede2dd",
                textHex: "#241a18",
                textSecondaryHex: "#6b4f47",
                cardHex: "#e3d8d3"
            )
        case .charcoal:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#1a1a1a",
                backgroundSecondaryHex: "#222222",
                textHex: "#e0e0e0",
                textSecondaryHex: "#888888",
                cardHex: "#1a1a1a"
            )
        case .cool:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#eef0f2",
                backgroundSecondaryHex: "#e4e7ea",
                textHex: "#1a1d21",
                textSecondaryHex: "#5a5f66",
                cardHex: "#d9dce0"
            )
        case .indigo:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#0e0c18",
                backgroundSecondaryHex: "#141120",
                textHex: "#d8d4e8",
                textSecondaryHex: "#7a74a0",
                cardHex: "#0e0c18"
            )
        case .sand:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#f0d59a",
                backgroundSecondaryHex: "#e8c888",
                textHex: "#1a0800",
                textSecondaryHex: "#5c3418",
                cardHex: "#e0c07a"
            )
        case .darkAmber:
            return BayaanReadingThemeSpec(
                id: self,
                backgroundHex: "#150e04",
                backgroundSecondaryHex: "#1e1508",
                textHex: "#e8d4a8",
                textSecondaryHex: "#8a6e48",
                cardHex: "#150e04"
            )
        }
    }
    /// Resolves this theme's canonical specification directly from Rust `engine.readingThemeDefinitions()`.
    public func paletteSpec(from engine: any BayaanEngineProtocol) -> BayaanReadingThemeSpec {
        if let def = engine.readingThemeDefinitions().first(where: { $0.id == rawValue }) {
            return BayaanReadingThemeSpec(definition: def)
        }
        return paletteSpec
    }

    /// Resolves the 7 canonical light theme IDs directly from Rust.
    public static func lightThemes(from engine: any BayaanEngineProtocol) -> [BayaanReadingThemeID] {
        let mapped = BayaanReadingTheme.lightDefinitions(from: engine).compactMap {
            BayaanReadingThemeID(rawValue: $0.id)
        }
        return mapped.isEmpty ? lightThemes : mapped
    }

    /// Resolves the 7 canonical dark theme IDs directly from Rust.
    public static func darkThemes(from engine: any BayaanEngineProtocol) -> [BayaanReadingThemeID] {
        let mapped = BayaanReadingTheme.darkDefinitions(from: engine).compactMap {
            BayaanReadingThemeID(rawValue: $0.id)
        }
        return mapped.isEmpty ? darkThemes : mapped
    }

    /// Resolves this theme's paired Light <-> Dark counterpart via Rust's single source of truth.
    public func paired(using engine: any BayaanEngineProtocol) -> BayaanReadingThemeID {
        if let pairedId = engine.pairedReadingThemeId(id: rawValue),
           let mapped = BayaanReadingThemeID(rawValue: pairedId)
        {
            return mapped
        }
        return pairedCounterpart
    }

    /// Switches this theme to `targetMode` using Rust's canonical positional pairing rule.
    public func switchedMode(
        to targetMode: ReadingThemeMode,
        using engine: any BayaanEngineProtocol
    ) -> BayaanReadingThemeID {
        let switched = engine.switchReadingThemeMode(currentId: rawValue, targetMode: targetMode)
        return BayaanReadingThemeID(rawValue: switched.id) ?? (targetMode == .dark ? .darkDefault : .default)
    }

    /// Resolves the localized display name for this theme from Rust `bayaan-i18n`.
    public func localizedDisplayName(using engine: any BayaanEngineProtocol) -> String {
        if let canonical = BayaanReadingTheme(rawValue: rawValue) {
            return canonical.localizedDisplayName(using: engine)
        }
        return engine.readingThemeEnglishLabel(id: rawValue) ?? displayName
    }
}

public struct BayaanReadingThemeSpec: Hashable, Sendable {
    public let id: BayaanReadingThemeID
    public let backgroundHex: String
    public let backgroundSecondaryHex: String
    public let textHex: String
    public let textSecondaryHex: String
    public let cardHex: String

    public init(
        id: BayaanReadingThemeID,
        backgroundHex: String,
        backgroundSecondaryHex: String,
        textHex: String,
        textSecondaryHex: String,
        cardHex: String
    ) {
        self.id = id
        self.backgroundHex = backgroundHex
        self.backgroundSecondaryHex = backgroundSecondaryHex
        self.textHex = textHex
        self.textSecondaryHex = textSecondaryHex
        self.cardHex = cardHex
    }

    /// Constructs a `BayaanReadingThemeSpec` directly from Rust's canonical `ReadingThemeDefinition`.
    public init(definition: ReadingThemeDefinition) {
        self.id = BayaanReadingThemeID(rawValue: definition.id) ?? (definition.isDark ? .darkDefault : .default)
        self.backgroundHex = definition.backgroundHex
        self.backgroundSecondaryHex = definition.backgroundSecondaryHex
        self.textHex = definition.textHex
        self.textSecondaryHex = definition.textSecondaryHex
        self.cardHex = definition.cardHex
    }

    public var isDark: Bool { id.isDark }
    public var backgroundRGBA: BayaanRGBA { BayaanRGBA(hex: backgroundHex) }
    public var backgroundSecondaryRGBA: BayaanRGBA { BayaanRGBA(hex: backgroundSecondaryHex) }
    public var textRGBA: BayaanRGBA { BayaanRGBA(hex: textHex) }
    public var textSecondaryRGBA: BayaanRGBA { BayaanRGBA(hex: textSecondaryHex) }
    public var cardRGBA: BayaanRGBA { BayaanRGBA(hex: cardHex) }
}

// MARK: - 18 Primary Accent Colors (`styles/colorSchemes.ts`)

/// All 18 user-selectable primary accents (`Blue` `#2196F3` default matching `store/themeStore.ts:71`).
public enum BayaanPrimaryAccent: String, CaseIterable, Codable, Sendable, Identifiable {
    case blue = "Blue"
    case green = "Green"
    case red = "Red"
    case orange = "Orange"
    case purple = "Purple"
    case deepBlue = "DeepBlue"
    case teal = "Teal"
    case cyan = "Cyan"
    case indigo = "Indigo"
    case deepOrange = "DeepOrange"
    case rose = "Rose"
    case amber = "Amber"
    case brown = "Brown"
    case pink = "Pink"
    case lime = "Lime"
    case deepPurple = "DeepPurple"
    case slate = "Slate"
    case steel = "Steel"

    public var id: String { rawValue }
    public static let `default`: BayaanPrimaryAccent = .blue

    public var hex: String {
        switch self {
        case .blue: return "#2196F3"
        case .green: return "#4CAF50"
        case .red: return "#F44336"
        case .orange: return "#FF9800"
        case .purple: return "#673AB7"
        case .deepBlue: return "#1565C0"
        case .teal: return "#009688"
        case .cyan: return "#00BCD4"
        case .indigo: return "#3F51B5"
        case .deepOrange: return "#FF5722"
        case .rose: return "#E91E63"
        case .amber: return "#FFC107"
        case .brown: return "#795548"
        case .pink: return "#FF4081"
        case .lime: return "#CDDC39"
        case .deepPurple: return "#7E57C2"
        case .slate: return "#607D8B"
        case .steel: return "#455A64"
        }
    }

    public var rgba: BayaanRGBA { BayaanRGBA(hex: hex) }
    public var color: Color { rgba.color }
}

// MARK: - Complete App-Wide Theme Model

/// Complete resolved Bayaan 4.0 theme combining one of 14 Reading Themes + one of 18 Primary Accents.
public struct BayaanTheme: Hashable, Sendable {
    public static let textContrastMinimum: Double = 4.5
    public static let iconContrastMinimum: Double = 3.0
    public static let accentSteps: Int = 20

    public let readingThemeID: BayaanReadingThemeID
    public let primaryAccent: BayaanPrimaryAccent
    /// Whether the core colours are those of the chosen reading theme instead of the app's own.
    public private(set) var usesReadingSurface = false

    public var isDarkMode: Bool { readingThemeID.isDark }
    /// Selected Mushaf Reading Theme surface palette (scoped strictly to Mushaf canvas & preview card).
    public var spec: BayaanReadingThemeSpec { readingThemeID.paletteSpec }
    /// Canonical app chrome palette (`styles/colorSchemes.ts`: Light `#f4f3ec` / Dark `#050b10`).
    /// Never tinted by Parchment/Sage/Rose/Sepia/OLED so app chrome stays decoupled from Mushaf paper (`M8-02`).
    public var chromeSpec: BayaanReadingThemeSpec {
        if usesReadingSurface { return spec }
        return isDarkMode ? BayaanReadingThemeID.darkDefault.paletteSpec : BayaanReadingThemeID.default.paletteSpec
    }

    public init(
        readingThemeID: BayaanReadingThemeID = .default,
        primaryAccent: BayaanPrimaryAccent = .default
    ) {
        self.readingThemeID = readingThemeID
        self.primaryAccent = primaryAccent
    }

    /// The palette of the chosen reading theme, for the verses and the queue in the player.
    public var readingSurface: BayaanTheme {
        var surface = self
        surface.usesReadingSurface = true
        return surface
    }

    // Core App-Chrome RGBA Tokens (1:1 `styles/colorSchemes.ts` — Light `#f4f3ec` / Dark `#050b10`)
    public var backgroundRGBA: BayaanRGBA { chromeSpec.backgroundRGBA }
    public var backgroundSecondaryRGBA: BayaanRGBA { chromeSpec.backgroundSecondaryRGBA }
    public var textRGBA: BayaanRGBA { chromeSpec.textRGBA }
    public var textSecondaryRGBA: BayaanRGBA { chromeSpec.textSecondaryRGBA }
    public var textTertiaryRGBA: BayaanRGBA {
        BayaanRGBA(hex: isDarkMode ? "#888888" : "#48646b")
    }
    public var secondaryAccentRGBA: BayaanRGBA {
        BayaanRGBA(hex: isDarkMode ? "#00623a" : "#5645a1")
    }
    public var tertiaryRGBA: BayaanRGBA {
        BayaanRGBA(hex: isDarkMode ? "#ba5b37" : "#5645a1")
    }
    public var neutralSecondaryRGBA: BayaanRGBA {
        BayaanRGBA(hex: isDarkMode ? "#1c1a1e" : "#f0f0f0")
    }
    public var lightNeutralRGBA: BayaanRGBA {
        BayaanRGBA(hex: isDarkMode ? "#242326" : "#f4f4f4")
    }
    public var cardRGBA: BayaanRGBA { chromeSpec.cardRGBA }
    public var borderRGBA: BayaanRGBA {
        BayaanRGBA(hex: isDarkMode ? "#332f38" : "#a4a4a4")
    }
    public var errorRGBA: BayaanRGBA {
        BayaanRGBA(hex: isDarkMode ? "#EF4444" : "#DC2626")
    }
    public var primaryRGBA: BayaanRGBA { primaryAccent.rgba }

    // Surface Tokens (`UI_DESIGN_SPEC.md` §3)
    public var groupedCardRGBA: BayaanRGBA {
        isDarkMode
            ? BayaanRGBA(r: 1.0, g: 1.0, b: 1.0, a: 0.07)
            : BayaanRGBA(hex: "#ffffff")
    }

    public var groupedSeparatorRGBA: BayaanRGBA {
        textRGBA.withAlpha(0.14)
    }

    /// Floating pill background (`BottomTabBar` & `MiniPlayerView`): `#ffffff` light, `background.mix(#ffffff, 0.08)` dark.
    public var floatingPillRGBA: BayaanRGBA {
        isDarkMode
            ? backgroundRGBA.mixed(with: BayaanRGBA(hex: "#ffffff"), weight: 0.08)
            : BayaanRGBA(hex: "#ffffff")
    }

    // SwiftUI Colors
    public var background: Color { backgroundRGBA.color }
    public var backgroundSecondary: Color { backgroundSecondaryRGBA.color }
    public var text: Color { textRGBA.color }
    public var textSecondary: Color { textSecondaryRGBA.color }
    public var textTertiary: Color { textTertiaryRGBA.color }
    public var accent: Color { secondaryAccentRGBA.color }
    public var tertiary: Color { tertiaryRGBA.color }
    public var card: Color { cardRGBA.color }
    public var border: Color { borderRGBA.color }
    public var error: Color { errorRGBA.color }
    public var primary: Color { primaryRGBA.color }
    public var groupedCardColor: Color { groupedCardRGBA.color }
    public var groupedSeparatorColor: Color { groupedSeparatorRGBA.color }
    public var floatingPillColor: Color { floatingPillRGBA.color }

    /// Secondary text opacity used on panels/cards (`homeKit.tsx`).
    public var panelSecondaryText: Color {
        textRGBA.withAlpha(isDarkMode ? 0.60 : 0.55).color
    }

    /// Opaque color produced by layering `color` at `alpha` over `backgroundRGBA` (`utils/themeUtils.ts`).
    public func overBackground(_ color: BayaanRGBA, alpha: Double) -> BayaanRGBA {
        backgroundRGBA.mixed(with: color, weight: alpha)
    }

    /// WCAG contrast-checked accent (`utils/themeUtils.ts` `readableAccent`).
    /// Steps `primary` toward `text` in increments of `1/20` until `contrast` passes on every background.
    public func readableAccentRGBA(
        backgrounds: [BayaanRGBA]? = nil,
        contrast: Double = BayaanTheme.textContrastMinimum
    ) -> BayaanRGBA {
        let grounds = backgrounds ?? [backgroundRGBA]
        let reads: (BayaanRGBA) -> Bool = { candidate in
            grounds.allSatisfy { candidate.contrastRatio(against: $0) >= contrast }
        }
        if reads(primaryRGBA) { return primaryRGBA }
        for step in 1..<Self.accentSteps {
            let mixed = primaryRGBA.mixed(with: textRGBA, weight: Double(step) / Double(Self.accentSteps))
            if reads(mixed) { return mixed }
        }
        return textRGBA
    }

    public func readableAccent(
        backgrounds: [BayaanRGBA]? = nil,
        contrast: Double = BayaanTheme.textContrastMinimum
    ) -> Color {
        readableAccentRGBA(backgrounds: backgrounds, contrast: contrast).color
    }

    public func readableAccentForIcon(backgrounds: [BayaanRGBA]? = nil) -> Color {
        readableAccent(backgrounds: backgrounds, contrast: Self.iconContrastMinimum)
    }

    /// WCAG AA (`>= 4.5:1`) foreground ink guaranteed readable over a solid `primary` CTA fill
    /// across all 18 selectable accent colors (including Amber, Lime, Cyan, Blue, and Rose).
    public var onPrimaryRGBA: BayaanRGBA {
        let white = BayaanRGBA(r: 1.0, g: 1.0, b: 1.0)
        if white.contrastRatio(against: primaryRGBA) >= Self.textContrastMinimum {
            return white
        }
        let darkInk = BayaanRGBA(hex: "#06151C")
        if darkInk.contrastRatio(against: primaryRGBA) >= Self.textContrastMinimum {
            return darkInk
        }
        let pureBlack = BayaanRGBA(r: 0.0, g: 0.0, b: 0.0)
        return pureBlack.contrastRatio(against: primaryRGBA) >= white.contrastRatio(against: primaryRGBA)
            ? pureBlack
            : white
    }

    public var onPrimary: Color {
        onPrimaryRGBA.color
    }
}

// MARK: - Legacy Compatibility Wrapper (`BayaanThemeMode` + `BayaanPalette`)

/// Legacy 4-case theme mode kept compatible with existing Mushaf/Settings views while mapping directly onto the 14 Reading Themes.
public enum BayaanThemeMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case light
    case dark
    case sepia
    case parchment

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .sepia: return "Sepia"
        case .parchment: return "Parchment"
        }
    }

    public var readingThemeID: BayaanReadingThemeID {
        switch self {
        case .light: return .default
        case .dark: return .darkDefault
        case .sepia: return .darkSepia
        case .parchment: return .parchment
        }
    }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .dark, .sepia: return .dark
        case .light, .parchment: return .light
        }
    }
}

/// Complete semantic color palette for Bayaan 4.0 SwiftUI views.
public struct BayaanPalette: Sendable {
    public let background: Color
    public let surface: Color
    public let mushafPaper: Color
    public let primaryAccent: Color
    public let goldAccent: Color
    public let primaryText: Color
    public let secondaryText: Color
    public let mushafInk: Color
    public let activeVerseHighlight: Color
    public let divider: Color

    public init(
        background: Color,
        surface: Color,
        mushafPaper: Color,
        primaryAccent: Color,
        goldAccent: Color,
        primaryText: Color,
        secondaryText: Color,
        mushafInk: Color,
        activeVerseHighlight: Color,
        divider: Color
    ) {
        self.background = background
        self.surface = surface
        self.mushafPaper = mushafPaper
        self.primaryAccent = primaryAccent
        self.goldAccent = goldAccent
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.mushafInk = mushafInk
        self.activeVerseHighlight = activeVerseHighlight
        self.divider = divider
    }

    public static func palette(from theme: BayaanTheme) -> BayaanPalette {
        let readable = theme.readableAccentRGBA()
        let allahGold = BayaanAllahHighlightPalette.gold.color(isDark: theme.isDarkMode)
        return BayaanPalette(
            background: theme.background,
            surface: theme.groupedCardColor,
            mushafPaper: theme.background,
            primaryAccent: readable.color,
            goldAccent: allahGold,
            primaryText: theme.text,
            secondaryText: theme.textSecondary,
            mushafInk: theme.text,
            activeVerseHighlight: readable.withAlpha(theme.isDarkMode ? 0.22 : 0.14).color,
            divider: theme.groupedSeparatorColor
        )
    }

    public static func palette(for mode: BayaanThemeMode) -> BayaanPalette {
        palette(from: BayaanTheme(readingThemeID: mode.readingThemeID))
    }
}

// MARK: - True OS Appearance Tracking (`M8-B4`: Immune to `.preferredColorScheme` Override)

/// Tracks the real OS Light/Dark appearance mode independently of any app `.preferredColorScheme(...)`
/// override so switching Dark -> Auto/System ALWAYS restores true OS appearance and live-tracks
/// Control Center Light/Dark changes (`M8-B4`).
@MainActor
@Observable
public final class BayaanAppearanceController {
    public static let shared = BayaanAppearanceController()

    public var appearanceMode: BayaanAppearanceSegment = .system
    public private(set) var systemIsDark: Bool

    private var systemChangeHandlers: [UUID: @MainActor (Bool) -> Void] = [:]

    private init() {
        self.systemIsDark = Self.readHardwareSystemIsDark()
    }

    /// Reads the un-overridden OS interface style directly from the active `UIScreen` trait collection
    /// (unaffected by `UIHostingController.overrideUserInterfaceStyle` / `.preferredColorScheme`).
    /// Strictly side-effect free so it is safe to call inside SwiftUI `View.body`.
    public func currentSystemIsDark() -> Bool {
        #if os(iOS)
        return Self.readHardwareSystemIsDark()
        #else
        return systemIsDark
        #endif
    }

    /// Updates observed OS dark state when SwiftUI reports an un-overridden `colorScheme` change
    /// or foreground resume detects a Control Center Light/Dark toggle.
    public func notifySystemAppearanceChanged(isDark: Bool) {
        guard systemIsDark != isDark else { return }
        systemIsDark = isDark
        for handler in systemChangeHandlers.values {
            handler(isDark)
        }
    }

    @discardableResult
    public func registerSystemAppearanceObserver(
        _ handler: @escaping @MainActor (Bool) -> Void
    ) -> UUID {
        let token = UUID()
        systemChangeHandlers[token] = handler
        return token
    }

    public func unregisterSystemAppearanceObserver(_ token: UUID) {
        systemChangeHandlers.removeValue(forKey: token)
    }

    public static func readHardwareSystemIsDark() -> Bool {
        #if os(iOS)
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        {
            return scene.screen.traitCollection.userInterfaceStyle == .dark
        }
        return UIScreen.main.traitCollection.userInterfaceStyle == .dark
        #else
        return false
        #endif
    }
}

// MARK: - SwiftUI Environment Integration

private struct BayaanThemeKey: EnvironmentKey {
    static let defaultValue: BayaanTheme = BayaanTheme()
}

private struct BayaanPaletteKey: EnvironmentKey {
    static let defaultValue: BayaanPalette = BayaanPalette.palette(from: BayaanTheme())
}

private struct BayaanSystemColorSchemeKey: EnvironmentKey {
    static let defaultValue: ColorScheme = .light
}

public extension EnvironmentValues {
    var bayaanTheme: BayaanTheme {
        get { self[BayaanThemeKey.self] }
        set { self[BayaanThemeKey.self] = newValue }
    }

    var bayaanPalette: BayaanPalette {
        get { self[BayaanPaletteKey.self] }
        set { self[BayaanPaletteKey.self] = newValue }
    }

    /// True un-overridden OS `ColorScheme` propagated beneath `BayaanThemeModifier`.
    var bayaanSystemColorScheme: ColorScheme {
        get { self[BayaanSystemColorSchemeKey.self] }
        set { self[BayaanSystemColorSchemeKey.self] = newValue }
    }
}

/// Applies Bayaan 4.0's active theme, accent, color scheme, and RTL/LTR layout direction app-wide.
///
/// Honors `.system` by unconditionally passing `.preferredColorScheme(nil)` so iOS Light/Dark
/// Control Center and scheduled transitions always propagate live through `@Environment(\.colorScheme)`
/// without pinning `.light` or `.dark` (`M8-B4`, `M8-R2-B1`).
public struct BayaanThemeModifier: ViewModifier {
    @Environment(\.colorScheme) private var inheritedColorScheme
    public let theme: BayaanTheme
    public let language: LanguageCode
    public let appearanceModeOverride: BayaanAppearanceSegment?

    public init(
        theme: BayaanTheme,
        language: LanguageCode,
        appearanceMode: BayaanAppearanceSegment? = nil
    ) {
        self.theme = theme
        self.language = language
        self.appearanceModeOverride = appearanceMode
    }

    public init(themeMode: BayaanThemeMode, language: LanguageCode) {
        self.theme = BayaanTheme(readingThemeID: themeMode.readingThemeID)
        self.language = language
        self.appearanceModeOverride = nil
    }

    /// Maps the effective `BayaanAppearanceSegment` to SwiftUI's `.preferredColorScheme(_:)`.
    /// Strictly returns `nil` for `.system` so OS appearance transitions always propagate live (`M8-R2-B1`).
    public static func preferredColorScheme(for mode: BayaanAppearanceSegment) -> ColorScheme? {
        switch mode {
        case .light:
            return .light
        case .dark:
            return .dark
        case .system:
            return nil
        }
    }

    public func body(content: Content) -> some View {
        let controller = BayaanAppearanceController.shared
        let effectiveMode = appearanceModeOverride ?? controller.appearanceMode
        let osIsDark = controller.currentSystemIsDark()
        let resolvedSystemScheme: ColorScheme = osIsDark ? .dark : .light
        let preferredScheme = Self.preferredColorScheme(for: effectiveMode)

        let palette = BayaanPalette.palette(from: theme)
        content
            .environment(\.bayaanTheme, theme)
            .environment(\.bayaanPalette, palette)
            .environment(\.bayaanSystemColorScheme, resolvedSystemScheme)
            .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
            .tint(theme.readableAccent())
            .preferredColorScheme(preferredScheme)
            .onChange(of: inheritedColorScheme) { _, nextScheme in
                if effectiveMode == .system && preferredScheme == nil {
                    controller.notifySystemAppearanceChanged(isDark: nextScheme == .dark)
                }
            }
            #if os(iOS)
            .onAppear {
                let freshIsDark = BayaanAppearanceController.readHardwareSystemIsDark()
                controller.notifySystemAppearanceChanged(isDark: freshIsDark)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                let freshIsDark = BayaanAppearanceController.readHardwareSystemIsDark()
                controller.notifySystemAppearanceChanged(isDark: freshIsDark)
            }
            #endif
    }
}

public extension View {
    func bayaanTheme(
        readingTheme: BayaanReadingThemeID,
        accent: BayaanPrimaryAccent = .default,
        language: LanguageCode = .en,
        appearanceMode: BayaanAppearanceSegment? = nil
    ) -> some View {
        modifier(
            BayaanThemeModifier(
                theme: BayaanTheme(readingThemeID: readingTheme, primaryAccent: accent),
                language: language,
                appearanceMode: appearanceMode
            )
        )
    }

    func bayaanTheme(mode: BayaanThemeMode, language: LanguageCode) -> some View {
        modifier(BayaanThemeModifier(themeMode: mode, language: language))
    }
}
