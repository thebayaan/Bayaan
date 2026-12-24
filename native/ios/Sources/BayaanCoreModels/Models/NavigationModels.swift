import Foundation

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

/// A recent reading place in the mushaf (`FfiRecentRead` mirror).
public struct RecentReadModel: Hashable, Codable, Sendable {
    /// `nil` only for a place imported without one.
    public let surahId: UInt16?
    public let page: UInt16
    public let timestampMs: Int64

    public init(surahId: UInt16?, page: UInt16, timestampMs: Int64) {
        self.surahId = surahId
        self.page = page
        self.timestampMs = timestampMs
    }
}
