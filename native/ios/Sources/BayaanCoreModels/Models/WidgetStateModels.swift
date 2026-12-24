import Foundation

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
