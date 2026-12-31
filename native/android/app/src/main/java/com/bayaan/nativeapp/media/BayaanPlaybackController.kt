package com.bayaan.nativeapp.media

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.util.Log
import androidx.core.graphics.drawable.toBitmap
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiSurahTimingMapping
import com.bayaan.core.ffi.FfiTrackedPositionResult
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.analytics.PlaybackListenTracker
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioEffect
import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.TimingLoadStatus
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.media.car.CarArtworkKeys
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.google.common.util.concurrent.ListenableFuture
import java.io.File
import kotlin.coroutines.ContinuationInterceptor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.guava.await
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.yield

/**
 * Pure lock-free Android Media3 effect executor implementing [PlayerBridge].
 *
 * Strictly zero portable audio arbitration, queue management, repeat-studio math,
 * sleep-timer countdown, or timestamp binary search lives in Kotlin:
 * - Every command dispatches directly into Rust's `UnifiedAudioState` via [BayaanRepository].
 * - Every returned [FfiUnifiedAudioTransition] is guarded by monotonic [FfiUnifiedAudioTransition.transitionSeq]
 *   and executed once on [BayaanMediaService]'s single primary [ExoPlayer], [BayaanForwardingPlayer],
 *   isolated [AmbientAudioMixer], isolated [WordPlaybackBackend], and [AudioFocusCoordinator].
 * - Handles all Android platform edge cases: queue-end pause-before-seek, buffering `wantsToPlay`
 *   preservation, `ACTION_AUDIO_BECOMING_NOISY`, Adhkar Play-All vs single-dhikr lock-screen controls,
 *   `#503` Main/Mushaf/Adhkar lock-screen handover, transient audio-focus duck/pause + resume ordering,
 *   EOF `END_GUARD_MS` (500 ms), offline cross-surah `timestamps_v5.db` lookup, non-blocking 5,000 ms
 *   timing-vote timeout with post-timeout background completion, deferred Repeat Studio `fromAyah > 1`
 *   initial seek, 4,000 ms `PlaybackFailureNotice` debounce, and Rust `UserDb` listening history sync.
 */
class BayaanPlaybackController(
    internal val repository: BayaanRepository,
    primaryEngine: PrimaryPlaybackEngine = NoOpPrimaryPlaybackEngine,
    lockScreenSink: LockScreenSink = NoOpLockScreenSink,
    internal val ambientMixer: AmbientAudioMixer,
    internal val scope: CoroutineScope,
    private val ownsScope: Boolean = false,
    internal val audioFocusCoordinator: AudioFocusCoordinator = NoOpAudioFocusCoordinator(),
    internal val wordBackend: WordPlaybackBackend = NoOpWordPlaybackBackend,
    internal val urlResolver: BayaanAudioUrlResolver = BayaanAudioUrlResolver(),
    internal val timestampsCdnFetcher: TimestampsCdnFetcher? = null,
    internal val pollIntervalMs: Long = DEFAULT_POLL_INTERVAL_MS,
    internal val sleepTimerTickIntervalMs: Long = SLEEP_TIMER_TICK_INTERVAL_MS,
    internal val timingVoteTimeoutMs: Long = SET_CLASS_VOTE_TIMEOUT_MS,
    internal val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    internal val clockMs: () -> Long = System::currentTimeMillis,
    sessionHistory: PlaybackHistorySource? = null,
    internal val playerText: PlayerTextLocalizer = PlayerTextLocalizer(repository),
    internal val lockScreenArtwork: LockScreenArtworkResolver? = null,
    /** When set, [restoreSession] runs by itself as soon as this returns. */
    awaitSessionRestoreReady: (suspend () -> Unit)? = null,
) : PlayerBridge {

    constructor(
        context: Context,
        repository: BayaanRepository,
        dispatcher: CoroutineDispatcher = Dispatchers.Main.immediate,
    ) : this(
        repository = repository,
        ambientMixer = AmbientAudioMixer(
            context = context,
            dispatcher = dispatcher,
            assetsRootDir = resolveAssetsRootDir(context),
        ),
        scope = CoroutineScope(
            SupervisorJob() + dispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
        ),
        ownsScope = true,
        audioFocusCoordinator = resolveBayaanApplication(context)?.audioFocusCoordinator
            ?: NoOpAudioFocusCoordinator(),
        wordBackend = ExoPlayerWordBackend(context),
        urlResolver = BayaanAudioUrlResolver(
            documentsDir = (context.applicationContext ?: context).filesDir,
            assetsRootDir = resolveAssetsRootDir(context),
        ),
        timestampsCdnFetcher = resolveBayaanApplication(context)
            ?.okHttpClient
            ?.let(::OkHttpTimestampsCdnFetcher),
        sessionHistory = resolveBayaanApplication(context)?.let { app ->
            EnginePlaybackHistorySource(Dispatchers.IO) { app.nativeEngine.engine }
        },
        playerText = createPlayerText(context, repository),
        lockScreenArtwork = LockScreenArtworkResolver(
            assetsRootDir = resolveAssetsRootDir(context),
            appIcon = { appIconFile(context) },
        ),
        awaitSessionRestoreReady = {
            // The controller is created while the application is still starting.
            yield()
            // The catalogue names the current audio servers, and an upgrade writes the saved queue.
            repository.isHydrated.first { it }
            resolveBayaanApplication(context)?.upgradeMigrator?.state?.first { state ->
                state !is AndroidUpgradeState.Migrating && state !is AndroidUpgradeState.Failed
            }
        },
    )

    private val executionDispatcher: CoroutineDispatcher =
        (scope.coroutineContext[ContinuationInterceptor] as? CoroutineDispatcher)
            ?: Dispatchers.Main.immediate

    /**
     * Held from reading the state, through the Rust call, to the end of [applyUnifiedTransition], so
     * commands and player callbacks run one at a time in the order they arrived. Never taken twice
     * by one coroutine and never held over a download or a delay.
     */
    internal val transitionMutex = Mutex()

    /** Commands from [dispatch], run in the order they were made, whichever thread made them. */
    private val commandQueue = Channel<AudioCommand>(Channel.UNLIMITED)

    /** Keep database writes in the order they were made. */
    internal val historyWriteMutex = Mutex()
    internal val sessionWriteMutex = Mutex()

    internal val sessionStore = PlaybackSessionStore(
        repository = repository,
        ioDispatcher = ioDispatcher,
        history = sessionHistory,
    )
    private var sessionRestoreStarted: Boolean = false
    private val restoresSessionByItself: Boolean = awaitSessionRestoreReady != null
    private val sessionRestored = CompletableDeferred<Unit>()
    internal var isRestoringSession: Boolean = false

    /** The restored track stays unloaded until it is played, so an offline launch reports no error. */
    internal var restoredTrackAwaitsLoad: Boolean = false

    /** A command already chose what the player holds, so an older session must not replace it. */
    internal var queueChosenByCommand: Boolean = false
    internal var sleepTimerChosenByCommand: Boolean = false
    internal var hasSavedSleepTimerEnd: Boolean = false
    internal var savedTransportApplied: Boolean = false
    internal var savedQueue: List<AudioTrack>? = null
    internal var savedPlace: PlaybackPlace? = null
    internal var savedAmbientSound: AmbientSound? = null
    internal var ambientChosenByCommand: Boolean = false
    private val ambientPreferencesLoaded = CompletableDeferred<Unit>()

    /** Error text the user closed; Rust repeats it in every transition until the next play. */
    internal var dismissedErrorMessage: String? = null

    /** Counts what the shared player was given, so a callback of an earlier track is not applied to it. */
    internal var primaryLoadCount: Long = 0L

    /** The shared player got a track that it has not reported ready yet. */
    internal var isPrimaryTrackLoading: Boolean = false

    /** What the player state shows, with the names Rust was given and before [playerText]. */
    internal var queueAsQueued: List<AudioTrack> = emptyList()
    internal var trackAsQueued: AudioTrack? = null
    internal var lockScreenAsQueued: LockScreenMetadata? = null

    internal val localArtworkUrls = mutableMapOf<String, String>()

    /** The queue track loaded last, with the file or address it was played from. */
    internal var lastLoadedQueueTrack: AudioTrack? = null

    internal var primaryEngine: PrimaryPlaybackEngine = primaryEngine
    internal var lockScreenSink: LockScreenSink = lockScreenSink

    internal var lastExecutedTransitionSeq: ULong = 0UL
    internal var isApplyingOwnTransition: Boolean = false
    internal var isTransientlyDucked: Boolean = false
    internal var resumeChannelAfterTransientLoss: FfiAudioChannel? = null
    internal var resumeAmbientAfterTransientLoss: Pair<AmbientSound, Float>? = null

    internal data class PendingPreBindPrimaryState(
        val track: AudioTrack,
        val source: AudioSourceKind,
        val channel: FfiAudioChannel,
        val startPositionMs: Long,
        val playbackRate: Float,
        val autoPlay: Boolean,
    )

    internal var loadedPrimaryTrackId: String? = null
    internal var loadedPrimarySource: AudioSourceKind? = null

    /** The [primaryLoadCount] of a load the user did not ask for. */
    internal var silentPrimaryLoad: Long = -1L
    internal var pendingPreBindPrimaryState: PendingPreBindPrimaryState? = null
    internal var serviceBindContext: Context? = null

    /**
     * Told about what the player state does not show: a main track that ended or was skipped, before the
     * player moves on.
     */
    @Volatile
    var listenTracker: PlaybackListenTracker? = null

    /** Receives the seeks, speed changes and ambient switches the listener makes. */
    @Volatile
    var analyticsEvents: BayaanAnalyticsEvents? = null

    internal var displayedMushafRewayah: RewayahId = RewayahId.HAFS

    /** The reader that shows another rewayah than the saved one, and that rewayah. */
    private var shownByReader: Pair<String, RewayahId>? = null
    internal var followAlongEnabled: Boolean = true
    internal var lastLoadedMushafUrl: String? = null
    internal var lastLoadedMushafSurah: Int? = null
    internal var lastLoadedMushafRewayatId: String? = null
    internal var lastLoadedMushafReciterRewayahName: String? = null

    /** Reciter's rewayah as shown to the user; timing calls resolve theirs from the stream id. */
    internal var lastLoadedMushafRewayahLabel: String? = null
    internal var lastLoadedMushafTrack: AudioTrack? = null
    internal var lastMushafRequest: FfiMushafPlaybackRequest? = null

    internal var currentSurahMapping: FfiSurahTimingMapping? = null

    /** The first track of a queue that was empty, and where to put it once the main player is in front. */
    internal var waitingPlace: Pair<String, Long>? = null

    /** A main track that waits at its start and was not heard yet: that is no place to remember. */
    internal var unheardTrackId: String? = null

    /** The active channel, or the one that a word clip or the microphone set aside. */
    internal var recitationChannel: FfiAudioChannel = FfiAudioChannel.IDLE
    internal var activeReciterRewayahName: String? = null
    internal var wordTimingsByVerseKey: Map<String, List<FfiWordTimingSegment>> = emptyMap()
    internal val inFlightTimingVotes: MutableSet<String> = mutableSetOf()
    /** Running fetches by stream and surah; a second caller waits for the first one's result. */
    private val inFlightSurahTimestampFetches: MutableMap<String, CompletableDeferred<Unit>> = mutableMapOf()

    /** Both keyed by [timingKey]. */
    private val timingStatuses: MutableMap<String, TimingLoadStatus> = mutableMapOf()
    internal val failedTimingLoads: MutableSet<String> = mutableSetOf()

    /** Counts the clips given to [wordBackend], so a callback of an earlier one is not applied to the next. */
    internal var wordPlayCount: Long = 0L

    internal var lastPlaybackFailureNoticeMs: Long = Long.MIN_VALUE / 2
    internal var lastPersistedPositionAtMs: Long = 0L
    internal var lastPersistedTrackId: String? = null

    internal var positionSyncJob: Job? = null
    internal var sleepTimerTickerJob: Job? = null

    /** Up to when the sleep timer has counted down. */
    internal var sleepTimerCountedAtMs: Long = 0L
    internal var mushafTimestampsFetchJob: Job? = null
    private var unregisterFocusTransitionListener: (() -> Unit)? = null
    private var mediaControllerFuture: ListenableFuture<MediaController>? = null
    private var mediaController: MediaController? = null

    /** Zero-reflection Robolectric test seam inspecting the active MediaController bind future. */
    internal val activeMediaControllerFutureForTest: ListenableFuture<MediaController>?
        get() = mediaControllerFuture

    internal val _uiState = MutableStateFlow(PlayerUiState())
    override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()

    internal val _miniPlayerState = MutableStateFlow(MiniPlayerState())
    override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()

    internal val _activeVerseKey = MutableStateFlow<VerseKey?>(null)
    override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()

    private val engineListener = object : PrimaryPlaybackEngine.Listener {
        override fun onTrackReady(durationMs: Long) {
            launchPlayerCallback { handleTrackReady(durationMs) }
        }

        override fun onBufferingChanged(buffering: Boolean) {
            launchPlayerCallback { handleBufferingChanged(buffering) }
        }

        override fun onExternalPause() {
            launchPlayerCallback { handleExternalPause() }
        }

        override fun onPlaybackStateChanged(status: PlaybackStatus, durationMs: Long) {
            // Legacy compatibility bridge for unit-test fakes emitting coarse status callbacks.
            launchPlayerCallback { handleLegacyPlaybackStateChanged(status, durationMs) }
        }

        override fun onTrackEnded() {
            launchPlayerCallback { handleTrackEnded() }
        }

        override fun onPlaybackError(message: String) {
            launchPlayerCallback { handlePlaybackError(message) }
        }
    }

    init {
        this.primaryEngine.setListener(engineListener)
        this.wordBackend.setOnWordEndedListener { launchWordCallback { handleWordEnded() } }
        this.wordBackend.setOnWordPlayingListener {
            launchWordCallback {
                _uiState.update { it.copy(wordClip = it.wordClip?.copy(status = WordClipStatus.PLAYING)) }
            }
        }
        this.wordBackend.setOnWordFailedListener { launchWordCallback { handleWordFailed() } }

        scope.launch {
            for (command in commandQueue) {
                runSuspendCatching { dispatchSuspending(command) }
                    .onFailure { Log.w("BayaanPlayback", "Command failed: ${command::class.simpleName}", it) }
            }
        }

        // Keep UI ambient projection synced with single-sound AmbientAudioMixer.
        scope.launch {
            ambientMixer.state.collect { ambientState ->
                _uiState.update { it.copy(ambient = ambientState) }
            }
        }

        scope.launch {
            loadAmbientPreferences()
            ambientPreferencesLoaded.complete(Unit)
            ambientMixer.state
                .map { it.sound to it.volume }
                .distinctUntilChanged()
                .filter { ambientChosenByCommand }
                .collectLatest { (sound, volume) ->
                    // The volume slider sends many values.
                    delay(AMBIENT_SAVE_DELAY_MS)
                    if (sound != null) savedAmbientSound = sound
                    saveSession { saveAmbient(savedAmbientSound, volume) }
                }
        }

        // Verse labels and follow-along use the numbering of the Mushaf on screen.
        scope.launch {
            repository.observePreferences().collect { preferences ->
                transitionMutex.withLock { updateDisplayedRewayah(preferences.rewayah) }
                if (followAlongEnabled != preferences.followAlongEnabled) {
                    transitionMutex.withLock {
                        followAlongEnabled = preferences.followAlongEnabled
                        refreshFollowAlongAtPosition(_uiState.value.positionMs)
                        publishTimingStatus()
                    }
                }
            }
        }

        scope.launch {
            playerText.languages.distinctUntilChanged().drop(1).collect {
                transitionMutex.withLock { showInCurrentLanguage() }
            }
        }

        // Observe Android OS audio-focus & becoming-noisy events from AudioFocusCoordinator.
        scope.launch {
            audioFocusCoordinator.events.collect { event ->
                transitionMutex.withLock { handleAudioFocusEvent(event) }
            }
        }

        // Observe externally initiated Rust UnifiedAudioTransitions (e.g. A3 setMicActive / PlayWord).
        unregisterFocusTransitionListener = audioFocusCoordinator.registerTransitionListener { transition ->
            if (isApplyingOwnTransition) return@registerTransitionListener
            val seq = transition.transitionSeq
            if (seq > 0UL && seq <= lastExecutedTransitionSeq) return@registerTransitionListener
            scope.launch {
                transitionMutex.withLock {
                    applyUnifiedTransition(transition = transition, owned = false)
                }
            }
        }

        awaitSessionRestoreReady?.let { awaitReady ->
            scope.launch {
                try {
                    awaitReady()
                    restoreSession()
                } finally {
                    sessionRestored.complete(Unit)
                }
            }
        }
    }

    private fun launchPlayerCallback(handle: suspend () -> Unit) {
        val loadCount = primaryLoadCount
        scope.launch {
            transitionMutex.withLock {
                if (loadCount == primaryLoadCount) handle()
            }
        }
    }

    private fun launchWordCallback(handle: suspend () -> Unit) {
        val playCount = wordPlayCount
        scope.launch {
            transitionMutex.withLock {
                if (playCount == wordPlayCount) handle()
            }
        }
    }

    internal fun loadOnPrimaryEngine(
        track: AudioTrack,
        startPositionMs: Long,
        autoPlay: Boolean,
        playbackRate: Float,
    ) {
        primaryLoadCount += 1L
        isPrimaryTrackLoading = true
        restoredTrackAwaitsLoad = false
        primaryEngine.loadAndPlay(
            track = playerText.localize(track),
            startPositionMs = startPositionMs,
            autoPlay = autoPlay,
            playbackRate = playbackRate,
        )
    }

    internal fun stopPrimaryEngine() {
        primaryLoadCount += 1L
        isPrimaryTrackLoading = false
        restoredTrackAwaitsLoad = false
        primaryEngine.stop()
    }

    /**
     * Attaches the live [BayaanMediaService] backends (`ExoPlayerPrimaryEngine` and
     * `ForwardingPlayerLockScreenSink`) to this controller, replaying authoritative lock-screen
     * metadata AND any in-flight primary track dispatched during a cold-start pre-bind race or
     * while detached after service teardown (`R2-MINOR-2`).
     */
    fun attachServiceBackends(
        engine: PrimaryPlaybackEngine,
        sink: LockScreenSink,
    ) {
        primaryEngine.setListener(null)
        primaryEngine = engine
        lockScreenSink = sink
        loadedPrimaryTrackId = null
        loadedPrimarySource = null
        primaryEngine.setListener(engineListener)

        val current = _uiState.value
        val desiredVolume = if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f
        primaryEngine.setVolume(desiredVolume)

        // Replay authoritative Rust lock-screen snapshot & channel context onto the live session.
        val metadata = current.lockScreen
        if (metadata != null) {
            lockScreenSink.updateLockScreen(
                metadata = metadata,
                capabilities = current.capabilities,
                channel = current.activeChannel,
                adhkarTrackControls = current.adhkarTrackControls,
                carMode = current.carMode,
            )
        } else {
            lockScreenSink.updateLockScreenContext(
                channel = current.activeChannel,
                adhkarTrackControls = current.adhkarTrackControls,
                carMode = current.carMode,
            )
        }

        // Replay any in-flight primary track dispatched before BayaanMediaService completed
        // onCreate() (or after a prior detachServiceBackends() teardown; R2-MINOR-2).
        val pending = pendingPreBindPrimaryState
        pendingPreBindPrimaryState = null
        if (engine !== NoOpPrimaryPlaybackEngine) {
            val replay = resolvePreBindReplayTarget(current = current, pending = pending)
            if (replay != null) {
                if (pending?.channel == replay.channel) {
                    // Looked up when it was recorded.
                    replayOnAttachedEngine(replay)
                } else {
                    val loadCount = primaryLoadCount
                    // Undispatched: a lookup that has nothing to wait for loads before this returns.
                    scope.launch(start = CoroutineStart.UNDISPATCHED) {
                        transitionMutex.withLock { replayWithCurrentFile(engine, loadCount) }
                    }
                }
            }
            if (restoredTrackAwaitsLoad) {
                scope.launch { transitionMutex.withLock { loadRestoredTrackForCar() } }
            }
        }
    }

    /** A download can have been added or removed since the held track was loaded. */
    private suspend fun replayWithCurrentFile(engine: PrimaryPlaybackEngine, loadCount: Long) {
        fun isSuperseded() = primaryEngine !== engine || primaryLoadCount != loadCount
        if (isSuperseded()) return
        val replay = resolvePreBindReplayTarget(current = _uiState.value, pending = null) ?: return
        val track = trackForLoad(replay.track)
        if (!isSuperseded()) replayOnAttachedEngine(replay.copy(track = track))
    }

    private fun replayOnAttachedEngine(replay: PendingPreBindPrimaryState) {
        val effectiveAutoPlay = replay.autoPlay && !isPlaybackBlockedByFocus()
        loadedPrimaryTrackId = replay.track.id
        loadedPrimarySource = replay.source
        loadOnPrimaryEngine(
            track = replay.track,
            startPositionMs = replay.startPositionMs.coerceAtLeast(0L),
            autoPlay = effectiveAutoPlay,
            playbackRate = replay.playbackRate,
        )
        primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
        val state = _uiState.value
        if (effectiveAutoPlay && shouldPollPosition(state.status, state.activeChannel)) {
            startPositionSync()
        }
    }

    /** Detaches service backends cleanly when [BayaanMediaService] is destroyed. */
    fun detachServiceBackends() {
        primaryEngine.setListener(null)
        primaryEngine = NoOpPrimaryPlaybackEngine
        lockScreenSink = NoOpLockScreenSink
        loadedPrimaryTrackId = null
        loadedPrimarySource = null
        pendingPreBindPrimaryState = null
        stopPositionSync()

        // Release and clear the MediaController bind future so the next MainActivity.onCreate()
        // or playback dispatch cleanly rebinds BayaanMediaService while the process stays alive (R2-MINOR-2).
        val previousFuture = mediaControllerFuture
        mediaControllerFuture = null
        mediaController = null
        previousFuture?.let { future ->
            runCatching { MediaController.releaseFuture(future) }
        }
    }

    /**
     * Connects a Media3 [MediaController] to [BayaanMediaService] so Android binds
     * the playback service while the UI is active.
     */
    fun bindToMediaService(context: Context) {
        val appContext = context.applicationContext ?: context
        serviceBindContext = appContext

        val existingController = mediaController
        if (existingController != null && existingController.isConnected) return
        val existingFuture = mediaControllerFuture
        if (existingFuture != null && !existingFuture.isDone) return
        if (existingFuture != null) {
            mediaControllerFuture = null
            mediaController = null
            runCatching { MediaController.releaseFuture(existingFuture) }
        }

        val sessionToken = SessionToken(
            appContext,
            ComponentName(appContext, BayaanMediaService::class.java),
        )
        val future = MediaController.Builder(appContext, sessionToken).buildAsync()
        mediaControllerFuture = future
        scope.launch {
            runSuspendCatching { future.await() }
                .onSuccess { controller ->
                    if (mediaControllerFuture === future) {
                        mediaController = controller
                    } else {
                        runCatching { controller.release() }
                    }
                }
                .onFailure {
                    if (mediaControllerFuture === future) {
                        mediaControllerFuture = null
                        mediaController = null
                        runCatching { MediaController.releaseFuture(future) }
                    }
                }
        }
    }

    internal suspend fun showRewayah(command: AudioCommand.MushafShowRewayah) {
        when {
            command.rewayah != null -> shownByReader = command.readerId to command.rewayah
            shownByReader?.first == command.readerId -> shownByReader = null
        }
        updateDisplayedRewayah(repository.observePreferences().value.rewayah)
    }

    /** Verse labels and repeats of a running Mushaf session follow the Mushaf now on screen. */
    private suspend fun updateDisplayedRewayah(saved: RewayahId) {
        val rewayah = shownByReader?.second ?: saved
        if (displayedMushafRewayah == rewayah) return
        displayedMushafRewayah = rewayah
        if (_uiState.value.mushafState?.active != true) return
        runSuspendCatching { repository.mushafPlayerSetDisplayedRewayah(rewayah) }
            .onSuccess { applyUnifiedTransition(transition = it, owned = true) }
    }

    /** The numbering to ask verse units in: the main player's own rewayah, else the Mushaf on screen. */
    internal fun unitRewayah(): RewayahId {
        val state = _uiState.value
        return if (state.activeChannel == FfiAudioChannel.MAIN) {
            state.recitedRewayah ?: RewayahId.HAFS
        } else {
            displayedMushafRewayah
        }
    }

    /** The rewayah of the catalogue stream that [track] plays; `null` when the app has no text of it. */
    internal suspend fun streamRewayah(track: AudioTrack): RewayahId? {
        val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return null
        return runSuspendCatching { repository.getReciter(reciterId) }.getOrNull()
            ?.rewayat
            ?.firstOrNull { it.id == track.rewayahId }
            ?.rewayahId
    }

    /** Supplies per-word timing segments for Rust `timingLookupWordAtPosition` (zero Kotlin search). */
    fun setWordTimings(timingsByVerseKey: Map<String, List<FfiWordTimingSegment>>) {
        wordTimingsByVerseKey = timingsByVerseKey
    }

    /** Clears cached per-word timing segments. */
    fun clearWordTimings() {
        wordTimingsByVerseKey = emptyMap()
        _uiState.update { it.copy(activeWordPosition = null) }
    }

    /** Dispatches an [AudioCommand] from Compose UI, Media3 notification, or hardware buttons. */
    override fun dispatch(command: AudioCommand) {
        commandQueue.trySend(command)
    }

    /** Suspending sequential entry point for dispatching an [AudioCommand] through Rust `UnifiedAudioState`. */
    suspend fun dispatchSuspending(command: AudioCommand) = withContext(executionDispatcher) {
        transitionMutex.withLock {
            // The time a sleeping phone skipped counts before a command can start playback again.
            if (sleepTimerTickerJob?.isActive == true && !_uiState.value.isActivelyPlaying) countDownSleepTimer()
            noteCommand(command)
            val sourceBefore = _uiState.value.activeSource
            placeWaitingTrack()
            handleCommand(command)
            placeWaitingTrack()
            applySavedTransport()
            saveAfterCommand(command, sourceBefore)
            saveQueueSetAside(command)
        }
    }

    /** Handles `AudioManager.ACTION_AUDIO_BECOMING_NOISY` immediately via Rust. */
    fun handleBecomingNoisy() {
        scope.launch { handleBecomingNoisySuspending() }
    }

    /** Suspending becoming-noisy handler for deterministic tests and service receiver delivery. */
    suspend fun handleBecomingNoisySuspending() = withContext(executionDispatcher) {
        transitionMutex.withLock { handleBecomingNoisyLocked() }
    }

    internal suspend fun handleBecomingNoisyLocked() {
        resumeChannelAfterTransientLoss = null
        resumeAmbientAfterTransientLoss = null
        val current = _uiState.value
        when {
            current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true -> {
                if (!current.mushafState.paused) {
                    val transition = repository.mushafPlayerPause()
                    applyUnifiedTransition(transition = transition, owned = true)
                }
            }
            current.activeChannel == FfiAudioChannel.WORD -> {
                val transition = repository.audioStopWord()
                applyUnifiedTransition(transition = transition, owned = true)
            }
            current.activeSource != null && (current.isActivelyPlaying || current.isLoadingTrack) -> {
                val transition = repository.audioUnifiedDispatch(AudioCommand.Pause)
                applyUnifiedTransition(transition = transition, owned = true)
            }
        }
        // Pause standalone audible ambient playback on headphone unplug too (`R1-MINOR-3`)
        // without discarding the user's selected soundscape.
        if (ambientMixer.state.value.isAudible) {
            val selectedSound = ambientMixer.state.value.sound
            ambientMixer.pause()
            val ambientTransition = repository.audioStopAllAmbient()
            applyUnifiedTransition(
                transition = ambientTransition,
                owned = true,
                preserveAmbientSelectedSound = selectedSound != null,
            )
        }
    }

    /**
     * Loads follow-along timestamps offline-first (`timestamps_v5.db` -> CDN only if missing/stale),
     * resolves numbering via Rust `TimingNumberingService`, starts a non-blocking 5,000 ms timing
     * vote with post-timeout background completion if `needsSetClass`, and fulfills any deferred
     * Repeat Studio `fromAyah > 1` initial seek.
     */
    suspend fun loadLiveTimestamps(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String? = null,
        mushafRewayah: RewayahId = unitRewayah(),
        reciterId: String? = null,
    ) = withContext(executionDispatcher) {
        if (rewayatId.isBlank() || surah !in 1..114) return@withContext
        val fetchKey = "$rewayatId:$surah"
        val streamReciterId = reciterId
            ?: _uiState.value.currentTrack?.takeIf { timingKey(it) == fetchKey }?.reciterId
        setTimingStatus(fetchKey, TimingLoadStatus.LOADING)
        val localStatus = repository.timestampsLocalSurahStatus(rewayatId, surah)
        if (localStatus.isCached) {
            val localMapping = repository.timingResolveLocalSurahNumbering(
                rewayatId = rewayatId,
                surah = surah,
                reciterRewayahName = reciterRewayahName,
                mushafRewayah = mushafRewayah,
            )
            if (localMapping != null) {
                val rawTimings = repository.timestampsRawForSurah(rewayatId, surah)
                applyResolvedSurahMapping(
                    rewayatId = rewayatId,
                    surah = surah,
                    reciterRewayahName = reciterRewayahName,
                    mushafRewayah = mushafRewayah,
                    mapping = localMapping,
                    rawTimings = rawTimings,
                )
            } else {
                // Held, but its verses cannot be numbered.
                setTimingStatus(fetchKey, TimingLoadStatus.READY)
            }
        }

        // Only hit CDN when missing or stale locally (offline-first).
        if (localStatus.isFresh) return@withContext
        val fetcher = timestampsCdnFetcher
        // As in RN (`r2HasSurah`), only timings the catalogue lists are asked for.
        if (fetcher == null || !isTimedSurah(streamReciterId, rewayatId, surah)) {
            noteMissingTimings(streamReciterId, rewayatId, surah)
            return@withContext
        }
        inFlightSurahTimestampFetches[fetchKey]?.let { running ->
            running.await()
            return@withContext
        }
        inFlightSurahTimestampFetches[fetchKey] = CompletableDeferred()

        try {
            val cdnUrl = repository.buildTimestampsCdnUrl(rewayatId, surah)
            val json = fetcher.fetchJson(cdnUrl)
            if (!json.isNullOrBlank()) {
                applyCdnTimestampsJson(
                    rewayatId = rewayatId,
                    surah = surah,
                    json = json,
                    reciterRewayahName = reciterRewayahName,
                    mushafRewayah = mushafRewayah,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            // Non-fatal on follow-along: malformed CDN payloads (e.g., 502 HTML) or transient
            // network failures degrade gracefully without crashing the controller scope.
        } finally {
            inFlightSurahTimestampFetches.remove(fetchKey)?.complete(Unit)
        }
        noteMissingTimings(streamReciterId, rewayatId, surah)
    }

    /** Loads the current recitation's verse timings again if that failed, as once the device is back online. */
    fun retryFailedTimestamps() {
        scope.launch {
            val track = trackAsQueued?.takeIf { _uiState.value.activeChannel == FfiAudioChannel.MAIN }
                ?: return@launch
            val key = timingKey(track) ?: return@launch
            if (failedTimingLoads.remove(key)) loadTimestampsForTrack(track)
        }
    }

    /** After a load: notes why there are no timings, when there are none. */
    private suspend fun noteMissingTimings(reciterId: String?, rewayatId: String, surah: Int) {
        if (repository.timestampsLocalSurahStatus(rewayatId, surah).isCached) return
        val stream = catalogueStream(reciterId, rewayatId)
        val status = when {
            // RN says nothing for a recitation it offers no follow-along for.
            stream == null || !stream.hasTimestamps -> TimingLoadStatus.IDLE
            !stream.coversTimings(surah) -> TimingLoadStatus.NOT_COVERED
            else -> TimingLoadStatus.FAILED
        }
        val key = "$rewayatId:$surah"
        if (status != TimingLoadStatus.NOT_COVERED) failedTimingLoads.add(key)
        setTimingStatus(key, status)
    }

    private fun timingKey(track: AudioTrack?): String? {
        if (track?.source != AudioSourceKind.MAIN) return null
        val surah = track.surah ?: return null
        val rewayatId = track.rewayahId ?: track.reciterId
        return rewayatId?.takeIf { it.isNotBlank() }?.let { "$it:$surah" }
    }

    internal fun shownTimingStatus(track: AudioTrack?, channel: FfiAudioChannel): TimingLoadStatus {
        return if (followAlongEnabled) verseTimingStatus(track, channel) else TimingLoadStatus.IDLE
    }

    internal fun verseTimingStatus(track: AudioTrack?, channel: FfiAudioChannel): TimingLoadStatus {
        if (channel != FfiAudioChannel.MAIN) return TimingLoadStatus.IDLE
        return timingKey(track)?.let(timingStatuses::get) ?: TimingLoadStatus.IDLE
    }

    internal fun setTimingStatus(key: String, status: TimingLoadStatus) {
        timingStatuses[key] = status
        publishTimingStatus()
    }

    private fun publishTimingStatus() {
        _uiState.update {
            it.copy(
                timingLoadStatus = shownTimingStatus(it.currentTrack, it.activeChannel),
                verseTimingStatus = verseTimingStatus(it.currentTrack, it.activeChannel),
            )
        }
    }

    /**
     * Ingests raw CDN timestamp JSON into Rust `timestamps_v5.db`, resolves numbering, fulfills
     * Mushaf player timestamps (ONLY when Mushaf is active on [rewayatId]), and attaches timings
     * to Repeat Studio (triggering any deferred `fromAyah > 1` initial seek).
     */
    suspend fun applyCdnTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
        reciterRewayahName: String? = null,
        mushafRewayah: RewayahId = unitRewayah(),
    ) = withContext(executionDispatcher) {
        ingestCdnTimestampsJson(
            rewayatId = rewayatId,
            surah = surah,
            json = json,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah,
            cancelPendingMushafFetch = true,
        )
    }

    internal suspend fun ingestCdnTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
        cancelPendingMushafFetch: Boolean,
    ) {
        if (rewayatId.isBlank() || surah !in 1..114 || json.isBlank()) return
        repository.timestampsCacheSurahJson(rewayatId = rewayatId, surah = surah, json = json, source = "r2")

        transitionMutex.withLock {
            if (mushafWantsTimestamps(rewayatId, surah)) {
                // The fetch itself calls this when its download arrives and must not cancel itself.
                if (cancelPendingMushafFetch) mushafTimestampsFetchJob?.cancel()
                mushafTimestampsFetchJob = null
                feedMushafPlayer {
                    repository.mushafPlayerProvideTimestampsJson(
                        rewayatId = rewayatId,
                        surah = surah,
                        json = json,
                    )
                }
            }
        }

        val mapping = repository.timingResolveSurahNumbering(
            rewayatId = rewayatId,
            surah = surah,
            timingsJson = json,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah,
        )
        val rawTimings = repository.timestampsRawForSurah(rewayatId, surah)
        applyResolvedSurahMapping(
            rewayatId = rewayatId,
            surah = surah,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah,
            mapping = mapping,
            rawTimings = rawTimings,
        )
    }

    /**
     * Whether the Mushaf session can use timings of [surah]. A session that a word clip or another
     * player interrupted while it loaded still takes them: nothing would fetch them again.
     */
    internal fun mushafWantsTimestamps(rewayatId: String, surah: Int): Boolean {
        val state = _uiState.value
        val mushaf = state.mushafState ?: return false
        return mushaf.active &&
            mushaf.rewayatId == rewayatId &&
            mushaf.currentSurah.toInt() == surah &&
            (state.activeChannel == FfiAudioChannel.MUSHAF || !mushaf.hasTimestamps)
    }

    /**
     * Applies timings or a vote verdict, either of which starts a loading Mushaf session. One that was
     * paused, or lost the player, while it loaded gets ready but stays paused.
     */
    internal suspend fun feedMushafPlayer(feed: suspend () -> FfiUnifiedAudioTransition) {
        val before = _uiState.value
        val staysPaused = before.activeChannel != FfiAudioChannel.MUSHAF || before.mushafState?.paused == true
        val fed = feed()
        val transition = if (staysPaused) {
            val paused = repository.mushafPlayerPause()
            paused.copy(effects = fed.effects + paused.effects, notices = fed.notices + paused.notices)
        } else {
            fed
        }
        applyUnifiedTransition(transition = transition, owned = true)
    }

    /**
     * Attaches pre-parsed raw surah timings directly to Rust Repeat Studio (triggering any
     * deferred `fromAyah > 1` initial seek) — ideal for offline caches and deterministic tests.
     */
    suspend fun setRawTimingsForSurah(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ) = withContext(executionDispatcher) {
        transitionMutex.withLock {
            attachRepeatStudioTimingsIfActive(
                surah = surah,
                rewayatId = rewayatId,
                reciterRewayahName = reciterRewayahName,
                rawTimings = rawTimings,
            )
        }
    }

    /** Forces a single position/follow-along/Repeat-Studio poll immediately (useful in deterministic tests). */
    suspend fun syncPositionNow() = withContext(executionDispatcher) {
        transitionMutex.withLock { pollPlaybackTick() }
    }

    /** Forces a single Rust sleep-timer tick immediately (useful in deterministic tests). */
    suspend fun tickSleepTimerNow(elapsedMs: Long = sleepTimerTickIntervalMs) = withContext(executionDispatcher) {
        transitionMutex.withLock {
            val transition = repository.audioOnSleepTimerTick(elapsedMs.coerceAtLeast(1L))
            handleSleepTimerTickTransition(transition)
        }
    }

    // ── Saved Session ────────────────────────────────────────────────────────

    /**
     * Shows the last main queue again, paused where it stood, and lets a sleep timer that still has
     * time left go on (`restoreSession.ts`). Runs once per controller; does nothing to a player that
     * already holds something.
     */
    suspend fun restoreSession() = withContext(executionDispatcher) {
        if (sessionRestoreStarted) return@withContext
        sessionRestoreStarted = true
        try {
            restoreSavedSession()
        } finally {
            sessionRestored.complete(Unit)
        }
    }

    override suspend fun awaitRestoredSession(): Boolean {
        if (restoresSessionByItself || sessionRestoreStarted) sessionRestored.await()
        return _uiState.value.currentTrack != null
    }

    /** Returns once `uiState.ambient` holds the saved volume, for a caller that starts the process. */
    suspend fun awaitAmbientPreferences() = ambientPreferencesLoaded.await()

    /** Executes legacy [AudioEffect]s directly (retained for thin unit-test verification). */
    fun executeEffects(effects: List<AudioEffect>) {
        for (effect in effects) {
            when (effect) {
                is AudioEffect.LoadAndPlay -> {
                    loadedPrimaryTrackId = effect.track.id
                    loadedPrimarySource = effect.track.source
                    loadOnPrimaryEngine(
                        track = effect.track,
                        startPositionMs = effect.startPositionMs,
                        autoPlay = effect.autoPlay,
                        playbackRate = effect.playbackRate,
                    )
                }
                AudioEffect.Pause -> primaryEngine.pause()
                AudioEffect.Resume -> primaryEngine.resume()
                is AudioEffect.SeekToMs -> primaryEngine.seekTo(effect.positionMs)
                AudioEffect.Stop -> {
                    loadedPrimaryTrackId = null
                    loadedPrimarySource = null
                    stopPrimaryEngine()
                }
                is AudioEffect.SetPlaybackRate -> primaryEngine.setPlaybackRate(effect.rate)
                is AudioEffect.UpdateLockScreen -> lockScreenSink.updateLockScreen(
                    metadata = effect.metadata,
                    capabilities = effect.capabilities,
                    channel = _uiState.value.activeChannel,
                    adhkarTrackControls = _uiState.value.adhkarTrackControls,
                    carMode = _uiState.value.carMode,
                )
                AudioEffect.ClearLockScreen -> lockScreenSink.clearLockScreen()
                is AudioEffect.SetAmbientVolume -> ambientMixer.applyEffect(effect)
            }
        }
    }

    /** Releases timers, listeners, MediaController binding, secondary backends, and owned coroutine scope. */
    fun release() {
        stopPositionSync()
        stopSleepTimerTicker()
        mushafTimestampsFetchJob?.cancel()
        mushafTimestampsFetchJob = null
        unregisterFocusTransitionListener?.invoke()
        unregisterFocusTransitionListener = null
        primaryEngine.setListener(null)
        wordBackend.setOnWordEndedListener(null)
        wordBackend.setOnWordPlayingListener(null)
        wordBackend.setOnWordFailedListener(null)
        wordBackend.release()
        mediaControllerFuture?.let { future ->
            runCatching { MediaController.releaseFuture(future) }
        }
        mediaControllerFuture = null
        mediaController = null
        pendingPreBindPrimaryState = null
        serviceBindContext = null
        ambientMixer.release()
        if (ownsScope) {
            scope.cancel()
        }
    }

    // ── Command Dispatch -> Rust UnifiedAudioState ───────────────────────────

    internal fun PlayerUiState.isMainPlayer(): Boolean =
        activeSource == AudioSourceKind.MAIN && activeChannel == FfiAudioChannel.MAIN

    // ── AudioFocusCoordinator Event Ordering ─────────────────────────────────

    /** The Mushaf channel also plays plain queues, which have no verse-by-verse session. */
    internal fun PlayerUiState.isMushafSession(): Boolean =
        activeChannel == FfiAudioChannel.MUSHAF && mushafState?.active == true

    /** The verse session, unless the main player or an adhkar took over: it stays open behind them. */
    private fun PlayerUiState.mushafInFront(): FfiMushafPlaybackSnapshot? = mushafState?.takeIf {
        activeChannel != FfiAudioChannel.MAIN && activeChannel != FfiAudioChannel.ADHKAR
    }

    internal fun PlayerUiState.recitedSurah(): Int? =
        mushafInFront()?.currentSurah?.toInt() ?: currentTrack?.surah

    internal fun PlayerUiState.recitedRewayatId(): String? =
        mushafInFront()?.rewayatId ?: currentTrack?.rewayahId ?: currentTrack?.reciterId

    // ── Offline-First Timestamps & Post-Timeout Background Vote Completion ───

    internal fun ReciterRewayah.coversTimings(surah: Int): Boolean =
        timestampsSurahList.isEmpty() || surah in timestampsSurahList

    // ── 20 Hz Position Polling & 1 Hz Rust Sleep-Timer Ticker ────────────────

    /** In the numbers of the recitation; null for what it does not number, such as the basmala of Warsh. */
    internal fun FfiTrackedPositionResult.recitedAyah(): Int? =
        activeAyah?.takeUnless { inBasmalaIntro }?.unitKeys?.firstOrNull()?.substringAfterLast(':')?.toIntOrNull()

    // ── Helpers & State Projection ───────────────────────────────────────────

    companion object {
        /** 20 Hz follow-along & Repeat Studio position polling interval (`50 ms`). */
        const val DEFAULT_POLL_INTERVAL_MS: Long = 50L

        /** 1 Hz Rust sleep-timer tick interval (`1_000 ms`). */
        const val SLEEP_TIMER_TICK_INTERVAL_MS: Long = 1_000L

        /** Matches `SET_CLASS_VOTE_TIMEOUT_MS = 5000` in `audio_contract_reference.json`. */
        const val SET_CLASS_VOTE_TIMEOUT_MS: Long = 5_000L

        /** Exact `PlaybackFailureNotice` debounce window (`4_000 ms`). */
        const val PLAYBACK_FAILURE_DEBOUNCE_MS: Long = 4_000L

        /** Periodic Rust `UserDb` listening position persistence interval (`10 s`). */
        const val POSITION_PERSIST_INTERVAL_MS: Long = 10_000L

        /** Quiet time after the last volume change before the ambient choice is saved. */
        const val AMBIENT_SAVE_DELAY_MS: Long = 500L

        /** Transient OS audio-focus ducking gain for primary speech player (`20%`). */
        const val DUCKED_PRIMARY_VOLUME: Float = 0.20f

        private fun resolveBayaanApplication(context: Context): BayaanApplication? =
            (context as? BayaanApplication) ?: (context.applicationContext as? BayaanApplication)

        private fun createPlayerText(context: Context, repository: BayaanRepository): PlayerTextLocalizer {
            val appName = { context.getString(R.string.app_name) }
            val app = resolveBayaanApplication(context) ?: return PlayerTextLocalizer(repository, appName)
            return PlayerTextLocalizer(
                repository = repository,
                appName = appName,
                languages = flow {
                    // The controller is created while the application is still starting.
                    yield()
                    emitAll(app.localizationController.activeLanguage)
                },
                isArabic = { app.localizationController.activeLanguage.value == LanguageCode.AR },
                reciterName = { id, arabic ->
                    withContext(Dispatchers.IO) { app.nativeEngine.engine.reciterDisplayName(id, arabic) }
                },
            )
        }

        /** The launcher icon as a file, which is what a media session can show. */
        private fun appIconFile(context: Context): File? = runCatching {
            val file = File(context.cacheDir, CarArtworkKeys.APP_ICON_FILE)
            if (!file.isFile || file.length() == 0L) {
                val icon = context.packageManager.getApplicationIcon(context.packageName)
                file.outputStream().use { output ->
                    icon.toBitmap(APP_ICON_SIZE_PX, APP_ICON_SIZE_PX).compress(Bitmap.CompressFormat.PNG, 100, output)
                }
            }
            file
        }.getOrNull()

        private const val APP_ICON_SIZE_PX = 512

        private fun resolveAssetsRootDir(context: Context): File {
            val app = resolveBayaanApplication(context)
            val baseFilesDir = (context.applicationContext ?: context).filesDir
            return app?.assetBootstrapManager?.paths?.rootDir
                ?: File(baseFilesDir, UniFfiBayaanNativeEngine.BAYAAN_DATA_DIR)
        }
    }
}
