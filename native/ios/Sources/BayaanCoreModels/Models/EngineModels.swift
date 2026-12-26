import Foundation

/// Structured error mirror of Rust `bayaan_models::BayaanError`.
public enum BayaanError: Error, Equatable, Sendable {
    case invalidSurah(surah: UInt16)
    case invalidAyah(surah: UInt16, ayah: UInt16, maxAyah: UInt16)
    case invalidVerseKey(input: String)
    case invalidVerseIndex(index: UInt16)
    case invalidPage(page: UInt16, maxPage: UInt16)
    case unsupportedRewayah(rewayah: String)
    case databaseNotOpen(name: String)
    case databaseError(message: String)
    case decompressionError(message: String)
    case serializationError(message: String)
    case notFound(entity: String, key: String)
    case invalidArgument(message: String)
    case audioError(message: String)
    case ioError(message: String)
    case cancelled
}

public struct AssetLoadReport: Hashable, Codable, Sendable {
    public let mushafLoaded: Bool
    public let fontsLoadedCount: UInt32
    public let qpcTajweedLoaded: Bool
    public let localesLoaded: Bool
    public let searchLoaded: Bool
    public let irabLoaded: Bool
    public let wordStudyLoaded: Bool
    public let wbwLoaded: Bool
    public let timestampsLoaded: Bool
    public let adhkarLoaded: Bool
    public let adhkarCount: UInt32
    public let recitersLoaded: Bool
    public let recitersCount: UInt32
    public let bundledTranslationsImported: UInt32
    public let bundledTafaseerImported: UInt32

    public init(
        mushafLoaded: Bool = false,
        fontsLoadedCount: UInt32 = 0,
        qpcTajweedLoaded: Bool = false,
        localesLoaded: Bool = false,
        searchLoaded: Bool = false,
        irabLoaded: Bool = false,
        wordStudyLoaded: Bool = false,
        wbwLoaded: Bool = false,
        timestampsLoaded: Bool = false,
        adhkarLoaded: Bool = false,
        adhkarCount: UInt32 = 0,
        recitersLoaded: Bool = false,
        recitersCount: UInt32 = 0,
        bundledTranslationsImported: UInt32 = 0,
        bundledTafaseerImported: UInt32 = 0
    ) {
        self.mushafLoaded = mushafLoaded
        self.fontsLoadedCount = fontsLoadedCount
        self.qpcTajweedLoaded = qpcTajweedLoaded
        self.localesLoaded = localesLoaded
        self.searchLoaded = searchLoaded
        self.irabLoaded = irabLoaded
        self.wordStudyLoaded = wordStudyLoaded
        self.wbwLoaded = wbwLoaded
        self.timestampsLoaded = timestampsLoaded
        self.adhkarLoaded = adhkarLoaded
        self.adhkarCount = adhkarCount
        self.recitersLoaded = recitersLoaded
        self.recitersCount = recitersCount
        self.bundledTranslationsImported = bundledTranslationsImported
        self.bundledTafaseerImported = bundledTafaseerImported
    }
}

public struct MemoryEvictionReport: Hashable, Codable, Sendable {
    public let evictedPages: UInt32
    public let evictedGeometries: UInt32
    public let evictedIdleConnections: UInt32
    public let evictedRewayahUnits: UInt32
    public let freedBytesEstimate: UInt64

    public init(
        evictedPages: UInt32 = 0,
        evictedGeometries: UInt32 = 0,
        evictedIdleConnections: UInt32 = 0,
        evictedRewayahUnits: UInt32 = 0,
        freedBytesEstimate: UInt64 = 0
    ) {
        self.evictedPages = evictedPages
        self.evictedGeometries = evictedGeometries
        self.evictedIdleConnections = evictedIdleConnections
        self.evictedRewayahUnits = evictedRewayahUnits
        self.freedBytesEstimate = freedBytesEstimate
    }
}

public enum UserDataDomain: String, Hashable, Codable, Sendable {
    case settings
    case bookmarks
    case highlights
    case notes
    case playlists
    case lovedTracks
    case favoriteReciters
    case recentlyPlayed
    case adhkar
    case downloads
    case uploads
    case recitationLog
    case searchHistory
    case analytics
}

public enum EngineEvent: Hashable, Sendable {
    case assetsHydrated(report: AssetLoadReport)
    case audioTransition(transition: UnifiedAudioTransition)
    case downloadProgress(
        taskId: String,
        kind: DownloadAssetKind,
        bytesDone: UInt64,
        bytesTotal: UInt64?,
        state: DownloadTaskState
    )
    case userDataChanged(domains: [UserDataDomain])
    case migrationProgress(stage: String, completedStages: UInt32, totalStages: UInt32)
    case memoryPressureHandled(freedBytesEstimate: UInt64)
    case catalogUpdated(catalogVersion: String)
}

/// Typed observer implemented by thin Swift coordinators (`FFI_SPEC.md` §1.4).
public protocol EngineObserver: AnyObject, Sendable {
    func onEngineEvent(_ event: EngineEvent)
}

/// Platform-agnostic cooperative cancellation token passed into Rust search & hydration calls.
///
/// Obtain live tokens from `engine.createCancellationToken()` (`UniFfiBayaanEngine` wraps
/// `BayaanFFI.FfiCancellationToken`). Calling `cancel()` causes in-flight Rust search passes
/// to bail out cooperatively with `BayaanError.cancelled`.
public protocol EngineCancellationToken: AnyObject, Sendable {
    func cancel()
    var isCancelled: Bool { get }
}
