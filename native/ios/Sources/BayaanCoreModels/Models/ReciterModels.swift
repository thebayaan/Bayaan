import Foundation

public enum RecitationStyleKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case murattal
    case mojawwad
    case muallim

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .murattal: return "Murattal"
        case .mojawwad: return "Mojawwad"
        case .muallim: return "Mu'allim"
        }
    }
}

public enum ReciterCollectionKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case featured
    case trending
    case bayaanOriginals
    case tajweed
    case memorization
    case beginnerFriendly
    case diverseRewayat

    public var id: String { rawValue }
}

public struct CatalogRewayatStream: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let reciterId: String
    public let rawName: String
    public let slug: String
    public let displayName: String
    public let mushafRewayah: RewayahId?
    public let rawStyle: String
    public let style: RecitationStyleKind
    public let serverUrl: String
    public let surahTotal: UInt16
    public let surahList: [UInt16]
    public let sourceType: String?
    public let hasTimestamps: Bool
    public let timestampsSurahList: [UInt16]

    public init(
        id: String,
        reciterId: String,
        rawName: String,
        slug: String,
        displayName: String,
        mushafRewayah: RewayahId? = nil,
        rawStyle: String = "murattal",
        style: RecitationStyleKind = .murattal,
        serverUrl: String,
        surahTotal: UInt16 = 114,
        surahList: [UInt16] = [],
        sourceType: String? = nil,
        hasTimestamps: Bool = false,
        timestampsSurahList: [UInt16] = []
    ) {
        self.id = id
        self.reciterId = reciterId
        self.rawName = rawName
        self.slug = slug
        self.displayName = displayName
        self.mushafRewayah = mushafRewayah
        self.rawStyle = rawStyle
        self.style = style
        self.serverUrl = serverUrl
        self.surahTotal = surahTotal
        self.surahList = surahList
        self.sourceType = sourceType
        self.hasTimestamps = hasTimestamps
        self.timestampsSurahList = timestampsSurahList
    }
}

public struct CatalogReciter: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let nameArabic: String?
    public let slug: String
    public let imageUrl: String?
    public let date: String?
    public let rewayat: [CatalogRewayatStream]

    public var hasFollowAlongTimestamps: Bool {
        rewayat.contains(where: \.hasTimestamps)
    }

    public init(
        id: String,
        name: String,
        nameArabic: String? = nil,
        slug: String,
        imageUrl: String? = nil,
        date: String? = nil,
        rewayat: [CatalogRewayatStream]
    ) {
        self.id = id
        self.name = name
        self.nameArabic = nameArabic
        self.slug = slug
        self.imageUrl = imageUrl
        self.date = date
        self.rewayat = rewayat
    }
}

public struct SystemPlaylistSpec: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let description: String
    public let backgroundColor: String
    public let surahIds: [UInt16]
    public let heightMultiplier: UInt8
    public let order: UInt8

    public init(
        id: String,
        title: String,
        subtitle: String?,
        description: String,
        backgroundColor: String,
        surahIds: [UInt16],
        heightMultiplier: UInt8,
        order: UInt8
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.description = description
        self.backgroundColor = backgroundColor
        self.surahIds = surahIds
        self.heightMultiplier = heightMultiplier
        self.order = order
    }
}

public struct CatalogKillswitchResultModel: Hashable, Codable, Sendable {
    public let useBackendApi: Bool
    public let fallbackApplied: Bool
    public let activeReciterCount: UInt32

    public init(useBackendApi: Bool, fallbackApplied: Bool, activeReciterCount: UInt32) {
        self.useBackendApi = useBackendApi
        self.fallbackApplied = fallbackApplied
        self.activeReciterCount = activeReciterCount
    }
}

public struct CatalogPollPlanModel: Hashable, Codable, Sendable {
    public let shouldPoll: Bool
    public let endpointUrl: String?
    public let timeoutMs: UInt64

    public init(shouldPoll: Bool, endpointUrl: String?, timeoutMs: UInt64) {
        self.shouldPoll = shouldPoll
        self.endpointUrl = endpointUrl
        self.timeoutMs = timeoutMs
    }
}

public struct CatalogVersionPollDecisionModel: Hashable, Codable, Sendable {
    public let shouldRefetch: Bool
    public let remoteVersion: String?
    public let versionedUrl: String?

    public init(shouldRefetch: Bool, remoteVersion: String?, versionedUrl: String?) {
        self.shouldRefetch = shouldRefetch
        self.remoteVersion = remoteVersion
        self.versionedUrl = versionedUrl
    }
}

public struct CatalogApiSyncPlanModel: Hashable, Codable, Sendable {
    public let canFetchFromApi: Bool
    public let shouldRefreshNow: Bool
    public let killswitchUrl: String?
    public let killswitchTimeoutMs: UInt64
    public let firstPageUrl: String?
    public let firstLoadTimeoutMs: UInt64
    public let refreshTimeoutMs: UInt64
    public let pageSize: UInt32

    public init(
        canFetchFromApi: Bool,
        shouldRefreshNow: Bool,
        killswitchUrl: String?,
        killswitchTimeoutMs: UInt64,
        firstPageUrl: String?,
        firstLoadTimeoutMs: UInt64,
        refreshTimeoutMs: UInt64,
        pageSize: UInt32
    ) {
        self.canFetchFromApi = canFetchFromApi
        self.shouldRefreshNow = shouldRefreshNow
        self.killswitchUrl = killswitchUrl
        self.killswitchTimeoutMs = killswitchTimeoutMs
        self.firstPageUrl = firstPageUrl
        self.firstLoadTimeoutMs = firstLoadTimeoutMs
        self.refreshTimeoutMs = refreshTimeoutMs
        self.pageSize = pageSize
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
