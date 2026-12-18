import Foundation

/// Appearance mode for a canonical Bayaan reading theme (mirrors Rust `ReadingThemeMode`).
public enum ReadingThemeMode: String, CaseIterable, Codable, Sendable {
    case light
    case dark
}

/// Complete canonical reading theme specification populated directly from Rust
/// (`BayaanEngine.readingThemeDefinitions()` — 7 light + 7 dark themes).
public struct ReadingThemeDefinition: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let nameKey: String
    public let mode: ReadingThemeMode
    public let isDark: Bool
    public let pairedThemeId: String
    public let backgroundHex: String
    public let backgroundSecondaryHex: String
    public let textHex: String
    public let textSecondaryHex: String
    public let cardHex: String
    public let accentHex: String
    public let highlightTintHex: String
    public let bookmarkTintHex: String
    public let backgroundArgb: UInt32
    public let backgroundSecondaryArgb: UInt32
    public let textArgb: UInt32
    public let textSecondaryArgb: UInt32
    public let cardArgb: UInt32
    public let accentArgb: UInt32
    public let highlightTintArgb: UInt32

    public init(
        id: String,
        name: String,
        nameKey: String,
        mode: ReadingThemeMode,
        isDark: Bool,
        pairedThemeId: String,
        backgroundHex: String,
        backgroundSecondaryHex: String,
        textHex: String,
        textSecondaryHex: String,
        cardHex: String,
        accentHex: String,
        highlightTintHex: String,
        bookmarkTintHex: String,
        backgroundArgb: UInt32,
        backgroundSecondaryArgb: UInt32,
        textArgb: UInt32,
        textSecondaryArgb: UInt32,
        cardArgb: UInt32,
        accentArgb: UInt32,
        highlightTintArgb: UInt32
    ) {
        self.id = id
        self.name = name
        self.nameKey = nameKey
        self.mode = mode
        self.isDark = isDark
        self.pairedThemeId = pairedThemeId
        self.backgroundHex = backgroundHex
        self.backgroundSecondaryHex = backgroundSecondaryHex
        self.textHex = textHex
        self.textSecondaryHex = textSecondaryHex
        self.cardHex = cardHex
        self.accentHex = accentHex
        self.highlightTintHex = highlightTintHex
        self.bookmarkTintHex = bookmarkTintHex
        self.backgroundArgb = backgroundArgb
        self.backgroundSecondaryArgb = backgroundSecondaryArgb
        self.textArgb = textArgb
        self.textSecondaryArgb = textSecondaryArgb
        self.cardArgb = cardArgb
        self.accentArgb = accentArgb
        self.highlightTintArgb = highlightTintArgb
    }

    /// Packed 24-bit RGB (`0xRRGGBB`) derived from `backgroundArgb`.
    public var backgroundRGB: UInt32 { backgroundArgb & 0x00FF_FFFF }

    /// Packed 24-bit RGB (`0xRRGGBB`) derived from `textArgb`.
    public var textRGB: UInt32 { textArgb & 0x00FF_FFFF }

    /// Packed 24-bit RGB (`0xRRGGBB`) derived from `accentArgb`.
    public var accentRGB: UInt32 { accentArgb & 0x00FF_FFFF }
}

/// Canonical identifier for all 14 `origin/develop` Reading Themes (7 Light <-> 7 Dark pairs).
///
/// Colors, localized names, and surface palettes are populated from Rust via
/// `engine.readingThemeDefinitions()` / `BayaanReadingTheme.definition(from:)`.
public enum BayaanReadingTheme: String, CaseIterable, Codable, Sendable, Identifiable {
    case cream = "default"
    case navy = "dark-default"
    case parchment = "parchment"
    case darkSepia = "dark-sepia"
    case white = "white"
    case oled = "oled"
    case sage = "sage"
    case darkSage = "dark-sage"
    case rose = "rose"
    case charcoal = "charcoal"
    case cool = "cool"
    case indigo = "indigo"
    case sand = "sand"
    case darkAmber = "dark-amber"

    public var id: String { rawValue }

    /// All 7 canonical light themes in `origin/develop` picker order.
    public static let lightThemes: [BayaanReadingTheme] = [
        .cream, .parchment, .white, .sage, .rose, .cool, .sand,
    ]

    /// All 7 canonical dark themes in `origin/develop` positional pair order.
    public static let darkThemes: [BayaanReadingTheme] = [
        .navy, .darkSepia, .oled, .darkSage, .charcoal, .indigo, .darkAmber,
    ]

    public var isDark: Bool {
        switch self {
        case .navy, .darkSepia, .oled, .darkSage, .charcoal, .indigo, .darkAmber:
            return true
        case .cream, .parchment, .white, .sage, .rose, .cool, .sand:
            return false
        }
    }

    public var mode: ReadingThemeMode {
        isDark ? .dark : .light
    }

    /// Positional light/dark counterpart (`default` <-> `dark-default`, etc.).
    public var pairedCounterpart: BayaanReadingTheme {
        switch self {
        case .cream: return .navy
        case .navy: return .cream
        case .parchment: return .darkSepia
        case .darkSepia: return .parchment
        case .white: return .oled
        case .oled: return .white
        case .sage: return .darkSage
        case .darkSage: return .sage
        case .rose: return .charcoal
        case .charcoal: return .rose
        case .cool: return .indigo
        case .indigo: return .cool
        case .sand: return .darkAmber
        case .darkAmber: return .sand
        }
    }

    /// Resolves this theme's complete canonical definition from Rust's 14-theme registry.
    public func definition(from engine: any BayaanEngineProtocol) -> ReadingThemeDefinition? {
        engine.readingThemeDefinitions().first(where: { $0.id == rawValue })
    }

    /// Resolves this theme's complete canonical definition from a pre-fetched Rust definition list.
    public func definition(in definitions: [ReadingThemeDefinition]) -> ReadingThemeDefinition? {
        definitions.first(where: { $0.id == rawValue })
    }

    /// Resolves the 7 canonical light reading theme definitions directly from Rust.
    public static func lightDefinitions(from engine: any BayaanEngineProtocol) -> [ReadingThemeDefinition] {
        engine.readingThemeDefinitions().filter { !$0.isDark }
    }

    /// Resolves the 7 canonical dark reading theme definitions directly from Rust.
    public static func darkDefinitions(from engine: any BayaanEngineProtocol) -> [ReadingThemeDefinition] {
        engine.readingThemeDefinitions().filter { $0.isDark }
    }

    /// Resolves this theme's paired light/dark counterpart via Rust's single source of truth.
    public func paired(using engine: any BayaanEngineProtocol) -> BayaanReadingTheme {
        guard let pairedId = engine.pairedReadingThemeId(id: rawValue),
              let mapped = BayaanReadingTheme(rawValue: pairedId)
        else {
            return pairedCounterpart
        }
        return mapped
    }

    /// Switches this theme to `targetMode` using Rust's canonical positional pairing rule.
    public func switchedMode(
        to targetMode: ReadingThemeMode,
        using engine: any BayaanEngineProtocol
    ) -> BayaanReadingTheme {
        let def = engine.switchReadingThemeMode(currentId: rawValue, targetMode: targetMode)
        return BayaanReadingTheme(rawValue: def.id) ?? (targetMode == .dark ? .navy : .cream)
    }

    /// Resolves the localized display name for this theme from Rust `bayaan-i18n`, falling back
    /// to Rust's canonical English label (`en/content.json::readingThemes.*`).
    public func localizedDisplayName(using engine: any BayaanEngineProtocol) -> String {
        if let def = definition(from: engine) {
            let localized = engine.translate(def.nameKey)
            if !localized.isEmpty && localized != def.nameKey {
                return localized
            }
            return def.name
        }
        return engine.readingThemeEnglishLabel(id: rawValue) ?? displayName
    }

    /// English fallback display label aligned 1:1 with Rust `en/content.json::readingThemes.*`.
    public var displayName: String {
        switch self {
        case .cream: return "Cream"
        case .navy: return "Dark Navy"
        case .parchment: return "Parchment"
        case .darkSepia: return "Dark Sepia"
        case .white: return "White"
        case .oled: return "True Black"
        case .sage: return "Sage"
        case .darkSage: return "Dark Sage"
        case .rose: return "Rose"
        case .charcoal: return "Charcoal"
        case .cool: return "Cool Gray"
        case .indigo: return "Indigo"
        case .sand: return "Sand"
        case .darkAmber: return "Dark Amber"
        }
    }
}

/// All 18 User-Selectable Primary Accent Colors (`docs/UI_DESIGN_SPEC.md §1.2`).
public enum BayaanAccentColor: String, CaseIterable, Codable, Sendable, Identifiable {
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

    public var hex: UInt32 {
        switch self {
        case .blue: return 0x2196F3
        case .green: return 0x4CAF50
        case .red: return 0xF44336
        case .orange: return 0xFF9800
        case .purple: return 0x673AB7
        case .deepBlue: return 0x1565C0
        case .teal: return 0x009688
        case .cyan: return 0x00BCD4
        case .indigo: return 0x3F51B5
        case .deepOrange: return 0xFF5722
        case .rose: return 0xE91E63
        case .amber: return 0xFFC107
        case .brown: return 0x795548
        case .pink: return 0xFF4081
        case .lime: return 0xCDDC39
        case .deepPurple: return 0x7E57C2
        case .slate: return 0x607D8B
        case .steel: return 0x455A64
        }
    }
}

/// Allah/Rabb name highlight style mirroring Rust `Option<AllahNameHighlightColor>`.
public enum AllahHighlightStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case gold
    case emerald
    case blue
    case rose

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "Off"
        case .gold: return "Gold"
        case .emerald: return "Emerald"
        case .blue: return "Blue"
        case .rose: return "Rose"
        }
    }
}
