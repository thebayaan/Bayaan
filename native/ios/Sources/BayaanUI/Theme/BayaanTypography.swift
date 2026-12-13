import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Responsive Scaling (`utils/scale.ts` 1:1)

/// Exact Swift port of `origin/develop/utils/scale.ts` (`scale`, `verticalScale`, `moderateScale`)
/// using the same 350x680 guideline base and 430x932 tablet cap.
@MainActor
public enum BayaanScale {
    public nonisolated static let guidelineBaseWidth: CGFloat = 350
    public nonisolated static let guidelineBaseHeight: CGFloat = 680
    public nonisolated static let phoneCapWidth: CGFloat = 430
    public nonisolated static let phoneCapHeight: CGFloat = 932

    public static var isTablet: Bool {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
    }

    private static var screenSize: CGSize {
        #if os(iOS)
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        {
            let size = scene.screen.bounds.size
            if size.width > 0 && size.height > 0 { return size }
        }
        return UIScreen.main.bounds.size
        #else
        return CGSize(width: 393, height: 852)
        #endif
    }

    private static var shortDimension: CGFloat {
        let size = screenSize
        let shortSide = min(size.width, size.height)
        return isTablet ? min(shortSide, phoneCapWidth) : shortSide
    }

    private static var longDimension: CGFloat {
        let size = screenSize
        let longSide = max(size.width, size.height)
        return isTablet ? min(longSide, phoneCapHeight) : longSide
    }

    public static func s(_ size: CGFloat) -> CGFloat {
        (shortDimension / guidelineBaseWidth) * size
    }

    public static func vs(_ size: CGFloat) -> CGFloat {
        (longDimension / guidelineBaseHeight) * size
    }

    public static func ms(_ size: CGFloat, factor: CGFloat = 0.5) -> CGFloat {
        size + (s(size) - size) * factor
    }

    public nonisolated static func ms(_ size: CGFloat, shortSide: CGFloat, factor: CGFloat = 0.5) -> CGFloat {
        let scaled = (shortSide / guidelineBaseWidth) * size
        return size + (scaled - size) * factor
    }
}

// MARK: - 20-Language Script & Font Registry (`UI_DESIGN_SPEC.md` §2)

/// Writing script classification for font selection and letter-spacing guardrails.
public enum BayaanWritingScript: String, CaseIterable, Codable, Sendable {
    case latn = "Latn"
    case arab = "Arab"
    case cyrl = "Cyrl"
    case beng = "Beng"
    case deva = "Deva"
    case mlym = "Mlym"
    case taml = "Taml"
    case thaa = "Thaa"

    /// Scripts that MUST ALWAYS receive `0pt` tracking (`NO_LETTER_SPACING_SCRIPTS`).
    public static let noLetterSpacingScripts: Set<BayaanWritingScript> = [
        .arab, .beng, .deva, .taml, .mlym, .thaa,
    ]

    public var allowsLetterSpacing: Bool {
        !Self.noLetterSpacingScripts.contains(self)
    }
}

public enum BayaanFontFamilyKind: String, Codable, Sendable {
    case manrope
    case plexSansArabic
    case system
}

public struct BayaanLanguageTypographySpec: Hashable, Sendable {
    public let code: LanguageCode
    public let script: BayaanWritingScript
    public let uiFont: BayaanFontFamilyKind
    public let allowsLetterSpacing: Bool
    public let understandsArabic: Bool

    public init(
        code: LanguageCode,
        script: BayaanWritingScript,
        uiFont: BayaanFontFamilyKind,
        understandsArabic: Bool = false
    ) {
        self.code = code
        self.script = script
        self.uiFont = uiFont
        self.allowsLetterSpacing = script.allowsLetterSpacing
        self.understandsArabic = understandsArabic
    }
}

public enum BayaanTypographyRegistry {
    public static func spec(for language: LanguageCode) -> BayaanLanguageTypographySpec {
        switch language {
        case .en, .id, .tr, .fr, .ms, .es, .de, .sw, .bs, .nl:
            return BayaanLanguageTypographySpec(code: language, script: .latn, uiFont: .manrope)
        case .ru:
            return BayaanLanguageTypographySpec(code: language, script: .cyrl, uiFont: .manrope)
        case .ar:
            return BayaanLanguageTypographySpec(code: language, script: .arab, uiFont: .plexSansArabic, understandsArabic: true)
        case .ur, .fa:
            return BayaanLanguageTypographySpec(code: language, script: .arab, uiFont: .plexSansArabic)
        case .bn:
            return BayaanLanguageTypographySpec(code: language, script: .beng, uiFont: .system)
        case .hi:
            return BayaanLanguageTypographySpec(code: language, script: .deva, uiFont: .system)
        case .ha, .uz:
            return BayaanLanguageTypographySpec(code: language, script: .latn, uiFont: .system)
        case .ml:
            return BayaanLanguageTypographySpec(code: language, script: .mlym, uiFont: .system)
        case .ta:
            return BayaanLanguageTypographySpec(code: language, script: .taml, uiFont: .system)
        }
    }

    /// Safe tracking: ALWAYS returns `0` for `Arab`, `Beng`, `Deva`, `Taml`, `Mlym`, `Thaa`.
    public static func safeTracking(_ requested: CGFloat, for language: LanguageCode) -> CGFloat {
        spec(for: language).allowsLetterSpacing ? requested : 0
    }

    /// Safe tracking for an arbitrary script.
    public static func safeTracking(_ requested: CGFloat, forScript script: BayaanWritingScript) -> CGFloat {
        script.allowsLetterSpacing ? requested : 0
    }
}

// MARK: - Type Scale & Font Resolution

public enum BayaanTypeToken: CaseIterable, Sendable {
    case heading     // 30pt Bold
    case subheading  // 18pt Bold / SemiBold
    case body        // 16pt Regular
    case medium      // 14pt SemiBold / Medium
    case small       // 12pt Regular / SemiBold
    case caption     // 10pt Medium / SemiBold
    case arabic      // 20pt UthmanicHafs1Ver18 / ScheherazadeNew

    public var baseSize: CGFloat {
        switch self {
        case .heading: return 30
        case .subheading: return 18
        case .body: return 16
        case .medium: return 14
        case .small: return 12
        case .caption: return 10
        case .arabic: return 20
        }
    }

    public var defaultWeight: Font.Weight {
        switch self {
        case .heading: return .bold
        case .subheading: return .bold
        case .body: return .regular
        case .medium: return .semibold
        case .small: return .regular
        case .caption: return .medium
        case .arabic: return .regular
        }
    }
}

public enum BayaanFont {
    /// Clamped phone scale cap (`PHONE_SCALE_CAP = 430pt` so tablets don't inflate fonts).
    public static let phoneScaleCap: CGFloat = 430

    public static func scaledSize(_ base: CGFloat, viewportWidth: CGFloat = 375) -> CGFloat {
        let clamped = min(max(viewportWidth, 320), phoneScaleCap)
        return (clamped / 375.0) * base
    }

    /// Resolves the exact PostScript font name for `language` and `weight`, falling back cleanly to system sans.
    public static func fontName(for language: LanguageCode, weight: Font.Weight) -> String? {
        let spec = BayaanTypographyRegistry.spec(for: language)
        switch spec.uiFont {
        case .manrope:
            return manropeName(for: weight)
        case .plexSansArabic:
            return plexArabicName(for: weight)
        case .system:
            return nil
        }
    }

    public static func manropeName(for weight: Font.Weight) -> String {
        switch weight {
        case .ultraLight, .thin, .light: return "Manrope-Light"
        case .regular: return "Manrope-Regular"
        case .medium: return "Manrope-Medium"
        case .semibold: return "Manrope-SemiBold"
        case .bold: return "Manrope-Bold"
        case .heavy, .black: return "Manrope-ExtraBold"
        default: return "Manrope-Regular"
        }
    }

    public static func plexArabicName(for weight: Font.Weight) -> String {
        switch weight {
        case .medium: return "IBMPlexSansArabic-Medium"
        case .semibold: return "IBMPlexSansArabic-SemiBold"
        case .bold, .heavy, .black: return "IBMPlexSansArabic-Bold"
        default: return "IBMPlexSansArabic-Regular"
        }
    }

    /// SwiftUI `Font` for UI text using bundled Manrope / IBMPlexSansArabic or OS fallback.
    /// Uses `fixedSize:` to preserve exact fractional `BayaanScale.ms(...)` point sizes without
    /// iOS `UIFontMetrics` integer-point quantization (`utils/scale.ts` / React Native `UIFont(name:size:)` parity).
    public static func ui(
        size: CGFloat,
        weight: Font.Weight = .regular,
        language: LanguageCode = .en
    ) -> Font {
        if let name = fontName(for: language, weight: weight) {
            return .custom(name, fixedSize: size)
        }
        return .system(size: size, weight: weight, design: .default)
    }

    public static func token(
        _ token: BayaanTypeToken,
        weight: Font.Weight? = nil,
        language: LanguageCode = .en
    ) -> Font {
        if token == .arabic {
            return quranArabic(size: token.baseSize)
        }
        return ui(size: token.baseSize, weight: weight ?? token.defaultWeight, language: language)
    }

    /// Quranic display font (`UthmanicHafs1Ver18` / `ScheherazadeNew` / system fallback).
    public static func quranArabic(size: CGFloat = 20) -> Font {
        .custom("UthmanicHafs1Ver18", fixedSize: size)
    }

    /// Surah calligraphic glyph font (`surah_names.ttf` / `SurahNameQCF`).
    public static func surahCalligraphy(size: CGFloat = 20) -> Font {
        .custom("SurahNameQCF", fixedSize: size)
    }
}

/// Applies Bayaan's font + script-safe tracking (never applies non-zero tracking to Arab/Indic cursive scripts).
public struct BayaanTextStyleModifier: ViewModifier {
    public let size: CGFloat
    public let weight: Font.Weight
    public let language: LanguageCode
    public let tracking: CGFloat

    public init(size: CGFloat, weight: Font.Weight = .regular, language: LanguageCode = .en, tracking: CGFloat = 0) {
        self.size = size
        self.weight = weight
        self.language = language
        self.tracking = tracking
    }

    public func body(content: Content) -> some View {
        let safeTrack = BayaanTypographyRegistry.safeTracking(tracking, for: language)
        content
            .font(BayaanFont.ui(size: size, weight: weight, language: language))
            .tracking(safeTrack)
    }
}

public extension View {
    func bayaanTextStyle(
        size: CGFloat,
        weight: Font.Weight = .regular,
        language: LanguageCode = .en,
        tracking: CGFloat = 0
    ) -> some View {
        modifier(BayaanTextStyleModifier(size: size, weight: weight, language: language, tracking: tracking))
    }
}
