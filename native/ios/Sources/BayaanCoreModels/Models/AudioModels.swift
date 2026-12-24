import Foundation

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
