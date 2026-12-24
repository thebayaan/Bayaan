import Foundation

public enum TextDirection: String, Codable, Sendable {
    case ltr
    case rtl
}

public enum LanguageCode: String, CaseIterable, Codable, Sendable, Identifiable {
    case en, ar, id, ur, tr, fr, bn, ms, fa, es, de, ru, hi, sw, ha, uz, bs, nl, ml, ta

    public var id: String { rawValue }

    public var direction: TextDirection {
        switch self {
        case .ar, .ur, .fa: return .rtl
        default: return .ltr
        }
    }

    public var isRTL: Bool { direction == .rtl }

    public var endonym: String {
        switch self {
        case .en: return "English"
        case .ar: return "العربية"
        case .id: return "Bahasa Indonesia"
        case .ur: return "اردو"
        case .tr: return "Türkçe"
        case .fr: return "Français"
        case .bn: return "বাংলা"
        case .ms: return "Bahasa Melayu"
        case .fa: return "فارسی"
        case .es: return "Español"
        case .de: return "Deutsch"
        case .ru: return "Русский"
        case .hi: return "हिन्दी"
        case .sw: return "Kiswahili"
        case .ha: return "Hausa"
        case .uz: return "Oʻzbek"
        case .bs: return "Bosanski"
        case .nl: return "Nederlands"
        case .ml: return "മലയാളം"
        case .ta: return "தமிழ்"
        }
    }
}

public enum LanguageScriptCode: String, Hashable, Codable, Sendable {
    case latn
    case arab
    case beng
    case deva
    case mlym
    case taml
    case cyrl
}

public enum UiFontStrategy: String, Hashable, Codable, Sendable {
    case manrope
    case plexSansArabic
    case system
}

public struct LanguageConfigModel: Hashable, Codable, Sendable, Identifiable {
    public var id: LanguageCode { code }
    public let code: LanguageCode
    public let bcp47: String
    public let endonym: String
    public let englishName: String
    public let direction: TextDirection
    public let script: LanguageScriptCode
    public let uiFont: UiFontStrategy
    public let allowsLetterSpacing: Bool
    public let scriptNameIsArabic: Bool
    public let understandsArabic: Bool
    public let recommendedTranslationId: String?
    public let recommendedTafseerId: String?

    public var isRTL: Bool { direction == .rtl }

    public init(
        code: LanguageCode,
        bcp47: String,
        endonym: String,
        englishName: String,
        direction: TextDirection,
        script: LanguageScriptCode,
        uiFont: UiFontStrategy,
        allowsLetterSpacing: Bool,
        scriptNameIsArabic: Bool,
        understandsArabic: Bool,
        recommendedTranslationId: String?,
        recommendedTafseerId: String?
    ) {
        self.code = code
        self.bcp47 = bcp47
        self.endonym = endonym
        self.englishName = englishName
        self.direction = direction
        self.script = script
        self.uiFont = uiFont
        self.allowsLetterSpacing = allowsLetterSpacing
        self.scriptNameIsArabic = scriptNameIsArabic
        self.understandsArabic = understandsArabic
        self.recommendedTranslationId = recommendedTranslationId
        self.recommendedTafseerId = recommendedTafseerId
    }
}

public struct TranslationParam: Hashable, Codable, Sendable {
    public let key: String
    public let value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

public enum TargetPlatformKind: String, CaseIterable, Hashable, Codable, Sendable {
    case ios
    case android
}

public enum LanguagePreferenceKind: String, Hashable, Codable, Sendable {
    case system
    case explicit
}

public struct ResolvedLanguagePreferenceModel: Hashable, Codable, Sendable {
    public let preferenceKind: LanguagePreferenceKind
    public let explicitLanguage: LanguageCode?
    public let resolvedLanguage: LanguageCode
    public let isRTL: Bool
    public let defaultShowEnglishReadingAids: Bool
    public let defaultShowTransliteration: Bool

    public init(
        preferenceKind: LanguagePreferenceKind,
        explicitLanguage: LanguageCode?,
        resolvedLanguage: LanguageCode,
        isRTL: Bool,
        defaultShowEnglishReadingAids: Bool,
        defaultShowTransliteration: Bool
    ) {
        self.preferenceKind = preferenceKind
        self.explicitLanguage = explicitLanguage
        self.resolvedLanguage = resolvedLanguage
        self.isRTL = isRTL
        self.defaultShowEnglishReadingAids = defaultShowEnglishReadingAids
        self.defaultShowTransliteration = defaultShowTransliteration
    }
}

public struct LocaleParityReportModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { namespace }
    public let namespace: String
    public let baseKeyCount: UInt32
    public let enKeyCount: UInt32
    public let arKeyCount: UInt32
    public let missingInAr: [String]
    public let unexpectedInAr: [String]
    public let incompleteArPlurals: [String]
    public let placeholderMismatches: [String]
    public let isClean: Bool

    public init(
        namespace: String,
        baseKeyCount: UInt32,
        enKeyCount: UInt32,
        arKeyCount: UInt32,
        missingInAr: [String],
        unexpectedInAr: [String],
        incompleteArPlurals: [String],
        placeholderMismatches: [String],
        isClean: Bool
    ) {
        self.namespace = namespace
        self.baseKeyCount = baseKeyCount
        self.enKeyCount = enKeyCount
        self.arKeyCount = arKeyCount
        self.missingInAr = missingInAr
        self.unexpectedInAr = unexpectedInAr
        self.incompleteArPlurals = incompleteArPlurals
        self.placeholderMismatches = placeholderMismatches
        self.isClean = isClean
    }
}
