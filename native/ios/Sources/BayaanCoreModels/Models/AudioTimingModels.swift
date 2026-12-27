import Foundation

// MARK: - M4 TimingNumberingService, Word/Verse Sync, Queue, Presets & Audio Notices

/// Resolved per-surah verse numbering mode (`TimingNumberingService`).
public enum TimingNumberingModeKind: String, Hashable, Codable, Sendable {
    case hafs
    case riwayah
    case disabled
}

/// Set-level numbering classification voted over discriminating surahs.
public enum TimingSetClassKind: String, Hashable, Codable, Sendable {
    case hafs
    case riwayah
    case unknown
}

/// Raw millisecond ayah timing entry preserving `ayah == 0` pre-roll and rewayah counts > Hafs.
public struct RawAyahTimingModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(surah):\(ayah)" }
    public let surah: UInt16
    public let ayah: UInt16
    public let timestampFromMs: UInt64
    public let timestampToMs: UInt64
    public let durationMs: UInt64

    public init(
        surah: UInt16,
        ayah: UInt16,
        timestampFromMs: UInt64,
        timestampToMs: UInt64,
        durationMs: UInt64? = nil
    ) {
        self.surah = surah
        self.ayah = ayah
        self.timestampFromMs = timestampFromMs
        self.timestampToMs = timestampToMs
        self.durationMs = durationMs ?? (timestampToMs > timestampFromMs ? timestampToMs - timestampFromMs : 0)
    }
}

/// Word-level timing segment inside an ayah for O(log n) word synchronization.
public struct WordTimingSegmentModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { wordPosition }
    public let wordPosition: UInt16
    public let timestampFromMs: UInt64
    public let timestampToMs: UInt64

    public init(wordPosition: UInt16, timestampFromMs: UInt64, timestampToMs: UInt64) {
        self.wordPosition = wordPosition
        self.timestampFromMs = timestampFromMs
        self.timestampToMs = timestampToMs
    }
}

/// One timing entry translated through Rust `TimingNumberingService` for Hafs & displayed Rewayah.
public struct MappedAyahTimingModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(surah):\(entryAyah)" }
    public let surah: UInt16
    public let entryAyah: UInt16
    public let timestampFromMs: UInt64
    public let timestampToMs: UInt64
    public let durationMs: UInt64
    public let reciterVerseKey: String
    public let primaryHafsAyah: UInt16
    public let primaryHafsKey: String
    public let hafsKeys: [String]
    public let unitKeys: [String]
    public let displayLabel: String?

    public init(
        surah: UInt16,
        entryAyah: UInt16,
        timestampFromMs: UInt64,
        timestampToMs: UInt64,
        durationMs: UInt64,
        reciterVerseKey: String,
        primaryHafsAyah: UInt16,
        primaryHafsKey: String,
        hafsKeys: [String],
        unitKeys: [String],
        displayLabel: String?
    ) {
        self.surah = surah
        self.entryAyah = entryAyah
        self.timestampFromMs = timestampFromMs
        self.timestampToMs = timestampToMs
        self.durationMs = durationMs
        self.reciterVerseKey = reciterVerseKey
        self.primaryHafsAyah = primaryHafsAyah
        self.primaryHafsKey = primaryHafsKey
        self.hafsKeys = hafsKeys
        self.unitKeys = unitKeys
        self.displayLabel = displayLabel
    }
}

/// Complete resolved per-surah timing translation table returned by Rust `TimingNumberingService`.
public struct SurahTimingMappingModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let mode: TimingNumberingModeKind
    public let reciterRewayahSlug: String?
    public let reason: String
    public let needsSetClass: Bool
    public let hasBasmalaIntro: Bool
    public let entries: [MappedAyahTimingModel]

    public init(
        surah: UInt16,
        mode: TimingNumberingModeKind,
        reciterRewayahSlug: String?,
        reason: String,
        needsSetClass: Bool,
        hasBasmalaIntro: Bool,
        entries: [MappedAyahTimingModel]
    ) {
        self.surah = surah
        self.mode = mode
        self.reciterRewayahSlug = reciterRewayahSlug
        self.reason = reason
        self.needsSetClass = needsSetClass
        self.hasBasmalaIntro = hasBasmalaIntro
        self.entries = entries
    }
}

/// Inclusive range of timing-entry ayah numbers covering one Hafs verse or rewayah unit.
public struct EntryAyahRangeModel: Hashable, Codable, Sendable {
    public let startEntryAyah: UInt16
    public let endEntryAyah: UInt16

    public init(startEntryAyah: UInt16, endEntryAyah: UInt16) {
        self.startEntryAyah = startEntryAyah
        self.endEntryAyah = endEntryAyah
    }
}

/// Resolved display rewayah and fallback flag for an audio track (`useCurrentTrackRewayah.ts`).
public struct ResolvedTrackRewayahModel: Hashable, Codable, Sendable {
    public let rewayah: RewayahId
    public let canonicalSlug: String?
    public let shortLabel: String
    public let isFallback: Bool

    public init(
        rewayah: RewayahId,
        canonicalSlug: String?,
        shortLabel: String,
        isFallback: Bool
    ) {
        self.rewayah = rewayah
        self.canonicalSlug = canonicalSlug
        self.shortLabel = shortLabel
        self.isFallback = isFallback
    }
}

/// Toast visual preset matching `origin/develop` `utils/toastUtils.ts`.
public enum AudioNoticePresetKind: String, Hashable, Codable, Sendable {
    case done
    case error
    case none
}

/// Structured user-facing audio/rewayah notice kind emitted by Rust `UnifiedAudioState`.
public enum AudioNoticeKindModel: String, Hashable, Codable, Sendable {
    case playingRewayahSwitch
    case playingRewayahFallbackToHafs
    case savedRewayahFallback
    case mushafUntrackedSurah
    case playbackFailure
}

/// User-facing toast / notice payload for Swift UI (`usePlayingRewayahObserver`,
/// `rewayahFallbackNotice`, `PlaybackFailureNotice`, `MushafPlayerBar`).
public struct AudioNoticeModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(kind.rawValue):\(dedupeKey)" }
    public let kind: AudioNoticeKindModel
    public let preset: AudioNoticePresetKind
    public let title: String
    public let message: String?
    public let rewayah: RewayahId?
    public let surah: UInt16?
    public let dedupeKey: String

    public init(
        kind: AudioNoticeKindModel,
        preset: AudioNoticePresetKind,
        title: String,
        message: String? = nil,
        rewayah: RewayahId? = nil,
        surah: UInt16? = nil,
        dedupeKey: String
    ) {
        self.kind = kind
        self.preset = preset
        self.title = title
        self.message = message
        self.rewayah = rewayah
        self.surah = surah
        self.dedupeKey = dedupeKey
    }
}

/// Explicit Adhkar Play-All lock-screen Next/Previous controls (`LockScreenService.ts`).
public struct TrackControlsModel: Hashable, Codable, Sendable {
    public let previous: Bool
    public let next: Bool

    public init(previous: Bool, next: Bool) {
        self.previous = previous
        self.next = next
    }
}

/// One dhikr item inside a structured Adhkar playback session.
public struct AdhkarItemSpecModel: Hashable, Codable, Sendable {
    public let track: AudioTrack
    public let repeatCount: UInt16

    public init(track: AudioTrack, repeatCount: UInt16 = 1) {
        self.track = track
        self.repeatCount = max(1, repeatCount)
    }
}

/// Complete snapshot of a primary channel's audio queue (`Main` or `Mushaf`).
public struct AudioQueueSnapshotModel: Hashable, Codable, Sendable {
    public let tracks: [AudioTrack]
    public let currentIndex: UInt32
    public let shuffled: Bool
    public let repeatMode: RepeatMode

    public init(
        tracks: [AudioTrack] = [],
        currentIndex: UInt32 = 0,
        shuffled: Bool = false,
        repeatMode: RepeatMode = .off
    ) {
        self.tracks = tracks
        self.currentIndex = currentIndex
        self.shuffled = shuffled
        self.repeatMode = repeatMode
    }
}

/// Exact `origin/develop` playback speed presets (`ListeningMenus.tsx` & `CarNowPlaying.swift`).
public struct PlaybackSpeedPresetsModel: Hashable, Codable, Sendable {
    public let options: [Float]
    public let carplayCycleRates: [Float]
    public let minRate: Float
    public let maxRate: Float
    public let defaultRate: Float

    public static let canonical = PlaybackSpeedPresetsModel(
        options: [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0],
        carplayCycleRates: [0.75, 1.0, 1.25, 1.5],
        minRate: 0.25,
        maxRate: 2.0,
        defaultRate: 1.0
    )

    public init(
        options: [Float],
        carplayCycleRates: [Float],
        minRate: Float,
        maxRate: Float,
        defaultRate: Float
    ) {
        self.options = options
        self.carplayCycleRates = carplayCycleRates
        self.minRate = minRate
        self.maxRate = maxRate
        self.defaultRate = defaultRate
    }
}

/// Exact `origin/develop` sleep timer presets (`constants/playback.ts` & `ListeningMenus.tsx`).
public struct SleepTimerPresetsModel: Hashable, Codable, Sendable {
    public let presetMinutes: [UInt32]
    public let toleranceMinutes: UInt32
    public let supportsEndOfSurah: Bool

    public static let canonical = SleepTimerPresetsModel(
        presetMinutes: [5, 15, 30, 45, 60],
        toleranceMinutes: 2,
        supportsEndOfSurah: true
    )

    public init(
        presetMinutes: [UInt32],
        toleranceMinutes: UInt32,
        supportsEndOfSurah: Bool
    ) {
        self.presetMinutes = presetMinutes
        self.toleranceMinutes = toleranceMinutes
        self.supportsEndOfSurah = supportsEndOfSurah
    }
}

/// How the translation of one Hafs verse is shown on a reading row (`FfiReadingTranslationPart` mirror).
public struct ReadingTranslationPartModel: Hashable, Codable, Sendable {
    public let hafsKey: String
    /// The first row holding this Hafs verse. A list shows its translation under this row only.
    public let ownedHere: Bool
    /// The rewayah divides this Hafs verse between rows.
    public let shared: Bool
    /// Shown under every row holding a shared verse.
    public let note: String?

    public init(hafsKey: String, ownedHere: Bool, shared: Bool, note: String? = nil) {
        self.hafsKey = hafsKey
        self.ownedHere = ownedHere
        self.shared = shared
        self.note = note
    }
}

/// One verse row projected by Rust in a rewayah's native numbering (`FfiReadingVerse` mirror)
/// for `PlayerQuranView` non-Hafs rendering (Warsh, Qalun, Al-Duri, Al-Susi, Al-Bazzi, Qunbul, Shu'bah).
public struct PlayerRewayahVerseModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { rowKey }
    public let verseKey: VerseKey
    public let rowKey: String
    public let unitKey: String?
    public let displayLabel: String?
    public let rewayahAyah: UInt16?
    public let isUnnumberedBasmala: Bool
    public let hafsKeys: [String]
    public let hafsAnchor: String?
    public let arabicText: String
    public let words: [WbwWord]
    /// The Hafs translations this row draws on, in reading order.
    public let translationParts: [ReadingTranslationPartModel]

    public init(
        verseKey: VerseKey,
        rowKey: String,
        unitKey: String?,
        displayLabel: String?,
        rewayahAyah: UInt16?,
        isUnnumberedBasmala: Bool,
        hafsKeys: [String],
        hafsAnchor: String?,
        arabicText: String,
        words: [WbwWord],
        translationParts: [ReadingTranslationPartModel] = []
    ) {
        self.verseKey = verseKey
        self.rowKey = rowKey
        self.unitKey = unitKey
        self.displayLabel = displayLabel
        self.rewayahAyah = rewayahAyah
        self.isUnnumberedBasmala = isUnnumberedBasmala
        self.hafsKeys = hafsKeys
        self.hafsAnchor = hafsAnchor
        self.arabicText = arabicText
        self.words = words
        self.translationParts = translationParts
    }
}

/// Offline cache availability & `data_version` freshness status for `(rewayatId, surah)`.
public struct LocalTimestampsStatusModel: Hashable, Codable, Sendable {
    public let isCached: Bool
    public let isFresh: Bool
    public let dataVersion: UInt32
    public let source: String?

    public init(isCached: Bool, isFresh: Bool, dataVersion: UInt32, source: String?) {
        self.isCached = isCached
        self.isFresh = isFresh
        self.dataVersion = dataVersion
        self.source = source
    }
}

/// Single-call O(log n) cached Follow-Along tick result from Rust `timing_track_position_cached`.
public struct TrackedPositionResultModel: Hashable, Codable, Sendable {
    public let mode: TimingNumberingModeKind
    public let inBasmalaIntro: Bool
    public let activeAyah: MappedAyahTimingModel?

    public init(
        mode: TimingNumberingModeKind,
        inBasmalaIntro: Bool,
        activeAyah: MappedAyahTimingModel?
    ) {
        self.mode = mode
        self.inBasmalaIntro = inBasmalaIntro
        self.activeAyah = activeAyah
    }
}

/// One verse of a rewayah to play or repeat on its own, such as one half of a Hafs verse the rewayah divides.
public struct AudioUnitTargetModel: Hashable, Codable, Sendable {
    /// The mushaf whose numbering `ayah` is in.
    public let rewayah: RewayahId
    public let surah: UInt16
    /// Verse number in `rewayah`'s own count, from 1.
    public let ayah: UInt16
    /// First and last Hafs ayah with words in this verse.
    public let hafsFirstAyah: UInt16
    public let hafsLastAyah: UInt16

    public init(rewayah: RewayahId, surah: UInt16, ayah: UInt16, hafsFirstAyah: UInt16, hafsLastAyah: UInt16) {
        self.rewayah = rewayah
        self.surah = surah
        self.ayah = ayah
        self.hafsFirstAyah = hafsFirstAyah
        self.hafsLastAyah = hafsLastAyah
    }

    /// Nil for the unnumbered basmala, which has no audio of its own.
    public init?(unit: VerseUnitModel) {
        let hafsAyahs = unit.hafsKeys.compactMap { key -> UInt16? in
            let parts = key.split(separator: ":")
            return parts.count == 2 ? UInt16(parts[1]) : nil
        }
        guard unit.ayah > 0, let first = hafsAyahs.min(), let last = hafsAyahs.max(), first > 0 else { return nil }
        self.init(
            rewayah: unit.rewayah,
            surah: unit.surah,
            ayah: unit.ayah,
            hafsFirstAyah: first,
            hafsLastAyah: last
        )
    }
}

/// Request starting or reconfiguring Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`).
public struct RepeatStudioRequestModel: Hashable, Codable, Sendable {
    public let source: AudioSourceKind
    public let surah: UInt16
    public let fromAyah: UInt16
    public let toAyah: UInt16
    public let verseRepeatCount: UInt32
    public let rangeRepeatCount: UInt32
    public let rewayatId: String?
    public let reciterRewayahName: String?
    public let mushafRewayah: RewayahId?
    public let rawTimings: [RawAyahTimingModel]
    public let seekToStart: Bool
    /// First and last verse of a range given in verses of the rewayah. Together they replace `fromAyah` and
    /// `toAyah`; the same verse at both ends repeats it alone.
    public let rangeStartUnit: AudioUnitTargetModel?
    public let rangeEndUnit: AudioUnitTargetModel?

    public init(
        source: AudioSourceKind,
        surah: UInt16,
        fromAyah: UInt16,
        toAyah: UInt16,
        verseRepeatCount: UInt32,
        rangeRepeatCount: UInt32,
        rewayatId: String? = nil,
        reciterRewayahName: String? = nil,
        mushafRewayah: RewayahId? = nil,
        rawTimings: [RawAyahTimingModel] = [],
        seekToStart: Bool = true,
        rangeStartUnit: AudioUnitTargetModel? = nil,
        rangeEndUnit: AudioUnitTargetModel? = nil
    ) {
        self.source = source
        self.surah = surah
        self.fromAyah = fromAyah
        self.toAyah = toAyah
        self.verseRepeatCount = verseRepeatCount
        self.rangeRepeatCount = rangeRepeatCount
        self.rewayatId = rewayatId
        self.reciterRewayahName = reciterRewayahName
        self.mushafRewayah = mushafRewayah
        self.rawTimings = rawTimings
        self.seekToStart = seekToStart
        self.rangeStartUnit = rangeStartUnit
        self.rangeEndUnit = rangeEndUnit
    }
}

/// Immutable snapshot of Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`).
public struct RepeatStudioSnapshotModel: Hashable, Codable, Sendable {
    public let active: Bool
    public let source: AudioSourceKind
    public let surah: UInt16
    public let fromAyah: UInt16
    public let toAyah: UInt16
    public let verseRepeatCount: UInt32
    public let rangeRepeatCount: UInt32
    public let versePlayCount: UInt32
    public let rangePlayCount: UInt32
    public let currentEntryAyah: UInt16
    public let numberingMode: TimingNumberingModeKind
    public let pendingSeekTargetMs: UInt64?

    public init(
        active: Bool = false,
        source: AudioSourceKind = .main,
        surah: UInt16 = 0,
        fromAyah: UInt16 = 1,
        toAyah: UInt16 = 1,
        verseRepeatCount: UInt32 = 1,
        rangeRepeatCount: UInt32 = 1,
        versePlayCount: UInt32 = 1,
        rangePlayCount: UInt32 = 1,
        currentEntryAyah: UInt16 = 0,
        numberingMode: TimingNumberingModeKind = .hafs,
        pendingSeekTargetMs: UInt64? = nil
    ) {
        self.active = active
        self.source = source
        self.surah = surah
        self.fromAyah = fromAyah
        self.toAyah = toAyah
        self.verseRepeatCount = verseRepeatCount
        self.rangeRepeatCount = rangeRepeatCount
        self.versePlayCount = versePlayCount
        self.rangePlayCount = rangePlayCount
        self.currentEntryAyah = currentEntryAyah
        self.numberingMode = numberingMode
        self.pendingSeekTargetMs = pendingSeekTargetMs
    }
}
