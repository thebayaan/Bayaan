import Foundation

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
    /// The Hafs range being played; nil when no range was chosen.
    public let rangeStartSurah: UInt16?
    public let rangeStartAyah: UInt16?
    public let rangeEndSurah: UInt16?
    public let rangeEndAyah: UInt16?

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
        reciterId: String? = nil,
        rangeStartSurah: UInt16? = nil,
        rangeStartAyah: UInt16? = nil,
        rangeEndSurah: UInt16? = nil,
        rangeEndAyah: UInt16? = nil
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
        self.rangeStartSurah = rangeStartSurah
        self.rangeStartAyah = rangeStartAyah
        self.rangeEndSurah = rangeEndSurah
        self.rangeEndAyah = rangeEndAyah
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
    /// The verse to start at. Applies only when `surah` and `startAyah` are its `surah` and `hafsFirstAyah`.
    public let startUnit: AudioUnitTargetModel?
    /// First and last verse of a range given in verses of the rewayah. Together they replace the Hafs range; the
    /// same verse at both ends repeats it alone.
    public let rangeStartUnit: AudioUnitTargetModel?
    public let rangeEndUnit: AudioUnitTargetModel?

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
        reciterId: String? = nil,
        startUnit: AudioUnitTargetModel? = nil,
        rangeStartUnit: AudioUnitTargetModel? = nil,
        rangeEndUnit: AudioUnitTargetModel? = nil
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
        self.startUnit = startUnit
        self.rangeStartUnit = rangeStartUnit
        self.rangeEndUnit = rangeEndUnit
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
