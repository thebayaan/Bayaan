import Foundation

public struct RecommendedContentModel: Hashable, Codable, Sendable {
    public let language: LanguageCode
    public let translationId: String?
    public let tafseerId: String?
    public let needsTranslation: Bool
    public let defaultActiveTranslations: [String]
    public let defaultActiveTafseer: String?

    public init(
        language: LanguageCode,
        translationId: String?,
        tafseerId: String?,
        needsTranslation: Bool,
        defaultActiveTranslations: [String],
        defaultActiveTafseer: String?
    ) {
        self.language = language
        self.translationId = translationId
        self.tafseerId = tafseerId
        self.needsTranslation = needsTranslation
        self.defaultActiveTranslations = defaultActiveTranslations
        self.defaultActiveTafseer = defaultActiveTafseer
    }
}

/// Strictly the 12 `branding.js` Home shelves (NO Khatmah shelf).
public enum HomeShelfKindModel: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case continueListening
    case newToQuran
    case favorites
    case featured
    case adhkar
    case followAlong
    case playlists
    case exclusives
    case tajweed
    case memorization
    case rewayat
    case collection

    public var id: String { rawValue }
}

public enum HomeShelfVariantModel: String, Hashable, Codable, Sendable {
    case recent
    case `default`
    case circular
    case adhkarHorizontal
    case playlist
    case featured
    case rewayat
}

public struct HomeShelfCardMetricsModel: Hashable, Codable, Sendable {
    public let widthPt: UInt16
    public let heightPt: UInt16?
    public let borderRadiusPt: UInt16

    public init(widthPt: UInt16, heightPt: UInt16?, borderRadiusPt: UInt16) {
        self.widthPt = widthPt
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
    }
}

public struct HomeShelfActionModel: Hashable, Codable, Sendable {
    public let labelI18nKey: String
    public let labelEn: String
    public let route: String?

    public init(labelI18nKey: String, labelEn: String, route: String?) {
        self.labelI18nKey = labelI18nKey
        self.labelEn = labelEn
        self.route = route
    }
}

public struct HomeRewayahCardModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { slug }
    public let slug: String
    public let displayName: String
    public let canonicalName: String
    public let teacher: String
    public let student: String
    public let mushafRewayah: RewayahId?
    public let reciterCount: UInt32

    public init(
        slug: String,
        displayName: String,
        canonicalName: String,
        teacher: String,
        student: String,
        mushafRewayah: RewayahId?,
        reciterCount: UInt32
    ) {
        self.slug = slug
        self.displayName = displayName
        self.canonicalName = canonicalName
        self.teacher = teacher
        self.student = student
        self.mushafRewayah = mushafRewayah
        self.reciterCount = reciterCount
    }
}

public struct HomeSystemPlaylistModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let description: String
    public let backgroundColor: String
    public let surahIds: [UInt16]

    public init(
        id: String,
        title: String,
        subtitle: String?,
        description: String,
        backgroundColor: String,
        surahIds: [UInt16]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.description = description
        self.backgroundColor = backgroundColor
        self.surahIds = surahIds
    }
}

public struct IpadShelfLayoutModel: Hashable, Codable, Sendable {
    public let numColumns: UInt32
    public let cardWidth: Double
    public let avatarWidth: Double
    public let leadingPadding: Double
    public let gap: Double

    public init(
        numColumns: UInt32,
        cardWidth: Double,
        avatarWidth: Double,
        leadingPadding: Double,
        gap: Double
    ) {
        self.numColumns = numColumns
        self.cardWidth = cardWidth
        self.avatarWidth = avatarWidth
        self.leadingPadding = leadingPadding
        self.gap = gap
    }
}

public enum LocalDayPartModel: String, Hashable, Codable, Sendable {
    case morning
    case afternoon
    case evening
    case night
}

public enum BayaanNowModeModel: String, Hashable, Codable, Sendable {
    case listening
    case morningAdhkar
    case eveningAdhkar
    case bedtime
}

public struct SituationalSurahPromptModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let reasonKey: String

    public init(surah: UInt16, reasonKey: String) {
        self.surah = surah
        self.reasonKey = reasonKey
    }
}

public enum SituationalPickTargetModel: Hashable, Codable, Sendable {
    case surah(surahId: UInt16, reciterId: String?, rewayatId: String?)
    case systemPlaylist(playlistId: String, surahIds: [UInt16], color: String)
}

public struct SituationalPickModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let priority: UInt8
    public let target: SituationalPickTargetModel

    public init(
        id: String,
        title: String,
        subtitle: String,
        priority: UInt8,
        target: SituationalPickTargetModel
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.priority = priority
        self.target = target
    }
}

public struct HomeSituationalContextModel: Hashable, Codable, Sendable {
    public let dayPart: LocalDayPartModel
    public let isFridayKahfWindow: Bool
    public let isBedtimeMulkWindow: Bool
    public let surahOfTheDay: UInt16
    public let situationalSurah: SituationalSurahPromptModel?
    public let adhkarClockWindow: AdhkarTimeWindowKind
    public let adhkarWidgetPeriod: AdhkarTimeWindowKind
    public let situationalAdhkarSuperId: String?
    public let bayaanNowMode: BayaanNowModeModel
    public let bayaanNowRelevance: Double
    public let situationalPicks: [SituationalPickModel]
    public let situationalAdhkarOrder: [String]
    public let situationalPlaylistOrder: [HomeSystemPlaylistModel]
    public let situationalReciters: [CatalogReciter]

    public init(
        dayPart: LocalDayPartModel,
        isFridayKahfWindow: Bool,
        isBedtimeMulkWindow: Bool,
        surahOfTheDay: UInt16,
        situationalSurah: SituationalSurahPromptModel?,
        adhkarClockWindow: AdhkarTimeWindowKind,
        adhkarWidgetPeriod: AdhkarTimeWindowKind,
        situationalAdhkarSuperId: String?,
        bayaanNowMode: BayaanNowModeModel,
        bayaanNowRelevance: Double,
        situationalPicks: [SituationalPickModel],
        situationalAdhkarOrder: [String],
        situationalPlaylistOrder: [HomeSystemPlaylistModel],
        situationalReciters: [CatalogReciter]
    ) {
        self.dayPart = dayPart
        self.isFridayKahfWindow = isFridayKahfWindow
        self.isBedtimeMulkWindow = isBedtimeMulkWindow
        self.surahOfTheDay = surahOfTheDay
        self.situationalSurah = situationalSurah
        self.adhkarClockWindow = adhkarClockWindow
        self.adhkarWidgetPeriod = adhkarWidgetPeriod
        self.situationalAdhkarSuperId = situationalAdhkarSuperId
        self.bayaanNowMode = bayaanNowMode
        self.bayaanNowRelevance = bayaanNowRelevance
        self.situationalPicks = situationalPicks
        self.situationalAdhkarOrder = situationalAdhkarOrder
        self.situationalPlaylistOrder = situationalPlaylistOrder
        self.situationalReciters = situationalReciters
    }
}

public struct ContinueReadingStateModel: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let surahName: String
    public let surahNameArabic: String
    public let ayah: UInt16?
    public let page: UInt16
    public let juz: UInt8
    public let updatedAtMs: Int64

    public init(
        surahId: UInt16,
        surahName: String,
        surahNameArabic: String,
        ayah: UInt16?,
        page: UInt16,
        juz: UInt8,
        updatedAtMs: Int64
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.surahNameArabic = surahNameArabic
        self.ayah = ayah
        self.page = page
        self.juz = juz
        self.updatedAtMs = updatedAtMs
    }
}

public struct ActiveAdhkarSessionSummaryModel: Hashable, Codable, Sendable {
    public let listId: String
    public let listTitle: String
    public let dhikrId: String
    public let currentIndex: UInt32
    public let totalItems: UInt32
    public let isPlaying: Bool

    public init(
        listId: String,
        listTitle: String,
        dhikrId: String,
        currentIndex: UInt32,
        totalItems: UInt32,
        isPlaying: Bool
    ) {
        self.listId = listId
        self.listTitle = listTitle
        self.dhikrId = dhikrId
        self.currentIndex = currentIndex
        self.totalItems = totalItems
        self.isPlaying = isPlaying
    }
}

public struct HomeRecentActivityItemModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { entry.id }
    public let entry: ListeningHistoryRecord
    public let remainingLabel: String
    public let progressFraction: Double

    public init(entry: ListeningHistoryRecord, remainingLabel: String, progressFraction: Double) {
        self.entry = entry
        self.remainingLabel = remainingLabel
        self.progressFraction = progressFraction
    }
}

public enum HomePinnedKindModel: String, Hashable, Codable, Sendable {
    case activeAdhkarSession
    case readingBookmark
    case savedAdhkarCollection
    case custom
}

public struct HomePinnedItemModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let kind: HomePinnedKindModel
    public let title: String
    public let subtitle: String?
    public let route: String

    public init(
        id: String,
        kind: HomePinnedKindModel,
        title: String,
        subtitle: String? = nil,
        route: String
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.route = route
    }
}

public struct LastCompletedRecitationModel: Hashable, Codable, Sendable {
    public let reciterId: String
    public let rewayatId: String
    public let surahId: UInt16
    public let availableSurahIds: [UInt16]

    public init(
        reciterId: String,
        rewayatId: String,
        surahId: UInt16,
        availableSurahIds: [UInt16]
    ) {
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.surahId = surahId
        self.availableSurahIds = availableSurahIds
    }
}

public struct HomeRowConfigEntryModel: Hashable, Codable, Sendable {
    public let kind: HomeShelfKindModel
    public let enabled: Bool

    public init(kind: HomeShelfKindModel, enabled: Bool) {
        self.kind = kind
        self.enabled = enabled
    }
}

public struct HomeFeedOptionsModel: Hashable, Codable, Sendable {
    public var sessionSeed: Int64
    public var recitersViewOpenCount: UInt32
    public var timestampsRegistryLoaded: Bool
    public var activeAdhkarSession: ActiveAdhkarSessionSummaryModel?
    public var isAudioPlaying: Bool
    public var rowConfig: [HomeRowConfigEntryModel]?
    public var lastCompletedRecitation: LastCompletedRecitationModel?
    public var customPinnedItems: [HomePinnedItemModel]
    public var recentLimit: UInt32

    public init(
        sessionSeed: Int64 = 1,
        recitersViewOpenCount: UInt32 = 0,
        timestampsRegistryLoaded: Bool = true,
        activeAdhkarSession: ActiveAdhkarSessionSummaryModel? = nil,
        isAudioPlaying: Bool = false,
        rowConfig: [HomeRowConfigEntryModel]? = nil,
        lastCompletedRecitation: LastCompletedRecitationModel? = nil,
        customPinnedItems: [HomePinnedItemModel] = [],
        recentLimit: UInt32 = 12
    ) {
        self.sessionSeed = sessionSeed
        self.recitersViewOpenCount = recitersViewOpenCount
        self.timestampsRegistryLoaded = timestampsRegistryLoaded
        self.activeAdhkarSession = activeAdhkarSession
        self.isAudioPlaying = isAudioPlaying
        self.rowConfig = rowConfig
        self.lastCompletedRecitation = lastCompletedRecitation
        self.customPinnedItems = customPinnedItems
        self.recentLimit = recentLimit
    }
}

public struct HomeRichShelfModel: Hashable, Codable, Sendable, Identifiable {
    public let order: UInt8
    public let id: String
    public let kind: HomeShelfKindModel
    public let titleI18nKey: String
    public let titleEn: String
    public let variant: HomeShelfVariantModel
    public let enabled: Bool
    public let isVisible: Bool
    public let headerAction: HomeShelfActionModel?
    public let cardMetricsPhone: HomeShelfCardMetricsModel
    public let showAdhkarSessionTile: Bool
    public let reciters: [CatalogReciter]
    public let userPlaylists: [UserPlaylistRecord]
    public let adhkarCategories: [AdhkarSuperCategoryModel]
    public let rewayat: [HomeRewayahCardModel]
    public let listeningHistory: [ListeningHistoryRecord]

    public init(
        order: UInt8,
        id: String,
        kind: HomeShelfKindModel,
        titleI18nKey: String,
        titleEn: String,
        variant: HomeShelfVariantModel,
        enabled: Bool,
        isVisible: Bool,
        headerAction: HomeShelfActionModel?,
        cardMetricsPhone: HomeShelfCardMetricsModel,
        showAdhkarSessionTile: Bool,
        reciters: [CatalogReciter],
        userPlaylists: [UserPlaylistRecord],
        adhkarCategories: [AdhkarSuperCategoryModel],
        rewayat: [HomeRewayahCardModel],
        listeningHistory: [ListeningHistoryRecord]
    ) {
        self.order = order
        self.id = id
        self.kind = kind
        self.titleI18nKey = titleI18nKey
        self.titleEn = titleEn
        self.variant = variant
        self.enabled = enabled
        self.isVisible = isVisible
        self.headerAction = headerAction
        self.cardMetricsPhone = cardMetricsPhone
        self.showAdhkarSessionTile = showAdhkarSessionTile
        self.reciters = reciters
        self.userPlaylists = userPlaylists
        self.adhkarCategories = adhkarCategories
        self.rewayat = rewayat
        self.listeningHistory = listeningHistory
    }
}

public struct HomeRichFeedModel: Hashable, Codable, Sendable {
    public let localYmd: String
    public let generatedAtMs: Int64
    public let sessionSeed: Int64
    public let heroCards: HomeHeroBundleModel
    public let situational: HomeSituationalContextModel
    public let continueReading: ContinueReadingStateModel?
    public let recentActivity: [HomeRecentActivityItemModel]
    public let pinnedItems: [HomePinnedItemModel]
    public let shelves: [HomeRichShelfModel]

    public init(
        localYmd: String,
        generatedAtMs: Int64,
        sessionSeed: Int64,
        heroCards: HomeHeroBundleModel,
        situational: HomeSituationalContextModel,
        continueReading: ContinueReadingStateModel?,
        recentActivity: [HomeRecentActivityItemModel],
        pinnedItems: [HomePinnedItemModel],
        shelves: [HomeRichShelfModel]
    ) {
        self.localYmd = localYmd
        self.generatedAtMs = generatedAtMs
        self.sessionSeed = sessionSeed
        self.heroCards = heroCards
        self.situational = situational
        self.continueReading = continueReading
        self.recentActivity = recentActivity
        self.pinnedItems = pinnedItems
        self.shelves = shelves
    }
}

public enum HomeCardVariantModel: String, Hashable, Codable, Sendable {
    case recent
    case reciter
}

public enum HomeCardActionIdModel: String, Hashable, Codable, Sendable, Identifiable {
    case `continue`
    case queue
    case reciter
    case favorite
    case love
    case collection
    case share
    case remove

    public var id: String { rawValue }
}

public struct HomeCardOptionsInputModel: Hashable, Codable, Sendable {
    public let reciterId: String
    public let reciterName: String
    public let surahId: UInt16?
    public let surahName: String?
    public let rewayatId: String?
    public let userRecitationId: String?
    public let uploadResolved: Bool
    public let uploadReciterId: String?
    public let uploadSurahId: UInt16?
    public let isFavoriteReciter: Bool
    public let isLoved: Bool
    public let variant: HomeCardVariantModel

    public init(
        reciterId: String,
        reciterName: String,
        surahId: UInt16? = nil,
        surahName: String? = nil,
        rewayatId: String? = nil,
        userRecitationId: String? = nil,
        uploadResolved: Bool = false,
        uploadReciterId: String? = nil,
        uploadSurahId: UInt16? = nil,
        isFavoriteReciter: Bool = false,
        isLoved: Bool = false,
        variant: HomeCardVariantModel
    ) {
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.surahId = surahId
        self.surahName = surahName
        self.rewayatId = rewayatId
        self.userRecitationId = userRecitationId
        self.uploadResolved = uploadResolved
        self.uploadReciterId = uploadReciterId
        self.uploadSurahId = uploadSurahId
        self.isFavoriteReciter = isFavoriteReciter
        self.isLoved = isLoved
        self.variant = variant
    }
}

public struct HomeCardActionModel: Hashable, Codable, Sendable, Identifiable {
    public let id: HomeCardActionIdModel
    public let labelEn: String
    public let sfSymbol: String
    public let destructive: Bool

    public init(id: HomeCardActionIdModel, labelEn: String, sfSymbol: String, destructive: Bool) {
        self.id = id
        self.labelEn = labelEn
        self.sfSymbol = sfSymbol
        self.destructive = destructive
    }
}

public struct HomeCardOptionsPlanModel: Hashable, Codable, Sendable {
    public let title: String
    public let subtitle: String?
    public let isUpload: Bool
    public let canAddToQueue: Bool
    public let canUseReciter: Bool
    public let canUseRecitation: Bool
    public let canShare: Bool
    public let actions: [HomeCardActionModel]

    public init(
        title: String,
        subtitle: String?,
        isUpload: Bool,
        canAddToQueue: Bool,
        canUseReciter: Bool,
        canUseRecitation: Bool,
        canShare: Bool,
        actions: [HomeCardActionModel]
    ) {
        self.title = title
        self.subtitle = subtitle
        self.isUpload = isUpload
        self.canAddToQueue = canAddToQueue
        self.canUseReciter = canUseReciter
        self.canUseRecitation = canUseRecitation
        self.canShare = canShare
        self.actions = actions
    }
}
