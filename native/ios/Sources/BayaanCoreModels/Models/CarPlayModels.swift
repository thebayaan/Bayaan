import Foundation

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
    /// The rewayah of `topReciterId` that system playlists are listed and played in.
    public let topRewayatId: String?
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
        topRewayatId: String? = nil,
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
        self.topRewayatId = topRewayatId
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
