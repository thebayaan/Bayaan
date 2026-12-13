import Foundation

// MARK: - Cooperative Search / Hydration Cancellation Token

/// Platform-agnostic cooperative cancellation token passed into Rust search & hydration calls.
///
/// Obtain live tokens from `engine.createCancellationToken()` (`UniFfiBayaanEngine` wraps
/// `BayaanFFI.FfiCancellationToken`). Calling `cancel()` causes in-flight Rust search passes
/// to bail out cooperatively with `BayaanError.cancelled`.
public protocol EngineCancellationToken: AnyObject, Sendable {
    func cancel()
    var isCancelled: Bool { get }
}

// MARK: - M5: Surahs, 30 Juz Sections, Universal Search, Reciters & System Playlists

public enum SurahSortModeKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case asc
    case desc
    case revelation

    public var id: String { rawValue }

    public var showsJuzHeaders: Bool {
        self != .revelation
    }
}

public struct JuzHeaderSectionModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { juz }
    public let juz: UInt8
    public let startPage: UInt16
    public let labelEn: String
    public let labelAr: String
    public let surahIds: [UInt16]

    public init(
        juz: UInt8,
        startPage: UInt16,
        labelEn: String,
        labelAr: String,
        surahIds: [UInt16]
    ) {
        self.juz = juz
        self.startPage = startPage
        self.labelEn = labelEn
        self.labelAr = labelAr
        self.surahIds = surahIds
    }
}

public struct SurahRowCellModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { surahId }
    public let surahId: UInt16
    public let juzStart: UInt8?

    public init(surahId: UInt16, juzStart: UInt8?) {
        self.surahId = surahId
        self.juzStart = juzStart
    }
}

public enum SurahListRowModel: Hashable, Codable, Sendable, Identifiable {
    case juzHeader(juz: UInt8, startPage: UInt16, labelEn: String, labelAr: String, key: String)
    case surahRow(surahIds: [UInt16], cells: [SurahRowCellModel], hasJuzStarts: Bool, key: String)

    public var id: String {
        switch self {
        case let .juzHeader(_, _, _, _, key): return key
        case let .surahRow(_, _, _, key): return key
        }
    }
}

public struct BuiltSurahListModel: Hashable, Codable, Sendable {
    public let items: [SurahListRowModel]
    public let stickyIndices: [UInt32]

    public init(items: [SurahListRowModel], stickyIndices: [UInt32]) {
        self.items = items
        self.stickyIndices = stickyIndices
    }
}

public enum QuranTextMatchKindModel: String, Hashable, Codable, Sendable {
    case phrase
    case allWords
}

public struct QuranTextSearchResultModel: Hashable, Codable, Sendable {
    public let kind: QuranTextMatchKindModel
    public let hits: [SearchHit]
    public let ayahCount: UInt32
    public let occurrenceCount: UInt32

    public init(
        kind: QuranTextMatchKindModel,
        hits: [SearchHit],
        ayahCount: UInt32,
        occurrenceCount: UInt32
    ) {
        self.kind = kind
        self.hits = hits
        self.ayahCount = ayahCount
        self.occurrenceCount = occurrenceCount
    }
}

public struct QuranRootSearchHitsModel: Hashable, Codable, Sendable {
    public let root: QuranRootModel
    public let lemmas: [QuranRootLemmaModel]
    public let hits: [SearchHit]

    public init(root: QuranRootModel, lemmas: [QuranRootLemmaModel], hits: [SearchHit]) {
        self.root = root
        self.lemmas = lemmas
        self.hits = hits
    }
}

public enum QuranSearchOutcomeModel: Hashable, Codable, Sendable {
    case none
    case text(result: QuranTextSearchResultModel, rootSuggestions: [QuranRootModel])
    case root(letters: String, candidates: [QuranRootModel], result: QuranRootSearchHitsModel?)
}

public struct CatalogSearchHitSurahModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { surahId }
    public let surahId: UInt16
    public let score: Double

    public init(surahId: UInt16, score: Double) {
        self.surahId = surahId
        self.score = score
    }
}

public struct CatalogSearchHitReciterModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { reciterId }
    public let reciterId: String
    public let score: Double

    public init(reciterId: String, score: Double) {
        self.reciterId = reciterId
        self.score = score
    }
}

public enum UnifiedCatalogHitModel: Hashable, Codable, Sendable, Identifiable {
    case surah(surahId: UInt16, score: Double)
    case reciter(reciterId: String, score: Double)

    public var id: String {
        switch self {
        case let .surah(surahId, _): return "surah:\(surahId)"
        case let .reciter(reciterId, _): return "reciter:\(reciterId)"
        }
    }
}

public struct UniversalSearchResultModel: Hashable, Codable, Sendable {
    public let catalogHits: [UnifiedCatalogHitModel]
    public let quranOutcome: QuranSearchOutcomeModel
    public let swappedQuranQuery: String?
    public let isQuranQuery: Bool

    public init(
        catalogHits: [UnifiedCatalogHitModel],
        quranOutcome: QuranSearchOutcomeModel,
        swappedQuranQuery: String?,
        isQuranQuery: Bool
    ) {
        self.catalogHits = catalogHits
        self.quranOutcome = quranOutcome
        self.swappedQuranQuery = swappedQuranQuery
        self.isQuranQuery = isQuranQuery
    }
}

public enum BentoColumnKind: String, Hashable, Codable, Sendable {
    case left
    case right
}

public struct SystemPlaylistLocalizedMetaModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let titleEn: String
    public let subtitleEn: String?
    public let descriptionEn: String
    public let titleAr: String
    public let subtitleAr: String?
    public let descriptionAr: String
    public let backgroundColor: String
    public let surahIds: [UInt16]
    public let heightMultiplier: UInt8
    public let column: BentoColumnKind
    public let order: UInt8
    public let estimatedDurationSecs: UInt32

    public init(
        id: String,
        titleEn: String,
        subtitleEn: String?,
        descriptionEn: String,
        titleAr: String,
        subtitleAr: String?,
        descriptionAr: String,
        backgroundColor: String,
        surahIds: [UInt16],
        heightMultiplier: UInt8,
        column: BentoColumnKind,
        order: UInt8,
        estimatedDurationSecs: UInt32
    ) {
        self.id = id
        self.titleEn = titleEn
        self.subtitleEn = subtitleEn
        self.descriptionEn = descriptionEn
        self.titleAr = titleAr
        self.subtitleAr = subtitleAr
        self.descriptionAr = descriptionAr
        self.backgroundColor = backgroundColor
        self.surahIds = surahIds
        self.heightMultiplier = heightMultiplier
        self.column = column
        self.order = order
        self.estimatedDurationSecs = estimatedDurationSecs
    }
}

public struct ResolvedPlaylistReciterModel: Hashable, Codable, Sendable {
    public let reciter: CatalogReciter
    public let rewayah: CatalogRewayatStream

    public init(reciter: CatalogReciter, rewayah: CatalogRewayatStream) {
        self.reciter = reciter
        self.rewayah = rewayah
    }
}

public struct SearchHistoryEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(scope):\(query)" }
    public let scope: String
    public let query: String
    public let payloadJson: String?
    public let updatedAtMs: Int64

    public init(scope: String, query: String, payloadJson: String?, updatedAtMs: Int64) {
        self.scope = scope
        self.query = query
        self.payloadJson = payloadJson
        self.updatedAtMs = updatedAtMs
    }
}

public enum RecentSearchItemKindModel: String, Hashable, Codable, Sendable {
    case surah
    case reciter
    case verse
}

public struct RecentSearchItemModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(kind.rawValue):\(targetId)" }
    public let kind: RecentSearchItemKindModel
    public let targetId: String
    public let positions: [UInt32]
    public let displayLabel: String?
    public let payloadJson: String?
    public let timestampMs: Int64

    public init(
        kind: RecentSearchItemKindModel,
        targetId: String,
        positions: [UInt32] = [],
        displayLabel: String? = nil,
        payloadJson: String? = nil,
        timestampMs: Int64
    ) {
        self.kind = kind
        self.targetId = targetId
        self.positions = positions
        self.displayLabel = displayLabel
        self.payloadJson = payloadJson
        self.timestampMs = timestampMs
    }
}

// MARK: - M6: Rich 12-Shelf Home Feed, Hero Cards, Situational Picks & Adhkar v9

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

public struct HeroColorThemeModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let bgStart: String
    public let bgEnd: String
    public let bgLightStart: String
    public let bgLightEnd: String
    public let accent: String
    public let accentLight: String
    public let accentDim: String
    public let accentDark: String

    public init(
        key: String,
        bgStart: String,
        bgEnd: String,
        bgLightStart: String,
        bgLightEnd: String,
        accent: String,
        accentLight: String,
        accentDim: String,
        accentDark: String
    ) {
        self.key = key
        self.bgStart = bgStart
        self.bgEnd = bgEnd
        self.bgLightStart = bgLightStart
        self.bgLightEnd = bgLightEnd
        self.accent = accent
        self.accentLight = accentLight
        self.accentDim = accentDim
        self.accentDark = accentDark
    }
}

public struct SurahMeshPaletteModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { index }
    public let index: UInt8
    public let name: String
    public let colors: [String]

    public init(index: UInt8, name: String, colors: [String]) {
        self.index = index
        self.name = name
        self.colors = colors
    }
}

public struct BrowseAllHeroCardModel: Hashable, Codable, Sendable {
    public let route: String
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let variantIndex: UInt32
    public let titleI18nKey: String
    public let titleEn: String
    public let labelI18nKey: String
    public let labelEn: String
    public let theme: HeroColorThemeModel
    public let animatedColumnCount: UInt8

    public init(
        route: String,
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        variantIndex: UInt32,
        titleI18nKey: String,
        titleEn: String,
        labelI18nKey: String,
        labelEn: String,
        theme: HeroColorThemeModel,
        animatedColumnCount: UInt8
    ) {
        self.route = route
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.variantIndex = variantIndex
        self.titleI18nKey = titleI18nKey
        self.titleEn = titleEn
        self.labelI18nKey = labelI18nKey
        self.labelEn = labelEn
        self.theme = theme
        self.animatedColumnCount = animatedColumnCount
    }
}

public struct RandomRecitationHeroCardModel: Hashable, Codable, Sendable {
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let paddingPt: UInt16
    public let backgroundDesign: String
    public let darkBaseHex: String
    public let lightBaseHex: String
    public let variantIndex: UInt32
    public let labelEn: String
    public let subtitleEn: String
    public let picksCount: UInt32

    public init(
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        paddingPt: UInt16,
        backgroundDesign: String,
        darkBaseHex: String,
        lightBaseHex: String,
        variantIndex: UInt32,
        labelEn: String,
        subtitleEn: String,
        picksCount: UInt32
    ) {
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.paddingPt = paddingPt
        self.backgroundDesign = backgroundDesign
        self.darkBaseHex = darkBaseHex
        self.lightBaseHex = lightBaseHex
        self.variantIndex = variantIndex
        self.labelEn = labelEn
        self.subtitleEn = subtitleEn
        self.picksCount = picksCount
    }
}

public struct AllSurahsHeroCardModel: Hashable, Codable, Sendable {
    public let route: String
    public let borderRadiusPt: UInt16
    public let paddingPt: UInt16
    public let defaultSeedId: UInt32
    public let titleI18nKey: String
    public let titleEn: String
    public let subtitleI18nKey: String
    public let subtitleEn: String
    public let gradientColors: [String]

    public init(
        route: String,
        borderRadiusPt: UInt16,
        paddingPt: UInt16,
        defaultSeedId: UInt32,
        titleI18nKey: String,
        titleEn: String,
        subtitleI18nKey: String,
        subtitleEn: String,
        gradientColors: [String]
    ) {
        self.route = route
        self.borderRadiusPt = borderRadiusPt
        self.paddingPt = paddingPt
        self.defaultSeedId = defaultSeedId
        self.titleI18nKey = titleI18nKey
        self.titleEn = titleEn
        self.subtitleI18nKey = subtitleI18nKey
        self.subtitleEn = subtitleEn
        self.gradientColors = gradientColors
    }
}

public struct ContinueReadingHeroCardModel: Hashable, Codable, Sendable {
    public let isContinueReading: Bool
    public let headerLabel: String
    public let surahId: UInt16
    public let surahName: String
    public let surahNameArabic: String
    public let translatedNameEnglish: String
    public let versesCount: UInt16
    public let revelationPlace: RevelationPlace
    public let resumePage: UInt16?
    public let route: String
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let theme: HeroColorThemeModel
    public let meshPalette: SurahMeshPaletteModel

    public init(
        isContinueReading: Bool,
        headerLabel: String,
        surahId: UInt16,
        surahName: String,
        surahNameArabic: String,
        translatedNameEnglish: String,
        versesCount: UInt16,
        revelationPlace: RevelationPlace,
        resumePage: UInt16?,
        route: String,
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        theme: HeroColorThemeModel,
        meshPalette: SurahMeshPaletteModel
    ) {
        self.isContinueReading = isContinueReading
        self.headerLabel = headerLabel
        self.surahId = surahId
        self.surahName = surahName
        self.surahNameArabic = surahNameArabic
        self.translatedNameEnglish = translatedNameEnglish
        self.versesCount = versesCount
        self.revelationPlace = revelationPlace
        self.resumePage = resumePage
        self.route = route
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.theme = theme
        self.meshPalette = meshPalette
    }
}

public struct SavedAdhkarHeroCardModel: Hashable, Codable, Sendable {
    public let savedCount: UInt32
    public let titleEn: String
    public let subtitleEn: String
    public let route: String
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let theme: HeroColorThemeModel

    public init(
        savedCount: UInt32,
        titleEn: String,
        subtitleEn: String,
        route: String,
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        theme: HeroColorThemeModel
    ) {
        self.savedCount = savedCount
        self.titleEn = titleEn
        self.subtitleEn = subtitleEn
        self.route = route
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.theme = theme
    }
}

public struct HomeHeroBundleModel: Hashable, Codable, Sendable {
    public let sessionSeed: Int64
    public let sharedTheme: HeroColorThemeModel
    public let browseAllHero: BrowseAllHeroCardModel
    public let randomRecitationHero: RandomRecitationHeroCardModel
    public let allSurahsHero: AllSurahsHeroCardModel
    public let continueReadingHero: ContinueReadingHeroCardModel
    public let savedAdhkarHero: SavedAdhkarHeroCardModel?

    public init(
        sessionSeed: Int64,
        sharedTheme: HeroColorThemeModel,
        browseAllHero: BrowseAllHeroCardModel,
        randomRecitationHero: RandomRecitationHeroCardModel,
        allSurahsHero: AllSurahsHeroCardModel,
        continueReadingHero: ContinueReadingHeroCardModel,
        savedAdhkarHero: SavedAdhkarHeroCardModel?
    ) {
        self.sessionSeed = sessionSeed
        self.sharedTheme = sharedTheme
        self.browseAllHero = browseAllHero
        self.randomRecitationHero = randomRecitationHero
        self.allSurahsHero = allSurahsHero
        self.continueReadingHero = continueReadingHero
        self.savedAdhkarHero = savedAdhkarHero
    }
}

public struct RandomRecitationPickModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(reciterId):\(rewayatId):\(surahId)" }
    public let reciterId: String
    public let reciterName: String
    public let rewayatId: String
    public let surahId: UInt16

    public init(reciterId: String, reciterName: String, rewayatId: String, surahId: UInt16) {
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayatId = rewayatId
        self.surahId = surahId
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

public enum SuperCategorySectionModel: String, Hashable, Codable, Sendable {
    case main
    case other
}

public struct AdhkarSuperCategoryModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let arabicTitle: String
    public let color: String
    public let heightMultiplier: UInt8
    public let column: BentoColumnKind
    public let sortOrder: UInt16
    public let section: SuperCategorySectionModel
    public let categoryIds: [String]
    public let dhikrIds: [String]?
    public let audioOverrides: [String: String]
    public let itemCount: UInt32

    public init(
        id: String,
        title: String,
        arabicTitle: String,
        color: String,
        heightMultiplier: UInt8,
        column: BentoColumnKind,
        sortOrder: UInt16,
        section: SuperCategorySectionModel,
        categoryIds: [String],
        dhikrIds: [String]?,
        audioOverrides: [String: String],
        itemCount: UInt32
    ) {
        self.id = id
        self.title = title
        self.arabicTitle = arabicTitle
        self.color = color
        self.heightMultiplier = heightMultiplier
        self.column = column
        self.sortOrder = sortOrder
        self.section = section
        self.categoryIds = categoryIds
        self.dhikrIds = dhikrIds
        self.audioOverrides = audioOverrides
        self.itemCount = itemCount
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

// MARK: - M6: Adhkar v9 Audio, Illustrations, Quran Passages & Play-All Session Reducer

public struct ResolvedAdhkarAudioModel: Hashable, Codable, Sendable {
    public let dhikrId: String
    public let superCategoryId: String?
    public let audioFile: String?
    public let defaultAudioFile: String?
    public let remoteUrl: String?
    public let isOverride: Bool
    public let isBundled: Bool
    public let isEveningFile: Bool

    public init(
        dhikrId: String,
        superCategoryId: String?,
        audioFile: String?,
        defaultAudioFile: String?,
        remoteUrl: String?,
        isOverride: Bool,
        isBundled: Bool,
        isEveningFile: Bool
    ) {
        self.dhikrId = dhikrId
        self.superCategoryId = superCategoryId
        self.audioFile = audioFile
        self.defaultAudioFile = defaultAudioFile
        self.remoteUrl = remoteUrl
        self.isOverride = isOverride
        self.isBundled = isBundled
        self.isEveningFile = isEveningFile
    }
}

public struct AdhkarAudioAuditModel: Hashable, Codable, Sendable {
    public let totalBundledMp3s: UInt32
    public let regularMp3s: UInt32
    public let eveningMp3s: UInt32
    public let activeEveningOverrides: UInt32
    public let eveningVariantRowMp3s: UInt32
    public let referencedUniqueMp3s: UInt32
    public let dhikrWithMissingAudioFile: [String]
    public let unbundledReferencedFiles: [String]
    public let unreferencedBundledFiles: [String]

    public init(
        totalBundledMp3s: UInt32,
        regularMp3s: UInt32,
        eveningMp3s: UInt32,
        activeEveningOverrides: UInt32,
        eveningVariantRowMp3s: UInt32,
        referencedUniqueMp3s: UInt32,
        dhikrWithMissingAudioFile: [String],
        unbundledReferencedFiles: [String],
        unreferencedBundledFiles: [String]
    ) {
        self.totalBundledMp3s = totalBundledMp3s
        self.regularMp3s = regularMp3s
        self.eveningMp3s = eveningMp3s
        self.activeEveningOverrides = activeEveningOverrides
        self.eveningVariantRowMp3s = eveningVariantRowMp3s
        self.referencedUniqueMp3s = referencedUniqueMp3s
        self.dhikrWithMissingAudioFile = dhikrWithMissingAudioFile
        self.unbundledReferencedFiles = unbundledReferencedFiles
        self.unreferencedBundledFiles = unreferencedBundledFiles
    }
}

public struct AdhkarIllustrationSetModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { superCategoryId }
    public let superCategoryId: String
    public let darkKey: String
    public let lightKey: String
    public let darkAssetPath: String
    public let lightAssetPath: String

    public init(
        superCategoryId: String,
        darkKey: String,
        lightKey: String,
        darkAssetPath: String,
        lightAssetPath: String
    ) {
        self.superCategoryId = superCategoryId
        self.darkKey = darkKey
        self.lightKey = lightKey
        self.darkAssetPath = darkAssetPath
        self.lightAssetPath = lightAssetPath
    }
}

public struct AdhkarPeriodSpecModel: Hashable, Codable, Sendable {
    public let period: AdhkarTimeWindowKind
    public let superCategoryId: String
    public let title: String
    public let arabicTitle: String
    public let featuredDhikrIds: [String]

    public init(
        period: AdhkarTimeWindowKind,
        superCategoryId: String,
        title: String,
        arabicTitle: String,
        featuredDhikrIds: [String]
    ) {
        self.period = period
        self.superCategoryId = superCategoryId
        self.title = title
        self.arabicTitle = arabicTitle
        self.featuredDhikrIds = featuredDhikrIds
    }
}

public enum AdhkarSegmentKindModel: String, Hashable, Codable, Sendable {
    case dhikr
    case narration
    case addition
}

public struct AdhkarArabicSegmentModel: Hashable, Codable, Sendable {
    public let kind: AdhkarSegmentKindModel
    public let text: String
    public let quranIndex: UInt32?

    public init(kind: AdhkarSegmentKindModel, text: String, quranIndex: UInt32?) {
        self.kind = kind
        self.text = text
        self.quranIndex = quranIndex
    }
}

public struct AdhkarTextRangeModel: Hashable, Codable, Sendable {
    public let start: UInt32
    public let end: UInt32

    public init(start: UInt32, end: UInt32) {
        self.start = start
        self.end = end
    }
}

public struct AdhkarQuranSpanModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayahFrom: UInt16
    public let ayahTo: UInt16
    public let wordFrom: UInt16?
    public let wordTo: UInt16?

    public init(
        surah: UInt16,
        ayahFrom: UInt16,
        ayahTo: UInt16,
        wordFrom: UInt16?,
        wordTo: UInt16?
    ) {
        self.surah = surah
        self.ayahFrom = ayahFrom
        self.ayahTo = ayahTo
        self.wordFrom = wordFrom
        self.wordTo = wordTo
    }
}

public struct AdhkarQuranPassagesModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { dhikrId }
    public let dhikrId: String
    public let ranges: [AdhkarTextRangeModel]
    public let spans: [AdhkarQuranSpanModel]

    public init(dhikrId: String, ranges: [AdhkarTextRangeModel], spans: [AdhkarQuranSpanModel]) {
        self.dhikrId = dhikrId
        self.ranges = ranges
        self.spans = spans
    }
}

public struct AdhkarPlayAllItemModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(index):\(dhikrId)" }
    public let index: UInt32
    public let dhikrId: String
    public let categoryId: String
    public let audioFile: String?
    public let remoteUrl: String?
    public let playable: Bool
    public let repeatCount: UInt16
    public let preview: String

    public init(
        index: UInt32,
        dhikrId: String,
        categoryId: String,
        audioFile: String?,
        remoteUrl: String?,
        playable: Bool,
        repeatCount: UInt16,
        preview: String
    ) {
        self.index = index
        self.dhikrId = dhikrId
        self.categoryId = categoryId
        self.audioFile = audioFile
        self.remoteUrl = remoteUrl
        self.playable = playable
        self.repeatCount = repeatCount
        self.preview = preview
    }
}

public struct AdhkarPlayAllQueueModel: Hashable, Codable, Sendable {
    public let listId: String
    public let listTitle: String
    public let listArabicTitle: String?
    public let items: [AdhkarPlayAllItemModel]
    public let playableCount: UInt32
    public let firstPlayableIndex: UInt32?

    public init(
        listId: String,
        listTitle: String,
        listArabicTitle: String?,
        items: [AdhkarPlayAllItemModel],
        playableCount: UInt32,
        firstPlayableIndex: UInt32?
    ) {
        self.listId = listId
        self.listTitle = listTitle
        self.listArabicTitle = listArabicTitle
        self.items = items
        self.playableCount = playableCount
        self.firstPlayableIndex = firstPlayableIndex
    }
}

public enum AdhkarPlaybackModeModel: String, Hashable, Codable, Sendable {
    case single
    case all
}

public enum AdhkarPlaybackStatusModel: String, Hashable, Codable, Sendable {
    case loading
    case playing
    case paused
}

public enum PlayAllButtonStateModel: String, Hashable, Codable, Sendable {
    case idle
    case playing
    case paused
}

public struct AdhkarPlaybackSessionModel: Hashable, Codable, Sendable {
    public let listId: String
    public let listTitle: String
    public let items: [AdhkarPlayAllItemModel]
    public let index: UInt32
    public let mode: AdhkarPlaybackModeModel
    public let loopSingle: Bool
    public let status: AdhkarPlaybackStatusModel
    public let error: Bool
    public let trackToken: UInt64
    public let positionSec: Double
    public let durationSec: Double?
    public let lastActiveAtMs: Int64

    public init(
        listId: String,
        listTitle: String,
        items: [AdhkarPlayAllItemModel],
        index: UInt32,
        mode: AdhkarPlaybackModeModel,
        loopSingle: Bool,
        status: AdhkarPlaybackStatusModel,
        error: Bool,
        trackToken: UInt64,
        positionSec: Double,
        durationSec: Double?,
        lastActiveAtMs: Int64
    ) {
        self.listId = listId
        self.listTitle = listTitle
        self.items = items
        self.index = index
        self.mode = mode
        self.loopSingle = loopSingle
        self.status = status
        self.error = error
        self.trackToken = trackToken
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.lastActiveAtMs = lastActiveAtMs
    }
}

public enum AdhkarSessionEventModel: Hashable, Sendable {
    case pressCard(queue: AdhkarPlayAllQueueModel, index: UInt32, loopSingle: Bool)
    case pressPlayAll(queue: AdhkarPlayAllQueueModel)
    case swipedTo(listId: String, dhikrId: String)
    case trackSkipped(listId: String, dhikrId: String)
    case trackEnded(token: UInt64)
    case toggle
    case stop
    case toggleLoop
    case playStarted(token: UInt64)
    case playFailed(token: UInt64)
    case playerPaused
    case playerResumed
    case otherAudioStarted
    case positionSaved(positionSec: Double, durationSec: Double?)
    case restored(session: AdhkarPlaybackSessionModel?)
}

// MARK: - M7: Flat Bookmarks, 5-Color Highlights, Multi-Verse Notes, Collection, Downloads & Uploads

public enum HighlightColorKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case yellow
    case green
    case blue
    case orange
    case purple

    public var id: String { rawValue }
}

/// Strictly flat bookmark anchored by Hafs `"S:A"` or `"S:A:W"` (zero folders).
public struct FlatBookmarkModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: String
    public let surahNumber: UInt16
    public let ayahNumber: UInt16
    public let pageNumber: UInt16?
    public let label: String?
    public let rewayahId: RewayahId
    public let createdAtMs: Int64
    public let updatedAtMs: Int64

    public init(
        id: String,
        verseKey: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        pageNumber: UInt16? = nil,
        label: String? = nil,
        rewayahId: RewayahId = .hafs,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.verseKey = verseKey
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.pageNumber = pageNumber
        self.label = label
        self.rewayahId = rewayahId
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

public struct MultiVerseNoteModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: String
    public let surahNumber: UInt16
    public let ayahNumber: UInt16
    public var content: String
    public let verseKeys: [String]
    public let tags: [String]
    public let rewayahId: RewayahId
    public let createdAtMs: Int64
    public var updatedAtMs: Int64

    public init(
        id: String,
        verseKey: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        content: String,
        verseKeys: [String] = [],
        tags: [String] = [],
        rewayahId: RewayahId = .hafs,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.verseKey = verseKey
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.content = content
        self.verseKeys = verseKeys
        self.tags = tags
        self.rewayahId = rewayahId
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

public struct AnnotatedHighlightModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: String
    public let surahNumber: UInt16
    public let ayahNumber: UInt16
    public let color: HighlightColorKind
    public let pageNumber: UInt16?
    public let rewayahId: RewayahId
    public let createdAtMs: Int64
    public let updatedAtMs: Int64

    public init(
        id: String,
        verseKey: String,
        surahNumber: UInt16,
        ayahNumber: UInt16,
        color: HighlightColorKind,
        pageNumber: UInt16? = nil,
        rewayahId: RewayahId = .hafs,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.verseKey = verseKey
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.color = color
        self.pageNumber = pageNumber
        self.rewayahId = rewayahId
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

public struct AnnotationBatchBookmarkModel: Hashable, Codable, Sendable {
    public let verseKey: String
    public let pageNumber: UInt16?
    public let label: String?
    public let rewayahId: RewayahId

    public init(
        verseKey: String,
        pageNumber: UInt16? = nil,
        label: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        self.verseKey = verseKey
        self.pageNumber = pageNumber
        self.label = label
        self.rewayahId = rewayahId
    }
}

public struct AnnotationBatchHighlightModel: Hashable, Codable, Sendable {
    public let verseKey: String
    public let color: HighlightColorKind
    public let pageNumber: UInt16?
    public let rewayahId: RewayahId
    public let createdAtOf: String?

    public init(
        verseKey: String,
        color: HighlightColorKind,
        pageNumber: UInt16? = nil,
        rewayahId: RewayahId = .hafs,
        createdAtOf: String? = nil
    ) {
        self.verseKey = verseKey
        self.color = color
        self.pageNumber = pageNumber
        self.rewayahId = rewayahId
        self.createdAtOf = createdAtOf
    }
}

public struct AnnotationBatchChangesModel: Hashable, Codable, Sendable {
    public var removeBookmarks: [String]
    public var addBookmarks: [AnnotationBatchBookmarkModel]
    public var removeHighlights: [String]
    public var upsertHighlights: [AnnotationBatchHighlightModel]

    public init(
        removeBookmarks: [String] = [],
        addBookmarks: [AnnotationBatchBookmarkModel] = [],
        removeHighlights: [String] = [],
        upsertHighlights: [AnnotationBatchHighlightModel] = []
    ) {
        self.removeBookmarks = removeBookmarks
        self.addBookmarks = addBookmarks
        self.removeHighlights = removeHighlights
        self.upsertHighlights = upsertHighlights
    }
}

public struct SurahAnnotationsBundleModel: Hashable, Codable, Sendable {
    public let bookmarks: [FlatBookmarkModel]
    public let notes: [MultiVerseNoteModel]
    public let highlights: [AnnotatedHighlightModel]

    public init(
        bookmarks: [FlatBookmarkModel] = [],
        notes: [MultiVerseNoteModel] = [],
        highlights: [AnnotatedHighlightModel] = []
    ) {
        self.bookmarks = bookmarks
        self.notes = notes
        self.highlights = highlights
    }
}

/// Exact 7-category Collection counts (strictly zero Highlights screen/category).
public struct CollectionCountsModel: Hashable, Codable, Sendable {
    public let playlists: UInt32
    public let favoriteReciters: UInt32
    public let downloads: UInt32
    public let lovedSurahs: UInt32
    public let bookmarks: UInt32
    public let notes: UInt32
    public let uploads: UInt32

    public init(
        playlists: UInt32 = 0,
        favoriteReciters: UInt32 = 0,
        downloads: UInt32 = 0,
        lovedSurahs: UInt32 = 0,
        bookmarks: UInt32 = 0,
        notes: UInt32 = 0,
        uploads: UInt32 = 0
    ) {
        self.playlists = playlists
        self.favoriteReciters = favoriteReciters
        self.downloads = downloads
        self.lovedSurahs = lovedSurahs
        self.bookmarks = bookmarks
        self.notes = notes
        self.uploads = uploads
    }
}

public struct ReciterRemapReportModel: Hashable, Codable, Sendable {
    public let favoriteRecitersUpdated: UInt32
    public let favoriteSurahsUpdated: UInt32
    public let playlistItemsUpdated: UInt32
    public let userUploadsUpdated: UInt32
    public let downloadedSurahsUpdated: UInt32

    public init(
        favoriteRecitersUpdated: UInt32 = 0,
        favoriteSurahsUpdated: UInt32 = 0,
        playlistItemsUpdated: UInt32 = 0,
        userUploadsUpdated: UInt32 = 0,
        downloadedSurahsUpdated: UInt32 = 0
    ) {
        self.favoriteRecitersUpdated = favoriteRecitersUpdated
        self.favoriteSurahsUpdated = favoriteSurahsUpdated
        self.playlistItemsUpdated = playlistItemsUpdated
        self.userUploadsUpdated = userUploadsUpdated
        self.downloadedSurahsUpdated = downloadedSurahsUpdated
    }
}

public enum UserUploadTypeKind: String, CaseIterable, Hashable, Codable, Sendable {
    case surah
    case other
}

public enum UserUploadCategoryKind: String, CaseIterable, Hashable, Codable, Sendable {
    case dua
    case lecture
    case tafsir
    case other
}

public enum UploadRecordingTypeKind: String, CaseIterable, Hashable, Codable, Sendable {
    case studio
    case salah
}

public enum FieldPatchModel<Value: Hashable & Sendable>: Hashable, Sendable {
    case keep
    case set(Value)
    case clear
}

public struct UserUploadOrganizeUpdateModel: Hashable, Sendable {
    public var uploadType: FieldPatchModel<UserUploadTypeKind>
    public var title: FieldPatchModel<String>
    public var category: FieldPatchModel<UserUploadCategoryKind>
    public var reciterId: FieldPatchModel<String>
    public var customReciterId: FieldPatchModel<String>
    public var surahNumber: FieldPatchModel<UInt16>
    public var startVerse: FieldPatchModel<UInt16>
    public var endVerse: FieldPatchModel<UInt16>
    public var rewayah: FieldPatchModel<String>
    public var style: FieldPatchModel<String>
    public var recordingType: FieldPatchModel<UploadRecordingTypeKind>
    public var durationMs: FieldPatchModel<UInt64>
    public var isPersonal: Bool?

    public init(
        uploadType: FieldPatchModel<UserUploadTypeKind> = .keep,
        title: FieldPatchModel<String> = .keep,
        category: FieldPatchModel<UserUploadCategoryKind> = .keep,
        reciterId: FieldPatchModel<String> = .keep,
        customReciterId: FieldPatchModel<String> = .keep,
        surahNumber: FieldPatchModel<UInt16> = .keep,
        startVerse: FieldPatchModel<UInt16> = .keep,
        endVerse: FieldPatchModel<UInt16> = .keep,
        rewayah: FieldPatchModel<String> = .keep,
        style: FieldPatchModel<String> = .keep,
        recordingType: FieldPatchModel<UploadRecordingTypeKind> = .keep,
        durationMs: FieldPatchModel<UInt64> = .keep,
        isPersonal: Bool? = nil
    ) {
        self.uploadType = uploadType
        self.title = title
        self.category = category
        self.reciterId = reciterId
        self.customReciterId = customReciterId
        self.surahNumber = surahNumber
        self.startVerse = startVerse
        self.endVerse = endVerse
        self.rewayah = rewayah
        self.style = style
        self.recordingType = recordingType
        self.durationMs = durationMs
        self.isPersonal = isPersonal
    }
}

public struct UploadDeletionCascadeReportModel: Hashable, Codable, Sendable {
    public let uploadsDeleted: UInt32
    public let lovedRemoved: UInt32
    public let playlistItemsRemoved: UInt32
    public let listeningHistoryRemoved: UInt32
    public let filePathsToDelete: [String]

    public init(
        uploadsDeleted: UInt32 = 0,
        lovedRemoved: UInt32 = 0,
        playlistItemsRemoved: UInt32 = 0,
        listeningHistoryRemoved: UInt32 = 0,
        filePathsToDelete: [String] = []
    ) {
        self.uploadsDeleted = uploadsDeleted
        self.lovedRemoved = lovedRemoved
        self.playlistItemsRemoved = playlistItemsRemoved
        self.listeningHistoryRemoved = listeningHistoryRemoved
        self.filePathsToDelete = filePathsToDelete
    }
}

public struct UploadOrphanReportModel: Hashable, Codable, Sendable {
    public let orphanPaths: [String]
    public let orphanBytes: UInt64
    public let trackedFileCount: UInt32
    public let missingTrackedIds: [String]
    public let trackedTotalBytes: UInt64

    public init(
        orphanPaths: [String] = [],
        orphanBytes: UInt64 = 0,
        trackedFileCount: UInt32 = 0,
        missingTrackedIds: [String] = [],
        trackedTotalBytes: UInt64 = 0
    ) {
        self.orphanPaths = orphanPaths
        self.orphanBytes = orphanBytes
        self.trackedFileCount = trackedFileCount
        self.missingTrackedIds = missingTrackedIds
        self.trackedTotalBytes = trackedTotalBytes
    }
}

public struct ShareExtensionMediaFileModel: Hashable, Codable, Sendable {
    public let path: String
    public let mimeType: String?
    public let fileName: String?
    public let fileSize: UInt64?
    public let durationMs: UInt64?

    public init(
        path: String,
        mimeType: String? = nil,
        fileName: String? = nil,
        fileSize: UInt64? = nil,
        durationMs: UInt64? = nil
    ) {
        self.path = path
        self.mimeType = mimeType
        self.fileName = fileName
        self.fileSize = fileSize
        self.durationMs = durationMs
    }
}

public struct ShareExtensionHandoffModel: Hashable, Codable, Sendable {
    public let appGroupId: String
    public let defaultsKey: String
    public let nonce: String?
    public let redirectType: String?
    public let audioFiles: [ShareExtensionMediaFileModel]
    public let skippedNonAudioCount: UInt32

    public init(
        appGroupId: String,
        defaultsKey: String,
        nonce: String?,
        redirectType: String?,
        audioFiles: [ShareExtensionMediaFileModel],
        skippedNonAudioCount: UInt32
    ) {
        self.appGroupId = appGroupId
        self.defaultsKey = defaultsKey
        self.nonce = nonce
        self.redirectType = redirectType
        self.audioFiles = audioFiles
        self.skippedNonAudioCount = skippedNonAudioCount
    }
}

public struct ShareExtensionHandoffRecordModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let handoff: ShareExtensionHandoffModel
    public let receivedAtMs: Int64
    public let processedAtMs: Int64?

    public init(
        id: String,
        handoff: ShareExtensionHandoffModel,
        receivedAtMs: Int64,
        processedAtMs: Int64?
    ) {
        self.id = id
        self.handoff = handoff
        self.receivedAtMs = receivedAtMs
        self.processedAtMs = processedAtMs
    }
}

public enum ShareExtensionPostImportActionModel: Hashable, Codable, Sendable {
    case openOrganizeSheet(uploadId: String)
    case navigateToUploadsList(importedCount: UInt32)
    case none
}

public struct DownloadedSurahModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(reciterId):\(rewayatId):\(surahNumber)" }
    public let reciterId: String
    public let rewayatId: String
    public let surahNumber: UInt16
    public let localPath: String
    public let fileSizeBytes: UInt64
    public let downloadedAtMs: Int64

    public init(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        localPath: String,
        fileSizeBytes: UInt64,
        downloadedAtMs: Int64
    ) {
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.surahNumber = surahNumber
        self.localPath = localPath
        self.fileSizeBytes = fileSizeBytes
        self.downloadedAtMs = downloadedAtMs
    }
}

public struct ReciterDownloadsGroupModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { reciterId }
    public let reciterId: String
    public let downloadCount: UInt32
    public let totalSizeBytes: UInt64
    public let downloads: [DownloadedSurahModel]

    public init(
        reciterId: String,
        downloadCount: UInt32,
        totalSizeBytes: UInt64,
        downloads: [DownloadedSurahModel]
    ) {
        self.reciterId = reciterId
        self.downloadCount = downloadCount
        self.totalSizeBytes = totalSizeBytes
        self.downloads = downloads
    }
}

public enum DownloadsListRowModel: Hashable, Codable, Sendable, Identifiable {
    case singleTrack(reciterId: String, download: DownloadedSurahModel)
    case reciterGroup(group: ReciterDownloadsGroupModel)

    public var id: String {
        switch self {
        case let .singleTrack(_, dl): return "single:\(dl.id)"
        case let .reciterGroup(group): return "group:\(group.reciterId)"
        }
    }
}

public struct DownloadQueueItemModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(reciterId):\(rewayatId):\(surahNumber)" }
    public let reciterId: String
    public let rewayatId: String
    public let surahNumber: UInt16
    public let relativePath: String
    public let resolvedLocalPath: String
    public let fileSizeBytes: UInt64

    public init(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        relativePath: String,
        resolvedLocalPath: String,
        fileSizeBytes: UInt64
    ) {
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.surahNumber = surahNumber
        self.relativePath = relativePath
        self.resolvedLocalPath = resolvedLocalPath
        self.fileSizeBytes = fileSizeBytes
    }
}

public struct DownloadDeleteReportModel: Hashable, Codable, Sendable {
    public let deletedFiles: UInt32
    public let missingFiles: UInt32
    public let reclaimedBytes: UInt64
    public let errors: [String]

    public init(
        deletedFiles: UInt32 = 0,
        missingFiles: UInt32 = 0,
        reclaimedBytes: UInt64 = 0,
        errors: [String] = []
    ) {
        self.deletedFiles = deletedFiles
        self.missingFiles = missingFiles
        self.reclaimedBytes = reclaimedBytes
        self.errors = errors
    }
}

public struct StorageUsageBreakdownInputModel: Hashable, Codable, Sendable {
    public let downloadsBytes: UInt64
    public let uploadsBytes: UInt64
    public let cacheBytes: UInt64
    public let deviceTotalBytes: UInt64
    public let deviceFreeBytes: UInt64
    public let otherAppsBytes: UInt64

    public init(
        downloadsBytes: UInt64,
        uploadsBytes: UInt64,
        cacheBytes: UInt64,
        deviceTotalBytes: UInt64,
        deviceFreeBytes: UInt64,
        otherAppsBytes: UInt64
    ) {
        self.downloadsBytes = downloadsBytes
        self.uploadsBytes = uploadsBytes
        self.cacheBytes = cacheBytes
        self.deviceTotalBytes = deviceTotalBytes
        self.deviceFreeBytes = deviceFreeBytes
        self.otherAppsBytes = otherAppsBytes
    }
}

public struct StorageBarSegmentsModel: Hashable, Codable, Sendable {
    public let otherAppsPct: Double
    public let downloadsPct: Double
    public let uploadsPct: Double
    public let cachePct: Double
    public let freePct: Double

    public init(
        otherAppsPct: Double = 0,
        downloadsPct: Double = 0,
        uploadsPct: Double = 0,
        cachePct: Double = 0,
        freePct: Double = 100
    ) {
        self.otherAppsPct = otherAppsPct
        self.downloadsPct = downloadsPct
        self.uploadsPct = uploadsPct
        self.cachePct = cachePct
        self.freePct = freePct
    }
}

// MARK: - M7: Share Card Studio (2-Theme Dynamic-Height 1080px) & App-Wide URL/Text Sharing

public enum StudioThemeModeKind: String, Hashable, Codable, Sendable {
    case light
    case dark
}

public struct StudioCardColorsModel: Hashable, Codable, Sendable {
    public let mode: StudioThemeModeKind
    public let isDarkMode: Bool
    public let background: UInt32
    public let text: UInt32
    public let secondary: UInt32
    public let divider: UInt32
    public let backgroundHex: String
    public let textHex: String
    public let secondaryHex: String
    public let dividerHex: String

    public init(
        mode: StudioThemeModeKind,
        isDarkMode: Bool,
        background: UInt32,
        text: UInt32,
        secondary: UInt32,
        divider: UInt32,
        backgroundHex: String,
        textHex: String,
        secondaryHex: String,
        dividerHex: String
    ) {
        self.mode = mode
        self.isDarkMode = isDarkMode
        self.background = background
        self.text = text
        self.secondary = secondary
        self.divider = divider
        self.backgroundHex = backgroundHex
        self.textHex = textHex
        self.secondaryHex = secondaryHex
        self.dividerHex = dividerHex
    }
}

public struct StudioVerseTextRunModel: Hashable, Codable, Sendable {
    public let text: String
    public let letterSpacing: Float
    public let isAyahSpace: Bool

    public init(text: String, letterSpacing: Float, isAyahSpace: Bool) {
        self.text = text
        self.letterSpacing = letterSpacing
        self.isAyahSpace = isAyahSpace
    }
}

public struct StudioVerseEntryModel: Hashable, Codable, Sendable {
    public let surahNumber: UInt16
    public let verseKey: String
    public let text: String
    public let basmallahText: String?

    public init(
        surahNumber: UInt16,
        verseKey: String,
        text: String,
        basmallahText: String? = nil
    ) {
        self.surahNumber = surahNumber
        self.verseKey = verseKey
        self.text = text
        self.basmallahText = basmallahText
    }
}

public struct StudioTextMeasureModel: Hashable, Codable, Sendable {
    public let wordWidths: [Float]
    public let spaceWidth: Float

    public init(wordWidths: [Float] = [], spaceWidth: Float = 0) {
        self.wordWidths = wordWidths
        self.spaceWidth = spaceWidth
    }
}

public struct StudioHostMetricsModel: Hashable, Codable, Sendable {
    public var dividerGlyphWidthAt100: Float
    public var dividerHeight: Float
    public var nameHeight: Float
    public var sectionBasmallahHeights: [Float]
    public var sectionVerseHeights: [Float]
    public var sectionVerseMeasures: [StudioTextMeasureModel]
    public var rewayahLabelHeight: Float
    public var watermarkTextWidth: Float
    public var watermarkTextHeight: Float

    public init(
        dividerGlyphWidthAt100: Float = 0,
        dividerHeight: Float = 0,
        nameHeight: Float = 0,
        sectionBasmallahHeights: [Float] = [],
        sectionVerseHeights: [Float] = [],
        sectionVerseMeasures: [StudioTextMeasureModel] = [],
        rewayahLabelHeight: Float = 0,
        watermarkTextWidth: Float = 0,
        watermarkTextHeight: Float = 0
    ) {
        self.dividerGlyphWidthAt100 = dividerGlyphWidthAt100
        self.dividerHeight = dividerHeight
        self.nameHeight = nameHeight
        self.sectionBasmallahHeights = sectionBasmallahHeights
        self.sectionVerseHeights = sectionVerseHeights
        self.sectionVerseMeasures = sectionVerseMeasures
        self.rewayahLabelHeight = rewayahLabelHeight
        self.watermarkTextWidth = watermarkTextWidth
        self.watermarkTextHeight = watermarkTextHeight
    }
}

public struct StudioShareCardRequestModel: Hashable, Codable, Sendable {
    public var verses: [StudioVerseEntryModel]
    public var canvasWidth: Float
    public var isDarkMode: Bool
    public var showWatermark: Bool
    public var showBasmallah: Bool
    public var rewayahSlug: String
    public var rewayahShortLabel: String?
    public var watermarkText: String
    public var metrics: StudioHostMetricsModel

    public init(
        verses: [StudioVerseEntryModel],
        canvasWidth: Float = 1080,
        isDarkMode: Bool,
        showWatermark: Bool = true,
        showBasmallah: Bool = true,
        rewayahSlug: String = "hafs",
        rewayahShortLabel: String? = nil,
        watermarkText: String = "Bayaan",
        metrics: StudioHostMetricsModel = StudioHostMetricsModel()
    ) {
        self.verses = verses
        self.canvasWidth = canvasWidth
        self.isDarkMode = isDarkMode
        self.showWatermark = showWatermark
        self.showBasmallah = showBasmallah
        self.rewayahSlug = rewayahSlug
        self.rewayahShortLabel = rewayahShortLabel
        self.watermarkText = watermarkText
        self.metrics = metrics
    }
}

public struct StudioLineBreakModel: Hashable, Codable, Sendable {
    public let start: UInt32
    public let end: UInt32
    public let width: Float

    public init(start: UInt32, end: UInt32, width: Float) {
        self.start = start
        self.end = end
        self.width = width
    }
}

public struct StudioBasmallahPlanModel: Hashable, Codable, Sendable {
    public let text: String
    public let fontSize: Float
    public let opentypeBasmFeature: Bool
    public let rect: MushafRect

    public init(text: String, fontSize: Float, opentypeBasmFeature: Bool, rect: MushafRect) {
        self.text = text
        self.fontSize = fontSize
        self.opentypeBasmFeature = opentypeBasmFeature
        self.rect = rect
    }
}

public struct StudioSurahSectionPlanModel: Hashable, Codable, Sendable {
    public let surahNumber: UInt16
    public let verseKeys: [String]
    public let dividerChar: String
    public let dividerFontSize: Float
    public let dividerRect: MushafRect
    public let qcfSurahChar: String
    public let nameFontSize: Float
    public let nameRect: MushafRect
    public let nameRecolorSrcIn: Bool
    public let basmallah: StudioBasmallahPlanModel?
    public let verseText: String
    public let verseRuns: [StudioVerseTextRunModel]
    public let verseFontSize: Float
    public let verseLineHeight: Float
    public let verseRect: MushafRect
    public let verseLines: [StudioLineBreakModel]

    public init(
        surahNumber: UInt16,
        verseKeys: [String],
        dividerChar: String,
        dividerFontSize: Float,
        dividerRect: MushafRect,
        qcfSurahChar: String,
        nameFontSize: Float,
        nameRect: MushafRect,
        nameRecolorSrcIn: Bool,
        basmallah: StudioBasmallahPlanModel?,
        verseText: String,
        verseRuns: [StudioVerseTextRunModel],
        verseFontSize: Float,
        verseLineHeight: Float,
        verseRect: MushafRect,
        verseLines: [StudioLineBreakModel]
    ) {
        self.surahNumber = surahNumber
        self.verseKeys = verseKeys
        self.dividerChar = dividerChar
        self.dividerFontSize = dividerFontSize
        self.dividerRect = dividerRect
        self.qcfSurahChar = qcfSurahChar
        self.nameFontSize = nameFontSize
        self.nameRect = nameRect
        self.nameRecolorSrcIn = nameRecolorSrcIn
        self.basmallah = basmallah
        self.verseText = verseText
        self.verseRuns = verseRuns
        self.verseFontSize = verseFontSize
        self.verseLineHeight = verseLineHeight
        self.verseRect = verseRect
        self.verseLines = verseLines
    }
}

public struct StudioRewayahLabelPlanModel: Hashable, Codable, Sendable {
    public let text: String
    public let fontSize: Float
    public let rect: MushafRect

    public init(text: String, fontSize: Float, rect: MushafRect) {
        self.text = text
        self.fontSize = fontSize
        self.rect = rect
    }
}

public struct StudioStarburstPlacementModel: Hashable, Codable, Sendable {
    public let x: Float
    public let y: Float
    public let scale: Float
    public let width: Float
    public let height: Float

    public init(x: Float, y: Float, scale: Float, width: Float, height: Float) {
        self.x = x
        self.y = y
        self.scale = scale
        self.width = width
        self.height = height
    }
}

public struct StudioWatermarkPlanModel: Hashable, Codable, Sendable {
    public let icon: StudioStarburstPlacementModel
    public let text: String
    public let textFontSize: Float
    public let textRect: MushafRect
    public let blockHeight: Float
    public let gap: Float

    public init(
        icon: StudioStarburstPlacementModel,
        text: String,
        textFontSize: Float,
        textRect: MushafRect,
        blockHeight: Float,
        gap: Float
    ) {
        self.icon = icon
        self.text = text
        self.textFontSize = textFontSize
        self.textRect = textRect
        self.blockHeight = blockHeight
        self.gap = gap
    }
}

public struct StudioShareCardPlanModel: Hashable, Codable, Sendable {
    public let width: Float
    public let totalHeight: Float
    public let padding: Float
    public let contentWidth: Float
    public let scale: Float
    public let isDarkMode: Bool
    public let colors: StudioCardColorsModel
    public let sections: [StudioSurahSectionPlanModel]
    public let rewayahLabel: StudioRewayahLabelPlanModel?
    public let watermark: StudioWatermarkPlanModel?

    public init(
        width: Float,
        totalHeight: Float,
        padding: Float,
        contentWidth: Float,
        scale: Float,
        isDarkMode: Bool,
        colors: StudioCardColorsModel,
        sections: [StudioSurahSectionPlanModel],
        rewayahLabel: StudioRewayahLabelPlanModel?,
        watermark: StudioWatermarkPlanModel?
    ) {
        self.width = width
        self.totalHeight = totalHeight
        self.padding = padding
        self.contentWidth = contentWidth
        self.scale = scale
        self.isDarkMode = isDarkMode
        self.colors = colors
        self.sections = sections
        self.rewayahLabel = rewayahLabel
        self.watermark = watermark
    }
}

public enum ShareUrlContentTypeKind: String, Hashable, Codable, Sendable {
    case verse
    case surah
    case mushaf
    case reciter
    case adhkar
}

// MARK: - M5 Canonical Qira'at Registry & Browse Reciters Models

public struct QiraatTeacherInfoModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let i18nPersonKey: String
    public let nameEn: String
    public let nameAr: String

    public init(key: String, i18nPersonKey: String, nameEn: String, nameAr: String) {
        self.key = key
        self.i18nPersonKey = i18nPersonKey
        self.nameEn = nameEn
        self.nameAr = nameAr
    }
}

public struct CanonicalRewayahEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { rewayatId }
    public let slug: String
    public let rewayatId: String
    public let canonicalRewayahId: String?
    public let canonicalApiName: String
    public let displayName: String
    public let displayNameAr: String
    public let description: String
    public let teacher: String
    public let student: String
    public let aliases: [String]
    public let mushafRewayah: RewayahId?

    public init(
        slug: String,
        rewayatId: String,
        canonicalRewayahId: String?,
        canonicalApiName: String,
        displayName: String,
        displayNameAr: String,
        description: String,
        teacher: String,
        student: String,
        aliases: [String],
        mushafRewayah: RewayahId?
    ) {
        self.slug = slug
        self.rewayatId = rewayatId
        self.canonicalRewayahId = canonicalRewayahId
        self.canonicalApiName = canonicalApiName
        self.displayName = displayName
        self.displayNameAr = displayNameAr
        self.description = description
        self.teacher = teacher
        self.student = student
        self.aliases = aliases
        self.mushafRewayah = mushafRewayah
    }
}

public struct ResolvedRewayatTeacherStudentModel: Hashable, Codable, Sendable {
    public let teacher: String
    public let student: String
    public let canonicalSlug: String?
    public let canonicalRewayahId: String?
    public let displayName: String

    public init(
        teacher: String,
        student: String,
        canonicalSlug: String?,
        canonicalRewayahId: String?,
        displayName: String
    ) {
        self.teacher = teacher
        self.student = student
        self.canonicalSlug = canonicalSlug
        self.canonicalRewayahId = canonicalRewayahId
        self.displayName = displayName
    }
}

public struct AvailableRewayatChipModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let labelEn: String
    public let labelAr: String
    public let reciterCount: UInt32

    public init(key: String, labelEn: String, labelAr: String, reciterCount: UInt32) {
        self.key = key
        self.labelEn = labelEn
        self.labelAr = labelAr
        self.reciterCount = reciterCount
    }
}

public enum ReciterBrowseSortModeKind: String, Hashable, Codable, Sendable, CaseIterable {
    case featured
    case alphabetical
    case favorites
}

public struct BrowseRecitersFilterModel: Hashable, Codable, Sendable {
    public let surahId: UInt16?
    public let query: String?
    public let teacher: String?
    public let student: String?
    public let styles: [String]
    public let rewayatChipKeys: [String]
    public let sortBy: ReciterBrowseSortModeKind

    public init(
        surahId: UInt16? = nil,
        query: String? = nil,
        teacher: String? = nil,
        student: String? = nil,
        styles: [String] = [],
        rewayatChipKeys: [String] = [],
        sortBy: ReciterBrowseSortModeKind = .featured
    ) {
        self.surahId = surahId
        self.query = query
        self.teacher = teacher
        self.student = student
        self.styles = styles
        self.rewayatChipKeys = rewayatChipKeys
        self.sortBy = sortBy
    }
}

// MARK: - M6 Adhkar Full Group, Resolved Digital Khatt Passages & Translation Segments

public struct AdhkarCategoryGroupModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { categoryId }
    public let categoryId: String
    public let categoryTitle: String
    public let shortTitle: String
    public let adhkar: [DhikrItem]

    public init(
        categoryId: String,
        categoryTitle: String,
        shortTitle: String,
        adhkar: [DhikrItem]
    ) {
        self.categoryId = categoryId
        self.categoryTitle = categoryTitle
        self.shortTitle = shortTitle
        self.adhkar = adhkar
    }
}

public struct SuperCategoryAdhkarModel: Hashable, Codable, Sendable {
    public let superCategory: AdhkarSuperCategoryModel
    public let categoryGroups: [AdhkarCategoryGroupModel]
    public let totalItems: UInt32
    public let skipSubcategoryScreen: Bool

    public init(
        superCategory: AdhkarSuperCategoryModel,
        categoryGroups: [AdhkarCategoryGroupModel],
        totalItems: UInt32,
        skipSubcategoryScreen: Bool
    ) {
        self.superCategory = superCategory
        self.categoryGroups = categoryGroups
        self.totalItems = totalItems
        self.skipSubcategoryScreen = skipSubcategoryScreen
    }
}

public struct ResolvedAdhkarQuranPassagesModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { dhikrId }
    public let dhikrId: String
    public let ranges: [AdhkarTextRangeModel]
    public let spans: [AdhkarQuranSpanModel]
    public let resolvedTexts: [String]

    public init(
        dhikrId: String,
        ranges: [AdhkarTextRangeModel],
        spans: [AdhkarQuranSpanModel],
        resolvedTexts: [String]
    ) {
        self.dhikrId = dhikrId
        self.ranges = ranges
        self.spans = spans
        self.resolvedTexts = resolvedTexts
    }
}

public enum AdhkarTranslationSegmentKindModel: String, Hashable, Codable, Sendable {
    case dhikr
    case narration
    case reference
}

public struct AdhkarTranslationSegmentModel: Hashable, Codable, Sendable {
    public let kind: AdhkarTranslationSegmentKindModel
    public let text: String

    public init(kind: AdhkarTranslationSegmentKindModel, text: String) {
        self.kind = kind
        self.text = text
    }
}

public struct CustomReciterRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let imageUri: String?
    public let createdAtMs: Int64

    public init(
        id: String,
        name: String,
        imageUri: String? = nil,
        createdAtMs: Int64
    ) {
        self.id = id
        self.name = name
        self.imageUri = imageUri
        self.createdAtMs = createdAtMs
    }
}
