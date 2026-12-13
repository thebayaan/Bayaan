import Foundation

// MARK: - M8 Localization, Storage Manager & Content Catalogs (`IR-AND-002`)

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

public enum StorageCategoryIdKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case downloads
    case uploads
    case cache
    case otherApps
    case free

    public var id: String { rawValue }
}

public struct StorageCategorySpecModel: Hashable, Codable, Sendable, Identifiable {
    public let id: StorageCategoryIdKind
    public let key: String
    public let labelI18nKey: String
    public let colorHex: String
    public let isAppControlled: Bool

    public init(
        id: StorageCategoryIdKind,
        key: String,
        labelI18nKey: String,
        colorHex: String,
        isAppControlled: Bool
    ) {
        self.id = id
        self.key = key
        self.labelI18nKey = labelI18nKey
        self.colorHex = colorHex
        self.isAppControlled = isAppControlled
    }
}

public enum StorageByteUnitKind: String, Hashable, Codable, Sendable {
    case bytes
    case kb
    case mb
    case gb
}

public struct FormattedStorageBytesModel: Hashable, Codable, Sendable {
    public let value: String
    public let unit: StorageByteUnitKind
    public let unitI18nKey: String

    public init(value: String, unit: StorageByteUnitKind, unitI18nKey: String) {
        self.value = value
        self.unit = unit
        self.unitI18nKey = unitI18nKey
    }
}

public struct ClearCacheReportModel: Hashable, Codable, Sendable {
    public let deletedEntries: UInt32
    public let reclaimedBytes: UInt64
    public let errors: [String]

    public init(deletedEntries: UInt32 = 0, reclaimedBytes: UInt64 = 0, errors: [String] = []) {
        self.deletedEntries = deletedEntries
        self.reclaimedBytes = reclaimedBytes
        self.errors = errors
    }
}

public enum EditionInstallStateKind: String, Hashable, Codable, Sendable {
    case bundled
    case installed
    case available
}

public struct TranslationCatalogEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { identifier }
    public let identifier: String
    public let language: String
    public let name: String
    public let englishName: String
    public let direction: TextDirection
    public let installState: EditionInstallStateKind
    public let isRecommended: Bool
    public let verseCount: UInt32
    public let downloadedAtMs: Int64?

    public init(
        identifier: String,
        language: String,
        name: String,
        englishName: String,
        direction: TextDirection,
        installState: EditionInstallStateKind,
        isRecommended: Bool,
        verseCount: UInt32 = 0,
        downloadedAtMs: Int64? = nil
    ) {
        self.identifier = identifier
        self.language = language
        self.name = name
        self.englishName = englishName
        self.direction = direction
        self.installState = installState
        self.isRecommended = isRecommended
        self.verseCount = verseCount
        self.downloadedAtMs = downloadedAtMs
    }
}

public struct VerseTranslationEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(editionId):\(verseKey.keyString)" }
    public let editionId: String
    public let editionName: String
    public let language: String
    public let direction: TextDirection
    public let verseKey: VerseKey
    public let text: String
    public let rawText: String
    public let footnotes: [String: String]

    public init(
        editionId: String,
        editionName: String,
        language: String,
        direction: TextDirection,
        verseKey: VerseKey,
        text: String,
        rawText: String,
        footnotes: [String: String] = [:]
    ) {
        self.editionId = editionId
        self.editionName = editionName
        self.language = language
        self.direction = direction
        self.verseKey = verseKey
        self.text = text
        self.rawText = rawText
        self.footnotes = footnotes
    }
}

public struct TranslationSearchHitModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(editionId):\(verseKey.keyString)" }
    public let editionId: String
    public let editionName: String
    public let language: String
    public let direction: TextDirection
    public let verseKey: VerseKey
    public let text: String
    public let snippet: String

    public init(
        editionId: String,
        editionName: String,
        language: String,
        direction: TextDirection,
        verseKey: VerseKey,
        text: String,
        snippet: String
    ) {
        self.editionId = editionId
        self.editionName = editionName
        self.language = language
        self.direction = direction
        self.verseKey = verseKey
        self.text = text
        self.snippet = snippet
    }
}

public enum TafseerSpanKindModel: String, Hashable, Codable, Sendable {
    case text
    case narrator
    case hadith
    case quranQuote
    case reference
}

public struct TafseerInlineSpanModel: Hashable, Codable, Sendable {
    public let kind: TafseerSpanKindModel
    public let text: String

    public init(kind: TafseerSpanKindModel, text: String) {
        self.kind = kind
        self.text = text
    }
}

public enum TafseerSectionBlockModel: Hashable, Codable, Sendable {
    case heading(level: UInt8, text: String)
    case paragraph(spans: [TafseerInlineSpanModel])
}

public struct TafseerCatalogEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { identifier }
    public let identifier: String
    public let language: String
    public let name: String
    public let englishName: String
    public let authorName: String?
    public let direction: TextDirection
    public let installState: EditionInstallStateKind
    public let isRecommended: Bool
    public let verseCount: UInt32
    public let downloadedAtMs: Int64?

    public init(
        identifier: String,
        language: String,
        name: String,
        englishName: String,
        authorName: String?,
        direction: TextDirection,
        installState: EditionInstallStateKind,
        isRecommended: Bool,
        verseCount: UInt32 = 0,
        downloadedAtMs: Int64? = nil
    ) {
        self.identifier = identifier
        self.language = language
        self.name = name
        self.englishName = englishName
        self.authorName = authorName
        self.direction = direction
        self.installState = installState
        self.isRecommended = isRecommended
        self.verseCount = verseCount
        self.downloadedAtMs = downloadedAtMs
    }
}

public struct VerseTafseerEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(editionId):\(groupVerseKey)" }
    public let editionId: String
    public let editionName: String
    public let authorName: String?
    public let language: String
    public let direction: TextDirection
    public let surahNumber: UInt16
    public let fromAyah: UInt16
    public let toAyah: UInt16
    public let groupVerseKey: String
    public let rawHtml: String
    public let plainText: String
    public let sections: [TafseerSectionBlockModel]

    public init(
        editionId: String,
        editionName: String,
        authorName: String?,
        language: String,
        direction: TextDirection,
        surahNumber: UInt16,
        fromAyah: UInt16,
        toAyah: UInt16,
        groupVerseKey: String,
        rawHtml: String,
        plainText: String,
        sections: [TafseerSectionBlockModel]
    ) {
        self.editionId = editionId
        self.editionName = editionName
        self.authorName = authorName
        self.language = language
        self.direction = direction
        self.surahNumber = surahNumber
        self.fromAyah = fromAyah
        self.toAyah = toAyah
        self.groupVerseKey = groupVerseKey
        self.rawHtml = rawHtml
        self.plainText = plainText
        self.sections = sections
    }
}

public struct BundledIbnKathirMetaModel: Hashable, Codable, Sendable {
    public let identifier: String
    public let name: String
    public let authorName: String
    public let language: String
    public let compactAssetPath: String
    public let compactGroupCount: UInt32
    public let compactBytes: UInt64
    public let compactSha256: String

    public init(
        identifier: String,
        name: String,
        authorName: String,
        language: String,
        compactAssetPath: String,
        compactGroupCount: UInt32,
        compactBytes: UInt64,
        compactSha256: String
    ) {
        self.identifier = identifier
        self.name = name
        self.authorName = authorName
        self.language = language
        self.compactAssetPath = compactAssetPath
        self.compactGroupCount = compactGroupCount
        self.compactBytes = compactBytes
        self.compactSha256 = compactSha256
    }
}

// MARK: - M8 Settings Metadata (Links, Credits, Changelog, WhatsNew, Privacy & Split-View)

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

public struct ChangelogHighlightModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(title):\(icon)" }
    public let title: String
    public let description: String
    public let icon: String

    public init(title: String, description: String, icon: String) {
        self.title = title
        self.description = description
        self.icon = icon
    }
}

public struct FullChangelogDetailsModel: Hashable, Codable, Sendable {
    public let features: [String]
    public let improvements: [String]
    public let fixes: [String]
    public let technical: [String]

    public init(features: [String], improvements: [String], fixes: [String], technical: [String]) {
        self.features = features
        self.improvements = improvements
        self.fixes = fixes
        self.technical = technical
    }
}

public struct ChangelogReleaseModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { version }
    public let version: String
    public let releaseDate: String
    public let title: String
    public let highlights: [ChangelogHighlightModel]
    public let fullChangelog: FullChangelogDetailsModel?

    public init(
        version: String,
        releaseDate: String,
        title: String,
        highlights: [ChangelogHighlightModel],
        fullChangelog: FullChangelogDetailsModel?
    ) {
        self.version = version
        self.releaseDate = releaseDate
        self.title = title
        self.highlights = highlights
        self.fullChangelog = fullChangelog
    }
}

public struct ChangelogSectionDisplaySpecModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let icon: String
    public let i18nKey: String

    public init(key: String, icon: String, i18nKey: String) {
        self.key = key
        self.icon = icon
        self.i18nKey = i18nKey
    }
}

public struct WhatsNewPageSpecModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let minVersion: String
    public let updateOnly: Bool
    public let icon: String
    public let isCustomIcon: Bool
    public let customIconName: String?
    public let gradientStartHex: String?
    public let gradientEndHex: String?
    public let titleI18nKey: String
    public let subtitleI18nKey: String?
    public let descriptionI18nKey: String
    public let interpolatesAppName: Bool

    public init(
        id: String,
        minVersion: String,
        updateOnly: Bool,
        icon: String,
        isCustomIcon: Bool,
        customIconName: String?,
        gradientStartHex: String?,
        gradientEndHex: String?,
        titleI18nKey: String,
        subtitleI18nKey: String?,
        descriptionI18nKey: String,
        interpolatesAppName: Bool
    ) {
        self.id = id
        self.minVersion = minVersion
        self.updateOnly = updateOnly
        self.icon = icon
        self.isCustomIcon = isCustomIcon
        self.customIconName = customIconName
        self.gradientStartHex = gradientStartHex
        self.gradientEndHex = gradientEndHex
        self.titleI18nKey = titleI18nKey
        self.subtitleI18nKey = subtitleI18nKey
        self.descriptionI18nKey = descriptionI18nKey
        self.interpolatesAppName = interpolatesAppName
    }
}

public enum WhatsNewLaunchDecisionModel: Hashable, Codable, Sendable {
    case showModal(pages: [WhatsNewPageSpecModel])
    case silentMarkSeen
    case doNotShow
}

public struct AnalyticsPolicyStatusModel: Hashable, Codable, Sendable {
    public let isConsentGranted: Bool
    public let canCapturePosthog: Bool
    public let isReadyToCapture: Bool
    public let isSentryEnabled: Bool

    public init(
        isConsentGranted: Bool,
        canCapturePosthog: Bool,
        isReadyToCapture: Bool,
        isSentryEnabled: Bool
    ) {
        self.isConsentGranted = isConsentGranted
        self.canCapturePosthog = canCapturePosthog
        self.isReadyToCapture = isReadyToCapture
        self.isSentryEnabled = isSentryEnabled
    }
}

public enum AppLifecycleStateKind: String, Hashable, Codable, Sendable {
    case active
    case inactive
    case background
}

public enum AnalyticsLifecycleEventKind: String, Hashable, Codable, Sendable {
    case appOpened
    case appBackgrounded
}

public struct AnalyticsLifecycleStepModel: Hashable, Codable, Sendable {
    public let nowBackgrounded: Bool
    public let emittedEvent: AnalyticsLifecycleEventKind?

    public init(nowBackgrounded: Bool, emittedEvent: AnalyticsLifecycleEventKind?) {
        self.nowBackgrounded = nowBackgrounded
        self.emittedEvent = emittedEvent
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

// MARK: - M9 Shell Contract (5 Tabs, 32 Sheets) & Deep-Link / Widget Command Router

public enum PrimaryTabIdKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case home
    case surahs
    case search
    case collection
    case settings

    public var id: String { rawValue }
}

public struct PrimaryTabSpecModel: Hashable, Codable, Sendable, Identifiable {
    public let index: UInt32
    public let id: PrimaryTabIdKind
    public let routeName: String
    public let labelI18nKey: String
    public let role: String?

    public init(
        index: UInt32,
        id: PrimaryTabIdKind,
        routeName: String,
        labelI18nKey: String,
        role: String?
    ) {
        self.index = index
        self.id = id
        self.routeName = routeName
        self.labelI18nKey = labelI18nKey
        self.role = role
    }
}

public enum SheetCategoryKind: String, Hashable, Codable, Sendable {
    case catalogAndAudio
    case collection
    case playback
    case mushaf
    case adhkar
    case tilawa
}

public struct RegisteredSheetSpecModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { wireId }
    public let index: UInt32
    public let wireId: String
    public let componentName: String
    public let category: SheetCategoryKind
    public let returnsValue: Bool

    public init(
        index: UInt32,
        wireId: String,
        componentName: String,
        category: SheetCategoryKind,
        returnsValue: Bool
    ) {
        self.index = index
        self.wireId = wireId
        self.componentName = componentName
        self.category = category
        self.returnsValue = returnsValue
    }
}

public enum SheetClassificationModel: Hashable, Codable, Sendable {
    case registered(spec: RegisteredSheetSpecModel)
    case retired(replacementWireId: String)
    case unknown
}

public enum DeepLinkSourceKind: String, Hashable, Codable, Sendable {
    case customScheme
    case devScheme
    case universalLink
}

public enum DeepLinkThemeHintKind: String, Hashable, Codable, Sendable {
    case light
    case dark
}

public enum DeepLinkPatternKindModel: String, CaseIterable, Hashable, Codable, Sendable {
    case player
    case adhkarPlaying
    case adhkarRoot
    case adhkarCategory
    case adhkarCategoryFocused
    case adhkarReader
    case mushafPage
    case mushafQuery
    case quranSurah
    case quranVerse
    case reciterRecitation
    case collectionDownloads
    case collectionPlaylists
    case shareExtensionHandoff
    case devRecitationSpike
    case widgetAction
    case reciterProfile
}

public enum WidgetAmbientSoundKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case rain
    case forest
    case ocean
    case stream
    case thunder
    case fireplace
    case wind

    public var id: String { rawValue }
}

public enum WidgetCommandModel: Hashable, Codable, Sendable {
    case setPlayback(playing: Bool)
    case playTrack(surahId: UInt16, reciterId: String?, rewayatId: String?, ayah: UInt16?)
    case playReciter(reciterId: String)
    case playPlaylist(playlistId: String, itemId: String?)
    case startBedtime(surahId: UInt16, reciterId: String?, sleepMinutes: UInt32, ambient: WidgetAmbientSoundKind?)
    case playAdhkar(superId: String, dhikrId: String?)
    case setAdhkarPlayback(playing: Bool)
}

public struct WidgetCommandDrainPlanModel: Hashable, Codable, Sendable {
    public let commands: [WidgetCommandModel]
    public let handledThroughMs: Int64
    public let staleDropped: UInt32
    public let forceContinueListeningReload: Bool

    public init(
        commands: [WidgetCommandModel],
        handledThroughMs: Int64,
        staleDropped: UInt32,
        forceContinueListeningReload: Bool
    ) {
        self.commands = commands
        self.handledThroughMs = handledThroughMs
        self.staleDropped = staleDropped
        self.forceContinueListeningReload = forceContinueListeningReload
    }
}

public enum DeepLinkRouteModel: Hashable, Codable, Sendable {
    case player
    case adhkarPlaying
    case adhkarRoot
    case adhkarCategory(superId: String, focusDhikrId: String?)
    case adhkarReader(superId: String, dhikrId: String)
    case mushafPage(page: UInt16, theme: DeepLinkThemeHintKind?)
    case mushafQuery(
        page: UInt16?,
        surah: UInt16?,
        ayah: UInt16?,
        anchor: String?,
        rewayah: RewayahId?,
        theme: DeepLinkThemeHintKind?
    )
    case quranSurah(surah: UInt16, ayah: UInt16?, rewayah: RewayahId?, theme: DeepLinkThemeHintKind?)
    case quranVerse(surah: UInt16, ayah: UInt16, rewayah: RewayahId?, word: UInt16?, theme: DeepLinkThemeHintKind?)
    case reciterRecitation(slug: String, surah: UInt16, rewayahId: String?, startSeconds: UInt32?)
    case reciterProfile(slug: String)
    case collectionDownloads
    case collectionPlaylists
    case shareExtensionHandoff(defaultsKey: String, nonce: String?, redirectType: String?)
    case devRecitationSpike
    case widgetAction(command: WidgetCommandModel)
}

public struct ParsedDeepLinkModel: Hashable, Codable, Sendable {
    public let route: DeepLinkRouteModel
    public let pattern: DeepLinkPatternKindModel
    public let source: DeepLinkSourceKind
    public let canonicalUrl: String
    public let isDevOnly: Bool
    public let reusesSingleMushafInstance: Bool
    public let cancelsColdMushafRestore: Bool

    public init(
        route: DeepLinkRouteModel,
        pattern: DeepLinkPatternKindModel,
        source: DeepLinkSourceKind,
        canonicalUrl: String,
        isDevOnly: Bool,
        reusesSingleMushafInstance: Bool,
        cancelsColdMushafRestore: Bool
    ) {
        self.route = route
        self.pattern = pattern
        self.source = source
        self.canonicalUrl = canonicalUrl
        self.isDevOnly = isDevOnly
        self.reusesSingleMushafInstance = reusesSingleMushafInstance
        self.cancelsColdMushafRestore = cancelsColdMushafRestore
    }
}

// MARK: - M9 Complete Widgets, ControlWidgets, Live Activities & Pending Tasbeeh (`IR-AND-003`)

public struct ReadingProgressModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let lastPage: UInt16
    public let lastVerseKey: VerseKey?
    public let rewayah: RewayahId
    public let scrollOffset: Double
    public let pagesRead: [UInt16]
    public let khatmCount: UInt32
    public let updatedAtMs: Int64

    public init(
        id: String = "default",
        lastPage: UInt16 = 1,
        lastVerseKey: VerseKey? = nil,
        rewayah: RewayahId = .hafs,
        scrollOffset: Double = 0,
        pagesRead: [UInt16] = [],
        khatmCount: UInt32 = 0,
        updatedAtMs: Int64 = 0
    ) {
        self.id = id
        self.lastPage = lastPage
        self.lastVerseKey = lastVerseKey
        self.rewayah = rewayah
        self.scrollOffset = scrollOffset
        self.pagesRead = pagesRead
        self.khatmCount = khatmCount
        self.updatedAtMs = updatedAtMs
    }
}

public enum WidgetKindModel: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case continueListening
    case continueReading
    case quickSurah
    case pinnedReciter
    case ayahOfTheDay
    case tasbeeh
    case listeningAccessory
    case verseOfTheDayAccessory
    case recentlyPlayed
    case libraryShelf
    case bedtime
    case reciterSpotlight
    case adhkar
    case bayaanNow

    public var id: String { rawValue }

    public var wireKind: String {
        switch self {
        case .continueListening: return "ContinueListening"
        case .continueReading: return "ContinueReading"
        case .quickSurah: return "QuickSurah"
        case .pinnedReciter: return "PinnedReciter"
        case .ayahOfTheDay: return "AyahOfTheDay"
        case .tasbeeh: return "Tasbeeh"
        case .listeningAccessory: return "ListeningAccessory"
        case .verseOfTheDayAccessory: return "VerseOfTheDayAccessory"
        case .recentlyPlayed: return "RecentlyPlayed"
        case .libraryShelf: return "LibraryShelf"
        case .bedtime: return "Bedtime"
        case .reciterSpotlight: return "ReciterSpotlight"
        case .adhkar: return "Adhkar"
        case .bayaanNow: return "BayaanNow"
        }
    }

    public static let allAndroidGlance: [WidgetKindModel] = [
        .continueListening, .continueReading, .quickSurah, .pinnedReciter,
        .ayahOfTheDay, .tasbeeh, .recentlyPlayed, .libraryShelf,
        .bedtime, .reciterSpotlight, .adhkar, .bayaanNow,
    ]

    public static let configurable: [WidgetKindModel] = [
        .quickSurah, .pinnedReciter, .tasbeeh, .libraryShelf, .bedtime,
    ]
}

public enum WidgetThemeModeKind: String, Hashable, Codable, Sendable {
    case light
    case dark
    case system
}

public struct WidgetTrackModel: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterName: String
    public let rewayatId: String?
    public let artworkFile: String?
    public let isUserUpload: Bool

    public init(
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterName: String,
        rewayatId: String?,
        artworkFile: String?,
        isUserUpload: Bool
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayatId = rewayatId
        self.artworkFile = artworkFile
        self.isUserUpload = isUserUpload
    }
}

public struct WidgetReciterModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let artworkFile: String?

    public init(id: String, name: String, artworkFile: String?) {
        self.id = id
        self.name = name
        self.artworkFile = artworkFile
    }
}

public struct WidgetNowPlayingModel: Hashable, Codable, Sendable {
    public let track: WidgetTrackModel
    public let isPlaying: Bool
    public let positionSec: Double
    public let durationSec: Double
    public let rate: Double

    public init(
        track: WidgetTrackModel,
        isPlaying: Bool,
        positionSec: Double,
        durationSec: Double,
        rate: Double
    ) {
        self.track = track
        self.isPlaying = isPlaying
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.rate = rate
    }
}

public struct WidgetLastReadModel: Hashable, Codable, Sendable {
    public let page: UInt16
    public let surahId: UInt16
    public let surahName: String
    public let juz: UInt8
    public let openingText: String

    public init(page: UInt16, surahId: UInt16, surahName: String, juz: UInt8, openingText: String) {
        self.page = page
        self.surahId = surahId
        self.surahName = surahName
        self.juz = juz
        self.openingText = openingText
    }
}

public struct WidgetTasbeehEntryModel: Hashable, Codable, Sendable {
    public let count: UInt32
    public let target: UInt32
    public let day: String

    public init(count: UInt32, target: UInt32, day: String) {
        self.count = count
        self.target = target
        self.day = day
    }
}

public struct WidgetAdhkarPlaybackModel: Hashable, Codable, Sendable {
    public let superId: String
    public let dhikrId: String
    public let isPlaying: Bool

    public init(superId: String, dhikrId: String, isPlaying: Bool) {
        self.superId = superId
        self.dhikrId = dhikrId
        self.isPlaying = isPlaying
    }
}

public struct WidgetSnapshotDocumentModel: Hashable, Codable, Sendable {
    public let version: UInt32
    public let generatedAt: Int64
    public let theme: WidgetThemeModeKind
    public let nowPlaying: WidgetNowPlayingModel?
    public let upNext: [WidgetTrackModel]
    public let recent: [WidgetTrackModel]
    public let defaultReciter: WidgetReciterModel?
    public let reciterRecents: [String: [WidgetTrackModel]]
    public let lastRead: WidgetLastReadModel?
    public let tasbeeh: [String: WidgetTasbeehEntryModel]
    public let adhkar: WidgetAdhkarPlaybackModel?

    public init(
        version: UInt32 = 1,
        generatedAt: Int64 = 0,
        theme: WidgetThemeModeKind = .system,
        nowPlaying: WidgetNowPlayingModel? = nil,
        upNext: [WidgetTrackModel] = [],
        recent: [WidgetTrackModel] = [],
        defaultReciter: WidgetReciterModel? = nil,
        reciterRecents: [String: [WidgetTrackModel]] = [:],
        lastRead: WidgetLastReadModel? = nil,
        tasbeeh: [String: WidgetTasbeehEntryModel] = [:],
        adhkar: WidgetAdhkarPlaybackModel? = nil
    ) {
        self.version = version
        self.generatedAt = generatedAt
        self.theme = theme
        self.nowPlaying = nowPlaying
        self.upNext = upNext
        self.recent = recent
        self.defaultReciter = defaultReciter
        self.reciterRecents = reciterRecents
        self.lastRead = lastRead
        self.tasbeeh = tasbeeh
        self.adhkar = adhkar
    }
}

public struct WidgetShelfItemModel: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterName: String
    public let rewayatId: String?
    public let itemId: String?

    public init(
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterName: String,
        rewayatId: String?,
        itemId: String?
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayatId = rewayatId
        self.itemId = itemId
    }
}

public struct WidgetPlaylistModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let itemCount: UInt32
    public let items: [WidgetShelfItemModel]

    public init(id: String, name: String, itemCount: UInt32, items: [WidgetShelfItemModel]) {
        self.id = id
        self.name = name
        self.itemCount = itemCount
        self.items = items
    }
}

public struct WidgetSpotlightReciterModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let artworkFile: String
    public let surahIds: [UInt16]

    public init(id: String, name: String, artworkFile: String, surahIds: [UInt16]) {
        self.id = id
        self.name = name
        self.artworkFile = artworkFile
        self.surahIds = surahIds
    }
}

public struct WidgetContentDocumentModel: Hashable, Codable, Sendable {
    public let version: UInt32
    public let generatedAt: Int64
    public let downloads: [WidgetShelfItemModel]
    public let downloadCount: UInt32
    public let playlists: [WidgetPlaylistModel]
    public let spotlight: [WidgetSpotlightReciterModel]
    public let sleepTimerEndsAt: Int64?

    public init(
        version: UInt32 = 1,
        generatedAt: Int64 = 0,
        downloads: [WidgetShelfItemModel] = [],
        downloadCount: UInt32 = 0,
        playlists: [WidgetPlaylistModel] = [],
        spotlight: [WidgetSpotlightReciterModel] = [],
        sleepTimerEndsAt: Int64? = nil
    ) {
        self.version = version
        self.generatedAt = generatedAt
        self.downloads = downloads
        self.downloadCount = downloadCount
        self.playlists = playlists
        self.spotlight = spotlight
        self.sleepTimerEndsAt = sleepTimerEndsAt
    }
}

public struct WidgetCatalogReciterModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let artworkFile: String

    public init(id: String, name: String, artworkFile: String) {
        self.id = id
        self.name = name
        self.artworkFile = artworkFile
    }
}

public struct WidgetCatalogDhikrModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let arabic: String
    public let translation: String?
    public let repeatCount: UInt32

    public init(id: String, arabic: String, translation: String?, repeatCount: UInt32) {
        self.id = id
        self.arabic = arabic
        self.translation = translation
        self.repeatCount = repeatCount
    }
}

public struct WidgetLibrarySourceOptionModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public struct WidgetCatalogDocumentModel: Hashable, Codable, Sendable {
    public let version: UInt32
    public let reciters: [WidgetCatalogReciterModel]
    public let adhkar: [WidgetCatalogDhikrModel]
    public let surahDefaults: [UInt16]
    public let sleepMinuteOptions: [UInt32]
    public let ambientOptions: [String]
    public let librarySources: [WidgetLibrarySourceOptionModel]

    public init(
        version: UInt32 = 1,
        reciters: [WidgetCatalogReciterModel] = [],
        adhkar: [WidgetCatalogDhikrModel] = [],
        surahDefaults: [UInt16] = [18, 36, 67, 56],
        sleepMinuteOptions: [UInt32] = [15, 30, 45, 60],
        ambientOptions: [String] = [],
        librarySources: [WidgetLibrarySourceOptionModel] = []
    ) {
        self.version = version
        self.reciters = reciters
        self.adhkar = adhkar
        self.surahDefaults = surahDefaults
        self.sleepMinuteOptions = sleepMinuteOptions
        self.ambientOptions = ambientOptions
        self.librarySources = librarySources
    }
}

public struct StaticAyahEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let surahId: UInt16
    public let ayah: UInt16
    public let surahName: String
    public let arabic: String
    public let translation: String

    public init(
        key: String,
        surahId: UInt16,
        ayah: UInt16,
        surahName: String,
        arabic: String,
        translation: String
    ) {
        self.key = key
        self.surahId = surahId
        self.ayah = ayah
        self.surahName = surahName
        self.arabic = arabic
        self.translation = translation
    }
}

public struct AyahOfTheDayStateModel: Hashable, Codable, Sendable {
    public let ayah: StaticAyahEntryModel
    public let reference: String
    public let deepLink: String

    public init(ayah: StaticAyahEntryModel, reference: String, deepLink: String) {
        self.ayah = ayah
        self.reference = reference
        self.deepLink = deepLink
    }
}

public enum WidgetAdhkarPeriodKindModel: String, Hashable, Codable, Sendable {
    case morning
    case evening
}

public enum WidgetBayaanNowModeKind: String, Hashable, Codable, Sendable {
    case listening
    case morningAdhkar
    case eveningAdhkar
    case bedtime
}

public struct BedtimeWidgetConfigModel: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let reciterId: String?
    public let reciterName: String?
    public let sleepMinutes: UInt32
    public let ambient: WidgetAmbientSoundKind?

    public init(
        surahId: UInt16 = 67,
        reciterId: String? = nil,
        reciterName: String? = nil,
        sleepMinutes: UInt32 = 30,
        ambient: WidgetAmbientSoundKind? = nil
    ) {
        self.surahId = surahId
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.sleepMinutes = sleepMinutes
        self.ambient = ambient
    }
}

public struct BedtimeWidgetStateModel: Hashable, Codable, Sendable {
    public let config: BedtimeWidgetConfigModel
    public let surahName: String
    public let sleepTimerActive: Bool
    public let sleepTimerEndsAtMs: Int64?
    public let relevance: Float

    public init(
        config: BedtimeWidgetConfigModel,
        surahName: String,
        sleepTimerActive: Bool,
        sleepTimerEndsAtMs: Int64?,
        relevance: Float
    ) {
        self.config = config
        self.surahName = surahName
        self.sleepTimerActive = sleepTimerActive
        self.sleepTimerEndsAtMs = sleepTimerEndsAtMs
        self.relevance = relevance
    }
}

public struct WidgetAdhkarSessionStateModel: Hashable, Codable, Sendable {
    public let period: WidgetAdhkarPeriodKindModel
    public let day: String
    public let index: UInt32
    public let remaining: UInt32
    public let completed: Bool
    public let startedAtMs: Int64?

    public init(
        period: WidgetAdhkarPeriodKindModel,
        day: String,
        index: UInt32,
        remaining: UInt32,
        completed: Bool,
        startedAtMs: Int64?
    ) {
        self.period = period
        self.day = day
        self.index = index
        self.remaining = remaining
        self.completed = completed
        self.startedAtMs = startedAtMs
    }
}

public enum WidgetAdhkarSessionActionKind: String, Hashable, Codable, Sendable {
    case next
    case prev
    case count
    case restart
}

public struct WidgetAdhkarSessionCompletionModel: Hashable, Codable, Sendable {
    public let category: String
    public let durationMs: Int64
    public let dhikrCount: UInt32
    public let completedAtMs: Int64

    public init(category: String, durationMs: Int64, dhikrCount: UInt32, completedAtMs: Int64) {
        self.category = category
        self.durationMs = durationMs
        self.dhikrCount = dhikrCount
        self.completedAtMs = completedAtMs
    }
}

public struct WidgetAdhkarSessionStepModel: Hashable, Codable, Sendable {
    public let state: WidgetAdhkarSessionStateModel
    public let completion: WidgetAdhkarSessionCompletionModel?

    public init(state: WidgetAdhkarSessionStateModel, completion: WidgetAdhkarSessionCompletionModel?) {
        self.state = state
        self.completion = completion
    }
}

public struct AdhkarWidgetStateModel: Hashable, Codable, Sendable {
    public let period: WidgetAdhkarPeriodKindModel
    public let superId: String
    public let sessionDay: String
    public let relevance: Float
    public let smallDeepLink: String
    public let sessionDeepLink: String

    public init(
        period: WidgetAdhkarPeriodKindModel,
        superId: String,
        sessionDay: String,
        relevance: Float,
        smallDeepLink: String,
        sessionDeepLink: String
    ) {
        self.period = period
        self.superId = superId
        self.sessionDay = sessionDay
        self.relevance = relevance
        self.smallDeepLink = smallDeepLink
        self.sessionDeepLink = sessionDeepLink
    }
}

public struct BayaanNowWidgetStateModel: Hashable, Codable, Sendable {
    public let mode: WidgetBayaanNowModeKind
    public let relevance: Float
    public let nextBoundaryMinutes: UInt32

    public init(mode: WidgetBayaanNowModeKind, relevance: Float, nextBoundaryMinutes: UInt32) {
        self.mode = mode
        self.relevance = relevance
        self.nextBoundaryMinutes = nextBoundaryMinutes
    }
}

public struct PinnedReciterRowModel: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let rewayatId: String?

    public init(surahId: UInt16, rewayatId: String?) {
        self.surahId = surahId
        self.rewayatId = rewayatId
    }
}

public enum PinnedReciterWidgetStateModel: Hashable, Codable, Sendable {
    case ready(id: String, name: String, artworkFile: String?, rows: [PinnedReciterRowModel])
    case unavailable
    case unset
}

public struct RecentlyPlayedWidgetShelfModel: Hashable, Codable, Sendable {
    public let tracks: [WidgetTrackModel]
    public let isSuggestion: Bool

    public init(tracks: [WidgetTrackModel], isSuggestion: Bool) {
        self.tracks = tracks
        self.isSuggestion = isSuggestion
    }
}

public enum LibraryShelfWidgetStateModel: Hashable, Codable, Sendable {
    case downloads(items: [WidgetShelfItemModel], count: UInt32, deepLink: String)
    case playlist(playlist: WidgetPlaylistModel, deepLink: String)
    case playlistUnavailable(deepLink: String)
    case noContent(deepLink: String)
}

public struct PlaybackControlSnapshotModel: Hashable, Codable, Sendable {
    public let isPlaying: Bool
    public let hasTrack: Bool
    public let surahName: String?
    public let reciterName: String?

    public init(isPlaying: Bool, hasTrack: Bool, surahName: String?, reciterName: String?) {
        self.isPlaying = isPlaying
        self.hasTrack = hasTrack
        self.surahName = surahName
        self.reciterName = reciterName
    }
}

public struct PlaySurahControlSnapshotModel: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let surahName: String
    public let defaultReciterId: String?
    public let defaultReciterName: String?

    public init(
        surahId: UInt16,
        surahName: String,
        defaultReciterId: String?,
        defaultReciterName: String?
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.defaultReciterId = defaultReciterId
        self.defaultReciterName = defaultReciterName
    }
}

public struct ControlWidgetsBundleModel: Hashable, Codable, Sendable {
    public let playbackControl: PlaybackControlSnapshotModel
    public let playSurahControl: PlaySurahControlSnapshotModel

    public init(
        playbackControl: PlaybackControlSnapshotModel,
        playSurahControl: PlaySurahControlSnapshotModel
    ) {
        self.playbackControl = playbackControl
        self.playSurahControl = playSurahControl
    }
}

public struct NowPlayingActivityAyahModel: Hashable, Codable, Sendable {
    public let number: UInt16
    public let count: UInt16
    public let text: String

    public init(number: UInt16, count: UInt16, text: String) {
        self.number = number
        self.count = count
        self.text = text
    }
}

public struct NowPlayingActivityStateModel: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let surahName: String
    public let reciterName: String
    public let artworkFile: String?
    public let isPlaying: Bool
    public let positionSec: Double
    public let durationSec: Double
    public let rate: Double
    public let anchorAt: Int64
    public let ayah: NowPlayingActivityAyahModel?
    public let deepLink: String

    public init(
        surahId: UInt16,
        surahName: String,
        reciterName: String,
        artworkFile: String?,
        isPlaying: Bool,
        positionSec: Double,
        durationSec: Double,
        rate: Double,
        anchorAt: Int64,
        ayah: NowPlayingActivityAyahModel?,
        deepLink: String
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterName = reciterName
        self.artworkFile = artworkFile
        self.isPlaying = isPlaying
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.rate = rate
        self.anchorAt = anchorAt
        self.ayah = ayah
        self.deepLink = deepLink
    }
}

public struct AdhkarSessionActivityStateModel: Hashable, Codable, Sendable {
    public let listTitle: String
    public let preview: String
    public let position: UInt32
    public let total: UInt32
    public let isPlaying: Bool
    public let deepLink: String

    public init(
        listTitle: String,
        preview: String,
        position: UInt32,
        total: UInt32,
        isPlaying: Bool,
        deepLink: String
    ) {
        self.listTitle = listTitle
        self.preview = preview
        self.position = position
        self.total = total
        self.isPlaying = isPlaying
        self.deepLink = deepLink
    }
}

public struct LiveActivitiesBundleModel: Hashable, Codable, Sendable {
    public let nowPlaying: NowPlayingActivityStateModel?
    public let adhkarSession: AdhkarSessionActivityStateModel?

    public init(
        nowPlaying: NowPlayingActivityStateModel? = nil,
        adhkarSession: AdhkarSessionActivityStateModel? = nil
    ) {
        self.nowPlaying = nowPlaying
        self.adhkarSession = adhkarSession
    }
}

public struct WidgetSituationalBundleModel: Hashable, Codable, Sendable {
    public let localYmd: String
    public let surahOfTheDay: UInt16
    public let ayahOfTheDay: AyahOfTheDayStateModel?
    public let bedtime: BedtimeWidgetStateModel
    public let spotlightReciter: WidgetSpotlightReciterModel?
    public let adhkar: AdhkarWidgetStateModel
    public let bayaanNow: BayaanNowWidgetStateModel
    public let recentlyPlayed: RecentlyPlayedWidgetShelfModel
    public let defaultLibraryShelf: LibraryShelfWidgetStateModel
    public let defaultPinnedReciter: PinnedReciterWidgetStateModel
    public let quickSurahIds: [UInt16]

    public init(
        localYmd: String,
        surahOfTheDay: UInt16,
        ayahOfTheDay: AyahOfTheDayStateModel?,
        bedtime: BedtimeWidgetStateModel,
        spotlightReciter: WidgetSpotlightReciterModel?,
        adhkar: AdhkarWidgetStateModel,
        bayaanNow: BayaanNowWidgetStateModel,
        recentlyPlayed: RecentlyPlayedWidgetShelfModel,
        defaultLibraryShelf: LibraryShelfWidgetStateModel,
        defaultPinnedReciter: PinnedReciterWidgetStateModel,
        quickSurahIds: [UInt16]
    ) {
        self.localYmd = localYmd
        self.surahOfTheDay = surahOfTheDay
        self.ayahOfTheDay = ayahOfTheDay
        self.bedtime = bedtime
        self.spotlightReciter = spotlightReciter
        self.adhkar = adhkar
        self.bayaanNow = bayaanNow
        self.recentlyPlayed = recentlyPlayed
        self.defaultLibraryShelf = defaultLibraryShelf
        self.defaultPinnedReciter = defaultPinnedReciter
        self.quickSurahIds = quickSurahIds
    }
}

public struct CompleteWidgetBundleModel: Hashable, Codable, Sendable {
    public let snapshot: WidgetSnapshotDocumentModel
    public let content: WidgetContentDocumentModel
    public let catalog: WidgetCatalogDocumentModel
    public let situational: WidgetSituationalBundleModel
    public let controls: ControlWidgetsBundleModel
    public let liveActivities: LiveActivitiesBundleModel

    public init(
        snapshot: WidgetSnapshotDocumentModel,
        content: WidgetContentDocumentModel,
        catalog: WidgetCatalogDocumentModel,
        situational: WidgetSituationalBundleModel,
        controls: ControlWidgetsBundleModel,
        liveActivities: LiveActivitiesBundleModel
    ) {
        self.snapshot = snapshot
        self.content = content
        self.catalog = catalog
        self.situational = situational
        self.controls = controls
        self.liveActivities = liveActivities
    }
}

public struct WidgetReloadCascadePlanModel: Hashable, Codable, Sendable {
    public let widgets: [WidgetKindModel]
    public let controlWidgets: [String]

    public init(widgets: [WidgetKindModel], controlWidgets: [String]) {
        self.widgets = widgets
        self.controlWidgets = controlWidgets
    }
}

public struct WidgetCoverageReportModel: Hashable, Codable, Sendable {
    public let iosWidgetsCovered: [WidgetKindModel]
    public let androidGlanceWidgetsCovered: [WidgetKindModel]
    public let configurableWidgetsCovered: [WidgetKindModel]
    public let iosControlWidgetsCovered: [String]
    public let iosLiveActivitiesCovered: [String]
    public let errors: [String]
    public let isComplete: Bool

    public init(
        iosWidgetsCovered: [WidgetKindModel],
        androidGlanceWidgetsCovered: [WidgetKindModel],
        configurableWidgetsCovered: [WidgetKindModel],
        iosControlWidgetsCovered: [String],
        iosLiveActivitiesCovered: [String],
        errors: [String],
        isComplete: Bool
    ) {
        self.iosWidgetsCovered = iosWidgetsCovered
        self.androidGlanceWidgetsCovered = androidGlanceWidgetsCovered
        self.configurableWidgetsCovered = configurableWidgetsCovered
        self.iosControlWidgetsCovered = iosControlWidgetsCovered
        self.iosLiveActivitiesCovered = iosLiveActivitiesCovered
        self.errors = errors
        self.isComplete = isComplete
    }
}

public struct WidgetSnapshotModel: Hashable, Codable, Sendable {
    public let generatedAtMs: Int64
    public let localYmd: String
    public let surahOfTheDay: UInt16
    public let situationalSurah: SituationalSurahPromptModel?
    public let adhkarTimeWindow: AdhkarTimeWindowKind
    public let situationalAdhkarSuperId: String?
    public let adhkarDailySummary: AdhkarDailySummaryModel
    public let lastListened: ListeningHistoryRecord?
    public let readingProgress: ReadingProgressModel?
    public let activeChannel: AudioChannelKind
    public let playbackState: PlaybackState
    public let bundle: CompleteWidgetBundleModel?
    public let snapshotJson: String
    public let contentJson: String
    public let catalogJson: String
    public let coveredIosWidgets: [WidgetKindModel]
    public let coveredAndroidGlanceWidgets: [WidgetKindModel]
    public let configurableWidgets: [WidgetKindModel]

    public init(
        generatedAtMs: Int64,
        localYmd: String,
        surahOfTheDay: UInt16,
        situationalSurah: SituationalSurahPromptModel?,
        adhkarTimeWindow: AdhkarTimeWindowKind,
        situationalAdhkarSuperId: String?,
        adhkarDailySummary: AdhkarDailySummaryModel,
        lastListened: ListeningHistoryRecord?,
        readingProgress: ReadingProgressModel?,
        activeChannel: AudioChannelKind,
        playbackState: PlaybackState,
        bundle: CompleteWidgetBundleModel?,
        snapshotJson: String,
        contentJson: String,
        catalogJson: String,
        coveredIosWidgets: [WidgetKindModel],
        coveredAndroidGlanceWidgets: [WidgetKindModel],
        configurableWidgets: [WidgetKindModel]
    ) {
        self.generatedAtMs = generatedAtMs
        self.localYmd = localYmd
        self.surahOfTheDay = surahOfTheDay
        self.situationalSurah = situationalSurah
        self.adhkarTimeWindow = adhkarTimeWindow
        self.situationalAdhkarSuperId = situationalAdhkarSuperId
        self.adhkarDailySummary = adhkarDailySummary
        self.lastListened = lastListened
        self.readingProgress = readingProgress
        self.activeChannel = activeChannel
        self.playbackState = playbackState
        self.bundle = bundle
        self.snapshotJson = snapshotJson
        self.contentJson = contentJson
        self.catalogJson = catalogJson
        self.coveredIosWidgets = coveredIosWidgets
        self.coveredAndroidGlanceWidgets = coveredAndroidGlanceWidgets
        self.configurableWidgets = configurableWidgets
    }
}

public struct PlannedTasbeehOpModel: Hashable, Codable, Sendable {
    public let dhikrKey: String
    public let reset: Bool
    public let increments: UInt32
    public let targetCount: UInt32?

    public init(dhikrKey: String, reset: Bool, increments: UInt32, targetCount: UInt32?) {
        self.dhikrKey = dhikrKey
        self.reset = reset
        self.increments = increments
        self.targetCount = targetCount
    }
}

public struct TasbeehReconciliationReportModel: Hashable, Codable, Sendable {
    public let localYmd: String
    public let appliedIncrements: UInt32
    public let resetsApplied: UInt32
    public let staleEntriesDropped: UInt32
    public let perDhikrOps: [PlannedTasbeehOpModel]

    public init(
        localYmd: String,
        appliedIncrements: UInt32,
        resetsApplied: UInt32,
        staleEntriesDropped: UInt32,
        perDhikrOps: [PlannedTasbeehOpModel]
    ) {
        self.localYmd = localYmd
        self.appliedIncrements = appliedIncrements
        self.resetsApplied = resetsApplied
        self.staleEntriesDropped = staleEntriesDropped
        self.perDhikrOps = perDhikrOps
    }
}

// MARK: - M9 CarPlay & Android Auto (`IR-AND-003`)

public enum CarTabKindModel: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case home
    case library
    case reciters
    case surahs

    public var id: String { rawValue }
}

public struct CarPlayTabBarPlanModel: Hashable, Codable, Sendable {
    public let titledTabs: [CarTabKindModel]
    public let detachedSearchTabEnabled: Bool

    public init(titledTabs: [CarTabKindModel], detachedSearchTabEnabled: Bool) {
        self.titledTabs = titledTabs
        self.detachedSearchTabEnabled = detachedSearchTabEnabled
    }
}

public enum CarIconNameKind: String, Hashable, Codable, Sendable {
    case loved
    case playlists
    case downloads
    case uploads
    case reciters
    case random
    case playlist
}

public enum CarArtworkModel: Hashable, Codable, Sendable {
    case surah(surahId: UInt16)
    case url(url: String)
    case asset(uri: String)
    case monogram(label: String, hex: String)
    case color(label: String, hex: String)
    case icon(name: CarIconNameKind, hex: String?)
}

public enum CarPlayRequestModel: Hashable, Codable, Sendable {
    case surah(reciterId: String, rewayatId: String, surahId: UInt16, startAt: Double?)
    case playlist(playlistId: String, system: Bool, startIndex: UInt32?)
    case loved(shuffle: Bool?, startIndex: UInt32?)
    case downloads(startIndex: UInt32?)
    case uploads(startIndex: UInt32?)
    case resume(recitationId: String?)
    case random
}

public enum CarBrowseTargetModel: Hashable, Codable, Sendable {
    case list(listId: String)
    case reciter(reciterId: String)
    case surahReciters(surahId: UInt16)
}

public enum CarItemActionModel: Hashable, Codable, Sendable {
    case play(request: CarPlayRequestModel)
    case browse(target: CarBrowseTargetModel)
}

public enum CarCompletionStatusKind: String, Hashable, Codable, Sendable {
    case notPlayed
    case partiallyPlayed
    case fullyPlayed
}

public enum CarSectionStyleKind: String, Hashable, Codable, Sendable {
    case rows
    case cards
    case circles
}

public struct CarItemModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let artwork: CarArtworkModel
    public let progress: Double?
    public let duration: Double?
    public let completionStatus: CarCompletionStatusKind
    public let isDownloaded: Bool
    public let action: CarItemActionModel

    public init(
        id: String,
        title: String,
        subtitle: String?,
        artwork: CarArtworkModel,
        progress: Double?,
        duration: Double?,
        completionStatus: CarCompletionStatusKind,
        isDownloaded: Bool,
        action: CarItemActionModel
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.artwork = artwork
        self.progress = progress
        self.duration = duration
        self.completionStatus = completionStatus
        self.isDownloaded = isDownloaded
        self.action = action
    }
}

public struct CarSectionModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let style: CarSectionStyleKind
    public let items: [CarItemModel]

    public init(id: String, title: String, style: CarSectionStyleKind, items: [CarItemModel]) {
        self.id = id
        self.title = title
        self.style = style
        self.items = items
    }
}

public struct CarListModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let items: [CarItemModel]

    public init(id: String, title: String, items: [CarItemModel]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public struct CarRewayahModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let style: String
    public let surahIds: [UInt16]

    public init(id: String, name: String, style: String, surahIds: [UInt16]) {
        self.id = id
        self.name = name
        self.style = style
        self.surahIds = surahIds
    }
}

public struct CarReciterModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let artwork: CarArtworkModel
    public let isFavorite: Bool
    public let rewayat: [CarRewayahModel]

    public init(
        id: String,
        name: String,
        artwork: CarArtworkModel,
        isFavorite: Bool,
        rewayat: [CarRewayahModel]
    ) {
        self.id = id
        self.name = name
        self.artwork = artwork
        self.isFavorite = isFavorite
        self.rewayat = rewayat
    }
}

public struct CarSurahModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt16
    public let name: String
    public let nameArabic: String
    public let translation: String
    public let versesCount: UInt16

    public init(
        id: UInt16,
        name: String,
        nameArabic: String,
        translation: String,
        versesCount: UInt16
    ) {
        self.id = id
        self.name = name
        self.nameArabic = nameArabic
        self.translation = translation
        self.versesCount = versesCount
    }
}

public struct CarJuzGroupModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { number }
    public let number: UInt8
    public let endNumber: UInt8
    public let title: String
    public let surahIds: [UInt16]

    public init(number: UInt8, endNumber: UInt8, title: String, surahIds: [UInt16]) {
        self.number = number
        self.endNumber = endNumber
        self.title = title
        self.surahIds = surahIds
    }
}

public struct CarVoiceSearchMetadataModel: Hashable, Codable, Sendable {
    public let reciterVocabulary: [String]
    public let playlistVocabulary: [String]
    public let librarySurahCount: UInt16
    public let listAliases: [String: [String]]
    public let reciterSeparators: [String]
    public let honorifics: [String]

    public init(
        reciterVocabulary: [String],
        playlistVocabulary: [String],
        librarySurahCount: UInt16,
        listAliases: [String: [String]],
        reciterSeparators: [String],
        honorifics: [String]
    ) {
        self.reciterVocabulary = reciterVocabulary
        self.playlistVocabulary = playlistVocabulary
        self.librarySurahCount = librarySurahCount
        self.listAliases = listAliases
        self.reciterSeparators = reciterSeparators
        self.honorifics = honorifics
    }
}

public enum CarVoiceMatchKindModel: String, Hashable, Codable, Sendable {
    case item
    case playlist
}

public struct CarVoiceMatchModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { identifier }
    public let request: CarPlayRequestModel
    public let identifier: String
    public let title: String
    public let artist: String?
    public let artwork: CarArtworkModel
    public let kind: CarVoiceMatchKindModel
    public let score: UInt32

    public init(
        request: CarPlayRequestModel,
        identifier: String,
        title: String,
        artist: String?,
        artwork: CarArtworkModel,
        kind: CarVoiceMatchKindModel,
        score: UInt32
    ) {
        self.request = request
        self.identifier = identifier
        self.title = title
        self.artist = artist
        self.artwork = artwork
        self.kind = kind
        self.score = score
    }
}

public struct CarCoverageReportModel: Hashable, Codable, Sendable {
    public let rootTabs: [CarTabKindModel]
    public let recitersCount: UInt32
    public let surahsCount: UInt32
    public let juzSpanComplete: Bool
    public let juz30Count: UInt32
    public let searchRecentsCount: UInt32
    public let surahArtworkBase: String
    public let voiceAliasesPresent: Bool
    public let errors: [String]
    public let isValid: Bool

    public init(
        rootTabs: [CarTabKindModel],
        recitersCount: UInt32,
        surahsCount: UInt32,
        juzSpanComplete: Bool,
        juz30Count: UInt32,
        searchRecentsCount: UInt32,
        surahArtworkBase: String,
        voiceAliasesPresent: Bool,
        errors: [String],
        isValid: Bool
    ) {
        self.rootTabs = rootTabs
        self.recitersCount = recitersCount
        self.surahsCount = surahsCount
        self.juzSpanComplete = juzSpanComplete
        self.juz30Count = juz30Count
        self.searchRecentsCount = searchRecentsCount
        self.surahArtworkBase = surahArtworkBase
        self.voiceAliasesPresent = voiceAliasesPresent
        self.errors = errors
        self.isValid = isValid
    }
}

public struct CarSnapshotModel: Hashable, Codable, Sendable {
    public let generatedAtMs: Int64
    public let localYmd: String
    public let tabs: [CarTabKindModel]
    public let searchTabEnabled: Bool
    public let surahOfTheDay: UInt16
    public let situationalSurah: SituationalSurahPromptModel?
    public let adhkarTimeWindow: AdhkarTimeWindowKind
    public let situationalAdhkarSuperId: String?
    public let recents: [ListeningHistoryRecord]
    public let favoriteReciters: [FavoriteReciterRecord]
    public let favoriteSurahs: [FavoriteSurahRecord]
    public let userPlaylists: [UserPlaylistRecord]
    public let systemPlaylists: [SystemPlaylistSpec]
    public let featuredReciters: [CatalogReciter]
    public let surahsCount: UInt16
    public let surahArtworkBase: String
    public let topReciterId: String?
    public let homeSections: [CarSectionModel]
    public let libraryItems: [CarItemModel]
    public let lists: [CarListModel]
    public let reciters: [CarReciterModel]
    public let totalRecitersBeforeCap: UInt32
    public let surahs: [CarSurahModel]
    public let juzGroups: [CarJuzGroupModel]
    public let juz30Groups: [CarJuzGroupModel]
    public let downloadedKeys: [String]
    public let searchRecents: [CarItemModel]
    public let voiceSearch: CarVoiceSearchMetadataModel?
    public let snapshotJson: String

    public init(
        generatedAtMs: Int64,
        localYmd: String,
        tabs: [CarTabKindModel],
        searchTabEnabled: Bool,
        surahOfTheDay: UInt16,
        situationalSurah: SituationalSurahPromptModel?,
        adhkarTimeWindow: AdhkarTimeWindowKind,
        situationalAdhkarSuperId: String?,
        recents: [ListeningHistoryRecord],
        favoriteReciters: [FavoriteReciterRecord],
        favoriteSurahs: [FavoriteSurahRecord],
        userPlaylists: [UserPlaylistRecord],
        systemPlaylists: [SystemPlaylistSpec],
        featuredReciters: [CatalogReciter],
        surahsCount: UInt16,
        surahArtworkBase: String,
        topReciterId: String?,
        homeSections: [CarSectionModel],
        libraryItems: [CarItemModel],
        lists: [CarListModel],
        reciters: [CarReciterModel],
        totalRecitersBeforeCap: UInt32,
        surahs: [CarSurahModel],
        juzGroups: [CarJuzGroupModel],
        juz30Groups: [CarJuzGroupModel],
        downloadedKeys: [String],
        searchRecents: [CarItemModel],
        voiceSearch: CarVoiceSearchMetadataModel?,
        snapshotJson: String
    ) {
        self.generatedAtMs = generatedAtMs
        self.localYmd = localYmd
        self.tabs = tabs
        self.searchTabEnabled = searchTabEnabled
        self.surahOfTheDay = surahOfTheDay
        self.situationalSurah = situationalSurah
        self.adhkarTimeWindow = adhkarTimeWindow
        self.situationalAdhkarSuperId = situationalAdhkarSuperId
        self.recents = recents
        self.favoriteReciters = favoriteReciters
        self.favoriteSurahs = favoriteSurahs
        self.userPlaylists = userPlaylists
        self.systemPlaylists = systemPlaylists
        self.featuredReciters = featuredReciters
        self.surahsCount = surahsCount
        self.surahArtworkBase = surahArtworkBase
        self.topReciterId = topReciterId
        self.homeSections = homeSections
        self.libraryItems = libraryItems
        self.lists = lists
        self.reciters = reciters
        self.totalRecitersBeforeCap = totalRecitersBeforeCap
        self.surahs = surahs
        self.juzGroups = juzGroups
        self.juz30Groups = juz30Groups
        self.downloadedKeys = downloadedKeys
        self.searchRecents = searchRecents
        self.voiceSearch = voiceSearch
        self.snapshotJson = snapshotJson
    }
}

// MARK: - Round 2 Remediation Domain Models (M8-M1, M8-M4, M8-B2, M9-M2)

public struct StorageUsageSummaryModel: Hashable, Codable, Sendable {
    public let disk: StorageBreakdownModel
    public let usage: StorageUsageBreakdownInputModel
    public let segments: StorageBarSegmentsModel
    public let tilawaModelsSubdir: String
    public let legacyTilawaModelsSubdir: String

    public init(
        disk: StorageBreakdownModel,
        usage: StorageUsageBreakdownInputModel,
        segments: StorageBarSegmentsModel,
        tilawaModelsSubdir: String,
        legacyTilawaModelsSubdir: String
    ) {
        self.disk = disk
        self.usage = usage
        self.segments = segments
        self.tilawaModelsSubdir = tilawaModelsSubdir
        self.legacyTilawaModelsSubdir = legacyTilawaModelsSubdir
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

public struct TelemetryConfigModel: Hashable, Codable, Sendable {
    public let posthogHost: String
    public let posthogFlushAt: UInt32
    public let posthogFlushIntervalMs: UInt64
    public let posthogPlatform: String
    public let sentryTracesSampleRate: Double
    public let sentryAutoSessionTracking: Bool
    public let analyticsConsentStorageKey: String
    public let analyticsOptOutDefault: Bool
    public let errorBoundaryMaxSessionRetries: UInt32

    public init(
        posthogHost: String,
        posthogFlushAt: UInt32,
        posthogFlushIntervalMs: UInt64,
        posthogPlatform: String,
        sentryTracesSampleRate: Double,
        sentryAutoSessionTracking: Bool,
        analyticsConsentStorageKey: String,
        analyticsOptOutDefault: Bool,
        errorBoundaryMaxSessionRetries: UInt32
    ) {
        self.posthogHost = posthogHost
        self.posthogFlushAt = posthogFlushAt
        self.posthogFlushIntervalMs = posthogFlushIntervalMs
        self.posthogPlatform = posthogPlatform
        self.sentryTracesSampleRate = sentryTracesSampleRate
        self.sentryAutoSessionTracking = sentryAutoSessionTracking
        self.analyticsConsentStorageKey = analyticsConsentStorageKey
        self.analyticsOptOutDefault = analyticsOptOutDefault
        self.errorBoundaryMaxSessionRetries = errorBoundaryMaxSessionRetries
    }
}

public struct WidgetSnapshotOptionsModel: Hashable, Codable, Sendable {
    public var cachedSurahArtworkIds: [UInt16]
    public var cachedReciterArtworkIds: [String]
    public var configuredPlaySurahControlId: UInt16?
    public var adhkarFeatureEnabled: Bool?
    public var bedtimeFeatureEnabled: Bool?
    public var lastReadOpeningTextOverride: String?

    public init(
        cachedSurahArtworkIds: [UInt16] = [],
        cachedReciterArtworkIds: [String] = [],
        configuredPlaySurahControlId: UInt16? = nil,
        adhkarFeatureEnabled: Bool? = nil,
        bedtimeFeatureEnabled: Bool? = nil,
        lastReadOpeningTextOverride: String? = nil
    ) {
        self.cachedSurahArtworkIds = cachedSurahArtworkIds
        self.cachedReciterArtworkIds = cachedReciterArtworkIds
        self.configuredPlaySurahControlId = configuredPlaySurahControlId
        self.adhkarFeatureEnabled = adhkarFeatureEnabled
        self.bedtimeFeatureEnabled = bedtimeFeatureEnabled
        self.lastReadOpeningTextOverride = lastReadOpeningTextOverride
    }
}

public struct WidgetArtworkRequestsModel: Hashable, Codable, Sendable {
    public let surahIds: [UInt16]
    public let reciterIds: [String]

    public init(surahIds: [UInt16] = [], reciterIds: [String] = []) {
        self.surahIds = surahIds
        self.reciterIds = reciterIds
    }
}

public struct WidgetPendingEventModel: Hashable, Codable, Sendable {
    public let name: String
    public let propsJson: String
    public let completedAtMs: Int64?

    public init(name: String, propsJson: String, completedAtMs: Int64?) {
        self.name = name
        self.propsJson = propsJson
        self.completedAtMs = completedAtMs
    }
}
