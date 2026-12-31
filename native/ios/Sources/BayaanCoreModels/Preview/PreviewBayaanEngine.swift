import Foundation

#if DEBUG
/// Pure-Swift in-memory preview harness strictly for `#if DEBUG` SwiftUI Previews and isolated tests.
/// Production code MUST NOT construct or reference `PreviewBayaanEngine`.
public final class PreviewBayaanEngine: BayaanEngineProtocol, @unchecked Sendable {
    let lock = NSLock()

    let maxCachedPages: Int

    var cachedPages: [String: PageLayout] = [:]

    var cacheOrder: [String] = []

    var activePageKey: String?

    var cacheHits: UInt64 = 0

    var cacheMisses: UInt64 = 0

    var cacheEvictions: UInt64 = 0

    var activeLanguage: LanguageCode

    var bookmarks: [VerseKey: Bookmark] = [:]

    var notes: [VerseKey: VerseNote] = [:]

    var highlights: [VerseKey: VerseHighlight] = [:]

    var settings = AppSettingsSnapshotModel()

    var mushafSession: MushafSessionStateModel?

    var reminderChoices = ReminderPreferencesModel()

    var preferences: [String: String] = [:]

    var lastSeenVersion: String?

    var playlists: [UserPlaylistRecord] = []

    var playlistTracks: [String: [PlaylistTrackRecord]] = [:]

    var favoriteReciters: [FavoriteReciterRecord] = []

    var favoriteSurahs: [FavoriteSurahRecord] = []

    var favoriteAdhkar: Set<String> = []

    var listeningHistory: [ListeningHistoryRecord] = []

    var uploads: [UserUploadRecord] = []

    var searchHistory: [String: [String]] = [:]

    var adhkarEntries: [String: AdhkarDailyEntryModel] = [:]

    var downloadTasks: [String: DownloadStatusModel] = [:]

    weak var observer: (any EngineObserver)?

    // Deterministic audio state
    var activeSource: AudioSourceKind?

    var micActive: Bool = false

    var status: PlaybackStatus = .idle

    var queues: [AudioSourceKind: [AudioTrack]] = [:]

    var unshuffledQueues: [AudioSourceKind: [AudioTrack]] = [:]

    var shuffledSources: Set<AudioSourceKind> = []

    var indices: [AudioSourceKind: Int] = [:]

    var positionMs: UInt64 = 0

    var playbackRate: Float = 1.0

    var repeatMode: RepeatMode = .off

    var sleepTimer: SleepTimerStateModel?

    var carMode: Bool = false

    var carAyahLabel: String?

    let allSurahs: [SurahMeta]

    let categories: [AdhkarCategory]

    let adhkarByCategory: [String: [DhikrItem]]

    public init(
        initialLanguage: LanguageCode = .en,
        maxCachedPages: Int = 6
    ) {
        self.activeLanguage = initialLanguage
        self.maxCachedPages = max(1, maxCachedPages)
        self.allSurahs = Self.buildCanonicalSurahs()
        self.categories = Self.buildAdhkarCategories()
        self.adhkarByCategory = Self.buildAdhkarItems()
    }

    public func isHydrated() -> Bool { true }

    @discardableResult
    public func hydrateBackground() throws -> AssetLoadReport {
        AssetLoadReport(localesLoaded: true)
    }

    public func setObserver(_ observer: any EngineObserver) throws {
        lock.withLock { self.observer = observer }
    }

    public func clearObserver() throws {
        lock.withLock { self.observer = nil }
    }

    public func onMemoryPressureReport() -> MemoryEvictionReport {
        let evicted = onMemoryPressure()
        return MemoryEvictionReport(
            evictedPages: evicted,
            freedBytesEstimate: UInt64(evicted) * 48_000
        )
    }
}
#endif
