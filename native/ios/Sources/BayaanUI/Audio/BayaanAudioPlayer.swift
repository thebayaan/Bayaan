import BayaanCoreModels
import Foundation
import Observation

#if os(iOS)
import UIKit
#endif

// MARK: - Observable SwiftUI Audio Controller

/// Thin observable SwiftUI playback controller driven by Rust's `UnifiedAudioState`,
/// `TimingNumberingService`, `LocalTimestampCacheDb` (`timestamps_v5.db`), `AmbientSoundsMixer`,
/// and `BayaanAudioSessionCoordinator`.
///
/// Zero queue/repeat/timing-numbering business logic is duplicated in Swift; all arbitration,
/// #503 lock-screen handover, shuffle/repeat/sleep-timer state, and rewayah numbering execute in Rust.
@MainActor
@Observable
public final class BayaanAudioPlayer: AudioPlaybackDelegate {
    public static let sessionPersistenceKey = "bayaan.mainPlayerSession.v1"
    public static let repeatModePrefKey = "player.repeatMode"
    public static let followAlongPrefKey = "follow-along-store"
    public static let sleepTimerPrefKey = "player.sleepTimer"
    /// Discrete playback state observed by views (`status`, `currentTrack`, `queueIndex`,
    /// `repeatMode`, `playbackRate`, `activeSource`, `durationMs`, etc.) with `positionMs`
    /// normalized to `0` so continuous position ticks NEVER mutate `BayaanAudioPlayer`'s
    /// `@Observable` registrar.
    var discretePlaybackState: PlaybackState = .idle
    @ObservationIgnored var livePositionMs: UInt64 = 0
    /// Standalone observable clock read ONLY by leaf scrubber & mini-player progress views.
    @ObservationIgnored public let timeClock = PlaybackTimeClock()

    /// Authoritative current playback state (exact live `positionMs` from Rust, while
    /// SwiftUI `@Observable` tracking triggers ONLY on discrete state changes).
    public var playbackState: PlaybackState {
        let base = discretePlaybackState
        return PlaybackState(
            activeSource: base.activeSource,
            status: base.status,
            currentTrack: base.currentTrack,
            positionMs: livePositionMs,
            durationMs: base.durationMs,
            playbackRate: base.playbackRate,
            repeatMode: base.repeatMode,
            queueIndex: base.queueIndex,
            queueLen: base.queueLen,
            errorMessage: base.errorMessage
        )
    }

    public internal(set) var capabilities: RemoteCapabilities = RemoteCapabilities()
    @ObservationIgnored public internal(set) var lockScreen: LockScreenMetadata?
    @ObservationIgnored public internal(set) var lastEffects: [AudioEffect] = []

    // M4 Unified Channel, Mushaf, Adhkar, CarPlay & Queue State (Projected from Rust)
    public internal(set) var activeChannel: AudioChannelKind = .idle
    public internal(set) var mushafState: MushafPlaybackSnapshotModel = .idle
    public internal(set) var adhkarSession: AdhkarSessionStateModel?
    public internal(set) var adhkarTrackControls: TrackControlsModel?
    public internal(set) var carMode: Bool = false
    public internal(set) var isShuffled: Bool = false
    public internal(set) var selectedSleepTimerOption: String?

    // Rich Full Player & Sheet State
    public internal(set) var queueTracks: [AudioTrack] = []
    @ObservationIgnored public internal(set) var activeTrackDurationMs: UInt64 = 0
    public internal(set) var sleepTimerMode: SleepTimerMode = .off
    /// Live 1 Hz remaining seconds (read ONLY by `SleepTimerSheet` live countdown pill).
    public internal(set) var sleepTimerRemainingSeconds: Int?
    /// Explicit active flag decoupled from 1 Hz `sleepTimerRemainingSeconds` ticks so
    /// `FullPlayerView`, `TabletPlayerLayout`, and `SleepTimerMenu` NEVER rebuild at 1 Hz.
    public internal(set) var isSleepTimerActive: Bool = false
    /// Rounded-up minutes (`ceil(sec / 60)`) when `>= 60s` (changes at most once per minute).
    public internal(set) var sleepTimerDisplayMinutes: Int?
    /// Sub-minute remaining seconds (`1...59`) when `< 60s` (`nil` while `>= 60s`).
    public internal(set) var sleepTimerSubMinuteSeconds: Int?
    /// Wall-clock deadline for an active countdown sleep timer (persisted across launches).
    public internal(set) var sleepTimerDeadline: Date?
    public var repeatStudio: VerseRepeatStudioConfig = VerseRepeatStudioConfig()
    public var followAlongEnabled: Bool = true {
        didSet {
            if oldValue != followAlongEnabled {
                persistFollowAlongEnabled(followAlongEnabled)
            }
        }
    }
    public internal(set) var currentSurahTimestamps: [AyahTimestamp] = []
    public internal(set) var currentAyahTimestamp: AyahTimestamp?
    public internal(set) var currentRawTimings: [RawAyahTimingModel] = []
    public internal(set) var currentSurahMapping: SurahTimingMappingModel?
    public internal(set) var currentMappedAyah: MappedAyahTimingModel?
    public internal(set) var currentWordSegment: WordTimingSegmentModel?
    public internal(set) var isInBasmalaIntro: Bool = false
    public internal(set) var lovedTrackIDs: Set<String> = []
    public internal(set) var isBuffering: Bool = false
    /// Debounced spinner flag preventing transient 30–180 ms `AVPlayer` play/resume buffer spin-up
    /// from flashing a spinner between Play and Pause states.
    public internal(set) var showBufferingSpinner: Bool = false
    @ObservationIgnored var bufferingSpinnerTask: Task<Void, Never>?

    // User-Facing Notices & Toasts (`PlaybackFailureNotice`, Rewayah Switch/Fallback, Untracked Surah)
    public internal(set) var activeNotice: AudioNoticeModel?
    public internal(set) var lastRewayahNotice: AudioNoticeModel?
    public internal(set) var playbackFailureMessage: String?
    public internal(set) var playbackFailureCounter: Int = 0
    public internal(set) var lastMushafErrorMessage: String?
    /// The reader words its own failures; verse audio started elsewhere, as from Search, needs a notice.
    @ObservationIgnored var mushafStartedByReader = true
    public var onNoticeEmitted: (@MainActor (AudioNoticeModel) -> Void)?

    /// Rewayah of the Mushaf reader, whose numbering verse labels and units use while Mushaf audio plays.
    public var displayedMushafRewayah: RewayahId = .hafs

    /// Rewayah whose verse numbers the timing mapping is expressed in: the full player shows Main's text
    /// in the track's own rewayah, whatever the Mushaf reader is set to.
    var timingDisplayRewayah: RewayahId {
        guard discretePlaybackState.activeSource == .main,
              let track = discretePlaybackState.currentTrack
        else { return displayedMushafRewayah }
        if let trackRewayahCache, trackRewayahCache.trackId == track.id {
            return trackRewayahCache.rewayah
        }
        let rewayah = resolvedRewayah(for: track).rewayah
        trackRewayahCache = (trackId: track.id, rewayah: rewayah)
        return rewayah
    }

    /// Optional callback for tests or custom surfaces to inject clock time (ms) for failure debouncing.
    public var clockMsProvider: () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    /// Timeout for parallel set-level timing votes (`SET_CLASS_VOTE_TIMEOUT_MS = 5000`).
    public var timingVoteTimeoutNs: UInt64 = BayaanPlaybackConstants.timingSetVoteTimeoutNs
    /// Optional injectable fetcher for set-level timing vote sample surahs (defaults to `downloadExecutor`).
    public var timingVoteSampleFetcher: (@Sendable (_ rewayatId: String, _ surah: UInt16) async throws -> String)?

    // Connected 7-track Ambient Mixer
    public let ambientMixer: AmbientSoundsMixer

    public let engine: any BayaanEngineProtocol
    let backend: any AudioExecutionBackend
    public let downloadExecutor: BayaanDownloadExecutor?
    public let isReadOnlyPreview: Bool
    let audioSessionCoordinator: BayaanAudioSessionCoordinator
    let documentsDirectory: URL
    let bundledDataRoots: [URL]
    private let transitionCleanup = PlayerTransitionCleanupBox()
    var isApplyingOwnTransition: Bool = false
    var sleepTimerTask: Task<Void, Never>?
    @ObservationIgnored var sleepTimerLastSyncedMs: Int64 = 0
    @ObservationIgnored var persistedPlaybackRate: Float = 1.0
    @ObservationIgnored var persistedRepeatMode: RepeatMode = .off
    @ObservationIgnored var isHydratingPreferences: Bool = false
    struct LoadedTimestampsKey: Equatable {
        let surah: UInt16
        let rewayahId: String
        let reciterId: String?
    }

    var timestampsTask: Task<Void, Never>?
    var sampleSurahsTask: Task<Void, Never>?
    @ObservationIgnored var lastRequestedTimestampsKey: LoadedTimestampsKey?
    @ObservationIgnored var timestampsLoadGeneration: UInt64 = 0
    @ObservationIgnored
    var failedTimestampsRequest: (rewayahId: String, surah: UInt16, reciterRewayahName: String?)?
    var activeRewayatIdForTimings: String?
    @ObservationIgnored public internal(set) var activeReciterRewayahNameForTimings: String?
    var activeMushafReciterId: String?
    var mushafReciterRewayahName: String?
    /// Rewayat id that the current timings and mapping belong to.
    @ObservationIgnored var loadedTimingsRewayatId: String?
    @ObservationIgnored var trackRewayahCache: (trackId: String, rewayah: RewayahId)?

    /// The item in the one `AVPlayer` that Main, Mushaf and Adhkar share.
    struct LoadedPrimaryItem {
        let source: AudioSourceKind
        let trackId: String
    }

    @ObservationIgnored var loadedPrimary: LoadedPrimaryItem?
    @ObservationIgnored var lastMushafTrack: AudioTrack?
    var activeSurahCachedInRust: Bool = false
    var activeTrackId: String?
    var currentWordSegmentsByAyah: [UInt16: [WordTimingSegmentModel]] = [:]
    var lastPlaybackFailureToastMs: Int64 = 0
    var lastCoordinatorPositionSyncMs: UInt64 = 0
    var lastCarAyahLabel: String?
    /// A start verse asked for while the reciter's numbering was still being worked out.
    @ObservationIgnored var pendingStartVerse: (trackId: String, ayah: UInt16)?
    var previousPrimaryPlaying: Bool = false
    var persistedLovedSurahs: [FavoriteSurahRecord] = []

    // Rapid-tap ±15s seek accumulation (`PENDING_SEEK_MS = 3000`, `seekBy.ts:9-76`).
    var pendingSeekTargetMs: UInt64?
    var pendingSeekAtMs: Int64 = 0
    var pendingSeekTrackId: String?
    // Deferred initial seek surah when Repeat Studio starts on an uncached surah with `fromAyah > 1` (`MAJOR-4`).
    var pendingRepeatStudioInitialSeekSurah: UInt16?

    // Authoritative listening position persistence & auto-resume (`recentlyPlayedStore.ts` & `playerStore.ts` parity).
    struct PersistedMainPlayerSession: Codable, Sendable {
        let tracks: [AudioTrack]
        let currentIndex: UInt32
        let positionMs: UInt64
        let durationMs: UInt64
        let playbackRate: Float
        let repeatModeRaw: String
        let updatedAtMs: Int64
        /// Joins `PersistedMainPlace` to this very write. Sessions of earlier versions have none.
        var writeId: String?
    }

    /// Where the saved queue stands now. Kept apart from it so that the write every few seconds stays small.
    struct PersistedMainPlace: Codable, Sendable {
        let writeId: String
        let trackId: String
        let currentIndex: UInt32
        let positionMs: UInt64
        let durationMs: UInt64
        let updatedAtMs: Int64
    }

    /// What the last full write held, apart from the place.
    @ObservationIgnored
    var lastFullSession: (writeId: String, tracks: [AudioTrack], playbackRate: Float, repeatModeRaw: String)?

    @ObservationIgnored
    let historyPersistQueue = DispatchQueue(label: "com.bayaan.history.persist", qos: .utility)
    @ObservationIgnored
    let sessionPersistenceDefaults: UserDefaults
    @ObservationIgnored
    let sessionPersistenceKey: String
    @ObservationIgnored
    var savedPositionsByKey: [String: UInt64] = [:]
    /// Where a recitation heard to its end was saved, which its card gives as the place to resume.
    @ObservationIgnored
    var finishedPositionsByKey: [String: UInt64] = [:]
    @ObservationIgnored
    var hasHydratedSavedPositions: Bool = false
    @ObservationIgnored
    var lastHistoryPersistMs: UInt64 = 0
    @ObservationIgnored
    var lastHistoryPersistTrackId: String?
    @ObservationIgnored
    var lastHistoryPersistWallMs: Int64 = 0
    @ObservationIgnored
    var suppressLockScreenForSilentRestore: Bool = false
    /// The session restored at launch has not been played yet, so it stays off the lock screen.
    @ObservationIgnored
    var silentRestoreAwaitingPlay: Bool = false
    @ObservationIgnored
    var hasRestoredPersistedSession: Bool = false
    @ObservationIgnored var listenClock = ListenClock()
    /// The seek that begins a track at the verse asked for is not one the listener made.
    @ObservationIgnored var isSeekingToStartVerse = false
    @ObservationIgnored let listeningAnalytics = PlayerListeningAnalytics()

    struct PersistedSleepTimer: Codable, Sendable {
        let mode: String
        let minutes: Int?
        let deadlineEpochMs: Int64?
    }

    private final class PlayerTransitionCleanupBox: @unchecked Sendable {
        var coordinator: BayaanAudioSessionCoordinator?
        var token: UUID?
        var willTerminateObserver: NSObjectProtocol?
        var didEnterBackgroundObserver: NSObjectProtocol?
        var willEnterForegroundObserver: NSObjectProtocol?
        deinit {
            if let coordinator, let token {
                coordinator.removeTransitionListener(token)
            }
            if let willTerminateObserver {
                NotificationCenter.default.removeObserver(willTerminateObserver)
            }
            if let didEnterBackgroundObserver {
                NotificationCenter.default.removeObserver(didEnterBackgroundObserver)
            }
            if let willEnterForegroundObserver {
                NotificationCenter.default.removeObserver(willEnterForegroundObserver)
            }
        }
    }

    /// Main's loaded track, also while Mushaf or Adhkar owns playback; `nil` once Main is stopped.
    public private(set) var mainPlayerTrack: AudioTrack?
    public private(set) var currentTrackSummary: AudioTrack?
    public private(set) var currentPlaybackStatus: PlaybackStatus = .idle
    public private(set) var currentPlaybackRate: Float = 1.0
    public private(set) var currentRepeatMode: RepeatMode = .off
    public private(set) var currentQueueIndex: UInt32 = 0
    public private(set) var currentQueueLen: UInt32 = 0

    func syncMiniPlayerMetadata(from state: PlaybackState) {
        if currentTrackSummary != state.currentTrack {
            currentTrackSummary = state.currentTrack
        }
        if currentPlaybackStatus != state.status {
            currentPlaybackStatus = state.status
        }
        updateBufferingSpinnerDebounce()
        let effectiveRate = (state.activeSource == nil) ? persistedPlaybackRate : state.playbackRate
        if abs(currentPlaybackRate - effectiveRate) > 0.0001 {
            currentPlaybackRate = effectiveRate
        }
        let effectiveRepeat = (state.activeSource == nil) ? persistedRepeatMode : state.repeatMode
        if currentRepeatMode != effectiveRepeat {
            currentRepeatMode = effectiveRepeat
        }
        if currentQueueIndex != state.queueIndex {
            currentQueueIndex = state.queueIndex
        }
        if currentQueueLen != state.queueLen {
            currentQueueLen = state.queueLen
        }
    }

    func syncMainPlayerTrack(from state: PlaybackState, effects: [AudioEffect]) {
        var next = mainPlayerTrack
        if state.activeSource == .main {
            next = state.status == .idle ? nil : state.currentTrack
        } else {
            for effect in effects {
                switch effect {
                case let .loadAndPlay(source, track, _, _) where source == .main:
                    next = track
                case let .loadPaused(source, track, _, _) where source == .main:
                    next = track
                case .stop(source: .main):
                    next = nil
                default:
                    break
                }
            }
        }
        if mainPlayerTrack != next {
            mainPlayerTrack = next
        }
    }

    /// Rust loads nothing for Main while another source owns playback, so after a change to Main's queue
    /// no effect may name its track.
    func syncCuedMainTrack() {
        guard !isMainPlayerActive, let snapshot = try? engine.audioQueueSnapshot(source: .main) else { return }
        let index = Int(snapshot.currentIndex)
        let next = snapshot.tracks.indices.contains(index) ? snapshot.tracks[index] : nil
        if mainPlayerTrack != next {
            mainPlayerTrack = next
        }
    }

    /// `true` while Main owns playback, so `currentPlaybackStatus` and `timeClock` describe `mainPlayerTrack`.
    public var isMainPlayerActive: Bool {
        discretePlaybackState.activeSource == .main
    }

    /// Hands playback back to Main's loaded track, pausing Mushaf or Adhkar audio.
    public func activateMainPlayer() {
        guard mainPlayerTrack != nil, !isMainPlayerActive else { return }
        dispatch(.activateSource(source: .main))
    }

    public func playMainPlayer() {
        activateMainPlayer()
        dispatch(.play)
    }

    /// Closes Main without touching Mushaf or Adhkar audio that is playing.
    public func stopMainPlayer() {
        if isMainPlayerActive {
            dispatch(.stop)
        } else {
            clearQueue(source: .main)
        }
    }

    public var isActivelyPlaying: Bool {
        currentPlaybackStatus == .playing
            || currentPlaybackStatus == .buffering
            || (isBuffering && currentPlaybackStatus != .paused && currentPlaybackStatus != .idle && currentPlaybackStatus != .ended)
    }

    /// A paused reader session stays `active` while Main or adhkar plays, so ownership needs the channel too.
    func mushafOwnsPlayback(_ channel: AudioChannelKind, _ state: MushafPlaybackSnapshotModel) -> Bool {
        channel == .mushaf && state.active
    }

    var readerOwnsPlayback: Bool {
        mushafOwnsPlayback(activeChannel, mushafState)
    }

    public var activeVerseKey: VerseKey? {
        if isInBasmalaIntro {
            return nil
        }
        if currentSurahMapping?.mode == .disabled {
            return nil
        }
        if let mapped = currentMappedAyah, mapped.primaryHafsAyah > 0 {
            return VerseKey(surah: mapped.surah, ayah: mapped.primaryHafsAyah)
        }
        if let ts = currentAyahTimestamp, ts.ayahNumber > 0 {
            return VerseKey(surah: ts.surahNumber, ayah: ts.ayahNumber)
        }
        if readerOwnsPlayback,
           mushafState.numberingMode != .disabled,
           mushafState.currentSurah > 0,
           mushafState.currentAyah > 0 {
            return VerseKey(surah: mushafState.currentSurah, ayah: mushafState.currentAyah)
        }
        return nil
    }

    private func effectiveDiscreteState(_ state: PlaybackState) -> PlaybackState {
        let effectiveRate = (state.activeSource == nil) ? persistedPlaybackRate : state.playbackRate
        let effectiveRepeat = (state.activeSource == nil) ? persistedRepeatMode : state.repeatMode
        return PlaybackState(
            activeSource: state.activeSource,
            status: state.status,
            currentTrack: state.currentTrack,
            positionMs: 0,
            durationMs: state.durationMs,
            playbackRate: effectiveRate,
            repeatMode: effectiveRepeat,
            queueIndex: state.queueIndex,
            queueLen: state.queueLen,
            errorMessage: state.errorMessage
        )
    }

    func setPlaybackState(_ next: PlaybackState, immediateClock: Bool = false) {
        livePositionMs = next.positionMs
        let discrete = effectiveDiscreteState(next)
        if discretePlaybackState != discrete {
            discretePlaybackState = discrete
        }
        let effDur = max(activeTrackDurationMs, next.durationMs)
        timeClock.update(positionMs: next.positionMs, durationMs: effDur, immediate: immediateClock)
    }

    public var effectiveDurationMs: UInt64 {
        max(activeTrackDurationMs, discretePlaybackState.durationMs)
    }

    public var progress: Double {
        let dur = effectiveDurationMs
        guard dur > 0 else { return 0 }
        return min(1.0, max(0.0, Double(livePositionMs) / Double(dur)))
    }

    public var isFollowAlongAvailable: Bool {
        if let mapping = currentSurahMapping, mapping.mode == .disabled {
            return false
        }
        if readerOwnsPlayback {
            return mushafState.hasTimestamps && mushafState.numberingMode != .disabled
        }
        return !currentSurahTimestamps.isEmpty
    }

    /// Exact `origin/develop` playback speed presets sourced from Rust.
    public var playbackSpeedPresets: PlaybackSpeedPresetsModel {
        engine.audioPlaybackSpeedPresets()
    }

    /// App-wide state-change callback so `AdhkarPlaybackCoordinator` observes every status, channel,
    /// and track change (including Play-All auto-advance & Lock Screen Next/Prev skips) regardless
    /// of which SwiftUI tab is currently mounted.
    @ObservationIgnored
    public var onUnifiedStateChanged: ((BayaanAudioPlayer) -> Void)?

    /// One-shot initial start position applied cleanly when `.loadAndPlay` or `.loadPaused` executes
    /// (guarantees `?t=<seconds>` deep-link & restored Adhkar positions seek reliably on `.readyToPlay`).
    @ObservationIgnored
    var pendingInitialStartPositionMs: UInt64 = 0
    /// Where Main's first track waits while something else plays: Rust keeps no place for a source that does not.
    var waitingCue: (trackId: String, positionMs: UInt64)?

    /// Exact `origin/develop` sleep timer presets sourced from Rust.
    public var sleepTimerPresets: SleepTimerPresetsModel {
        engine.audioSleepTimerPresets()
    }

    public init(
        engine: any BayaanEngineProtocol,
        backend: (any AudioExecutionBackend)? = nil,
        ambientMixer: AmbientSoundsMixer? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        audioSessionCoordinator: BayaanAudioSessionCoordinator = .shared,
        documentsDirectory: URL = BayaanAudioURLResolver.defaultDocumentsDirectory(),
        bundledDataRoots: [URL] = BayaanAudioURLResolver.defaultBundledDataRoots(),
        sessionPersistenceDefaults: UserDefaults = .standard,
        sessionPersistenceKey: String = BayaanAudioPlayer.sessionPersistenceKey,
        isReadOnlyPreview: Bool = false
    ) {
        self.engine = engine
        self.documentsDirectory = documentsDirectory
        self.bundledDataRoots = bundledDataRoots
        self.sessionPersistenceDefaults = sessionPersistenceDefaults
        self.sessionPersistenceKey = sessionPersistenceKey
        self.isReadOnlyPreview = isReadOnlyPreview
        let resolvedBackend = backend ?? AVFoundationAudioBackend(
            audioSessionCoordinator: audioSessionCoordinator,
            documentsDirectory: documentsDirectory,
            bundledDataRoots: bundledDataRoots
        )
        self.backend = resolvedBackend
        let resolvedMixer = ambientMixer ?? AmbientSoundsMixer(
            enableAudioHardware: !isReadOnlyPreview,
            audioSessionCoordinator: audioSessionCoordinator
        )
        self.ambientMixer = resolvedMixer
        self.downloadExecutor = downloadExecutor
        self.audioSessionCoordinator = audioSessionCoordinator

        // Hydrate persisted playback speed, repeat mode, and follow-along toggle BEFORE initial state sync.
        hydratePlayerPreferencesFromEngine()

        let initialState = engine.audioState()
        setPlaybackState(initialState, immediateClock: true)
        syncMiniPlayerMetadata(from: initialState)

        if !isReadOnlyPreview {
            resolvedMixer.bindEngine(engine)

            if let avBackend = resolvedBackend as? AVFoundationAudioBackend {
                avBackend.delegate = self
                avBackend.unkeyedRewayatId = { [engine] reciterId in
                    Self.unkeyedRewayatId(ofReciter: reciterId, engine: engine)
                }
                avBackend.recordedDownload = { [downloadExecutor] track in
                    guard let surah = track.surah, let reciterId = track.reciterId else { return nil }
                    return downloadExecutor?.localSurahAudioURLIfDownloaded(
                        reciterId: reciterId,
                        rewayatId: track.rewayahId,
                        surah: surah
                    )
                }
                // The backend is stubbed where AVFoundation is missing.
                #if canImport(AVFoundation)
                avBackend.catalogueStream = { [engine] track in
                    BayaanAudioURLResolver.catalogueStreamURL(for: track, engine: engine)
                }
                avBackend.reciterEnglishName = { [engine] reciterId in
                    (try? engine.reciter(id: reciterId))?.name
                }
                #endif
            }
            resolvedBackend.configureRemoteCommands { [weak self] command in
                self?.handleRemoteCommand(command)
            }
            // The app sleeps during a call. A timer that ran out meanwhile ends before anything starts again.
            audioSessionCoordinator.onInterruptionEnded = { [weak self] _ in
                self?.syncSleepTimerWithWallClock()
            }
            transitionCleanup.coordinator = audioSessionCoordinator
            transitionCleanup.token = audioSessionCoordinator.addTransitionListener { [weak self] transition in
                self?.applyUnifiedTransition(transition)
            }
            #if os(iOS)
            transitionCleanup.willTerminateObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.flushListeningProgress(synchronous: true)
                }
            }
            transitionCleanup.didEnterBackgroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.flushListeningProgress(synchronous: false)
                }
            }
            transitionCleanup.willEnterForegroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncSleepTimerWithWallClock()
                    self?.retryFailedTimestampsIfNeeded()
                }
            }
            #endif
        }

        refreshLovedTracksFromEngine()

        if let snapshot = try? engine.audioUnifiedSnapshotM4() {
            syncPublishedState(from: snapshot)
        }

        if !isReadOnlyPreview {
            restorePersistedSleepTimerIfNeeded()
        }
    }

    private static func unkeyedRewayatId(ofReciter reciterId: String, engine: any BayaanEngineProtocol) -> String? {
        (try? engine.reciter(id: reciterId))?.rewayat.first?.id
    }

    /// The downloaded file of a recitation: the one its download record names, else the one named after it.
    func downloadedSurahURL(surah: UInt16, reciterId: String, rewayatId: String?) -> URL? {
        downloadExecutor?.localSurahAudioURLIfDownloaded(reciterId: reciterId, rewayatId: rewayatId, surah: surah)
            ?? BayaanAudioURLResolver.resolveOfflineSurahURL(
                surah: surah,
                reciterId: reciterId,
                rewayatId: rewayatId,
                unkeyedRewayatId: Self.unkeyedRewayatId(ofReciter: reciterId, engine: engine),
                documentsDirectory: documentsDirectory
            )
    }
}
