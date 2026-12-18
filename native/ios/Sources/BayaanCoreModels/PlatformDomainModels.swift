import Foundation

// MARK: - Lifecycle, Hydration, Memory Pressure & Observer (`FFI_SPEC.md` §1.4, §3.1)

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

// MARK: - Localization, Recommended Content & Tajweed Definitions (`FFI_SPEC.md` §3.2)

public enum LanguageScriptCode: String, Hashable, Codable, Sendable {
    case latn
    case arab
    case beng
    case deva
    case mlym
    case taml
    case cyrl
}

public enum UiFontStrategy: String, Hashable, Codable, Sendable {
    case manrope
    case plexSansArabic
    case system
}

public struct LanguageConfigModel: Hashable, Codable, Sendable, Identifiable {
    public var id: LanguageCode { code }
    public let code: LanguageCode
    public let bcp47: String
    public let endonym: String
    public let englishName: String
    public let direction: TextDirection
    public let script: LanguageScriptCode
    public let uiFont: UiFontStrategy
    public let allowsLetterSpacing: Bool
    public let scriptNameIsArabic: Bool
    public let understandsArabic: Bool
    public let recommendedTranslationId: String?
    public let recommendedTafseerId: String?

    public var isRTL: Bool { direction == .rtl }

    public init(
        code: LanguageCode,
        bcp47: String,
        endonym: String,
        englishName: String,
        direction: TextDirection,
        script: LanguageScriptCode,
        uiFont: UiFontStrategy,
        allowsLetterSpacing: Bool,
        scriptNameIsArabic: Bool,
        understandsArabic: Bool,
        recommendedTranslationId: String?,
        recommendedTafseerId: String?
    ) {
        self.code = code
        self.bcp47 = bcp47
        self.endonym = endonym
        self.englishName = englishName
        self.direction = direction
        self.script = script
        self.uiFont = uiFont
        self.allowsLetterSpacing = allowsLetterSpacing
        self.scriptNameIsArabic = scriptNameIsArabic
        self.understandsArabic = understandsArabic
        self.recommendedTranslationId = recommendedTranslationId
        self.recommendedTafseerId = recommendedTafseerId
    }
}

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

public struct TranslationParam: Hashable, Codable, Sendable {
    public let key: String
    public let value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

public enum TajweedRuleGroup: String, Hashable, Codable, Sendable {
    case necessaryProlongation
    case obligatoryProlongation
    case permissibleProlongation
    case normalProlongation
    case ghunnah
    case qalqalah
    case tafkhim
    case silent
    case silah
}

public struct TajweedRuleMeta: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { ruleId }
    public let ruleId: UInt8
    public let key: String
    public let colorHex: String
    public let colorArgb: UInt32
    public let group: TajweedRuleGroup
    public let hafsOnly: Bool
    public let nameEn: String
    public let nameArabic: String

    public init(
        ruleId: UInt8,
        key: String,
        colorHex: String,
        colorArgb: UInt32,
        group: TajweedRuleGroup,
        hafsOnly: Bool,
        nameEn: String,
        nameArabic: String
    ) {
        self.ruleId = ruleId
        self.key = key
        self.colorHex = colorHex
        self.colorArgb = colorArgb
        self.group = group
        self.hafsOnly = hafsOnly
        self.nameEn = nameEn
        self.nameArabic = nameArabic
    }
}

// MARK: - Reciters Catalog & System Playlists (`FFI_SPEC.md` §3.6)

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

// MARK: - Rust Download Coordinator & Storage DTOs (`FFI_SPEC.md` §3.7, ADR-009)

public enum DownloadAssetKind: String, Hashable, Codable, Sendable {
    case qcfFont
    case tilawaModel
    case tilawaReference
    case tilawaSecondLookModel
    case surahAudio
    case translation
    case tafseerChapter
    case wbwOverlay
    case timestamps
    case mushafDb
    case adhkarAudio
}

public enum DownloadTaskState: String, Hashable, Codable, Sendable {
    case pending
    case downloading
    case paused
    case verifying
    case completed
    case failed
    case cancelled

    public var isTerminal: Bool {
        self == .completed || self == .failed || self == .cancelled
    }
}

public struct DownloadSpecModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { taskId }
    public let taskId: String
    public let kind: DownloadAssetKind
    public let url: String
    public let partPath: String
    public let finalPath: String
    public let relativePath: String
    public let expectedBytes: UInt64?
    public let expectedSha256: String?
    public let allowCellular: Bool
    public let metadataJson: String

    public init(
        taskId: String,
        kind: DownloadAssetKind,
        url: String,
        partPath: String,
        finalPath: String,
        relativePath: String,
        expectedBytes: UInt64?,
        expectedSha256: String?,
        allowCellular: Bool,
        metadataJson: String
    ) {
        self.taskId = taskId
        self.kind = kind
        self.url = url
        self.partPath = partPath
        self.finalPath = finalPath
        self.relativePath = relativePath
        self.expectedBytes = expectedBytes
        self.expectedSha256 = expectedSha256
        self.allowCellular = allowCellular
        self.metadataJson = metadataJson
    }
}

public struct DownloadPlanModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { planId }
    public let planId: String
    public let kind: DownloadAssetKind
    public let specs: [DownloadSpecModel]
    public let totalExpectedBytes: UInt64?
    public let legacyCleanupPatterns: [String]

    public init(
        planId: String,
        kind: DownloadAssetKind,
        specs: [DownloadSpecModel],
        totalExpectedBytes: UInt64?,
        legacyCleanupPatterns: [String]
    ) {
        self.planId = planId
        self.kind = kind
        self.specs = specs
        self.totalExpectedBytes = totalExpectedBytes
        self.legacyCleanupPatterns = legacyCleanupPatterns
    }
}

public struct DownloadStatusModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { taskId }
    public let taskId: String
    public let kind: DownloadAssetKind
    public let state: DownloadTaskState
    public let bytesDone: UInt64
    public let bytesTotal: UInt64?
    public let attempt: UInt32
    public let retryAfterMs: UInt64?
    public let errorCode: String?
    public let errorMessage: String?
    public let finalPath: String
    public let updatedAtMs: Int64

    public var progress: Double {
        if state == .completed { return 1.0 }
        guard let total = bytesTotal, total > 0 else { return 0.0 }
        return min(1.0, max(0.0, Double(bytesDone) / Double(total)))
    }

    public init(
        taskId: String,
        kind: DownloadAssetKind,
        state: DownloadTaskState,
        bytesDone: UInt64,
        bytesTotal: UInt64?,
        attempt: UInt32,
        retryAfterMs: UInt64?,
        errorCode: String?,
        errorMessage: String?,
        finalPath: String,
        updatedAtMs: Int64
    ) {
        self.taskId = taskId
        self.kind = kind
        self.state = state
        self.bytesDone = bytesDone
        self.bytesTotal = bytesTotal
        self.attempt = attempt
        self.retryAfterMs = retryAfterMs
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.finalPath = finalPath
        self.updatedAtMs = updatedAtMs
    }
}

public enum DownloadCommitActionModel: Hashable, Sendable {
    case commitAtomicRename(partPath: String, finalPath: String, verifiedBytes: UInt64, sha256Hex: String)
    case alreadyComplete(finalPath: String, verifiedBytes: UInt64)
    case deleteCorruptAndFail(partPath: String, reason: String)
}

public enum DownloadRetryDecisionModel: Hashable, Sendable {
    case retry(delayMs: UInt64, nextAttempt: UInt32)
    case giveUp(reason: String)
}

public struct OrphanSweepPlanModel: Hashable, Codable, Sendable {
    public let pathsToDelete: [String]
    public let protectedCacheEntries: [String]

    public init(pathsToDelete: [String], protectedCacheEntries: [String]) {
        self.pathsToDelete = pathsToDelete
        self.protectedCacheEntries = protectedCacheEntries
    }
}

public struct StoragePathsModel: Hashable, Codable, Sendable {
    public let documentsDir: String
    public let cachesDir: String?
    public let sqliteDir: String?
    public let bundledAssetsDir: String?

    public init(
        documentsDir: String,
        cachesDir: String? = nil,
        sqliteDir: String? = nil,
        bundledAssetsDir: String? = nil
    ) {
        self.documentsDir = documentsDir
        self.cachesDir = cachesDir
        self.sqliteDir = sqliteDir
        self.bundledAssetsDir = bundledAssetsDir
    }
}

public struct StorageBreakdownModel: Hashable, Codable, Sendable {
    public let totalBytes: UInt64
    public let qcfFontsBytes: UInt64
    public let qcfFontsCount: UInt32
    public let tilawaModelsBytes: UInt64
    public let surahAudioBytes: UInt64
    public let surahAudioCount: UInt32
    public let uploadsBytes: UInt64
    public let uploadsCount: UInt32
    public let databasesBytes: UInt64
    public let cachesBytes: UInt64
    public let otherBytes: UInt64

    public init(
        totalBytes: UInt64 = 0,
        qcfFontsBytes: UInt64 = 0,
        qcfFontsCount: UInt32 = 0,
        tilawaModelsBytes: UInt64 = 0,
        surahAudioBytes: UInt64 = 0,
        surahAudioCount: UInt32 = 0,
        uploadsBytes: UInt64 = 0,
        uploadsCount: UInt32 = 0,
        databasesBytes: UInt64 = 0,
        cachesBytes: UInt64 = 0,
        otherBytes: UInt64 = 0
    ) {
        self.totalBytes = totalBytes
        self.qcfFontsBytes = qcfFontsBytes
        self.qcfFontsCount = qcfFontsCount
        self.tilawaModelsBytes = tilawaModelsBytes
        self.surahAudioBytes = surahAudioBytes
        self.surahAudioCount = surahAudioCount
        self.uploadsBytes = uploadsBytes
        self.uploadsCount = uploadsCount
        self.databasesBytes = databasesBytes
        self.cachesBytes = cachesBytes
        self.otherBytes = otherBytes
    }

    public static func formatBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }
}

// MARK: - Unified Audio, Mic Arbitration & Ambient Overlay (`FFI_SPEC.md` §3.5)

public enum AudioChannelKind: String, Hashable, Codable, Sendable {
    case idle
    case main
    case mushaf
    case adhkar
    case word
    case micActive
}

public enum AudioSessionModeKind: String, Hashable, Codable, Sendable {
    case inactive
    case playback
    case micCapture
}

public enum AmbientSoundKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case rain
    case forest
    case ocean
    case stream
    case thunder
    case fireplace
    case wind

    public var id: String { rawValue }
}

public struct AmbientTrackStateModel: Hashable, Codable, Sendable {
    public let soundId: AmbientSoundKind
    public let enabled: Bool
    public let playing: Bool
    public let volume: Float

    public init(soundId: AmbientSoundKind, enabled: Bool, playing: Bool, volume: Float) {
        self.soundId = soundId
        self.enabled = enabled
        self.playing = playing
        self.volume = volume
    }
}

public struct AmbientMixerStateModel: Hashable, Codable, Sendable {
    public let tracks: [AmbientTrackStateModel]
    public let pausedForMic: Bool

    public init(tracks: [AmbientTrackStateModel] = [], pausedForMic: Bool = false) {
        self.tracks = tracks
        self.pausedForMic = pausedForMic
    }
}

public enum SleepTimerModeModel: Hashable, Codable, Sendable {
    case endOfSurah
    case minutes(UInt32)
}

public struct SleepTimerStateModel: Hashable, Codable, Sendable {
    public let mode: SleepTimerModeModel
    public let remainingMs: UInt64?

    public init(mode: SleepTimerModeModel, remainingMs: UInt64?) {
        self.mode = mode
        self.remainingMs = remainingMs
    }
}

public struct WordPlaybackStateModel: Hashable, Codable, Sendable {
    public let verseKey: VerseKey
    public let position: UInt16
    public let url: String
    public let isPlaying: Bool

    public init(verseKey: VerseKey, position: UInt16, url: String, isPlaying: Bool) {
        self.verseKey = verseKey
        self.position = position
        self.url = url
        self.isPlaying = isPlaying
    }
}

public struct AdhkarSessionStateModel: Hashable, Codable, Sendable {
    public let categoryId: String
    public let categoryTitle: String
    public let currentIndex: UInt32
    public let totalItems: UInt32
    public let repeatCount: UInt16
    public let currentRepeat: UInt16
    public let currentTrack: AudioTrack?

    public init(
        categoryId: String,
        categoryTitle: String,
        currentIndex: UInt32,
        totalItems: UInt32,
        repeatCount: UInt16,
        currentRepeat: UInt16,
        currentTrack: AudioTrack?
    ) {
        self.categoryId = categoryId
        self.categoryTitle = categoryTitle
        self.currentIndex = currentIndex
        self.totalItems = totalItems
        self.repeatCount = repeatCount
        self.currentRepeat = currentRepeat
        self.currentTrack = currentTrack
    }
}

public struct MushafPlaybackSnapshotModel: Hashable, Codable, Sendable {
    public let active: Bool
    public let paused: Bool
    public let rewayatId: String
    public let reciterName: String
    public let currentSurah: UInt16
    public let currentAyah: UInt16
    public let rate: Float
    public let inBasmalaIntro: Bool
    public let hasTimestamps: Bool
    public let numberingMode: TimingNumberingModeKind
    public let currentVerseKeys: [String]
    public let currentVerseLabel: String?
    public let verseRepeatCount: UInt32
    public let rangeRepeatCount: UInt32
    public let versePlayCount: UInt32
    public let rangePlayCount: UInt32
    public let ignoredStartVerseKey: String?
    public let reciterId: String?

    public static let idle = MushafPlaybackSnapshotModel(
        active: false,
        paused: false,
        rewayatId: "",
        reciterName: "",
        currentSurah: 0,
        currentAyah: 0,
        rate: 1.0,
        inBasmalaIntro: false,
        hasTimestamps: false
    )

    public init(
        active: Bool,
        paused: Bool,
        rewayatId: String,
        reciterName: String,
        currentSurah: UInt16,
        currentAyah: UInt16,
        rate: Float,
        inBasmalaIntro: Bool,
        hasTimestamps: Bool,
        numberingMode: TimingNumberingModeKind = .hafs,
        currentVerseKeys: [String] = [],
        currentVerseLabel: String? = nil,
        verseRepeatCount: UInt32 = 1,
        rangeRepeatCount: UInt32 = 1,
        versePlayCount: UInt32 = 1,
        rangePlayCount: UInt32 = 1,
        ignoredStartVerseKey: String? = nil,
        reciterId: String? = nil
    ) {
        self.active = active
        self.paused = paused
        self.rewayatId = rewayatId
        self.reciterName = reciterName
        self.currentSurah = currentSurah
        self.currentAyah = currentAyah
        self.rate = rate
        self.inBasmalaIntro = inBasmalaIntro
        self.hasTimestamps = hasTimestamps
        self.numberingMode = numberingMode
        self.currentVerseKeys = currentVerseKeys
        self.currentVerseLabel = currentVerseLabel
        self.verseRepeatCount = verseRepeatCount
        self.rangeRepeatCount = rangeRepeatCount
        self.versePlayCount = versePlayCount
        self.rangePlayCount = rangePlayCount
        self.ignoredStartVerseKey = ignoredStartVerseKey
        self.reciterId = reciterId
    }

    public func matchesCoreMushafState(_ other: MushafPlaybackSnapshotModel) -> Bool {
        active == other.active
            && paused == other.paused
            && rewayatId == other.rewayatId
            && reciterName == other.reciterName
            && currentSurah == other.currentSurah
            && currentAyah == other.currentAyah
            && rate == other.rate
            && inBasmalaIntro == other.inBasmalaIntro
            && hasTimestamps == other.hasTimestamps
    }
}

public struct MushafPlaybackRequestModel: Hashable, Codable, Sendable {
    public let rewayatId: String
    public let reciterName: String
    public let serverUrl: String
    public let surah: UInt16
    public let startAyah: UInt16
    public let rangeStartSurah: UInt16?
    public let rangeStartAyah: UInt16?
    public let rangeEndSurah: UInt16?
    public let rangeEndAyah: UInt16?
    public let verseRepeat: UInt32
    public let rangeRepeat: UInt32
    public let rate: Float
    public let reciterRewayahName: String?
    public let mushafRewayah: RewayahId?
    public let reciterId: String?

    public init(
        rewayatId: String,
        reciterName: String,
        serverUrl: String,
        surah: UInt16,
        startAyah: UInt16,
        rangeStartSurah: UInt16? = nil,
        rangeStartAyah: UInt16? = nil,
        rangeEndSurah: UInt16? = nil,
        rangeEndAyah: UInt16? = nil,
        verseRepeat: UInt32 = 1,
        rangeRepeat: UInt32 = 1,
        rate: Float = 1.0,
        reciterRewayahName: String? = nil,
        mushafRewayah: RewayahId? = nil,
        reciterId: String? = nil
    ) {
        self.rewayatId = rewayatId
        self.reciterName = reciterName
        self.serverUrl = serverUrl
        self.surah = surah
        self.startAyah = startAyah
        self.rangeStartSurah = rangeStartSurah
        self.rangeStartAyah = rangeStartAyah
        self.rangeEndSurah = rangeEndSurah
        self.rangeEndAyah = rangeEndAyah
        self.verseRepeat = verseRepeat
        self.rangeRepeat = rangeRepeat
        self.rate = rate
        self.reciterRewayahName = reciterRewayahName
        self.mushafRewayah = mushafRewayah
        self.reciterId = reciterId
    }
}

public enum MushafPlayerEffectModel: Hashable, Sendable {
    case fetchTimestamps(rewayatId: String, surah: UInt16, cdnUrl: String)
    case fetchTimingVoteSamples(rewayatId: String, surahs: [UInt16], cdnUrls: [String])
    case loadSurahAudio(
        url: String,
        surah: UInt16,
        ayah: UInt16,
        seekMs: UInt64,
        rate: Float,
        reciterName: String,
        reciterId: String? = nil,
        autoPlay: Bool = true
    )
    case seekToMs(positionMs: UInt64, surah: UInt16, ayah: UInt16)
    case setRate(rate: Float)
    case pausePlayer
    case resumePlayer
    case stopPlayer
    case emitState(playbackState: String, surah: UInt16, ayah: UInt16)
    case emitAyah(surah: UInt16, ayah: UInt16, verseKey: String)
    case emitBasmalaIntro(surah: UInt16)
    case emitError(message: String)
}

public enum UnifiedAudioEffect: Hashable, Sendable {
    case configureAudioSession(mode: AudioSessionModeKind)
    case pauseChannel(channel: AudioChannelKind)
    case stopRecitation(reason: String)
    case coordinator(effect: AudioEffect)
    case mushafPlayer(effect: MushafPlayerEffectModel)
    case playWord(verseKey: VerseKey, position: UInt16, url: String)
    case stopWord
    case setAmbientTrack(soundId: AmbientSoundKind, enabled: Bool, volume: Float)
    case pauseAllAmbient
    case stopAllAmbient

    fileprivate func matchesCoreEffect(_ other: UnifiedAudioEffect) -> Bool {
        switch (self, other) {
        case let (.coordinator(a), .coordinator(b)):
            switch (a, b) {
            case let (.loadAndPlay(s1, t1, p1, r1), .loadAndPlay(s2, t2, p2, r2)):
                return s1 == s2 && t1.matchesCoreTrack(t2) && p1 == p2 && r1 == r2
            case let (.loadPaused(s1, t1, p1, r1), .loadPaused(s2, t2, p2, r2)):
                return s1 == s2 && t1.matchesCoreTrack(t2) && p1 == p2 && r1 == r2
            default:
                return a == b
            }
        default:
            return self == other
        }
    }
}

public struct UnifiedAudioTransition: Hashable, Sendable {
    public let activeChannel: AudioChannelKind
    public let playbackState: PlaybackState
    public let mushafState: MushafPlaybackSnapshotModel
    public let adhkarSession: AdhkarSessionStateModel?
    public let wordState: WordPlaybackStateModel?
    public let ambientMixer: AmbientMixerStateModel
    public let micActive: Bool
    public let sessionMode: AudioSessionModeKind
    public let lockScreen: LockScreenMetadata?
    public let capabilities: RemoteCapabilities
    public let sleepTimer: SleepTimerStateModel?
    public let carMode: Bool
    public let adhkarTrackControls: TrackControlsModel?
    public let notices: [AudioNoticeModel]
    public let effects: [UnifiedAudioEffect]
    public let transitionSeq: UInt64

    public init(
        activeChannel: AudioChannelKind,
        playbackState: PlaybackState,
        mushafState: MushafPlaybackSnapshotModel,
        adhkarSession: AdhkarSessionStateModel?,
        wordState: WordPlaybackStateModel?,
        ambientMixer: AmbientMixerStateModel,
        micActive: Bool,
        sessionMode: AudioSessionModeKind,
        lockScreen: LockScreenMetadata?,
        capabilities: RemoteCapabilities,
        sleepTimer: SleepTimerStateModel?,
        carMode: Bool = false,
        adhkarTrackControls: TrackControlsModel? = nil,
        notices: [AudioNoticeModel] = [],
        effects: [UnifiedAudioEffect],
        transitionSeq: UInt64 = 0
    ) {
        self.activeChannel = activeChannel
        self.playbackState = playbackState
        self.mushafState = mushafState
        self.adhkarSession = adhkarSession
        self.wordState = wordState
        self.ambientMixer = ambientMixer
        self.micActive = micActive
        self.sessionMode = sessionMode
        self.lockScreen = lockScreen
        self.capabilities = capabilities
        self.sleepTimer = sleepTimer
        self.carMode = carMode
        self.adhkarTrackControls = adhkarTrackControls
        self.notices = notices
        self.effects = effects
        self.transitionSeq = transitionSeq
    }

    /// Matches core transition semantics (ignoring M4-additive optional fields that M1 observer
    /// bridges may omit) so async observer echoes are deterministically deduplicated.
    public func matchesCoreTransition(_ other: UnifiedAudioTransition) -> Bool {
        guard activeChannel == other.activeChannel,
              micActive == other.micActive,
              sessionMode == other.sessionMode,
              lockScreen == other.lockScreen,
              capabilities == other.capabilities,
              sleepTimer == other.sleepTimer,
              wordState == other.wordState,
              ambientMixer == other.ambientMixer,
              mushafState.matchesCoreMushafState(other.mushafState),
              playbackState.activeSource == other.playbackState.activeSource,
              playbackState.status == other.playbackState.status,
              playbackState.positionMs == other.playbackState.positionMs,
              playbackState.durationMs == other.playbackState.durationMs,
              playbackState.playbackRate == other.playbackState.playbackRate,
              playbackState.repeatMode == other.playbackState.repeatMode,
              playbackState.queueIndex == other.playbackState.queueIndex,
              playbackState.queueLen == other.playbackState.queueLen,
              playbackState.errorMessage == other.playbackState.errorMessage,
              effects.count == other.effects.count
        else {
            return false
        }
        switch (playbackState.currentTrack, other.playbackState.currentTrack) {
        case (nil, nil): break
        case let (t1?, t2?):
            if !t1.matchesCoreTrack(t2) { return false }
        default:
            return false
        }
        for (a, b) in zip(effects, other.effects) where !a.matchesCoreEffect(b) {
            return false
        }
        return true
    }
}

// MARK: - Adhkar Daily Progress in Rust `UserDb` (`ADR-002`)

public enum AdhkarTimeWindowKind: String, Hashable, Codable, Sendable {
    case morning
    case evening
}

public struct AdhkarDailyEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(dateYmd):\(dhikrKey)" }
    public let dhikrKey: String
    public let dateYmd: String
    public let count: UInt32
    public let targetCount: UInt32
    public let completed: Bool
    public let updatedAtMs: Int64

    public init(
        dhikrKey: String,
        dateYmd: String,
        count: UInt32,
        targetCount: UInt32,
        completed: Bool,
        updatedAtMs: Int64
    ) {
        self.dhikrKey = dhikrKey
        self.dateYmd = dateYmd
        self.count = count
        self.targetCount = targetCount
        self.completed = completed
        self.updatedAtMs = updatedAtMs
    }
}

public struct AdhkarDailySummaryModel: Hashable, Codable, Sendable {
    public let dateYmd: String
    public let todayTotalTaps: UInt32
    public let todayCompletedItems: UInt32
    public let currentStreakDays: UInt32
    public let longestStreakDays: UInt32
    public let lifetimeTotalTaps: UInt64
    public let activeDaysCount: UInt32
    public let entries: [AdhkarDailyEntryModel]

    public init(
        dateYmd: String,
        todayTotalTaps: UInt32,
        todayCompletedItems: UInt32,
        currentStreakDays: UInt32,
        longestStreakDays: UInt32,
        lifetimeTotalTaps: UInt64,
        activeDaysCount: UInt32,
        entries: [AdhkarDailyEntryModel]
    ) {
        self.dateYmd = dateYmd
        self.todayTotalTaps = todayTotalTaps
        self.todayCompletedItems = todayCompletedItems
        self.currentStreakDays = currentStreakDays
        self.longestStreakDays = longestStreakDays
        self.lifetimeTotalTaps = lifetimeTotalTaps
        self.activeDaysCount = activeDaysCount
        self.entries = entries
    }
}

public struct AdhkarAudioRefModel: Hashable, Codable, Sendable {
    public let dhikrId: String
    public let audioFile: String?
    public let remoteUrl: String?

    public init(dhikrId: String, audioFile: String?, remoteUrl: String?) {
        self.dhikrId = dhikrId
        self.audioFile = audioFile
        self.remoteUrl = remoteUrl
    }
}

// MARK: - Rust `UserDb` App Settings, Session & Collection Records

public struct AppSettingsSnapshotModel: Hashable, Codable, Sendable {
    public let language: LanguageCode
    public let readingThemeId: String
    public let darkReadingThemeId: String
    public let mushafScript: MushafScript
    public let rewayah: RewayahId
    public let tajweedEnabled: Bool
    public let rewayahHighlightsEnabled: Bool
    public let allahNameHighlightColor: AllahHighlightStyle
    public let keepScreenAwake: Bool
    public let arabicFontScale: Float
    public let translationFontScale: Float
    public let activeTranslationIds: [String]
    public let activeTafseerId: String?
    public let defaultReciterId: String?
    public let defaultRewayatId: String?
    public let playbackSpeed: Float
    public let recitationHideText: Bool
    public let recitationCheckMistakes: Bool
    public let recitationCheckTashkeel: Bool
    public let recitationCheckTajweed: Bool
    public let recitationMistakeHaptics: Bool
    public let hapticsEnabled: Bool
    public let analyticsConsent: Bool
    public let updatedAtMs: Int64
    public let appearanceMode: String
    public let pageDesign: String
    public let arabicTextWeight: String
    public let showThemes: Bool
    public let showWbw: Bool
    public let viewMode: String
    public let scrollDirection: String
    public let lastScreenWasMushaf: Bool

    public init(
        language: LanguageCode = .en,
        readingThemeId: String = BayaanReadingTheme.cream.rawValue,
        darkReadingThemeId: String = BayaanReadingTheme.navy.rawValue,
        mushafScript: MushafScript = .madani1421,
        rewayah: RewayahId = .hafs,
        tajweedEnabled: Bool = false,
        rewayahHighlightsEnabled: Bool = true,
        allahNameHighlightColor: AllahHighlightStyle = .none,
        keepScreenAwake: Bool = true,
        arabicFontScale: Float = 1.0,
        translationFontScale: Float = 1.0,
        activeTranslationIds: [String] = ["saheeh"],
        activeTafseerId: String? = "169",
        defaultReciterId: String? = nil,
        defaultRewayatId: String? = nil,
        playbackSpeed: Float = 1.0,
        recitationHideText: Bool = false,
        recitationCheckMistakes: Bool = true,
        recitationCheckTashkeel: Bool = false,
        recitationCheckTajweed: Bool = false,
        recitationMistakeHaptics: Bool = true,
        hapticsEnabled: Bool = true,
        analyticsConsent: Bool = true,
        updatedAtMs: Int64 = 0,
        appearanceMode: String = "system",
        pageDesign: String = "book",
        arabicTextWeight: String = "normal",
        showThemes: Bool = false,
        showWbw: Bool = false,
        viewMode: String = "mushaf",
        scrollDirection: String = "horizontal",
        lastScreenWasMushaf: Bool = false
    ) {
        self.language = language
        self.readingThemeId = readingThemeId
        self.darkReadingThemeId = darkReadingThemeId
        self.mushafScript = mushafScript
        self.rewayah = rewayah
        self.tajweedEnabled = tajweedEnabled
        self.rewayahHighlightsEnabled = rewayahHighlightsEnabled
        self.allahNameHighlightColor = allahNameHighlightColor
        self.keepScreenAwake = keepScreenAwake
        self.arabicFontScale = arabicFontScale
        self.translationFontScale = translationFontScale
        self.activeTranslationIds = activeTranslationIds
        self.activeTafseerId = activeTafseerId
        self.defaultReciterId = defaultReciterId
        self.defaultRewayatId = defaultRewayatId
        self.playbackSpeed = playbackSpeed
        self.recitationHideText = recitationHideText
        self.recitationCheckMistakes = recitationCheckMistakes
        self.recitationCheckTashkeel = recitationCheckTashkeel
        self.recitationCheckTajweed = recitationCheckTajweed
        self.recitationMistakeHaptics = recitationMistakeHaptics
        self.hapticsEnabled = hapticsEnabled
        self.analyticsConsent = analyticsConsent
        self.updatedAtMs = updatedAtMs
        self.appearanceMode = appearanceMode
        self.pageDesign = pageDesign
        self.arabicTextWeight = arabicTextWeight
        self.showThemes = showThemes
        self.showWbw = showWbw
        self.viewMode = viewMode
        self.scrollDirection = scrollDirection
        self.lastScreenWasMushaf = lastScreenWasMushaf
    }
}

public struct AppSettingsPatchModel: Hashable, Codable, Sendable {
    public var language: LanguageCode?
    public var readingThemeId: String?
    public var darkReadingThemeId: String?
    public var mushafScript: MushafScript?
    public var rewayah: RewayahId?
    public var tajweedEnabled: Bool?
    public var rewayahHighlightsEnabled: Bool?
    public var setAllahNameHighlight: Bool
    public var allahNameHighlightColor: AllahHighlightStyle?
    public var keepScreenAwake: Bool?
    public var arabicFontScale: Float?
    public var translationFontScale: Float?
    public var activeTranslationIds: [String]?
    public var setActiveTafseer: Bool
    public var activeTafseerId: String?
    public var setDefaultReciter: Bool
    public var defaultReciterId: String?
    public var defaultRewayatId: String?
    public var playbackSpeed: Float?
    public var recitationHideText: Bool?
    public var recitationCheckMistakes: Bool?
    public var recitationCheckTashkeel: Bool?
    public var recitationCheckTajweed: Bool?
    public var recitationMistakeHaptics: Bool?
    public var hapticsEnabled: Bool?
    public var analyticsConsent: Bool?
    public var appearanceMode: String?
    public var pageDesign: String?
    public var arabicTextWeight: String?
    public var showThemes: Bool?
    public var showWbw: Bool?
    public var viewMode: String?
    public var scrollDirection: String?
    public var lastScreenWasMushaf: Bool?

    public init(
        language: LanguageCode? = nil,
        readingThemeId: String? = nil,
        darkReadingThemeId: String? = nil,
        mushafScript: MushafScript? = nil,
        rewayah: RewayahId? = nil,
        tajweedEnabled: Bool? = nil,
        rewayahHighlightsEnabled: Bool? = nil,
        setAllahNameHighlight: Bool = false,
        allahNameHighlightColor: AllahHighlightStyle? = nil,
        keepScreenAwake: Bool? = nil,
        arabicFontScale: Float? = nil,
        translationFontScale: Float? = nil,
        activeTranslationIds: [String]? = nil,
        setActiveTafseer: Bool = false,
        activeTafseerId: String? = nil,
        setDefaultReciter: Bool = false,
        defaultReciterId: String? = nil,
        defaultRewayatId: String? = nil,
        playbackSpeed: Float? = nil,
        recitationHideText: Bool? = nil,
        recitationCheckMistakes: Bool? = nil,
        recitationCheckTashkeel: Bool? = nil,
        recitationCheckTajweed: Bool? = nil,
        recitationMistakeHaptics: Bool? = nil,
        hapticsEnabled: Bool? = nil,
        analyticsConsent: Bool? = nil,
        appearanceMode: String? = nil,
        pageDesign: String? = nil,
        arabicTextWeight: String? = nil,
        showThemes: Bool? = nil,
        showWbw: Bool? = nil,
        viewMode: String? = nil,
        scrollDirection: String? = nil,
        lastScreenWasMushaf: Bool? = nil
    ) {
        self.language = language
        self.readingThemeId = readingThemeId
        self.darkReadingThemeId = darkReadingThemeId
        self.mushafScript = mushafScript
        self.rewayah = rewayah
        self.tajweedEnabled = tajweedEnabled
        self.rewayahHighlightsEnabled = rewayahHighlightsEnabled
        self.setAllahNameHighlight = setAllahNameHighlight
        self.allahNameHighlightColor = allahNameHighlightColor
        self.keepScreenAwake = keepScreenAwake
        self.arabicFontScale = arabicFontScale
        self.translationFontScale = translationFontScale
        self.activeTranslationIds = activeTranslationIds
        self.setActiveTafseer = setActiveTafseer
        self.activeTafseerId = activeTafseerId
        self.setDefaultReciter = setDefaultReciter
        self.defaultReciterId = defaultReciterId
        self.defaultRewayatId = defaultRewayatId
        self.playbackSpeed = playbackSpeed
        self.recitationHideText = recitationHideText
        self.recitationCheckMistakes = recitationCheckMistakes
        self.recitationCheckTashkeel = recitationCheckTashkeel
        self.recitationCheckTajweed = recitationCheckTajweed
        self.recitationMistakeHaptics = recitationMistakeHaptics
        self.hapticsEnabled = hapticsEnabled
        self.analyticsConsent = analyticsConsent
        self.appearanceMode = appearanceMode
        self.pageDesign = pageDesign
        self.arabicTextWeight = arabicTextWeight
        self.showThemes = showThemes
        self.showWbw = showWbw
        self.viewMode = viewMode
        self.scrollDirection = scrollDirection
        self.lastScreenWasMushaf = lastScreenWasMushaf
    }
}

/// Per-UI-language reading-aid toggles (`store/readingAidsByLanguage.ts`).
public struct ReadingAidsSettingsModel: Hashable, Codable, Sendable {
    public let showTranslation: Bool
    public let showTransliteration: Bool
    public let wbwShowTranslation: Bool
    public let wbwShowTransliteration: Bool

    public init(
        showTranslation: Bool,
        showTransliteration: Bool,
        wbwShowTranslation: Bool,
        wbwShowTransliteration: Bool
    ) {
        self.showTranslation = showTranslation
        self.showTransliteration = showTransliteration
        self.wbwShowTranslation = wbwShowTranslation
        self.wbwShowTransliteration = wbwShowTransliteration
    }
}

/// Sparse patch applied to a single UI language's reading-aid toggles.
public struct ReadingAidsPatchModel: Hashable, Codable, Sendable {
    public var showTranslation: Bool?
    public var showTransliteration: Bool?
    public var wbwShowTranslation: Bool?
    public var wbwShowTransliteration: Bool?

    public init(
        showTranslation: Bool? = nil,
        showTransliteration: Bool? = nil,
        wbwShowTranslation: Bool? = nil,
        wbwShowTransliteration: Bool? = nil
    ) {
        self.showTranslation = showTranslation
        self.showTransliteration = showTransliteration
        self.wbwShowTranslation = wbwShowTranslation
        self.wbwShowTransliteration = wbwShowTransliteration
    }
}

public struct MushafSessionStateModel: Hashable, Codable, Sendable {
    public let script: MushafScript
    public let rewayah: RewayahId
    public let page: UInt16
    public let viewMode: String
    public let lastVerseKey: VerseKey?
    public let updatedAtMs: Int64

    public init(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        viewMode: String = "mushaf",
        lastVerseKey: VerseKey? = nil,
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.script = script
        self.rewayah = rewayah
        self.page = page
        self.viewMode = viewMode
        self.lastVerseKey = lastVerseKey
        self.updatedAtMs = updatedAtMs
    }
}

public struct UserPlaylistRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public var description: String?
    public var color: String
    public let createdAtMs: Int64
    public var updatedAtMs: Int64
    public var itemCount: UInt32

    public init(
        id: String,
        name: String,
        description: String? = nil,
        color: String = "#4CAF50",
        createdAtMs: Int64,
        updatedAtMs: Int64,
        itemCount: UInt32 = 0
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.color = color
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
        self.itemCount = itemCount
    }
}

public struct PlaylistTrackRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let playlistId: String
    public let surahNumber: UInt16
    public let reciterId: String
    public let rewayatId: String?
    public let userRecitationId: String?
    public let orderIndex: UInt32
    public let addedAtMs: Int64

    public init(
        id: String,
        playlistId: String,
        surahNumber: UInt16,
        reciterId: String,
        rewayatId: String? = nil,
        userRecitationId: String? = nil,
        orderIndex: UInt32,
        addedAtMs: Int64
    ) {
        self.id = id
        self.playlistId = playlistId
        self.surahNumber = surahNumber
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.userRecitationId = userRecitationId
        self.orderIndex = orderIndex
        self.addedAtMs = addedAtMs
    }
}

public struct FavoriteReciterRecord: Hashable, Codable, Sendable, Identifiable {
    public var id: String { reciterId }
    public let reciterId: String
    public let rewayatId: String?
    public let createdAtMs: Int64

    public init(reciterId: String, rewayatId: String? = nil, createdAtMs: Int64) {
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.createdAtMs = createdAtMs
    }
}

public struct FavoriteSurahRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let surahNumber: UInt16
    public let reciterId: String?
    public let rewayatId: String?
    public let userRecitationId: String?
    public let createdAtMs: Int64

    public init(
        id: String,
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String? = nil,
        createdAtMs: Int64
    ) {
        self.id = id
        self.surahNumber = surahNumber
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.userRecitationId = userRecitationId
        self.createdAtMs = createdAtMs
    }
}

public struct ListeningHistoryRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let reciterId: String
    public let rewayatId: String?
    public let surahNumber: UInt16?
    public let positionMs: UInt64
    public let durationMs: UInt64
    public let isUserUpload: Bool
    public let userRecitationId: String?
    public let titleOverride: String?
    public let artistOverride: String?
    public let playCount: UInt32
    public let updatedAtMs: Int64

    public init(
        id: String,
        reciterId: String,
        rewayatId: String?,
        surahNumber: UInt16?,
        positionMs: UInt64 = 0,
        durationMs: UInt64 = 0,
        isUserUpload: Bool = false,
        userRecitationId: String? = nil,
        titleOverride: String? = nil,
        artistOverride: String? = nil,
        playCount: UInt32 = 1,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.surahNumber = surahNumber
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.isUserUpload = isUserUpload
        self.userRecitationId = userRecitationId
        self.titleOverride = titleOverride
        self.artistOverride = artistOverride
        self.playCount = playCount
        self.updatedAtMs = updatedAtMs
    }
}

public struct UserUploadRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public var localPath: String
    public var originalFilename: String
    public var title: String?
    public var reciterId: String?
    public var customReciterId: String?
    public var surahNumber: UInt16?
    public var startVerse: UInt16?
    public var endVerse: UInt16?
    public var durationMs: UInt64?
    public var rewayah: String?
    public var style: String?
    public var isPersonal: Bool
    public var uploadType: UserUploadTypeKind?
    public var category: UserUploadCategoryKind?
    public var recordingType: UploadRecordingTypeKind?
    public let createdAtMs: Int64
    public var updatedAtMs: Int64

    public init(
        id: String,
        localPath: String,
        originalFilename: String,
        title: String? = nil,
        reciterId: String? = nil,
        customReciterId: String? = nil,
        surahNumber: UInt16? = nil,
        startVerse: UInt16? = nil,
        endVerse: UInt16? = nil,
        durationMs: UInt64? = nil,
        rewayah: String? = "hafs",
        style: String? = nil,
        isPersonal: Bool = true,
        uploadType: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil,
        recordingType: UploadRecordingTypeKind? = nil,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.localPath = localPath
        self.originalFilename = originalFilename
        self.title = title
        self.reciterId = reciterId
        self.customReciterId = customReciterId
        self.surahNumber = surahNumber
        self.startVerse = startVerse
        self.endVerse = endVerse
        self.durationMs = durationMs
        self.rewayah = rewayah
        self.style = style
        self.isPersonal = isPersonal
        self.uploadType = uploadType
        self.category = category
        self.recordingType = recordingType
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

/// Millisecond timing bounds for one recited ayah sourced from Rust `timestamps.db` / CDN parser.
public struct AyahTimingModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { verseKey.keyString }
    public let verseKey: VerseKey
    public let timestampFromMs: UInt64
    public let timestampToMs: UInt64
    public let durationMs: UInt64

    public init(
        verseKey: VerseKey,
        timestampFromMs: UInt64,
        timestampToMs: UInt64,
        durationMs: UInt64? = nil
    ) {
        self.verseKey = verseKey
        self.timestampFromMs = timestampFromMs
        self.timestampToMs = timestampToMs
        self.durationMs = durationMs ?? (timestampToMs > timestampFromMs ? timestampToMs - timestampFromMs : 0)
    }
}

// MARK: - Runtime Catalog Sync (`F-CT-01`: Killswitch & Version Poll)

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
