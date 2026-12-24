import Foundation

// MARK: - Errors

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

// MARK: - Quran Domain Models

/// Canonical 1-based Quran verse coordinate (`1:1`..`114:6`).
public struct VerseKey: Hashable, Codable, Sendable, Identifiable {
    public let surah: UInt16
    public let ayah: UInt16

    public var id: String { "\(surah):\(ayah)" }
    public var keyString: String { "\(surah):\(ayah)" }

    public init(surah: UInt16, ayah: UInt16) {
        self.surah = surah
        self.ayah = ayah
    }

    public static func parse(_ input: String) throws -> VerseKey {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2,
              let surah = UInt16(parts[0]),
              let ayah = UInt16(parts[1]),
              (1...114).contains(surah),
              ayah >= 1,
              ayah <= QuranCatalog.verseCount(forSurah: surah)
        else {
            throw BayaanError.invalidVerseKey(input: input)
        }
        return VerseKey(surah: surah, ayah: ayah)
    }
}

public enum RevelationPlace: String, CaseIterable, Codable, Sendable {
    case makkah
    case madinah
}

public struct SurahMeta: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt16
    public let name: String
    public let nameArabic: String
    public let translatedNameEnglish: String
    public let revelationPlace: RevelationPlace
    public let revelationOrder: UInt16
    public let versesCount: UInt16
    public let startPage: UInt16
    public let endPage: UInt16
    public let juzStart: UInt8

    public init(
        id: UInt16,
        name: String,
        nameArabic: String,
        translatedNameEnglish: String,
        revelationPlace: RevelationPlace,
        revelationOrder: UInt16 = 0,
        versesCount: UInt16,
        startPage: UInt16,
        endPage: UInt16,
        juzStart: UInt8
    ) {
        self.id = id
        self.name = name
        self.nameArabic = nameArabic
        self.translatedNameEnglish = translatedNameEnglish
        self.revelationPlace = revelationPlace
        self.revelationOrder = revelationOrder
        self.versesCount = versesCount
        self.startPage = startPage
        self.endPage = endPage
        self.juzStart = juzStart
    }
}

/// Supported Mushaf script/layout editions (mirrors `bayaan_models::MushafScript`).
public enum MushafScript: String, CaseIterable, Codable, Sendable, Identifiable {
    case madani1405
    case madani1421
    case madani1441
    case indoPak
    case qcfV1
    case qcfV2

    public var id: String { rawValue }

    public var totalPages: UInt16 {
        604
    }

    public var displayName: String {
        switch self {
        case .madani1405: return "Madani 1405"
        case .madani1421: return "Madani 1421"
        case .madani1441: return "Madani 1441"
        case .indoPak: return "IndoPak"
        case .qcfV1: return "QCF v1"
        case .qcfV2: return "QCF v2"
        }
    }
}

/// All 8 Digital Khatt Rewayat supported natively by Rust core.
public enum RewayahId: String, CaseIterable, Codable, Sendable, Identifiable {
    case hafs
    case warsh
    case qalun
    case shubah
    case duri
    case susi
    case bazzi
    case qunbul

    public var id: String { rawValue }

    public var displayNameEn: String {
        switch self {
        case .hafs: return "Hafs 'an 'Asim"
        case .warsh: return "Warsh 'an Nafi'"
        case .qalun: return "Qalun 'an Nafi'"
        case .shubah: return "Shu'bah 'an 'Asim"
        case .duri: return "Ad-Duri 'an Abi 'Amr"
        case .susi: return "As-Susi 'an Abi 'Amr"
        case .bazzi: return "Al-Bazzi 'an Ibn Kathir"
        case .qunbul: return "Qunbul 'an Ibn Kathir"
        }
    }

    public var displayNameArabic: String {
        switch self {
        case .hafs: return "حفص عن عاصم"
        case .warsh: return "ورش عن نافع"
        case .qalun: return "قالون عن نافع"
        case .shubah: return "شعبة عن عاصم"
        case .duri: return "الدوري عن أبي عمرو"
        case .susi: return "السوسي عن أبي عمرو"
        case .bazzi: return "البزي عن ابن كثير"
        case .qunbul: return "قنبل عن ابن كثير"
        }
    }
}

public enum MushafLineType: String, Codable, Sendable {
    case surahName
    case basmallah
    case ayah
}

public enum LineAlignment: String, Codable, Sendable {
    case justifiedRtl
    case centeredRtl
    case rightAlignedRtl
}

public struct MushafWord: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let text: String
    public let isAyahEnd: Bool

    public init(id: UInt32, verseKey: VerseKey, position: UInt16, text: String, isAyahEnd: Bool) {
        self.id = id
        self.verseKey = verseKey
        self.position = position
        self.text = text
        self.isAyahEnd = isAyahEnd
    }
}

public struct MushafLine: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { lineNumber }
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let isCentered: Bool
    public let surahNumber: UInt16?
    public let words: [MushafWord]

    public init(
        lineNumber: UInt8,
        lineType: MushafLineType,
        isCentered: Bool,
        surahNumber: UInt16? = nil,
        words: [MushafWord] = []
    ) {
        self.lineNumber = lineNumber
        self.lineType = lineType
        self.isCentered = isCentered
        self.surahNumber = surahNumber
        self.words = words
    }
}

public struct PageLayout: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { pageNumber }
    public let pageNumber: UInt16
    public let script: MushafScript
    public let rewayah: RewayahId
    public let juzNumber: UInt8
    public let hizbNumber: UInt8
    public let lines: [MushafLine]

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        juzNumber: UInt8,
        hizbNumber: UInt8,
        lines: [MushafLine]
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.rewayah = rewayah
        self.juzNumber = juzNumber
        self.hizbNumber = hizbNumber
        self.lines = lines
    }
}

public struct MushafRect: Hashable, Codable, Sendable {
    public let x: Float
    public let y: Float
    public let width: Float
    public let height: Float

    public init(x: Float, y: Float, width: Float, height: Float) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(x px: Float, y py: Float) -> Bool {
        px >= x && px <= (x + width) && py >= y && py <= (y + height)
    }
}

public struct WordHit: Hashable, Codable, Sendable {
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let lineNumber: UInt8
    public let isAyahEnd: Bool
    public let rect: MushafRect

    public init(
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        lineNumber: UInt8,
        isAyahEnd: Bool,
        rect: MushafRect
    ) {
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.lineNumber = lineNumber
        self.isAyahEnd = isAyahEnd
        self.rect = rect
    }
}

public struct MushafCacheStats: Hashable, Codable, Sendable {
    public let hits: UInt64
    public let misses: UInt64
    public let evictions: UInt64
    public let livePages: UInt32
    public let capacity: UInt32
    public let estimatedBytes: UInt64

    public init(
        hits: UInt64,
        misses: UInt64,
        evictions: UInt64,
        livePages: UInt32,
        capacity: UInt32,
        estimatedBytes: UInt64
    ) {
        self.hits = hits
        self.misses = misses
        self.evictions = evictions
        self.livePages = livePages
        self.capacity = capacity
        self.estimatedBytes = estimatedBytes
    }
}

public enum NavigationCommand: Hashable, Sendable {
    case verse(VerseKey)
    case page(UInt16)
    case surah(UInt16)
    case juz(UInt8)
    case hizb(UInt8)
}

// MARK: - Search, Study & User Content Models

public struct SearchMatchSpanModel: Hashable, Codable, Sendable {
    /// 1-based Digital Khatt word position.
    public let position: UInt16
    /// Number of consecutive matched words (`>= 1`).
    public let length: UInt16

    public init(position: UInt16, length: UInt16) {
        self.position = position
        self.length = length
    }
}

/// The part of an ayah a search result shows (`utils/search/verseSnippet.ts`).
public struct SearchVerseSnippetModel: Hashable, Sendable {
    public let text: String
    /// Words of the ayah were left out before / after `text`.
    public let cutStart: Bool
    public let cutEnd: Bool
    /// 1-based positions, among the words of `text`, of the words that matched.
    public let matchedPositions: [UInt32]
}

public struct SearchHit: Hashable, Codable, Sendable, Identifiable {
    public var id: String { verseKey.id }
    public let verseKey: VerseKey
    /// The whole ayah as Rust returns it. Result rows show `verseSnippet`.
    public let arabicSnippet: String
    public let translationSnippet: String
    public let pageNumber: UInt16
    public let score: UInt32
    /// Exact 1-based matched word spans computed by Rust `bayaan-db`.
    public let matches: [SearchMatchSpanModel]

    public init(
        verseKey: VerseKey,
        arabicSnippet: String,
        translationSnippet: String,
        pageNumber: UInt16,
        score: UInt32,
        matches: [SearchMatchSpanModel] = []
    ) {
        self.verseKey = verseKey
        self.arabicSnippet = arabicSnippet
        self.translationSnippet = translationSnippet
        self.pageNumber = pageNumber
        self.score = score
        self.matches = matches
    }

    /// Expanded sorted unique 1-based matched word positions derived strictly from Rust `matches`.
    public var matchedPositions: [UInt32] {
        guard !matches.isEmpty else { return [] }
        var set = Set<UInt32>()
        for span in matches {
            let count = max(UInt16(1), span.length)
            for offset in 0 ..< count {
                set.insert(UInt32(span.position) + UInt32(offset))
            }
        }
        return set.sorted()
    }

    /// The whole ayah up to 20 words, otherwise the 20 words from 5 before the first match, so a long
    /// ayah neither fills the results nor hides its matched words.
    public var verseSnippet: SearchVerseSnippetModel {
        let maxWords = 20
        let leadWords = 5
        let words = arabicSnippet.split(whereSeparator: \.isWhitespace)
        let matched = matchedPositions.filter { $0 >= 1 && Int($0) <= words.count }
        var start = 0
        var end = words.count
        if words.count > maxWords {
            let firstMatch = matched.first.map { Int($0) - 1 } ?? 0
            end = min(words.count, max(0, firstMatch - leadWords) + maxWords)
            start = end - maxWords
        }
        return SearchVerseSnippetModel(
            text: words[start..<end].joined(separator: " "),
            cutStart: start > 0,
            cutEnd: end < words.count,
            matchedPositions: matched.filter { Int($0) > start && Int($0) <= end }.map { $0 - UInt32(start) }
        )
    }
}

public struct WbwWord: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let textUthmani: String
    public let translation: String
    public let transliteration: String

    public init(
        id: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        textUthmani: String,
        translation: String,
        transliteration: String
    ) {
        self.id = id
        self.verseKey = verseKey
        self.position = position
        self.textUthmani = textUthmani
        self.translation = translation
        self.transliteration = transliteration
    }
}

public struct Bookmark: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: VerseKey
    public let pageNumber: UInt16?
    public let label: String?
    public let createdAtMs: Int64
    /// Stored Hafs anchor: `"S:A"`, or `"S:A:W"` on a verse of `rewayahId` that is part of Hafs `S:A`.
    public let anchor: String
    /// The rewayah it was saved in.
    public let rewayahId: RewayahId

    public init(
        id: String,
        verseKey: VerseKey,
        pageNumber: UInt16?,
        label: String?,
        createdAtMs: Int64,
        anchor: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        self.id = id
        self.verseKey = verseKey
        self.pageNumber = pageNumber
        self.label = label
        self.createdAtMs = createdAtMs
        self.anchor = anchor ?? verseKey.keyString
        self.rewayahId = rewayahId
    }
}

public struct VerseNote: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: VerseKey
    public let body: String
    public let tags: [String]
    public let updatedAtMs: Int64

    public init(id: String, verseKey: VerseKey, body: String, tags: [String], updatedAtMs: Int64) {
        self.id = id
        self.verseKey = verseKey
        self.body = body
        self.tags = tags
        self.updatedAtMs = updatedAtMs
    }
}

public struct VerseHighlight: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let verseKey: VerseKey
    public let colorHex: String
    public let updatedAtMs: Int64
    /// Stored Hafs anchor: `"S:A"`, or `"S:A:W"` on a verse of `rewayahId` that is part of Hafs `S:A`.
    public let anchor: String
    /// The rewayah it was saved in.
    public let rewayahId: RewayahId

    public init(
        id: String,
        verseKey: VerseKey,
        colorHex: String,
        updatedAtMs: Int64,
        anchor: String? = nil,
        rewayahId: RewayahId = .hafs
    ) {
        self.id = id
        self.verseKey = verseKey
        self.colorHex = colorHex
        self.updatedAtMs = updatedAtMs
        self.anchor = anchor ?? verseKey.keyString
        self.rewayahId = rewayahId
    }
}

public struct AdhkarCategory: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let dhikrCount: UInt32

    public init(id: String, title: String, subtitle: String, dhikrCount: UInt32) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.dhikrCount = dhikrCount
    }
}

public struct DhikrItem: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let categoryId: String
    public let categoryName: String
    public let arabic: String
    public let translation: String
    public let transliteration: String
    public let instruction: String
    public let repeatCount: UInt16
    public let audioUrl: String?
    public let audioFile: String?

    public init(
        id: String,
        categoryId: String,
        categoryName: String = "",
        arabic: String,
        translation: String,
        transliteration: String,
        instruction: String = "",
        repeatCount: UInt16,
        audioUrl: String? = nil,
        audioFile: String? = nil
    ) {
        self.id = id
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.arabic = arabic
        self.translation = translation
        self.transliteration = transliteration
        self.instruction = instruction
        self.repeatCount = repeatCount
        self.audioUrl = audioUrl
        self.audioFile = audioFile
    }
}

// MARK: - Localization (All 20 Shipped Languages)

public enum TextDirection: String, Codable, Sendable {
    case ltr
    case rtl
}

public enum LanguageCode: String, CaseIterable, Codable, Sendable, Identifiable {
    case en, ar, id, ur, tr, fr, bn, ms, fa, es, de, ru, hi, sw, ha, uz, bs, nl, ml, ta

    public var id: String { rawValue }

    public var direction: TextDirection {
        switch self {
        case .ar, .ur, .fa: return .rtl
        default: return .ltr
        }
    }

    public var isRTL: Bool { direction == .rtl }

    public var endonym: String {
        switch self {
        case .en: return "English"
        case .ar: return "العربية"
        case .id: return "Bahasa Indonesia"
        case .ur: return "اردو"
        case .tr: return "Türkçe"
        case .fr: return "Français"
        case .bn: return "বাংলা"
        case .ms: return "Bahasa Melayu"
        case .fa: return "فارسی"
        case .es: return "Español"
        case .de: return "Deutsch"
        case .ru: return "Русский"
        case .hi: return "हिन्दी"
        case .sw: return "Kiswahili"
        case .ha: return "Hausa"
        case .uz: return "Oʻzbek"
        case .bs: return "Bosanski"
        case .nl: return "Nederlands"
        case .ml: return "മലയാളം"
        case .ta: return "தமிழ்"
        }
    }
}

// MARK: - Audio Models & Rust Coordinator Effects

public enum AudioSourceKind: String, Codable, Sendable {
    case main
    case mushaf
    case adhkar
    case ambient
}

public enum PlaybackStatus: String, Codable, Sendable {
    case idle
    case loading
    case buffering
    case playing
    case paused
    case ended
    case error
}

public enum RepeatMode: String, CaseIterable, Codable, Sendable {
    case off
    case one
    case all
    case ayahRange
}

public struct AudioTrack: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let source: AudioSourceKind
    public let title: String
    public let subtitle: String
    public let artist: String
    public let artworkUrl: String?
    public let url: String
    public let durationMs: UInt64?
    public let surah: UInt16?
    public let ayah: UInt16?
    public let localPath: String?
    public let reciterId: String?
    public let rewayahId: String?

    public init(
        id: String,
        source: AudioSourceKind,
        title: String,
        subtitle: String,
        artist: String,
        artworkUrl: String? = nil,
        url: String,
        durationMs: UInt64? = nil,
        surah: UInt16? = nil,
        ayah: UInt16? = nil,
        localPath: String? = nil,
        reciterId: String? = nil,
        rewayahId: String? = nil
    ) {
        self.id = id
        self.source = source
        self.title = title
        self.subtitle = subtitle
        self.artist = artist
        self.artworkUrl = artworkUrl
        self.url = url
        self.durationMs = durationMs
        self.surah = surah
        self.ayah = ayah
        self.localPath = localPath
        self.reciterId = reciterId
        self.rewayahId = rewayahId
    }

    /// Compares core M1 track identity fields (ignoring M4-additive optional metadata fields that
    /// may be omitted by legacy observer adapters) for deterministic observer echo deduplication.
    public func matchesCoreTrack(_ other: AudioTrack) -> Bool {
        id == other.id
            && source == other.source
            && title == other.title
            && subtitle == other.subtitle
            && artist == other.artist
            && artworkUrl == other.artworkUrl
            && url == other.url
            && durationMs == other.durationMs
            && surah == other.surah
            && ayah == other.ayah
    }
}

public struct RemoteCapabilities: Hashable, Codable, Sendable {
    public let canPlay: Bool
    public let canPause: Bool
    public let canNext: Bool
    public let canPrevious: Bool
    public let canSeek: Bool
    public let canStop: Bool

    public init(
        canPlay: Bool = false,
        canPause: Bool = false,
        canNext: Bool = false,
        canPrevious: Bool = false,
        canSeek: Bool = false,
        canStop: Bool = false
    ) {
        self.canPlay = canPlay
        self.canPause = canPause
        self.canNext = canNext
        self.canPrevious = canPrevious
        self.canSeek = canSeek
        self.canStop = canStop
    }
}

public struct LockScreenMetadata: Hashable, Codable, Sendable {
    public let source: AudioSourceKind
    public let title: String
    public let artist: String
    public let album: String
    public let artworkUrl: String?
    public let durationMs: UInt64
    public let positionMs: UInt64
    public let isPlaying: Bool
    public let playbackRate: Float

    public init(
        source: AudioSourceKind,
        title: String,
        artist: String,
        album: String,
        artworkUrl: String? = nil,
        durationMs: UInt64,
        positionMs: UInt64,
        isPlaying: Bool,
        playbackRate: Float
    ) {
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkUrl = artworkUrl
        self.durationMs = durationMs
        self.positionMs = positionMs
        self.isPlaying = isPlaying
        self.playbackRate = playbackRate
    }
}

public struct PlaybackState: Hashable, Codable, Sendable {
    public let activeSource: AudioSourceKind?
    public let status: PlaybackStatus
    public let currentTrack: AudioTrack?
    public let positionMs: UInt64
    public let durationMs: UInt64
    public let playbackRate: Float
    public let repeatMode: RepeatMode
    public let queueIndex: UInt32
    public let queueLen: UInt32
    public let errorMessage: String?

    public static let idle = PlaybackState(
        activeSource: nil,
        status: .idle,
        currentTrack: nil,
        positionMs: 0,
        durationMs: 0,
        playbackRate: 1.0,
        repeatMode: .off,
        queueIndex: 0,
        queueLen: 0,
        errorMessage: nil
    )

    public init(
        activeSource: AudioSourceKind?,
        status: PlaybackStatus,
        currentTrack: AudioTrack?,
        positionMs: UInt64,
        durationMs: UInt64,
        playbackRate: Float,
        repeatMode: RepeatMode,
        queueIndex: UInt32,
        queueLen: UInt32,
        errorMessage: String? = nil
    ) {
        self.activeSource = activeSource
        self.status = status
        self.currentTrack = currentTrack
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.playbackRate = playbackRate
        self.repeatMode = repeatMode
        self.queueIndex = queueIndex
        self.queueLen = queueLen
        self.errorMessage = errorMessage
    }
}

public enum PlayerCommand: Hashable, Sendable {
    case play
    case pause
    case togglePlayPause
    case stop
    case seekTo(positionMs: UInt64)
    case skipNext
    case skipPrevious
    case setRate(rate: Float)
    case setRepeatMode(mode: RepeatMode)
    case loadQueue(source: AudioSourceKind, tracks: [AudioTrack], startIndex: UInt32, autoPlay: Bool)
    case activateSource(source: AudioSourceKind)
    case releaseSource(source: AudioSourceKind)
}

/// Pure side-effect commands emitted by Rust `AudioCoordinator` for `BayaanAudioPlayer`.
public enum AudioEffect: Hashable, Sendable {
    case loadAndPlay(source: AudioSourceKind, track: AudioTrack, startPositionMs: UInt64, playbackRate: Float)
    case loadPaused(source: AudioSourceKind, track: AudioTrack, startPositionMs: UInt64, playbackRate: Float)
    case pause(source: AudioSourceKind)
    case resume(source: AudioSourceKind)
    case seekToMs(source: AudioSourceKind, positionMs: UInt64)
    case stop(source: AudioSourceKind)
    case setPlaybackRate(source: AudioSourceKind, rate: Float)
    case setAmbientVolume(volume: Float)
    case updateLockScreen(metadata: LockScreenMetadata, capabilities: RemoteCapabilities)
    case clearLockScreen
}

public struct AudioTransition: Hashable, Sendable {
    public let state: PlaybackState
    public let capabilities: RemoteCapabilities
    public let lockScreen: LockScreenMetadata?
    public let effects: [AudioEffect]

    public init(
        state: PlaybackState,
        capabilities: RemoteCapabilities,
        lockScreen: LockScreenMetadata?,
        effects: [AudioEffect]
    ) {
        self.state = state
        self.capabilities = capabilities
        self.lockScreen = lockScreen
        self.effects = effects
    }
}

// MARK: - Canonical Surah Verse Counts

public enum QuranCatalog {
    public static let surahVerseCounts: [UInt16] = [
        7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
        123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
        112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
        34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
        54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
        60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
        14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
        28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
        29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
        15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
        11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
        5, 4, 5, 6,
    ]

    public static func verseCount(forSurah surah: UInt16) -> UInt16 {
        guard (1...114).contains(surah) else { return 0 }
        return surahVerseCounts[Int(surah - 1)]
    }
}
