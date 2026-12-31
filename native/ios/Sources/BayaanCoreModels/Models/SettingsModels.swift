import Foundation

public struct AppSettingsSnapshotModel: Hashable, Codable, Sendable {
    public let language: LanguageCode
    public let readingThemeId: String
    public let darkReadingThemeId: String
    public let mushafScript: MushafScript
    public let rewayah: RewayahId
    public let tajweedEnabled: Bool
    public let rewayahHighlightsEnabled: Bool
    public let allahNameHighlightColor: AllahHighlightStyle
    /// The colour picked last, kept while the highlight is off so that switching it on brings it back.
    public let chosenAllahNameHighlightColor: AllahHighlightStyle
    public let keepScreenAwake: Bool
    public let arabicFontScale: Float
    public let translationFontScale: Float
    public let activeTranslationIds: [String]
    public let activeTafseerId: String?
    public let defaultReciterId: String?
    public let defaultRewayatId: String?
    public let playbackSpeed: Float
    public let recitationHideText: Bool
    public let recitationCheckMistakes: Bool
    public let recitationMistakeHaptics: Bool
    public let hapticsEnabled: Bool
    public let analyticsConsent: Bool
    public let updatedAtMs: Int64
    public let appearanceMode: String
    public let pageDesign: String
    public let arabicTextWeight: String
    public let showThemes: Bool
    public let showWbw: Bool
    public let viewMode: String
    public let scrollDirection: String
    public let lastScreenWasMushaf: Bool

    public init(
        language: LanguageCode = .en,
        readingThemeId: String = BayaanReadingTheme.cream.rawValue,
        darkReadingThemeId: String = BayaanReadingTheme.navy.rawValue,
        mushafScript: MushafScript = .madani1421,
        rewayah: RewayahId = .hafs,
        tajweedEnabled: Bool = false,
        rewayahHighlightsEnabled: Bool = true,
        allahNameHighlightColor: AllahHighlightStyle = .none,
        chosenAllahNameHighlightColor: AllahHighlightStyle = .gold,
        keepScreenAwake: Bool = true,
        arabicFontScale: Float = 1.0,
        translationFontScale: Float = 1.0,
        activeTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
        activeTafseerId: String? = "169",
        defaultReciterId: String? = nil,
        defaultRewayatId: String? = nil,
        playbackSpeed: Float = 1.0,
        recitationHideText: Bool = false,
        recitationCheckMistakes: Bool = true,
        recitationMistakeHaptics: Bool = true,
        hapticsEnabled: Bool = true,
        analyticsConsent: Bool = true,
        updatedAtMs: Int64 = 0,
        appearanceMode: String = "system",
        pageDesign: String = "book",
        arabicTextWeight: String = "normal",
        showThemes: Bool = false,
        showWbw: Bool = false,
        viewMode: String = "mushaf",
        scrollDirection: String = "horizontal",
        lastScreenWasMushaf: Bool = false
    ) {
        self.language = language
        self.readingThemeId = readingThemeId
        self.darkReadingThemeId = darkReadingThemeId
        self.mushafScript = mushafScript
        self.rewayah = rewayah
        self.tajweedEnabled = tajweedEnabled
        self.rewayahHighlightsEnabled = rewayahHighlightsEnabled
        self.allahNameHighlightColor = allahNameHighlightColor
        self.chosenAllahNameHighlightColor = chosenAllahNameHighlightColor
        self.keepScreenAwake = keepScreenAwake
        self.arabicFontScale = arabicFontScale
        self.translationFontScale = translationFontScale
        self.activeTranslationIds = activeTranslationIds
        self.activeTafseerId = activeTafseerId
        self.defaultReciterId = defaultReciterId
        self.defaultRewayatId = defaultRewayatId
        self.playbackSpeed = playbackSpeed
        self.recitationHideText = recitationHideText
        self.recitationCheckMistakes = recitationCheckMistakes
        self.recitationMistakeHaptics = recitationMistakeHaptics
        self.hapticsEnabled = hapticsEnabled
        self.analyticsConsent = analyticsConsent
        self.updatedAtMs = updatedAtMs
        self.appearanceMode = appearanceMode
        self.pageDesign = pageDesign
        self.arabicTextWeight = arabicTextWeight
        self.showThemes = showThemes
        self.showWbw = showWbw
        self.viewMode = viewMode
        self.scrollDirection = scrollDirection
        self.lastScreenWasMushaf = lastScreenWasMushaf
    }
}

public struct AppSettingsPatchModel: Hashable, Codable, Sendable {
    public var language: LanguageCode?
    public var readingThemeId: String?
    public var darkReadingThemeId: String?
    public var mushafScript: MushafScript?
    public var rewayah: RewayahId?
    public var tajweedEnabled: Bool?
    public var rewayahHighlightsEnabled: Bool?
    public var setAllahNameHighlight: Bool
    public var allahNameHighlightColor: AllahHighlightStyle?
    public var keepScreenAwake: Bool?
    public var arabicFontScale: Float?
    public var translationFontScale: Float?
    public var activeTranslationIds: [String]?
    public var setActiveTafseer: Bool
    public var activeTafseerId: String?
    public var setDefaultReciter: Bool
    public var defaultReciterId: String?
    public var defaultRewayatId: String?
    public var playbackSpeed: Float?
    public var recitationHideText: Bool?
    public var recitationCheckMistakes: Bool?
    public var recitationMistakeHaptics: Bool?
    public var hapticsEnabled: Bool?
    public var analyticsConsent: Bool?
    public var appearanceMode: String?
    public var pageDesign: String?
    public var arabicTextWeight: String?
    public var showThemes: Bool?
    public var showWbw: Bool?
    public var viewMode: String?
    public var scrollDirection: String?
    public var lastScreenWasMushaf: Bool?

    public init(
        language: LanguageCode? = nil,
        readingThemeId: String? = nil,
        darkReadingThemeId: String? = nil,
        mushafScript: MushafScript? = nil,
        rewayah: RewayahId? = nil,
        tajweedEnabled: Bool? = nil,
        rewayahHighlightsEnabled: Bool? = nil,
        setAllahNameHighlight: Bool = false,
        allahNameHighlightColor: AllahHighlightStyle? = nil,
        keepScreenAwake: Bool? = nil,
        arabicFontScale: Float? = nil,
        translationFontScale: Float? = nil,
        activeTranslationIds: [String]? = nil,
        setActiveTafseer: Bool = false,
        activeTafseerId: String? = nil,
        setDefaultReciter: Bool = false,
        defaultReciterId: String? = nil,
        defaultRewayatId: String? = nil,
        playbackSpeed: Float? = nil,
        recitationHideText: Bool? = nil,
        recitationCheckMistakes: Bool? = nil,
        recitationMistakeHaptics: Bool? = nil,
        hapticsEnabled: Bool? = nil,
        analyticsConsent: Bool? = nil,
        appearanceMode: String? = nil,
        pageDesign: String? = nil,
        arabicTextWeight: String? = nil,
        showThemes: Bool? = nil,
        showWbw: Bool? = nil,
        viewMode: String? = nil,
        scrollDirection: String? = nil,
        lastScreenWasMushaf: Bool? = nil
    ) {
        self.language = language
        self.readingThemeId = readingThemeId
        self.darkReadingThemeId = darkReadingThemeId
        self.mushafScript = mushafScript
        self.rewayah = rewayah
        self.tajweedEnabled = tajweedEnabled
        self.rewayahHighlightsEnabled = rewayahHighlightsEnabled
        self.setAllahNameHighlight = setAllahNameHighlight
        self.allahNameHighlightColor = allahNameHighlightColor
        self.keepScreenAwake = keepScreenAwake
        self.arabicFontScale = arabicFontScale
        self.translationFontScale = translationFontScale
        self.activeTranslationIds = activeTranslationIds
        self.setActiveTafseer = setActiveTafseer
        self.activeTafseerId = activeTafseerId
        self.setDefaultReciter = setDefaultReciter
        self.defaultReciterId = defaultReciterId
        self.defaultRewayatId = defaultRewayatId
        self.playbackSpeed = playbackSpeed
        self.recitationHideText = recitationHideText
        self.recitationCheckMistakes = recitationCheckMistakes
        self.recitationMistakeHaptics = recitationMistakeHaptics
        self.hapticsEnabled = hapticsEnabled
        self.analyticsConsent = analyticsConsent
        self.appearanceMode = appearanceMode
        self.pageDesign = pageDesign
        self.arabicTextWeight = arabicTextWeight
        self.showThemes = showThemes
        self.showWbw = showWbw
        self.viewMode = viewMode
        self.scrollDirection = scrollDirection
        self.lastScreenWasMushaf = lastScreenWasMushaf
    }
}

/// Per-UI-language reading-aid toggles (`store/readingAidsByLanguage.ts`).
public struct ReadingAidsSettingsModel: Hashable, Codable, Sendable {
    public let showTranslation: Bool
    public let showTransliteration: Bool
    public let wbwShowTranslation: Bool
    public let wbwShowTransliteration: Bool

    public init(
        showTranslation: Bool,
        showTransliteration: Bool,
        wbwShowTranslation: Bool,
        wbwShowTransliteration: Bool
    ) {
        self.showTranslation = showTranslation
        self.showTransliteration = showTransliteration
        self.wbwShowTranslation = wbwShowTranslation
        self.wbwShowTransliteration = wbwShowTransliteration
    }
}

/// Sparse patch applied to a single UI language's reading-aid toggles.
public struct ReadingAidsPatchModel: Hashable, Codable, Sendable {
    public var showTranslation: Bool?
    public var showTransliteration: Bool?
    public var wbwShowTranslation: Bool?
    public var wbwShowTransliteration: Bool?

    public init(
        showTranslation: Bool? = nil,
        showTransliteration: Bool? = nil,
        wbwShowTranslation: Bool? = nil,
        wbwShowTransliteration: Bool? = nil
    ) {
        self.showTranslation = showTranslation
        self.showTransliteration = showTransliteration
        self.wbwShowTranslation = wbwShowTranslation
        self.wbwShowTransliteration = wbwShowTransliteration
    }
}

public enum ExternalLinkKindModel: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case rateApp
    case featureRequest
    case support
    case github
    case terms
    case privacy

    public var id: String { rawValue }
}

public struct ExternalLinkSpecModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let kind: ExternalLinkKindModel
    public let titleI18nKey: String
    public let descriptionI18nKey: String
    public let iosPrimaryUrl: String
    public let iosFallbackUrl: String?
    public let androidPrimaryUrl: String
    public let androidFallbackUrl: String?
    public let marksAsRatedBeforeOpen: Bool
    public let conditionalGate: String?

    public init(
        id: String,
        kind: ExternalLinkKindModel,
        titleI18nKey: String,
        descriptionI18nKey: String,
        iosPrimaryUrl: String,
        iosFallbackUrl: String?,
        androidPrimaryUrl: String,
        androidFallbackUrl: String?,
        marksAsRatedBeforeOpen: Bool,
        conditionalGate: String?
    ) {
        self.id = id
        self.kind = kind
        self.titleI18nKey = titleI18nKey
        self.descriptionI18nKey = descriptionI18nKey
        self.iosPrimaryUrl = iosPrimaryUrl
        self.iosFallbackUrl = iosFallbackUrl
        self.androidPrimaryUrl = androidPrimaryUrl
        self.androidFallbackUrl = androidFallbackUrl
        self.marksAsRatedBeforeOpen = marksAsRatedBeforeOpen
        self.conditionalGate = conditionalGate
    }
}

public struct ResolvedExternalLinkUrlsModel: Hashable, Codable, Sendable {
    public let primaryUrl: String
    public let fallbackUrl: String?
    public let marksAsRatedBeforeOpen: Bool

    public init(primaryUrl: String, fallbackUrl: String?, marksAsRatedBeforeOpen: Bool) {
        self.primaryUrl = primaryUrl
        self.fallbackUrl = fallbackUrl
        self.marksAsRatedBeforeOpen = marksAsRatedBeforeOpen
    }
}

public struct CreditItemSpecModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { descriptionI18nKey }
    public let titleLiteral: String?
    public let titleI18nKey: String?
    public let descriptionI18nKey: String
    public let link: String?
    public let preserveLatinDigits: Bool
    public let interpolatesAppName: Bool
    public let interpolatesSupportUrl: Bool

    public init(
        titleLiteral: String?,
        titleI18nKey: String?,
        descriptionI18nKey: String,
        link: String?,
        preserveLatinDigits: Bool,
        interpolatesAppName: Bool,
        interpolatesSupportUrl: Bool
    ) {
        self.titleLiteral = titleLiteral
        self.titleI18nKey = titleI18nKey
        self.descriptionI18nKey = descriptionI18nKey
        self.link = link
        self.preserveLatinDigits = preserveLatinDigits
        self.interpolatesAppName = interpolatesAppName
        self.interpolatesSupportUrl = interpolatesSupportUrl
    }
}

public struct CreditSectionSpecModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let sectionI18nKey: String
    public let items: [CreditItemSpecModel]

    public init(id: String, sectionI18nKey: String, items: [CreditItemSpecModel]) {
        self.id = id
        self.sectionI18nKey = sectionI18nKey
        self.items = items
    }
}

public enum SettingsSplitNavActionModel: Hashable, Codable, Sendable {
    case none
    case home
    case push(routeName: String)
    case replace(routeName: String)
    case reset(routeName: String)
}

public struct AboutSettingsMetadataModel: Hashable, Codable, Sendable {
    public let appName: String
    public let urlScheme: String
    public let iosBundleId: String
    public let androidBundleId: String
    public let appStoreId: String
    public let supportUrl: String
    public let termsUrl: String
    public let privacyUrl: String
    public let githubUrl: String
    public let shareBaseUrl: String
    public let featureKeys: [String]
    public let comingSoonKeys: [String]
    public let subpageRoutes: [String]
    public let splitMinWidth: UInt32
    public let listWidth: UInt32
    public let pageMaxWidth: UInt32
    public let defaultRoute: String

    public init(
        appName: String,
        urlScheme: String,
        iosBundleId: String,
        androidBundleId: String,
        appStoreId: String,
        supportUrl: String,
        termsUrl: String,
        privacyUrl: String,
        githubUrl: String,
        shareBaseUrl: String,
        featureKeys: [String],
        comingSoonKeys: [String],
        subpageRoutes: [String],
        splitMinWidth: UInt32,
        listWidth: UInt32,
        pageMaxWidth: UInt32,
        defaultRoute: String
    ) {
        self.appName = appName
        self.urlScheme = urlScheme
        self.iosBundleId = iosBundleId
        self.androidBundleId = androidBundleId
        self.appStoreId = appStoreId
        self.supportUrl = supportUrl
        self.termsUrl = termsUrl
        self.privacyUrl = privacyUrl
        self.githubUrl = githubUrl
        self.shareBaseUrl = shareBaseUrl
        self.featureKeys = featureKeys
        self.comingSoonKeys = comingSoonKeys
        self.subpageRoutes = subpageRoutes
        self.splitMinWidth = splitMinWidth
        self.listWidth = listWidth
        self.pageMaxWidth = pageMaxWidth
        self.defaultRoute = defaultRoute
    }
}

public struct ReadingThemePreviewContentModel: Hashable, Codable, Sendable {
    public let rewayah: RewayahId
    public let surahNumber: UInt16
    public let basmala: String
    public let verses: [String]
    public let joinedVersesText: String
    public let isRewayahAuthentic: Bool

    public init(
        rewayah: RewayahId,
        surahNumber: UInt16,
        basmala: String,
        verses: [String],
        joinedVersesText: String,
        isRewayahAuthentic: Bool
    ) {
        self.rewayah = rewayah
        self.surahNumber = surahNumber
        self.basmala = basmala
        self.verses = verses
        self.joinedVersesText = joinedVersesText
        self.isRewayahAuthentic = isRewayahAuthentic
    }
}
