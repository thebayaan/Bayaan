import Foundation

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
