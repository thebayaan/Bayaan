package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.models.RecitationMistakeKind
import com.bayaan.core.models.RecitationPurpose
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.core.models.RecitationTakeAyah
import com.bayaan.core.models.RecitationTakeFlag
import com.bayaan.core.models.RecitationTakeRecord
import com.bayaan.core.models.RecitationWordResult
import com.bayaan.core.models.RecitationWordResultKind
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents // @ai
import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.updateAndGet
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

/** Lifecycle stage of an offline follow-along recitation take. */
enum class HifzRecitationPhase {
    IDLE,
    UNAVAILABLE,
    MODELS_REQUIRED,
    DOWNLOADING,
    LOADING_ENGINE,
    LISTENING,
    PAUSED,
    COMPLETED,
    ERROR,
}

/** Transient mistake banner shown above the Mushaf overlay when recitation is enabled. */
data class HifzMistakeBanner(
    val id: Long,
    val surah: Int,
    val ayah: Int,
    val wordInAyah: Int,
    val arabicText: String,
    val kind: HifzMistakeKind,
)

/** Complete observable UI state for dormant opt-in Follow-Along recitation. */
data class HifzUiState(
    val phase: HifzRecitationPhase = HifzRecitationPhase.IDLE,
    val lifecycleState: HifzLifecycleState = HifzLifecycleState.IDLE,
    val passageTitle: String = "",
    /** Single `origin/develop` text hiding toggle (`recitationHideText`). */
    val hideText: Boolean = false,
    val checkMistakesEnabled: Boolean = true,
    val activeTakeChecksMistakes: Boolean = true,
    val mistakeHapticsEnabled: Boolean = true,
    val temporaryPractice: Boolean = false,
    val words: List<HifzWordState> = emptyList(),
    val revealedThrough: HifzRevealedThrough? = null,
    val activeMarks: List<HifzWordMark> = emptyList(),
    val isSpeechActive: Boolean = false,
    val micLevel: Float = 0f,
    /** Rolling 24-bar loudness history (`0f..1f`) for the live mic waveform pill (unboxed). */
    val waveformBars: FloatArray = FloatArray(WAVEFORM_BAR_COUNT),
    val activeBanner: HifzMistakeBanner? = null,
    val summary: HifzSessionSummary = HifzSessionSummary(),
    val judgeStats: HifzJudgeStats = HifzJudgeStats(),
    val lastTakeId: String? = null,
    val statusText: String = "",
    val errorMessage: String? = null,
    val showModelDownloadSheet: Boolean = false,
    val showSummarySheet: Boolean = false,
    val isJudgeEnabled: Boolean = false,
    val isHeld: Boolean = false,
    /** `false` while the reader's place is being searched for. */
    val isLocked: Boolean = false,
    val currentWord: HifzCurrentWord? = null,
    val recitedAyat: List<HifzVerseRef> = emptyList(),
    /** Ayat the take left out, less those the reader said they read. */
    val shownFlags: List<RecitationShownFlag> = emptyList(),
    /** Of all model files together, `0f..1f`, while [HifzRecitationPhase.DOWNLOADING]. */
    val downloadProgress: Float = 0f,
    /** Why the take did not start, or stopped without the reader asking. */
    val errorCode: RecitationErrorCode? = null,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is HifzUiState) return false
        return phase == other.phase &&
            lifecycleState == other.lifecycleState &&
            passageTitle == other.passageTitle &&
            hideText == other.hideText &&
            checkMistakesEnabled == other.checkMistakesEnabled &&
            activeTakeChecksMistakes == other.activeTakeChecksMistakes &&
            mistakeHapticsEnabled == other.mistakeHapticsEnabled &&
            temporaryPractice == other.temporaryPractice &&
            words == other.words &&
            revealedThrough == other.revealedThrough &&
            activeMarks == other.activeMarks &&
            isSpeechActive == other.isSpeechActive &&
            micLevel == other.micLevel &&
            waveformBars.contentEquals(other.waveformBars) &&
            activeBanner == other.activeBanner &&
            summary == other.summary &&
            judgeStats == other.judgeStats &&
            lastTakeId == other.lastTakeId &&
            statusText == other.statusText &&
            errorMessage == other.errorMessage &&
            showModelDownloadSheet == other.showModelDownloadSheet &&
            showSummarySheet == other.showSummarySheet &&
            isJudgeEnabled == other.isJudgeEnabled &&
            isHeld == other.isHeld &&
            isLocked == other.isLocked &&
            currentWord == other.currentWord &&
            recitedAyat == other.recitedAyat &&
            shownFlags == other.shownFlags &&
            downloadProgress == other.downloadProgress &&
            errorCode == other.errorCode
    }

    override fun hashCode(): Int {
        var result = phase.hashCode()
        result = 31 * result + lifecycleState.hashCode()
        result = 31 * result + passageTitle.hashCode()
        result = 31 * result + hideText.hashCode()
        result = 31 * result + checkMistakesEnabled.hashCode()
        result = 31 * result + activeTakeChecksMistakes.hashCode()
        result = 31 * result + mistakeHapticsEnabled.hashCode()
        result = 31 * result + temporaryPractice.hashCode()
        result = 31 * result + words.hashCode()
        result = 31 * result + (revealedThrough?.hashCode() ?: 0)
        result = 31 * result + activeMarks.hashCode()
        result = 31 * result + isSpeechActive.hashCode()
        result = 31 * result + micLevel.hashCode()
        result = 31 * result + waveformBars.contentHashCode()
        result = 31 * result + (activeBanner?.hashCode() ?: 0)
        result = 31 * result + summary.hashCode()
        result = 31 * result + judgeStats.hashCode()
        result = 31 * result + (lastTakeId?.hashCode() ?: 0)
        result = 31 * result + statusText.hashCode()
        result = 31 * result + (errorMessage?.hashCode() ?: 0)
        result = 31 * result + showModelDownloadSheet.hashCode()
        result = 31 * result + showSummarySheet.hashCode()
        result = 31 * result + isJudgeEnabled.hashCode()
        result = 31 * result + isHeld.hashCode()
        result = 31 * result + isLocked.hashCode()
        result = 31 * result + (currentWord?.hashCode() ?: 0)
        result = 31 * result + recitedAyat.hashCode()
        result = 31 * result + shownFlags.hashCode()
        result = 31 * result + downloadProgress.hashCode()
        result = 31 * result + (errorCode?.hashCode() ?: 0)
        return result
    }

    companion object {
        const val WAVEFORM_BAR_COUNT: Int = 24
    }
}

/** Observable state for dormant opt-in Whole-Quran "Which Ayah?" identification. */
data class IdentifyUiState(
    val status: IdentifyStatus = IdentifyStatus.STOPPED,
    val isListening: Boolean = false,
    val isLoading: Boolean = false,
    val candidates: List<IdentifyCandidate> = emptyList(),
    val wordProgress: IdentifyWordProgress? = null,
    val matched: HifzVerseRef? = null,
    val current: HifzVerseRef? = null,
    val twins: List<HifzVerseRef> = emptyList(),
    val summary: IdentifySummary? = null,
    val errorMessage: String? = null,
    val isPaused: Boolean = false,
    /** `0f..1f` while the models download, else null. */
    val downloadProgress: Float? = null,
    val errorCode: RecitationErrorCode? = null,
)

/** Observable state for dormant opt-in Targeted Ayah Practice. */
data class PracticeUiState(
    val target: PracticeTarget? = null,
    val isListening: Boolean = false,
    val isLoading: Boolean = false,
    val isPaused: Boolean = false,
    val words: List<HifzWordState> = emptyList(),
    val current: HifzVerseRef? = null,
    val wordProgress: IdentifyWordProgress? = null,
    val flags: List<PracticeCorrectionFlag> = emptyList(),
    val attempt: Int = 1,
    val summary: PracticeSummary? = null,
    val errorMessage: String? = null,
    /** `0f..1f` while the models download, else null. */
    val downloadProgress: Float? = null,
    val errorCode: RecitationErrorCode? = null,
)

/**
 * Priority queue for 2-pass `secondLook` verification matching Rust / `origin/develop`
 * (`CHECK_QUEUE_CAP = 4`, Pass-2 `PADDED_WORD` inserted at head ahead of Pass-1 `FIRST_PASS`).
 */
private class SecondLookPriorityQueue(
    private val pass1Cap: Int = HifzRecitationController.JUDGE_QUEUE_CAP,
) {
    private val lock = Any()
    private val queue = ArrayDeque<HifzJudgeRequestLe>()
    private var active: Boolean = false
    private var inFlight: Boolean = false

    fun activate() = synchronized(lock) {
        queue.clear()
        active = true
        inFlight = false
    }

    fun deactivate(): List<HifzJudgeRequestLe> = synchronized(lock) {
        active = false
        val drained = queue.toList()
        queue.clear()
        drained
    }

    /**
     * Enqueues a Pass-2 request at the head or a Pass-1 request at the tail (if under [pass1Cap]).
     * Returns `null` when accepted, or the dropped request to fail-open immediately when full/inactive.
     */
    fun enqueue(request: HifzJudgeRequestLe): HifzJudgeRequestLe? = synchronized(lock) {
        if (!active) return@synchronized request
        if (request.pass == HifzJudgePass.PADDED_WORD) {
            queue.addFirst(request)
            null
        } else {
            val waitingPass1 = queue.count { it.pass == HifzJudgePass.FIRST_PASS }
            if (waitingPass1 >= pass1Cap) {
                request
            } else {
                queue.addLast(request)
                null
            }
        }
    }

    fun pollNext(): HifzJudgeRequestLe? = synchronized(lock) {
        if (!active || queue.isEmpty()) {
            inFlight = false
            return@synchronized null
        }
        inFlight = true
        queue.removeFirst()
    }

    fun markItemFinished() = synchronized(lock) {
        if (queue.isEmpty()) {
            inFlight = false
        }
    }

    val isIdle: Boolean
        get() = synchronized(lock) { queue.isEmpty() && !inFlight }
}

/**
 * Dormant offline recitation coordinator bridging:
 * - [AudioCaptureSource] (16 kHz mono packed Little-Endian `i16` PCM [ByteArray]),
 * - [HifzEngineAdapter] (zero-boxing packed-LE Rust `FfiHifzEngine` for Follow-Along, Identify, Practice),
 * - [RecitationInferenceBackend] (compile-time selected via `PlatformRecitationInferenceFactory.create()`),
 * - [AudioFocusCoordinator] (`AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE` via [AudioSessionMode.MIC_CAPTURE]),
 * - Rust `BayaanEngine.setMicActive(true/false)` (strictly outside any `FfiHifzEngine` call — Rule 7),
 * - Rust `DownloadCoordinator` model paths ([TilawaAssetPaths] — ZERO standalone HTTP downloader).
 *
 * Fail-closed invariant (`origin/develop@e7495f2e` Android parity):
 * EVERY session-start entry point ([startRecitation], [startWhichAyah], [startPractice],
 * [retryPractice]) checks [RecitationAvailability.isRecitationAvailable] first and fails closed
 * without touching audio focus, microphone hardware, `setMicActive`, ONNX Runtime, or Rust Hifz
 * state when `false`.
 */
class HifzRecitationController(
    private val audioCapture: AudioCaptureSource,
    private val engine: HifzEngineAdapter,
    private val inference: RecitationInferenceBackend = PlatformRecitationInferenceFactory.create(),
    private val assetPathsProvider: () -> TilawaAssetPaths? = { null },
    private val audioFocusCoordinator: AudioFocusCoordinator? = null,
    private val setMicActive: ((Boolean) -> FfiUnifiedAudioTransition?)? = null,
    private val recitationLog: RecitationLogSink? = null,
    private val inferenceConfig: OnnxInferenceConfig = OnnxInferenceConfig(),
    private val isRecitationAvailable: () -> Boolean = {
        RecitationAvailability.isRecitationAvailable
    },
    /** Downloads the models that are missing. Without it a start needs them on the phone. */
    private val modelDownload: ((includeSecondLook: Boolean) -> Flow<RecitationDownloadState>)? = null,
    /**
     * Asked before Bayaan's own audio is paused for the microphone: returns what plays it again when
     * the start fails before the microphone opens, or null when nothing was playing.
     */
    private val playbackToResume: (() -> (() -> Unit)?)? = null,
    /** Whether Bayaan plays a recitation or adhkar. */
    private val isAudioPlaying: () -> Boolean = { false },
    private val onAutoPageTurn: ((HifzAutoPageTurn) -> Unit)? = null,
    private val computeDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val judgeDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val monotonicNowMs: () -> Long = { System.nanoTime() / 1_000_000L },
    private val wallClockNowMs: () -> Long = { System.currentTimeMillis() },
    /** The recitation events of `services/analytics/events.ts`; consent is checked on capture. */
    private val analytics: () -> BayaanAnalyticsEvents? = { null }, // @ai
) : AutoCloseable {

    companion object {
        /** Exact Bayaan `CHECK_TIMEOUT_MS` (fails open if judge exceeds 2 s). */
        const val JUDGE_TIMEOUT_MS: Long = 2_000L

        /** Exact Bayaan `CHECK_QUEUE_CAP` (drops excess Pass-1 judge wakes fail-open). */
        const val JUDGE_QUEUE_CAP: Int = 4

        /** Exact Bayaan `V1_SETTLE_CHECKS_MS` settle window for final-word checks on stop. */
        const val V1_SETTLE_CHECKS_MS: Long = 3_000L

        /** Watchdog poll interval for `tickJudgeTimeoutsLe` and `checkWatchdog`. */
        const val WATCHDOG_POLL_MS: Long = 1_000L

        /** Default Whole-Quran Identify timeout (`20_000` ms). */
        const val IDENTIFY_TIMEOUT_MS: Long = 20_000L

        /** Default Targeted Practice timeout (`25_000` ms) and max session ceiling (`180_000` ms). */
        const val PRACTICE_TIMEOUT_MS: Long = 25_000L
        const val PRACTICE_MAX_MS: Long = 180_000L
        const val PRACTICE_COMPLETE_GRACE_MS: Long = 1_200L

        /** Longest a stop goes on reading audio recorded before it (`BEFORE_STOP_MS`). */
        const val FINISH_QUEUED_AUDIO_MS: Long = 5_000L

        private const val PEEK_WORD = "word"
        private const val PEEK_AYAH = "ayah"

        /** Reveal position meaning the whole ayah, as Rust counts it. */
        private const val WHOLE_AYAH = 65_535
        private const val SKIPPED_AYAH = "possible_skipped_ayah"
        private const val SHOWN_SKIPPED_AYAH = "skippedAyah"

        // @ai-start
        private const val DOWNLOAD_FAILED = "The recitation models did not download"
        private const val ENGINE_LOAD_FAILED = "Failed to initialize offline recitation engine"
        // @ai-end
    }

    private val scope = CoroutineScope(SupervisorJob() + computeDispatcher)

    // @ai-start
    /** Followed in [scope], so a download outlives a start that is cancelled. */
    private val modelDownloads = modelDownload?.let {
        RecitationModelDownloads(scope, it, monotonicNowMs, ::trackModelDownload)
    }
    // @ai-end

    private val _activeMode = MutableStateFlow(ActiveRecitationMode.NONE)
    val activeMode: StateFlow<ActiveRecitationMode> = _activeMode.asStateFlow()

    private val _uiState = MutableStateFlow(HifzUiState())
    val uiState: StateFlow<HifzUiState> = _uiState.asStateFlow()

    private val _identifyState = MutableStateFlow(IdentifyUiState())
    val identifyState: StateFlow<IdentifyUiState> = _identifyState.asStateFlow()

    private val _practiceState = MutableStateFlow(PracticeUiState())
    val practiceState: StateFlow<PracticeUiState> = _practiceState.asStateFlow()

    private val _mistakeHaptics = MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    /** One event each time new mistakes show while listening, if the reader wants the vibration. */
    val mistakeHaptics: SharedFlow<Unit> = _mistakeHaptics.asSharedFlow()

    private val _pageTurns = MutableSharedFlow<HifzAutoPageTurn>(extraBufferCapacity = 4)

    /** The reader recited on to another page. */
    val pageTurns: SharedFlow<HifzAutoPageTurn> = _pageTurns.asSharedFlow()

    // No limit: audio waits here while the model is behind, so no word is lost (3.2 KB a frame).
    private val pcmChannel = Channel<ByteArray>(capacity = Channel.UNLIMITED)
    private val judgeWakeSignal = Channel<Unit>(capacity = Channel.CONFLATED)
    private val secondLookQueue = SecondLookPriorityQueue(JUDGE_QUEUE_CAP)

    private val micExclusionHeld = AtomicBoolean(false)
    private val referencesLoaded = AtomicBoolean(false)
    private val stoppingSession = AtomicBoolean(false)
    private val isInterrupted = AtomicBoolean(false)
    private val resumingFromInterruption = AtomicBoolean(false)
    private val closed = AtomicBoolean(false)

    @Volatile
    private var activePassage: List<HifzPassageWord> = emptyList()

    @Volatile
    private var activeScript: MushafScript = MushafScript.MADANI_1421

    @Volatile
    private var activeJudgeModelPath: String? = null

    @Volatile
    private var isHeld: Boolean = false

    @Volatile
    private var sessionMonotonicStartMs: Long = 0L

    @Volatile
    private var sessionWallStartMs: Long = 0L

    @Volatile
    private var checkMistakesForTake: Boolean = true

    /** Held by every stop, and passed by every start, so a new session never meets the old one's end. */
    private val sessionMutex = Mutex()

    /** Counts the starts asked for; [activeRun] is the one whose session is active. */
    @Volatile
    private var startCount: Long = 0L

    @Volatile
    private var activeRun: Long = 0L

    /** The mode being started, [ActiveRecitationMode.NONE] once it listens or has failed. */
    @Volatile
    private var bootingMode: ActiveRecitationMode = ActiveRecitationMode.NONE

    /** The kind of session the Rust engine holds, also after it ended. */
    @Volatile
    private var engineSession: ActiveRecitationMode = ActiveRecitationMode.NONE

    @Volatile
    private var activeTilawaModelPath: String? = null

    @Volatile
    private var currentPage: Int? = null

    /** With the text hidden: a page turn that waits until the reader is on that page. */
    @Volatile
    private var pendingPageTurn: HifzAutoPageTurn? = null

    /** How far peeks before the engine found the reader have shown the open page. */
    @Volatile
    private var peekedThrough: HifzRevealedThrough? = null

    @Volatile
    private var isPracticePlaced: Boolean = false

    /** Flags the reader has answered with "I read it correctly", as the log had them at the start. */
    @Volatile
    private var dismissedFlagKeys: Set<String> = emptySet()

    // @ai-start
    /** The take and the Which Ayah run that are listening, for their events. */
    @Volatile
    private var takeAnalytics: FollowTakeAnalytics? = null

    @Volatile
    private var identifyAnalytics: IdentifyRunAnalytics? = null

    /** Why other audio stopped the take, when it did. */
    @Volatile
    private var coordinatorStopReason: String? = null

    /** How long the last load of the models took. */
    @Volatile
    private var modelsLoadMs: Long = 0L

    /** What the last model download failed with. */
    @Volatile
    private var downloadError: String = DOWNLOAD_FAILED

    private val feedStats = RecitationFeedStats()
    // @ai-end

    private val recorder = TakeRecorder(wallClockNowMs)
    private val wordsLock = Any()
    private val dismissedMarkIds = LinkedHashSet<String>()

    /** Dismissed marks the engine no longer has in its passage. */
    private val dismissedOutsideEngine = LinkedHashMap<String, HifzMistakeEntry>()
    private val shownMistakeKeys = HashSet<String>()
    private var bannerCounter: Long = 0L

    private var bootJob: Job? = null
    private var pipelineJob: Job? = null
    private var judgeJob: Job? = null
    private var watchdogJob: Job? = null
    private var timeoutJob: Job? = null
    private var practiceGraceJob: Job? = null
    private var practicePlacementJob: Job? = null
    private var focusEventsJob: Job? = null
    private var unregisterTransitionListener: (() -> Unit)? = null

    init {
        require(!(audioCapture.managesAudioSession && (audioFocusCoordinator != null || setMicActive != null))) {
            "Dual AudioFocusCoordinator/setMicActive ownership is forbidden: pass audioFocusCoordinator and " +
                "setMicActive ONLY to HifzRecitationController (not to PlatformAudioCaptureFactory.create)."
        }
        val coordinator = audioFocusCoordinator
        if (coordinator != null) {
            unregisterTransitionListener = coordinator.registerTransitionListener { transition ->
                // @ai-start
                transition.effects.filterIsInstance<FfiUnifiedAudioEffect.StopRecitation>().firstOrNull()
                    ?.let { stopForOtherAudio(it.reason) }
                // @ai-end
            }
            focusEventsJob = scope.launch {
                coordinator.events.collect { event ->
                    if (_activeMode.value == ActiveRecitationMode.NONE && bootingMode == ActiveRecitationMode.NONE) {
                        return@collect
                    }
                    when (event) {
                        AudioFocusEvent.FocusLost -> handlePermanentFocusLoss()
                        AudioFocusEvent.FocusLostTransient -> handleTransientInterruptionBegan()
                        AudioFocusEvent.FocusGained -> handleTransientInterruptionEnded()
                        AudioFocusEvent.FocusLostTransientCanDuck,
                        AudioFocusEvent.BecomingNoisy,
                        -> Unit
                    }
                }
            }
        }
    }

    // ── Follow-Along Passage Preparation & Single `hideText` Toggle ───────────

    /** Loads a passage in idle preview state without starting the microphone. */
    fun preparePassage(
        title: String,
        passageWords: List<HifzPassageWord>,
        hideText: Boolean = _uiState.value.hideText,
        currentPage: Int? = null,
        script: MushafScript = activeScript,
    ) {
        activePassage = passageWords
        activeScript = script
        if (currentPage != null) setCurrentPage(currentPage)
        val visibility = if (hideText) HifzWordVisibility.HIDDEN else HifzWordVisibility.VISIBLE
        val initialWords = passageWords.mapIndexed { idx, w ->
            HifzWordState(
                index = idx,
                surah = w.surah,
                ayah = w.ayah,
                wordInAyah = w.wordInAyah,
                arabicText = w.arabicText,
                status = if (idx == 0) HifzWordStatus.CURRENT else HifzWordStatus.PENDING,
                visibility = visibility,
            )
        }
        clearDismissals()
        isHeld = false
        isInterrupted.set(false)
        _uiState.update {
            it.copy(
                phase = HifzRecitationPhase.IDLE,
                lifecycleState = HifzLifecycleState.IDLE,
                passageTitle = title,
                hideText = hideText,
                activeTakeChecksMistakes = it.checkMistakesEnabled,
                words = initialWords,
                revealedThrough = null,
                activeMarks = emptyList(),
                summary = HifzSessionSummary(totalWords = passageWords.size),
                activeBanner = null,
                errorMessage = null,
                showSummarySheet = false,
                isHeld = false,
                statusText = "",
            )
        }
    }

    /**
     * The page on screen: where a take first looks for the reader, what a peek shows before they are
     * found, and which page the reciter may have to be brought back from. Marks and results stay.
     */
    fun setOpenPage(page: Int, pageWords: List<HifzPassageWord>, script: MushafScript) {
        activePassage = pageWords
        activeScript = script
        setCurrentPage(page)
        val pageAyat = pageWords.map { HifzVerseRef(it.surah, it.ayah) }.distinct()
        if (pageAyat.isEmpty() || engineSession != ActiveRecitationMode.FOLLOW_ALONG || !engine.isLoaded) return
        scope.launch { runCatchingNonCancellation { engine.setPageHint(pageAyat.first(), pageAyat) } }
    }

    private fun setCurrentPage(page: Int) {
        currentPage = page
        if (pendingPageTurn?.toPage == page) pendingPageTurn = null
        if (engineSession != ActiveRecitationMode.FOLLOW_ALONG || !engine.isLoaded) return
        scope.launch { currentPage?.let { runCatchingNonCancellation { engine.setCurrentMushafPage(it) } } }
    }

    fun setCheckMistakesEnabled(enabled: Boolean) {
        _uiState.update { it.copy(checkMistakesEnabled = enabled) }
    }

    fun setMistakeHapticsEnabled(enabled: Boolean) {
        _uiState.update { it.copy(mistakeHapticsEnabled = enabled) }
    }

    fun setHideText(hidden: Boolean) {
        if (_uiState.value.hideText == hidden) return
        if (_activeMode.value == ActiveRecitationMode.FOLLOW_ALONG && engine.isLoaded) {
            // First, so words settled from now on are recorded with it.
            _uiState.update { it.copy(hideText = hidden) }
            val updates = runCatchingNonCancellation { engine.setHideText(hidden) }.orEmpty()
            applyWordUpdates(updates)
            _uiState.update { it.copy(revealedThrough = shownRevealedThrough()) }
            if (!hidden) releasePendingPageTurn()
        } else {
            // A setting only: the last take's marks and results stay until the next one.
            val visibility = if (hidden) HifzWordVisibility.HIDDEN else HifzWordVisibility.VISIBLE
            _uiState.update { state ->
                state.copy(hideText = hidden, words = state.words.map { it.copy(visibility = visibility) })
            }
        }
    }

    fun peekNextWord() = peek(PEEK_WORD)

    fun peekNextAyah() = peek(PEEK_AYAH)

    private fun peek(kind: String) {
        if (_activeMode.value != ActiveRecitationMode.FOLLOW_ALONG || !engine.isLoaded) return
        val before = _uiState.value.revealedThrough
        // Before the reader is found, and while such peeks are still ahead of the engine, only the open
        // page is shown further: a peek in the engine would take the page's first ayah as their place.
        val engineCursor = runCatchingNonCancellation { engine.revealedThrough() }
        val isEngineBehind = peekedThrough?.let { engineCursor == null || it.isAfter(engineCursor) } == true
        val onPage = if (!_uiState.value.isLocked || isEngineBehind) nextOnPage(before, kind) else null
        if (onPage != null) {
            peekedThrough = onPage
        } else if (_uiState.value.isLocked) {
            val updates = runCatchingNonCancellation {
                if (kind == PEEK_WORD) engine.peekNextWord() else engine.peekNextAyah()
            }
            applyWordUpdates(updates.orEmpty())
        }
        val revealed = shownRevealedThrough()
        if (revealed != null && revealed != before) recorder.onPeek(revealed, kind)
        _uiState.update { it.copy(revealedThrough = revealed) }
    }

    /** The next word (or the rest of its ayah) of the open page after [through]. */
    private fun nextOnPage(through: HifzRevealedThrough?, kind: String): HifzRevealedThrough? {
        val next = activePassage
            .map { HifzRevealedThrough(it.surah, it.ayah, mushafWordPosition(it.surah, it.ayah, it.wordInAyah)) }
            .firstOrNull { through == null || it.isAfter(through) }
            ?: return null
        return if (kind == PEEK_WORD) next else next.copy(position = WHOLE_AYAH)
    }

    private fun shownRevealedThrough(): HifzRevealedThrough? {
        val engineCursor = runCatchingNonCancellation { engine.revealedThrough() }
        val peeked = peekedThrough ?: return engineCursor
        return if (engineCursor == null || peeked.isAfter(engineCursor)) peeked else engineCursor
    }

    private fun HifzRevealedThrough.isAfter(other: HifzRevealedThrough): Boolean =
        compareValuesBy(this, other, { it.surah }, { it.ayah }, { it.position }) > 0

    fun holdRecitationTracking(): Boolean {
        if (_activeMode.value != ActiveRecitationMode.FOLLOW_ALONG || !engine.isLoaded) return false
        val held = engine.holdSession()
        if (held) {
            isHeld = true
            _uiState.update {
                it.copy(
                    isHeld = true,
                    phase = HifzRecitationPhase.PAUSED,
                    lifecycleState = HifzLifecycleState.HELD,
                )
            }
        }
        return held
    }

    fun releaseRecitationTracking() {
        if (!isHeld || !engine.isLoaded) return
        engine.releaseSession(elapsedSessionMs())
        isHeld = false
        if (_activeMode.value == ActiveRecitationMode.FOLLOW_ALONG) {
            val pausedByInterruption = isInterrupted.get()
            _uiState.update {
                it.copy(
                    isHeld = false,
                    phase = if (pausedByInterruption) HifzRecitationPhase.PAUSED else HifzRecitationPhase.LISTENING,
                    lifecycleState = if (pausedByInterruption) {
                        HifzLifecycleState.PAUSED
                    } else {
                        HifzLifecycleState.LISTENING
                    },
                )
            }
        }
    }

    fun dismissMistake(
        wordIndex: Int,
        surah: Int,
        ayah: Int,
        wordPosition1Based: Int,
        kind: HifzWordMarkKind,
        takeId: String? = _uiState.value.lastTakeId,
    ) {
        val added = kind == HifzWordMarkKind.ADDED
        val mark = _uiState.value.activeMarks.firstOrNull {
            it.surah == surah && it.ayah == ayah && it.wordPosition1Based == wordPosition1Based && it.kind == kind
        }
        val markKey = markKey(surah, ayah, wordPosition1Based, kind)
        synchronized(dismissedMarkIds) { dismissedMarkIds.add(markKey) }
        // The passage, and with it every index, may have changed since the word was marked.
        val words = _uiState.value.words
        val word = mark?.word ?: words.getOrNull(wordIndex)?.takeIf {
            it.surah == surah && it.ayah == ayah && it.wordPosition1Based == wordPosition1Based
        }?.wordInAyah ?: (wordPosition1Based - 1)
        val index = words
            .firstOrNull { it.surah == surah && it.ayah == ayah && it.wordInAyah == word }
            ?.index
        val diff = if (index != null && engineSession == ActiveRecitationMode.FOLLOW_ALONG && engine.isLoaded) {
            runCatchingNonCancellation { engine.dismissMistakeWithKind(index, added) }
        } else {
            null
        }
        if (diff != null) {
            applyStepDiff(diff)
        } else {
            synchronized(dismissedMarkIds) {
                dismissedOutsideEngine[markKey] = HifzMistakeEntry(
                    surah = surah,
                    ayah = ayah,
                    wordInAyah = word,
                    index = -1,
                    kind = when (kind) {
                        HifzWordMarkKind.WRONG -> HifzMistakeKind.WRONG
                        HifzWordMarkKind.MISSED -> HifzMistakeKind.OMITTED
                        HifzWordMarkKind.ADDED -> HifzMistakeKind.ADDED
                    },
                    confidence = 1f,
                    dismissed = true,
                )
            }
        }
        _uiState.update { it.copy(activeMarks = filterDismissedMarks(it.activeMarks)) }
        // A running take saves its own dismissals when it ends.
        if (takeId == null || _activeMode.value == ActiveRecitationMode.FOLLOW_ALONG) return
        scope.launch {
            runCatchingNonCancellation {
                recitationLog?.dismissRecitationWord(
                    takeId = takeId,
                    surah = surah,
                    ayah = ayah,
                    wordPosition1Based = wordPosition1Based,
                    added = added,
                )
            }
        }
    }

    fun dismissShownFlag(flag: RecitationShownFlag) {
        dismissedFlagKeys = dismissedFlagKeys + flag.key
        _uiState.update { state -> state.copy(shownFlags = state.shownFlags.filterNot { it.key == flag.key }) }
        scope.launch { runCatchingNonCancellation { recitationLog?.dismissRecitationFlag(flag) } }
    }

    /** The UI has shown the error. */
    fun clearError() {
        _uiState.update {
            it.copy(
                phase = if (it.phase == HifzRecitationPhase.ERROR) HifzRecitationPhase.IDLE else it.phase,
                lifecycleState = if (it.lifecycleState == HifzLifecycleState.ERROR) {
                    HifzLifecycleState.IDLE
                } else {
                    it.lifecycleState
                },
                errorCode = null,
                errorMessage = null,
            )
        }
    }

    fun toggleTemporaryPractice() {
        _uiState.update { it.copy(temporaryPractice = !it.temporaryPractice) }
    }

    fun dismissBanner() {
        _uiState.update { it.copy(activeBanner = null) }
    }

    fun openModelDownloadSheet() {
        if (!isRecitationAvailable()) return
        _uiState.update { it.copy(showModelDownloadSheet = true) }
    }

    fun dismissModelDownloadSheet() {
        _uiState.update {
            val nextPhase = if (it.phase == HifzRecitationPhase.MODELS_REQUIRED) {
                HifzRecitationPhase.IDLE
            } else {
                it.phase
            }
            it.copy(showModelDownloadSheet = false, phase = nextPhase)
        }
    }

    fun dismissSummarySheet() {
        _uiState.update {
            it.copy(
                showSummarySheet = false,
                phase = if (it.phase == HifzRecitationPhase.COMPLETED) HifzRecitationPhase.IDLE else it.phase,
            )
        }
    }

    // ── Session Start Entry Points (ALL Guarded Fail-Closed) ──────────────────

    /**
     * Starts a Follow-Along recitation take from wherever the reader is; the open page is only a hint.
     *
     * Guarded fail-closed by [RecitationAvailability.isRecitationAvailable].
     *
     * @param allowDownload the reader agreed to the model download, which then comes first
     */
    fun startRecitation(allowDownload: Boolean = false): Boolean {
        if (closed.get() || !isRecitationAvailable()) {
            _uiState.update {
                it.copy(
                    phase = HifzRecitationPhase.UNAVAILABLE,
                    lifecycleState = HifzLifecycleState.IDLE,
                    errorMessage = null,
                )
            }
            return false
        }
        if (isRunningOrStarting(ActiveRecitationMode.FOLLOW_ALONG)) return true
        if (!allowDownload && assetPathsProvider()?.isV1BundleReady() != true) {
            _uiState.update {
                it.copy(
                    phase = HifzRecitationPhase.MODELS_REQUIRED,
                    lifecycleState = HifzLifecycleState.IDLE,
                    showModelDownloadSheet = true,
                )
            }
            return false
        }
        if (!audioCapture.hasPermission()) {
            trackFollowError("permission", "denied") // @ai
            failFollowAlong("Microphone permission is required", RecitationErrorCode.PERMISSION)
            return false
        }
        launchBoot(ActiveRecitationMode.FOLLOW_ALONG) { bootFollowAlongSession() }
        return true
    }

    /**
     * Starts a Whole-Quran "Which Ayah?" Identify take.
     *
     * Guarded fail-closed by [RecitationAvailability.isRecitationAvailable].
     */
    fun startWhichAyah(hint: HifzVerseRef? = null, allowDownload: Boolean = false): Boolean {
        if (closed.get() || !isRecitationAvailable()) {
            _identifyState.update {
                it.copy(
                    status = IdentifyStatus.STOPPED,
                    isListening = false,
                    isLoading = false,
                )
            }
            return false
        }
        if (isRunningOrStarting(ActiveRecitationMode.IDENTIFY)) return true
        if (!allowDownload && assetPathsProvider()?.isCoreReady() != true) {
            failIdentify("Offline recitation models required", RecitationErrorCode.DOWNLOAD)
            return false
        }
        if (!audioCapture.hasPermission()) {
            failIdentify("Microphone permission is required", RecitationErrorCode.PERMISSION)
            return false
        }
        launchBoot(ActiveRecitationMode.IDENTIFY) { bootIdentifySession(hint) }
        return true
    }

    /**
     * Starts a Targeted Ayah Practice take (`Correction` or `Tracking`).
     *
     * Guarded fail-closed by [RecitationAvailability.isRecitationAvailable].
     */
    fun startPractice(
        target: PracticeTarget,
        passageWords: List<HifzPassageWord> = emptyList(),
        allowDownload: Boolean = false,
    ): Boolean {
        if (closed.get() || !isRecitationAvailable()) {
            _practiceState.update {
                it.copy(
                    isListening = false,
                    isLoading = false,
                    isPaused = false,
                )
            }
            return false
        }
        if (!allowDownload && assetPathsProvider()?.isCoreReady() != true) {
            failPractice("Offline recitation models required", RecitationErrorCode.DOWNLOAD)
            return false
        }
        if (!audioCapture.hasPermission()) {
            failPractice("Microphone permission is required", RecitationErrorCode.PERMISSION)
            return false
        }
        launchBoot(ActiveRecitationMode.PRACTICE) {
            bootPracticeSession(target, passageWords, isRetry = false)
        }
        return true
    }

    /**
     * Starts a retry attempt on the active Practice target.
     *
     * Guarded fail-closed by [RecitationAvailability.isRecitationAvailable].
     */
    fun retryPractice(): Boolean {
        if (closed.get() || !isRecitationAvailable()) return false
        val target = _practiceState.value.target ?: return false
        val paths = assetPathsProvider() ?: return false
        if (!paths.isCoreReady() || !audioCapture.hasPermission()) return false

        launchBoot(ActiveRecitationMode.PRACTICE, isRetry = true) {
            bootPracticeSession(target, activePassage, isRetry = true)
        }
        return true
    }

    private fun isRunningOrStarting(mode: ActiveRecitationMode): Boolean =
        bootingMode == mode || (_activeMode.value == mode && !stoppingSession.get())

    /** Runs [boot] once the session before it, running or still starting, has ended completely. */
    private fun launchBoot(mode: ActiveRecitationMode, isRetry: Boolean = false, boot: suspend () -> Unit) {
        val previous = bootJob
        val superseded = bootingMode
        startCount += 1L
        val run = startCount
        bootingMode = mode
        if (superseded != mode) resetLoadingState(superseded)
        showLoading(mode)
        val job = scope.launch {
            previous?.cancelAndJoin()
            if (!isRetry) stopActiveMode()
            sessionMutex.withLock { activeRun = run }
            // The end of the session before may have written its result.
            showLoading(mode)
            boot()
        }
        bootJob = job
        job.invokeOnCompletion { if (startCount == run) bootingMode = ActiveRecitationMode.NONE }
    }

    private fun showLoading(mode: ActiveRecitationMode) {
        when (mode) {
            ActiveRecitationMode.FOLLOW_ALONG -> _uiState.update {
                it.copy(
                    phase = HifzRecitationPhase.LOADING_ENGINE,
                    lifecycleState = HifzLifecycleState.LOADING,
                    errorMessage = null,
                    errorCode = null,
                    activeBanner = null,
                    showModelDownloadSheet = false,
                    showSummarySheet = false,
                )
            }
            ActiveRecitationMode.IDENTIFY ->
                _identifyState.value = IdentifyUiState(status = IdentifyStatus.LISTENING, isLoading = true)
            // The words, flags and cursor of the attempt before must not show in this one.
            ActiveRecitationMode.PRACTICE -> _practiceState.update {
                PracticeUiState(target = it.target, isLoading = true, attempt = it.attempt)
            }
            ActiveRecitationMode.NONE -> Unit
        }
    }

    /** A start that was cancelled leaves its mode as if it had not been asked for. */
    private fun resetLoadingState(mode: ActiveRecitationMode) {
        when (mode) {
            ActiveRecitationMode.FOLLOW_ALONG -> _uiState.update {
                if (it.isStarting) {
                    it.copy(phase = HifzRecitationPhase.IDLE, lifecycleState = HifzLifecycleState.IDLE)
                } else {
                    it
                }
            }
            ActiveRecitationMode.IDENTIFY -> _identifyState.update {
                if (it.isLoading) {
                    it.copy(status = IdentifyStatus.STOPPED, isLoading = false, downloadProgress = null)
                } else {
                    it
                }
            }
            ActiveRecitationMode.PRACTICE -> _practiceState.update {
                it.copy(isLoading = false, downloadProgress = null)
            }
            ActiveRecitationMode.NONE -> Unit
        }
    }

    private val HifzUiState.isStarting: Boolean
        get() = phase == HifzRecitationPhase.LOADING_ENGINE || phase == HifzRecitationPhase.DOWNLOADING

    // @ai-start
    /**
     * The model files, downloaded first when they are missing; null when they cannot be had.
     * [reportsDownload] is false for practice, which sends no events.
     */
    private suspend fun readyPaths(
        needsJudge: Boolean,
        reportsDownload: Boolean = true,
        onProgress: (Float) -> Unit,
    ): TilawaAssetPaths? {
        // @ai-end
        fun ready() = assetPathsProvider()?.takeIf { if (needsJudge) it.isV1BundleReady() else it.isCoreReady() }
        ready()?.let { return it }
        downloadError = DOWNLOAD_FAILED // @ai
        // @ai-start
        val downloads = modelDownloads ?: return null
        val end = downloads.join(needsJudge, reported = reportsDownload)
            .onEach { if (it is RecitationDownloadState.Downloading) onProgress(it.progress) }
            .first { it !is RecitationDownloadState.Downloading }
        if (end != RecitationDownloadState.Ready) downloadError = downloadErrorText(end)
        // @ai-end
        return if (end == RecitationDownloadState.Ready) ready() else null
    }

    // @ai-start
    private fun downloadErrorText(end: RecitationDownloadState): String =
        analyticsErrorText((end as? RecitationDownloadState.Failed)?.message ?: DOWNLOAD_FAILED)

    private fun trackModelDownload(end: RecitationDownloadState, durationMs: Long) {
        val isReady = end == RecitationDownloadState.Ready
        analytics()?.recitationModelDownloaded(isReady, durationMs, if (isReady) null else downloadErrorText(end))
    }
    // @ai-end

    // ── Session Stop Entry Points ─────────────────────────────────────────────

    fun stopRecitation(reason: HifzStopReason = HifzStopReason.USER) {
        val target = stopTarget()
        scope.launch { stopFollowAlong(reason, target) }
    }

    suspend fun stopRecitationAndAwait(reason: HifzStopReason = HifzStopReason.USER) =
        stopFollowAlong(reason, stopTarget())

    private suspend fun stopFollowAlong(reason: HifzStopReason, target: StopTarget) {
        cancelBoot(target, ActiveRecitationMode.FOLLOW_ALONG)
        stopSession(target, reason, isActive = { _activeMode.value == ActiveRecitationMode.FOLLOW_ALONG }) {
            stopFollowAlongInternal(reason)
        }
    }

    fun stopWhichAyah(reason: HifzStopReason = HifzStopReason.USER) {
        val target = stopTarget()
        scope.launch { stopIdentify(reason, target) }
    }

    suspend fun stopWhichAyahAndAwait(reason: HifzStopReason = HifzStopReason.USER) =
        stopIdentify(reason, stopTarget())

    private suspend fun stopIdentify(reason: HifzStopReason, target: StopTarget) {
        cancelBoot(target, ActiveRecitationMode.IDENTIFY)
        stopSession(target, reason, isActive = { _activeMode.value == ActiveRecitationMode.IDENTIFY }) {
            stopIdentifyInternal(reason)
        }
    }

    /** Stops listening and clears the result: the sheet has closed. */
    fun closeWhichAyah(): Job {
        val target = stopTarget()
        return scope.launch {
            stopIdentify(HifzStopReason.USER, target)
            if (startCount == target.run) _identifyState.value = IdentifyUiState()
        }
    }

    fun stopPractice(reason: HifzStopReason = HifzStopReason.USER) {
        val target = stopTarget()
        scope.launch { stopPractice(reason, target) }
    }

    suspend fun stopPracticeAndAwait(reason: HifzStopReason = HifzStopReason.USER) =
        stopPractice(reason, stopTarget())

    private suspend fun stopPractice(reason: HifzStopReason, target: StopTarget) {
        cancelBoot(target, ActiveRecitationMode.PRACTICE)
        stopSession(target, reason, isActive = { _activeMode.value == ActiveRecitationMode.PRACTICE }) {
            stopPracticeInternal(reason)
        }
    }

    /** Stops listening and clears the result: the sheet has closed. */
    fun closePractice(): Job {
        val target = stopTarget()
        return scope.launch {
            stopPractice(HifzStopReason.USER, target)
            if (startCount == target.run) _practiceState.value = PracticeUiState()
        }
    }

    /** What a stop means at the moment it is asked for; a start asked for later is left alone. */
    private class StopTarget(val run: Long, val boot: Job?, val bootingMode: ActiveRecitationMode)

    private fun stopTarget() = StopTarget(startCount, bootJob, bootingMode)

    private suspend fun cancelBoot(target: StopTarget, mode: ActiveRecitationMode) {
        val boot = target.boot ?: return
        if (target.bootingMode != mode || !boot.isActive || boot === currentCoroutineContext()[Job]) return
        if (startCount == target.run) resetLoadingState(mode)
        boot.cancelAndJoin()
        if (startCount == target.run) resetLoadingState(mode)
    }

    /**
     * Ends the session [target] names, waiting out a stop already in progress. A stop always runs to its
     * end, also when the timer that asked for it is cancelled by it.
     */
    private suspend fun stopSession(
        target: StopTarget,
        reason: HifzStopReason,
        isActive: () -> Boolean,
        stop: suspend () -> Unit,
    ) = sessionMutex.withLock {
        if (activeRun > target.run) return@withLock
        if (!isActive()) {
            if (_activeMode.value == ActiveRecitationMode.NONE && bootingMode == ActiveRecitationMode.NONE) {
                releaseMicExclusion(superseded = reason == HifzStopReason.SUPERSEDED)
            }
            return@withLock
        }
        stoppingSession.set(true)
        try {
            withContext(NonCancellable) { stop() }
        } finally {
            stoppingSession.set(false)
        }
    }

    // ── App / Mushaf Lifecycle & Memory Pressure ──────────────────────────────

    // @ai-start
    /** Rust asks for the session to end because other audio starts; [reason] is what the take reports. */
    internal fun stopForOtherAudio(reason: String) {
        if (_activeMode.value == ActiveRecitationMode.FOLLOW_ALONG) coordinatorStopReason = reason
        stopActiveSessionForSystemReason(HifzStopReason.SUPERSEDED)
    }
    // @ai-end

    fun handleMemoryPressure() {
        if (_activeMode.value == ActiveRecitationMode.NONE && bootingMode == ActiveRecitationMode.NONE) {
            inference.handleMemoryPressure()
        }
    }

    /** Leaving the mushaf ends its take and lets the model go soon after, unless the reader comes back. */
    fun handleDidLeaveMushaf() {
        if (isRunningOrStarting(ActiveRecitationMode.FOLLOW_ALONG)) {
            val target = stopTarget()
            scope.launch {
                stopFollowAlong(HifzStopReason.MUSHAF_CLOSED, target)
                if (startCount == target.run) {
                    inference.scheduleIdleUnload(RecitationInferenceBackend.LEAVE_MUSHAF_UNLOAD_MS)
                }
            }
        } else if (_activeMode.value == ActiveRecitationMode.NONE && bootingMode == ActiveRecitationMode.NONE) {
            inference.scheduleIdleUnload(RecitationInferenceBackend.LEAVE_MUSHAF_UNLOAD_MS)
        }
    }

    /** Ends any session and lets the models go, so that their files can be deleted. */
    suspend fun releaseModels() {
        stopRecitationAndAwait(HifzStopReason.MODEL_REMOVED)
        stopWhichAyahAndAwait(HifzStopReason.MODEL_REMOVED)
        stopPracticeAndAwait(HifzStopReason.MODEL_REMOVED)
        inference.handleMemoryPressure()
        referencesLoaded.set(false)
    }

    fun handleDidEnterMushaf() {
        if (inference.isTilawaLoaded || inference.isJudgeLoaded) {
            inference.scheduleIdleUnload(RecitationInferenceBackend.DEFAULT_IDLE_UNLOAD_MS)
        }
    }

    fun handleAppBackgrounded() {
        stopActiveSessionForSystemReason(HifzStopReason.BACKGROUND)
    }

    /** Direct packed-LE PCM injection hook for deterministic unit / host-JNI tests. */
    internal fun processPcmFrameLeForTest(pcmI16Le: ByteArray) {
        handlePcmFrameLe(pcmI16Le, useJudge = _uiState.value.isJudgeEnabled)
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        unregisterTransitionListener?.invoke()
        unregisterTransitionListener = null
        focusEventsJob?.cancel()
        focusEventsJob = null
        bootJob?.cancel()
        watchdogJob?.cancel()
        timeoutJob?.cancel()
        practiceGraceJob?.cancel()
        practicePlacementJob?.cancel()
        audioCapture.close()
        secondLookQueue.deactivate()
        pipelineJob?.cancel()
        judgeJob?.cancel()
        pcmChannel.close()
        judgeWakeSignal.close()
        _activeMode.value = ActiveRecitationMode.NONE
        isInterrupted.set(false)
        releaseMicExclusion(superseded = false)
        inference.close()
        scope.cancel()
    }

    // ── Session Boot Internals ────────────────────────────────────────────────

    /**
     * Ends a start when audio was begun while its models downloaded: the reader chose to listen
     * (`AudioCoordinator.ts`).
     */
    private suspend fun giveWayToPlayback(wasPlaying: Boolean) {
        if (wasPlaying || !isAudioPlaying()) return
        stopActiveSessionForSystemReason(HifzStopReason.SUPERSEDED)
        awaitCancellation()
    }

    private suspend fun bootFollowAlongSession() {
        clearDismissals()
        peekedThrough = null
        pendingPageTurn = null
        // The marks and results of the take before stay until this point.
        _uiState.update {
            it.copy(
                words = emptyList(),
                revealedThrough = null,
                activeMarks = emptyList(),
                summary = HifzSessionSummary(),
                lastTakeId = null,
                isLocked = false,
                currentWord = null,
                recitedAyat = emptyList(),
                shownFlags = emptyList(),
                isHeld = false,
            )
        }

        var resumePlayback: (() -> Unit)? = null
        var errorStage = "model_load" // @ai
        try {
            val wasPlaying = isAudioPlaying()
            val paths = readyPaths(needsJudge = true) { progress ->
                _uiState.update { it.copy(phase = HifzRecitationPhase.DOWNLOADING, downloadProgress = progress) }
            }
            if (paths == null) {
                trackFollowError("download", downloadError) // @ai
                failFollowAlong(DOWNLOAD_FAILED, RecitationErrorCode.DOWNLOAD)
                return
            }
            _uiState.update { it.copy(phase = HifzRecitationPhase.LOADING_ENGINE) }
            giveWayToPlayback(wasPlaying)
            // Bayaan's own audio stops before the models load, which takes a second or two.
            resumePlayback = playbackToResume?.invoke()
            acquireMicExclusion()
            val wantsChecking = _uiState.value.checkMistakesEnabled
            val modelWasLoaded = inference.isTilawaLoaded // @ai
            val loaded = ensureModelsLoaded(paths, loadJudge = wantsChecking)
            if (!loaded) {
                releaseMicExclusion(superseded = false)
                trackFollowError("model_load", ENGINE_LOAD_FAILED) // @ai
                failFollowAlong(ENGINE_LOAD_FAILED)
                resumePlayback?.invoke()
                return
            }

            // Without the second model most marks would be false, so the take follows without checking.
            val useJudge = wantsChecking && paths.isJudgeReady() && inference.isJudgeLoaded
            checkMistakesForTake = useJudge
            val hideText = _uiState.value.hideText
            currentCoroutineContext().ensureActive()
            errorStage = "mic" // @ai
            currentPage?.let { page -> runCatchingNonCancellation { engine.setCurrentMushafPage(page) } }
            val pageWords = activePassage
            val initialWords = engine.startFreeFollowSessionV1(
                pageWords = pageWords,
                hint = pageWords.firstOrNull()?.let { HifzVerseRef(it.surah, it.ayah) },
                hideText = hideText,
                enableSecondLook = useJudge,
                checkMistakes = useJudge,
            )
            engineSession = ActiveRecitationMode.FOLLOW_ALONG
            recorder.start(hidden = hideText)
            dismissedFlagKeys = runCatchingNonCancellation { recitationLog?.listDismissedRecitationFlags() }
                .orEmpty().toSet()
            applyWordUpdates(initialWords)
            drainPcmChannel()

            sessionMonotonicStartMs = monotonicNowMs()
            sessionWallStartMs = wallClockNowMs()
            isHeld = false
            isInterrupted.set(false)
            // @ai-start
            feedStats.reset()
            coordinatorStopReason = null
            takeAnalytics = null
            // @ai-end
            _activeMode.value = ActiveRecitationMode.FOLLOW_ALONG
            if (useJudge) {
                secondLookQueue.activate()
            } else {
                secondLookQueue.deactivate()
            }

            when (val captureResult = startCaptureForActiveMode()) {
                AudioCaptureStartResult.Started -> {
                    currentCoroutineContext().ensureActive()
                    // @ai-start
                    // Before the workers start, so that the first audio finds it.
                    takeAnalytics = analytics()?.let { events ->
                        FollowTakeAnalytics(events, pageWords.firstOrNull()?.surah, sessionMonotonicStartMs)
                            .also { it.started(modelLoaded = modelWasLoaded) }
                    }
                    // @ai-end
                    startWorkers(useJudge)
                    startWatchdog()
                    val isLocked = runCatchingNonCancellation { engine.isFollowLocked() } == true
                    val revealed = shownRevealedThrough()
                    _uiState.update {
                        it.copy(
                            phase = HifzRecitationPhase.LISTENING,
                            lifecycleState = HifzLifecycleState.LISTENING,
                            isLocked = isLocked,
                            revealedThrough = revealed,
                            activeTakeChecksMistakes = useJudge,
                            isJudgeEnabled = useJudge,
                            isHeld = false,
                            waveformBars = FloatArray(HifzUiState.WAVEFORM_BAR_COUNT),
                        )
                    }
                }
                AudioCaptureStartResult.Unavailable -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    secondLookQueue.deactivate()
                    releaseMicExclusion(superseded = false)
                    _uiState.update {
                        it.copy(
                            phase = HifzRecitationPhase.UNAVAILABLE,
                            lifecycleState = HifzLifecycleState.IDLE,
                        )
                    }
                }
                AudioCaptureStartResult.PermissionDenied -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    secondLookQueue.deactivate()
                    releaseMicExclusion(superseded = false)
                    trackFollowError("permission", "denied") // @ai
                    failFollowAlong("Microphone permission was denied", RecitationErrorCode.PERMISSION)
                }
                is AudioCaptureStartResult.HardwareError -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    secondLookQueue.deactivate()
                    releaseMicExclusion(superseded = false)
                    trackFollowError("mic", captureResult.message) // @ai
                    failFollowAlong(captureResult.message)
                }
            }
        } catch (ce: CancellationException) {
            audioCapture.stop()
            secondLookQueue.deactivate()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = true)
            throw ce
        } catch (t: Throwable) {
            val hadStarted = _activeMode.value != ActiveRecitationMode.NONE
            audioCapture.stop()
            secondLookQueue.deactivate()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            trackFollowError(errorStage, t.message) // @ai
            failFollowAlong(t.message ?: "Recitation start failed")
            if (!hadStarted) resumePlayback?.invoke()
        }
    }

    private suspend fun bootIdentifySession(hint: HifzVerseRef?) {
        var resumePlayback: (() -> Unit)? = null
        try {
            val wasPlaying = isAudioPlaying()
            val paths = readyPaths(needsJudge = false) { progress ->
                _identifyState.update { it.copy(downloadProgress = progress) }
            }
            if (paths == null) {
                failIdentify("The recitation models did not download", RecitationErrorCode.DOWNLOAD)
                return
            }
            _identifyState.update { it.copy(downloadProgress = null) }
            giveWayToPlayback(wasPlaying)
            resumePlayback = playbackToResume?.invoke()
            acquireMicExclusion()
            val modelWasLoaded = inference.isTilawaLoaded // @ai
            if (!ensureModelsLoaded(paths, loadJudge = false)) {
                releaseMicExclusion(superseded = false)
                failIdentify("Failed to initialize offline recitation engine", RecitationErrorCode.OTHER)
                resumePlayback?.invoke()
                return
            }

            currentCoroutineContext().ensureActive()
            engine.startIdentifySession(
                IdentifyConfig(
                    hintSurah = hint?.surah,
                    hintAyah = hint?.ayah,
                    // startIdentifyTimeout() ends the search: it starts over after an interruption, which
                    // the engine's own clock does not.
                    timeoutMs = Long.MAX_VALUE,
                    engineVersion = TilawaEngineVersion.V1,
                ),
            )
            engineSession = ActiveRecitationMode.IDENTIFY
            drainPcmChannel()

            sessionMonotonicStartMs = monotonicNowMs()
            sessionWallStartMs = wallClockNowMs()
            isInterrupted.set(false)
            _activeMode.value = ActiveRecitationMode.IDENTIFY

            when (val captureResult = startCaptureForActiveMode()) {
                AudioCaptureStartResult.Started -> {
                    currentCoroutineContext().ensureActive()
                    // @ai-start
                    identifyAnalytics = analytics()?.let { events ->
                        IdentifyRunAnalytics(events, monotonicNowMs()).also { it.started(modelWasLoaded) }
                    }
                    // @ai-end
                    startWorkers(useJudge = false)
                    startIdentifyTimeout()
                    startWatchdog()
                    _identifyState.update {
                        it.copy(
                            status = IdentifyStatus.LISTENING,
                            isListening = true,
                            isLoading = false,
                            errorMessage = null,
                        )
                    }
                }
                AudioCaptureStartResult.Unavailable -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    _identifyState.update {
                        it.copy(status = IdentifyStatus.STOPPED, isListening = false, isLoading = false)
                    }
                }
                AudioCaptureStartResult.PermissionDenied -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    failIdentify("Microphone permission was denied", RecitationErrorCode.PERMISSION)
                }
                is AudioCaptureStartResult.HardwareError -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    failIdentify(captureResult.message, RecitationErrorCode.OTHER)
                }
            }
        } catch (ce: CancellationException) {
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = true)
            throw ce
        } catch (t: Throwable) {
            val hadStarted = _activeMode.value != ActiveRecitationMode.NONE
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            failIdentify(t.message ?: "Identify start failed", RecitationErrorCode.OTHER)
            if (!hadStarted) resumePlayback?.invoke()
        }
    }

    private suspend fun bootPracticeSession(
        target: PracticeTarget,
        passageWords: List<HifzPassageWord>,
        isRetry: Boolean,
    ) {
        val continuesSession = isRetry && engineSession == ActiveRecitationMode.PRACTICE
        if (_activeMode.value == ActiveRecitationMode.PRACTICE) {
            audioCapture.stop()
            pipelineJob?.cancel()
            pipelineJob?.join()
            pipelineJob = null
            _activeMode.value = ActiveRecitationMode.NONE
        } else if (isRetry) {
            stopActiveMode()
        }
        practiceGraceJob?.cancel()
        practiceGraceJob = null
        practicePlacementJob?.cancel()
        practicePlacementJob = null
        timeoutJob?.cancel()
        timeoutJob = null

        // The words, flags and cursor of an earlier attempt or target must not show in this one.
        _practiceState.update {
            PracticeUiState(target = target, isLoading = true, attempt = if (continuesSession) it.attempt else 1)
        }

        var resumePlayback: (() -> Unit)? = null
        try {
            val wasPlaying = isAudioPlaying()
            val paths = readyPaths(needsJudge = false, reportsDownload = false) { progress -> // @ai
                _practiceState.update { it.copy(downloadProgress = progress) }
            }
            if (paths == null) {
                failPractice("The recitation models did not download", RecitationErrorCode.DOWNLOAD)
                return
            }
            _practiceState.update { it.copy(downloadProgress = null) }
            giveWayToPlayback(wasPlaying)
            resumePlayback = playbackToResume?.invoke()
            acquireMicExclusion()
            if (!ensureModelsLoaded(paths, loadJudge = false)) {
                releaseMicExclusion(superseded = false)
                failPractice("Failed to initialize offline recitation engine", RecitationErrorCode.OTHER)
                resumePlayback?.invoke()
                return
            }

            val dismissedKeys = runCatchingNonCancellation {
                recitationLog?.listDismissedRecitationFlags().orEmpty()
            }.orEmpty()
            val placementTimeoutMs = if (target.timeoutMs <= 0L) PRACTICE_TIMEOUT_MS else target.timeoutMs
            val enrichedTarget = target.copy(
                // startPracticePlacementTimer() ends it: it starts over after an interruption, which the
                // engine's own clock does not.
                timeoutMs = Long.MAX_VALUE,
                dismissedFlagKeys = (target.dismissedFlagKeys + dismissedKeys).distinct(),
            )

            currentCoroutineContext().ensureActive()
            val words = if (continuesSession) {
                engine.practiceRetryAttempt()
            } else {
                engine.startPracticeSession(enrichedTarget, passageWords)
            }
            engineSession = ActiveRecitationMode.PRACTICE
            val attempt = engine.practiceAttempt().coerceAtLeast(1)
            recorder.start(hidden = true)
            recorder.onPassage(words)
            isPracticePlaced = false
            drainPcmChannel()

            sessionMonotonicStartMs = monotonicNowMs()
            sessionWallStartMs = wallClockNowMs()
            isInterrupted.set(false)
            _activeMode.value = ActiveRecitationMode.PRACTICE

            when (val captureResult = startCaptureForActiveMode()) {
                AudioCaptureStartResult.Started -> {
                    currentCoroutineContext().ensureActive()
                    startWorkers(useJudge = false)
                    startPracticeMaxTimer()
                    startPracticePlacementTimer(placementTimeoutMs)
                    startWatchdog()
                    _practiceState.update {
                        it.copy(
                            target = enrichedTarget.copy(timeoutMs = placementTimeoutMs),
                            words = words,
                            attempt = attempt,
                            isListening = true,
                            isLoading = false,
                            isPaused = false,
                            errorMessage = null,
                        )
                    }
                }
                AudioCaptureStartResult.Unavailable -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    _practiceState.update {
                        it.copy(isListening = false, isLoading = false)
                    }
                }
                AudioCaptureStartResult.PermissionDenied -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    failPractice("Microphone permission was denied", RecitationErrorCode.PERMISSION)
                }
                is AudioCaptureStartResult.HardwareError -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    failPractice(captureResult.message, RecitationErrorCode.OTHER)
                }
            }
        } catch (ce: CancellationException) {
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = true)
            throw ce
        } catch (t: Throwable) {
            val hadStarted = _activeMode.value != ActiveRecitationMode.NONE
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            failPractice(t.message ?: "Practice start failed", RecitationErrorCode.OTHER)
            if (!hadStarted) resumePlayback?.invoke()
        }
    }

    // ── Session Stop Internals ────────────────────────────────────────────────

    /** Reads the audio recorded before the stop that still waits for the model, for at most a few seconds. */
    private suspend fun finishQueuedAudio(reason: HifzStopReason, useJudge: Boolean) {
        // Stops after the current frame, so that the rest is read here in order.
        pipelineJob?.cancel()
        pipelineJob?.join()
        pipelineJob = null
        if (reason.triggersSummary) {
            val deadline = monotonicNowMs() + FINISH_QUEUED_AUDIO_MS
            while (monotonicNowMs() < deadline) {
                val frame = pcmChannel.tryReceive().getOrNull() ?: break
                runCatchingNonCancellation { handlePcmFrameLe(frame, useJudge) }
            }
        }
        drainPcmChannel()
    }

    private suspend fun stopFollowAlongInternal(reason: HifzStopReason) {
        watchdogJob?.cancel()
        watchdogJob = null
        val wasListening = _activeMode.value == ActiveRecitationMode.FOLLOW_ALONG
        // @ai-start
        // Taken now: audio read after the stop sends no first lock, and the take ends at this moment.
        val take = takeAnalytics
        takeAnalytics = null
        val stopReason = coordinatorStopReason ?: reason.wireValue
        coordinatorStopReason = null
        val stoppedMs = monotonicNowMs()
        // @ai-end
        // Stop hardware capture synchronously FIRST before draining Rust state.
        audioCapture.stop()
        finishQueuedAudio(reason, useJudge = _uiState.value.isJudgeEnabled)
        pendingPageTurn = null
        _activeMode.value = ActiveRecitationMode.NONE
        isHeld = false
        isInterrupted.set(false)

        val shouldSettleJudges = wasListening &&
            checkMistakesForTake &&
            reason.triggersSummary &&
            _uiState.value.isJudgeEnabled

        var finalDiff: HifzStepDiffLe? = null
        var pendingDiff: HifzStepDiffLe? = null
        var finalMarks: List<HifzWordMark> = emptyList()
        var finalDismissed: List<HifzMistakeEntry> = emptyList()
        var finalStats = HifzJudgeStats()
        var finalTakeWords = emptyList<HifzWordState>()

        if (wasListening && engine.isLoaded) {
            // A stop without a summary settles nothing (`beforeStop`): a flush would judge the half
            // said word, so only the marks already waiting for their check show.
            val settles = reason.triggersSummary
            // 1. Drain trailing padded Tilawa windows (~320-450 ms) before finishSessionLe().
            val tailDiff = runCatchingNonCancellation {
                val tail = if (settles) engine.drainTailWindows() else null
                if (tail != null && tail.windowCount > 0 && inference.isTilawaLoaded) {
                    val out = inference.inferTilawaLe(tail.fbankWindowsF32Le, tail.windowCount)
                    if (out != null && out.frames > 0 && out.logitsF32Le.isNotEmpty()) {
                        engine.feedCtcLogitsLeAt(
                            logitsF32Le = out.logitsF32Le,
                            frames = out.frames,
                            vocab = out.vocab,
                            nowMs = elapsedSessionMs(),
                        )
                    } else {
                        null
                    }
                } else {
                    null
                }
            }

            if (tailDiff != null) {
                applyStepDiff(tailDiff)
            }

            // 2. Finalize aligner session so trailing final-word judge requests are emitted.
            finalDiff = if (settles) runCatchingNonCancellation { engine.finishSessionLe() } else null
            if (finalDiff != null) {
                applyStepDiff(finalDiff)
            }

            // 3. Settle pending + final-word 2-pass secondLook checks up to V1_SETTLE_CHECKS_MS.
            if (shouldSettleJudges) {
                val stopRequests = tailDiff?.judgeRequests.orEmpty() + finalDiff?.judgeRequests.orEmpty()
                for (req in stopRequests) {
                    enqueueJudgeRequest(req, useJudge = true)
                }
                val settleDeadline = monotonicNowMs() + V1_SETTLE_CHECKS_MS
                while (monotonicNowMs() < settleDeadline) {
                    val pendingCount = runCatchingNonCancellation { engine.judgeStats().pendingCount } ?: 0
                    if (secondLookQueue.isIdle && pendingCount == 0) break
                    delay(25L)
                }
            }

            // 4. Deactivate queue, join judge worker, and fail-open any remaining held checks.
            secondLookQueue.deactivate()
            judgeJob?.cancel()
            judgeJob?.join()
            judgeJob = null

            pendingDiff = runCatchingNonCancellation { engine.failOpenAllPendingJudgesLe() }
            finalMarks = runCatchingNonCancellation { engine.activeMarks() }.orEmpty()
            finalDismissed = runCatchingNonCancellation { engine.dismissedMistakes() }.orEmpty()
            finalStats = runCatchingNonCancellation { engine.judgeStats() } ?: HifzJudgeStats()
            if (checkMistakesForTake) finalTakeWords = runCatchingNonCancellation { engine.takeWordStates() }.orEmpty()
        } else {
            secondLookQueue.deactivate()
            judgeJob?.cancel()
            judgeJob?.join()
            judgeJob = null
        }

        // Lock Hierarchy Rule 7: release mic exclusion strictly AFTER FfiHifzEngine calls complete!
        releaseMicExclusion(superseded = reason == HifzStopReason.SUPERSEDED)

        if (pendingDiff != null) {
            applyStepDiff(pendingDiff)
        }
        if (finalTakeWords.isNotEmpty()) recorder.settle(finalTakeWords, hidden = _uiState.value.hideText)
        val authoritativeSummary = pendingDiff?.summary?.takeIf { it.totalWords > 0 }
            ?: finalDiff?.summary
            ?: _uiState.value.summary
        val undismissedMarks = if (checkMistakesForTake) filterDismissedMarks(finalMarks) else emptyList()
        val skippedAyat = skippedAyatOf(undismissedMarks)
        val visibleMarks = undismissedMarks.filterNot { it.isOfSkippedAyah(skippedAyat) }
        val outsideEngine = synchronized(dismissedMarkIds) { dismissedOutsideEngine.values.toList() }
        val shownFlags = shownFlagsOf(skippedAyat)
        val recitedAyat = recorder.recitedAyat

        val takeId = if (wasListening) {
            persistFollowAlongTakeIfNeeded(
                marks = visibleMarks,
                skippedAyat = skippedAyat,
                dismissedEntries = if (checkMistakesForTake) finalDismissed + outsideEngine else emptyList(),
                reason = reason,
            )
        } else {
            null
        }

        _uiState.update {
            it.copy(
                phase = if (wasListening) HifzRecitationPhase.COMPLETED else HifzRecitationPhase.IDLE,
                lifecycleState = HifzLifecycleState.IDLE,
                summary = authoritativeSummary,
                activeMarks = visibleMarks,
                judgeStats = finalStats,
                lastTakeId = if (wasListening) takeId else it.lastTakeId,
                recitedAyat = recitedAyat,
                shownFlags = shownFlags,
                errorCode = if (wasListening) reason.errorCode() else it.errorCode,
                isSpeechActive = false,
                micLevel = 0f,
                isHeld = false,
                waveformBars = FloatArray(HifzUiState.WAVEFORM_BAR_COUNT),
                showSummarySheet = wasListening && checkMistakesForTake && reason.triggersSummary &&
                    (recitedAyat.isNotEmpty() || visibleMarks.isNotEmpty() || shownFlags.isNotEmpty()),
            )
        }
        take?.stopped(stopReason, recitedAyat.size, feedStats, modelsLoadMs, stoppedMs) // @ai
    }

    /** Stops the reader did not ask for, which the UI explains (`STOP_ERRORS`). */
    private fun HifzStopReason.errorCode(): RecitationErrorCode? = when (this) {
        HifzStopReason.MIC_SILENT -> RecitationErrorCode.MIC
        HifzStopReason.INTERRUPTION -> RecitationErrorCode.INTERRUPTED
        else -> null
    }

    private suspend fun stopIdentifyInternal(reason: HifzStopReason) {
        watchdogJob?.cancel()
        watchdogJob = null
        timeoutJob?.cancel()
        timeoutJob = null
        // @ai-start
        val run = identifyAnalytics
        identifyAnalytics = null
        val stoppedMs = monotonicNowMs()
        // @ai-end
        audioCapture.stop()
        finishQueuedAudio(reason, useJudge = false)
        _activeMode.value = ActiveRecitationMode.NONE
        isInterrupted.set(false)

        val summary = if (engine.isLoaded) {
            runCatchingNonCancellation {
                val tail = engine.identifyDrainTailWindows()
                if (tail.windowCount > 0 && inference.isTilawaLoaded) {
                    val out = inference.inferTilawaLe(tail.fbankWindowsF32Le, tail.windowCount)
                    if (out != null && out.frames > 0 && out.logitsF32Le.isNotEmpty()) {
                        engine.identifyFeedCtcLogitsLe(out.logitsF32Le, out.frames, out.vocab)
                    }
                }
                engine.finishIdentifySession()
            }
        } else {
            null
        }

        // Lock Hierarchy Rule 7: release mic exclusion strictly AFTER FfiHifzEngine calls complete!
        releaseMicExclusion(superseded = reason == HifzStopReason.SUPERSEDED)

        _identifyState.update { state ->
            val found = state.matched ?: summary?.matched ?: summary?.current
            state.copy(
                status = when {
                    found != null -> IdentifyStatus.FOUND
                    reason == HifzStopReason.NOT_FOUND -> IdentifyStatus.NOT_FOUND
                    else -> IdentifyStatus.STOPPED
                },
                isListening = false,
                isLoading = false,
                isPaused = false,
                matched = found,
                current = summary?.current ?: state.current ?: found,
                twins = if (summary?.current != null) summary.twins else state.twins,
                candidates = summary?.candidates ?: state.candidates,
                summary = summary,
                errorCode = if (found == null) reason.errorCode() else null,
            )
        }
        run?.ended(reason, stoppedMs) // @ai
    }

    private suspend fun stopPracticeInternal(reason: HifzStopReason) {
        watchdogJob?.cancel()
        watchdogJob = null
        practiceGraceJob?.cancel()
        practiceGraceJob = null
        practicePlacementJob?.cancel()
        practicePlacementJob = null
        timeoutJob?.cancel()
        timeoutJob = null
        audioCapture.stop()
        finishQueuedAudio(reason, useJudge = false)
        // A frame read just now may have started the grace timer again.
        practiceGraceJob?.cancel()
        practiceGraceJob = null
        _activeMode.value = ActiveRecitationMode.NONE
        isInterrupted.set(false)

        val summary = if (engine.isLoaded) {
            runCatchingNonCancellation {
                val tail = engine.practiceDrainTailWindows()
                if (tail.windowCount > 0 && inference.isTilawaLoaded) {
                    val out = inference.inferTilawaLe(tail.fbankWindowsF32Le, tail.windowCount)
                    if (out != null && out.frames > 0 && out.logitsF32Le.isNotEmpty()) {
                        engine.practiceFeedCtcLogitsLe(out.logitsF32Le, out.frames, out.vocab)
                    }
                }
                engine.finishPracticeSession()
            }
        } else {
            null
        }

        // Lock Hierarchy Rule 7: release mic exclusion strictly AFTER FfiHifzEngine calls complete!
        releaseMicExclusion(superseded = reason == HifzStopReason.SUPERSEDED)

        _practiceState.update { state ->
            state.copy(
                isListening = false,
                isLoading = false,
                isPaused = false,
                attempt = summary?.attempt?.coerceAtLeast(1) ?: state.attempt,
                flags = summary?.flags ?: state.flags,
                summary = summary,
            )
        }

        if (summary != null && (summary.recited.isNotEmpty() || summary.flags.isNotEmpty())) {
            persistPracticeTakeIfNeeded(summary, reason)
        }
    }

    private suspend fun stopActiveMode() {
        when (_activeMode.value) {
            ActiveRecitationMode.FOLLOW_ALONG -> stopRecitationAndAwait(HifzStopReason.SUPERSEDED)
            ActiveRecitationMode.IDENTIFY -> stopWhichAyahAndAwait(HifzStopReason.SUPERSEDED)
            ActiveRecitationMode.PRACTICE -> stopPracticeAndAwait(HifzStopReason.SUPERSEDED)
            ActiveRecitationMode.NONE -> Unit
        }
    }

    /** Also ends a session that is still starting, so that the microphone never opens later. */
    private fun stopActiveSessionForSystemReason(reason: HifzStopReason) {
        for (mode in setOf(bootingMode, _activeMode.value)) {
            when (mode) {
                ActiveRecitationMode.FOLLOW_ALONG -> stopRecitation(reason)
                ActiveRecitationMode.IDENTIFY -> stopWhichAyah(reason)
                ActiveRecitationMode.PRACTICE -> stopPractice(reason)
                ActiveRecitationMode.NONE -> Unit
            }
        }
    }

    // ── Workers & Packed-LE Audio/Neural Pipeline ─────────────────────────────

    private fun startCaptureForActiveMode(): AudioCaptureStartResult =
        audioCapture.start(
            onFrameLe = { pcmLe ->
                if (!isInterrupted.get() && _activeMode.value != ActiveRecitationMode.NONE) {
                    pcmChannel.trySend(pcmLe)
                }
            },
            onError = { msg -> handleCaptureError(msg) },
            onEvent = { event -> handleCaptureEvent(event) },
        )

    private fun startWorkers(useJudge: Boolean) {
        pipelineJob?.cancel()
        judgeJob?.cancel()

        pipelineJob = scope.launch {
            for (pcmLe in pcmChannel) {
                handlePcmFrameLe(pcmLe, useJudge)
                // Receiving a queued frame does not notice that the session was stopped.
                ensureActive()
            }
        }

        if (useJudge) {
            judgeJob = scope.launch(judgeDispatcher) {
                for (signal in judgeWakeSignal) {
                    drainJudgeQueue()
                }
            }
        }
    }

    /** The follower, loaded again if it was let go while the session was held or silent. */
    private fun isTilawaReady(): Boolean {
        if (inference.isTilawaLoaded) return true
        val path = activeTilawaModelPath ?: return false
        return inference.isAvailable &&
            runCatchingNonCancellation { inference.loadTilawa(path, inferenceConfig) } == true
    }

    private fun handlePcmFrameLe(pcmI16Le: ByteArray, useJudge: Boolean) {
        val mode = _activeMode.value
        if (mode == ActiveRecitationMode.NONE || isHeld || isInterrupted.get() || pcmI16Le.isEmpty()) return
        val nowMs = elapsedSessionMs()

        when (mode) {
            ActiveRecitationMode.FOLLOW_ALONG -> {
                val feedStartNs = System.nanoTime() // @ai
                val pcmStep = engine.feedPcmChunkLeAt(pcmI16Le, nowMs)
                var diff: HifzStepDiffLe? = null
                var autoTurn: HifzAutoPageTurn? = null

                if (pcmStep.windowCount > 0 && isTilawaReady()) {
                    val out = inference.inferTilawaLe(
                        fbankWindowsF32Le = pcmStep.fbankWindowsF32Le,
                        windowCount = pcmStep.windowCount,
                    )
                    if (out != null && out.frames > 0 && out.logitsF32Le.isNotEmpty()) {
                        diff = engine.feedCtcLogitsLeAt(
                            logitsF32Le = out.logitsF32Le,
                            frames = out.frames,
                            vocab = out.vocab,
                            nowMs = elapsedSessionMs(),
                        )
                        autoTurn = engine.checkAutoPageTurn(activeScript)
                    }
                }
                feedStats.fed(pcmI16Le.size, (System.nanoTime() - feedStartNs) / 1_000_000.0) // @ai

                val judgeRequests = pcmStep.judgeRequests + diff?.judgeRequests.orEmpty()
                for (req in judgeRequests) {
                    enqueueJudgeRequest(req, useJudge)
                }

                applyWordUpdates(pcmStep.wordUpdates)
                val isLocked = engine.isFollowLocked()
                val revealed = shownRevealedThrough()
                val (marks, flags) = currentMarksAndFlags()
                val stats = engine.judgeStats()

                _uiState.update { state ->
                    val nextBars = FloatArray(HifzUiState.WAVEFORM_BAR_COUNT)
                    val prev = state.waveformBars
                    if (prev.size == nextBars.size) {
                        prev.copyInto(nextBars, destinationOffset = 0, startIndex = 1, endIndex = prev.size)
                    }
                    nextBars[nextBars.lastIndex] = pcmStep.level.coerceIn(0f, 1f)
                    state.copy(
                        isSpeechActive = pcmStep.isSpeech,
                        micLevel = pcmStep.level,
                        waveformBars = nextBars,
                        isLocked = isLocked,
                        revealedThrough = revealed,
                        activeMarks = marks,
                        shownFlags = flags,
                        judgeStats = stats,
                    )
                }
                if (diff != null) {
                    applyStepDiff(diff)
                }
                if (isLocked) trackFirstLock() // @ai
                signalNewMistakes(marks)
                if (!stoppingSession.get()) {
                    if (autoTurn != null) onAutoTurn(autoTurn)
                    releasePendingPageTurn()
                }
            }

            ActiveRecitationMode.IDENTIFY -> {
                val step = engine.identifyFeedPcmChunkLeAt(pcmI16Le, nowMs)
                if (step.windowCount <= 0 || !isTilawaReady()) return
                val out = inference.inferTilawaLe(step.fbankWindowsF32Le, step.windowCount) ?: return
                if (out.frames <= 0 || out.logitsF32Le.isEmpty()) return
                val update = engine.identifyFeedCtcLogitsLe(out.logitsF32Le, out.frames, out.vocab)
                applyIdentifyUpdate(update)
            }

            ActiveRecitationMode.PRACTICE -> {
                val step = engine.practiceFeedPcmChunkLeAt(pcmI16Le, nowMs)
                // Words settled by a pause come with the audio, not with the model's answer.
                if (step.wordUpdates.isNotEmpty()) applyPracticeWords(step.wordUpdates)
                if (step.windowCount > 0 && isTilawaReady()) {
                    val out = inference.inferTilawaLe(step.fbankWindowsF32Le, step.windowCount)
                    if (out != null && out.frames > 0 && out.logitsF32Le.isNotEmpty()) {
                        applyPracticeUpdate(
                            engine.practiceFeedCtcLogitsLe(out.logitsF32Le, out.frames, out.vocab),
                        )
                    }
                } else if (step.windowCount == 0) {
                    // A pause can settle the last word wrong, and only this answer says that the take is over.
                    val update = engine.practiceFeedCtcLogitsLe(ByteArray(0), 0, TilawaTensorSpec.TILAWA_VOCAB_SIZE)
                    if (update.completedGraceStarted || update.shouldStopReason != null) applyPracticeUpdate(update)
                }
                // Silence decodes no window, so the reason to stop also comes with the audio.
                step.shouldStopReason?.let(::stopPracticeAsAsked)
            }

            ActiveRecitationMode.NONE -> Unit
        }
    }

    // @ai-start
    /** The reader's place once found: the word the cursor is on, as React Native's first `word_progress`. */
    private fun trackFirstLock() {
        val take = takeAnalytics ?: return
        val words = _uiState.value.words
        val at = words.firstOrNull { it.status == HifzWordStatus.CURRENT } ?: words.firstOrNull() ?: return
        take.locked(at.surah, at.ayah, monotonicNowMs())
    }

    private fun trackFollowError(stage: String, message: String?) {
        analytics()?.recitationTrackingError(stage, analyticsErrorText(message))
    }
    // @ai-end

    /**
     * Turns the page the reader recited on to. With the text hidden the next page waits for its first
     * word to be said, so that it is not given away (`useMushafAutoPageTurn.ts`).
     */
    private fun onAutoTurn(turn: HifzAutoPageTurn) {
        if (_uiState.value.hideText && turn.toPage == turn.fromPage + 1) {
            pendingPageTurn = turn
        } else {
            pendingPageTurn = null
            turnPage(turn)
        }
    }

    private fun releasePendingPageTurn() {
        val turn = pendingPageTurn ?: return
        val word = recorder.currentWord
        val isThere = word != null &&
            word.surah == turn.surah &&
            (word.ayah > turn.ayah || (word.ayah == turn.ayah && word.word >= turn.wordInAyah))
        if (!_uiState.value.hideText || isThere) {
            pendingPageTurn = null
            turnPage(turn)
        }
    }

    private fun turnPage(turn: HifzAutoPageTurn) {
        currentPage = turn.toPage
        _pageTurns.tryEmit(turn)
        onAutoPageTurn?.invoke(turn)
    }

    private fun enqueueJudgeRequest(request: HifzJudgeRequestLe, useJudge: Boolean) {
        if (!useJudge) {
            val diff = engine.judgeFailOpenForCheckLe(request.wordIndex, request.checkId, request.isAdded)
            applyStepDiff(diff)
            return
        }
        val dropped = secondLookQueue.enqueue(request)
        if (dropped != null) {
            val diff = engine.judgeFailOpenForCheckLe(dropped.wordIndex, dropped.checkId, dropped.isAdded)
            applyStepDiff(diff)
            return
        }
        judgeWakeSignal.trySend(Unit)
    }

    private suspend fun drainJudgeQueue() {
        while (scope.isActive) {
            val req = secondLookQueue.pollNext() ?: break
            try {
                if (!inference.isJudgeLoaded && inference.isAvailable) {
                    activeJudgeModelPath?.let { path ->
                        runCatchingNonCancellation { inference.loadJudge(path, inferenceConfig) }
                    }
                }
                val timeoutMs = req.timeoutMs.coerceAtLeast(100L)
                val startedAtMs = monotonicNowMs()
                val logits = if (inference.isJudgeLoaded) {
                    runCatchingNonCancellation {
                        val inferred = inference.inferJudgeLe(req.fbankF32Le, req.fbankFrames)
                        if (monotonicNowMs() - startedAtMs > timeoutMs) null else inferred
                    }
                } else {
                    null
                }

                val diff = runCatchingNonCancellation {
                    if (!inference.isJudgeLoaded) {
                        // No second model, no check: like a take without it, the word shows no mark.
                        engine.dismissMistakeWithKind(req.wordIndex, req.isAdded)
                    } else if (logits != null && logits.frames > 0 && logits.logProbsF32Le.isNotEmpty()) {
                        if (req.pass == HifzJudgePass.PADDED_WORD) {
                            engine.submitPaddedJudgeLogitsForCheckLe(
                                wordIndex = req.wordIndex,
                                checkId = req.checkId,
                                logProbsF32Le = logits.logProbsF32Le,
                                frames = logits.frames,
                            )
                        } else {
                            val step = engine.submitJudgeLogitsStepForCheckLe(
                                wordIndex = req.wordIndex,
                                checkId = req.checkId,
                                isAdded = req.isAdded,
                                logProbsF32Le = logits.logProbsF32Le,
                                frames = logits.frames,
                                nowMs = elapsedSessionMs(),
                            )
                            val padded = step.paddedRequest
                            if (padded != null) {
                                enqueueJudgeRequest(padded, useJudge = true)
                            }
                            step.diff
                        }
                    } else {
                        engine.judgeFailOpenForCheckLe(req.wordIndex, req.checkId, req.isAdded)
                    }
                }

                if (diff != null) {
                    applyStepDiff(diff)
                    val (marks, flags) = currentMarksAndFlags()
                    val stats = runCatchingNonCancellation { engine.judgeStats() } ?: _uiState.value.judgeStats
                    _uiState.update { it.copy(activeMarks = marks, shownFlags = flags, judgeStats = stats) }
                    signalNewMistakes(marks)
                }
            } finally {
                secondLookQueue.markItemFinished()
            }
        }
    }

    // ── Model & Threshold Loading (Zero Reflection, Zero HTTP) ────────────────

    private suspend fun ensureModelsLoaded(
        paths: TilawaAssetPaths,
        loadJudge: Boolean,
    ): Boolean = withContext(computeDispatcher) {
        if (!engine.isLoaded || !referencesLoaded.get()) {
            if (!engine.loadReference(paths.referencePath)) {
                return@withContext false
            }
            paths.readBundledAlternativesJson()?.let { json ->
                runCatchingNonCancellation { engine.loadSecondLookAlternativesJson(json) }
            }
            val v1Const = paths.readBundledV1ConstantsJson()
            val followerConst = paths.readBundledFollowerConstantsJson()
            if (v1Const != null && followerConst != null) {
                runCatchingNonCancellation { engine.loadFollowerConstantsJson(v1Const, followerConst) }
            }
            referencesLoaded.set(true)
        }

        val judgePath = if (loadJudge && paths.isJudgeReady()) paths.secondLookModelPath else null
        activeJudgeModelPath = judgePath
        activeTilawaModelPath = paths.tilawaModelPath

        if (!inference.isAvailable) {
            return@withContext true
        }
        val loadStartMs = monotonicNowMs() // @ai
        val wasLoaded = inference.isTilawaLoaded // @ai

        // Load Tilawa & Judge concurrently under their strictly independent mutexes.
        val tilawaDeferred = async(computeDispatcher) {
            if (!inference.isTilawaLoaded) {
                inference.loadTilawa(paths.tilawaModelPath, inferenceConfig)
            } else {
                inference.resetTilawaStates()
                true
            }
        }
        val judgeDeferred = async(judgeDispatcher) {
            if (judgePath == null) {
                false
            } else if (inference.isJudgeLoaded) {
                true
            } else {
                inference.loadJudge(judgePath, inferenceConfig)
            }
        }

        val tilawaOk = tilawaDeferred.await()
        judgeDeferred.await()
        if (tilawaOk && !wasLoaded) modelsLoadMs = monotonicNowMs() - loadStartMs // @ai
        tilawaOk
    }

    // ── AudioFocus & Rust `setMicActive` Hygiene (Lock Hierarchy Rule 7) ──────

    private fun acquireMicExclusion() {
        if (audioFocusCoordinator == null && setMicActive == null) return
        if (!micExclusionHeld.compareAndSet(false, true)) return
        try {
            val transition = setMicActive?.invoke(true)
            if (transition != null) {
                audioFocusCoordinator?.applyTransition(transition)
            }
            if (audioFocusCoordinator != null &&
                audioFocusCoordinator.currentMode.value != AudioSessionMode.MIC_CAPTURE
            ) {
                audioFocusCoordinator.applyMode(AudioSessionMode.MIC_CAPTURE)
            }
        } catch (t: Throwable) {
            micExclusionHeld.set(false)
            throw t
        }
    }

    private fun releaseMicExclusion(superseded: Boolean) {
        if (!micExclusionHeld.compareAndSet(true, false)) return
        val shouldInvokeRust = !superseded ||
            audioFocusCoordinator == null ||
            audioFocusCoordinator.currentMode.value == AudioSessionMode.MIC_CAPTURE
        if (!shouldInvokeRust) return
        val transition = runCatchingNonCancellation { setMicActive?.invoke(false) }
        if (transition != null) {
            runCatchingNonCancellation { audioFocusCoordinator?.applyTransition(transition) }
        } else if (audioFocusCoordinator?.currentMode?.value == AudioSessionMode.MIC_CAPTURE) {
            runCatchingNonCancellation { audioFocusCoordinator?.abandonFocus() }
        }
    }

    // ── Watchdog, Timeouts & Interruptions ────────────────────────────────────

    /** Ends a session whose microphone went silent or whose interruption lasts, and any check left waiting. */
    private fun startWatchdog() {
        watchdogJob?.cancel()
        val mode = _activeMode.value
        watchdogJob = scope.launch {
            while (isActive) {
                delay(WATCHDOG_POLL_MS)
                if (_activeMode.value != mode || stoppingSession.get() || !engine.isLoaded) break
                // The model stays for the whole session, also through a long silence or hold.
                inference.scheduleIdleUnload(RecitationInferenceBackend.DEFAULT_IDLE_UNLOAD_MS)
                val nowMs = elapsedSessionMs()
                if (mode == ActiveRecitationMode.FOLLOW_ALONG) tickChecks(nowMs)
                val stopReason = runCatchingNonCancellation { engine.checkWatchdog(nowMs) }
                if (stopReason != null) {
                    stopActiveSessionForSystemReason(stopReason)
                    break
                }
            }
        }
    }

    private fun tickChecks(nowMs: Long) {
        val timeoutDiff = runCatchingNonCancellation { engine.tickJudgeTimeoutsLe(nowMs) } ?: return
        for (req in timeoutDiff.judgeRequests) {
            enqueueJudgeRequest(req, useJudge = _uiState.value.isJudgeEnabled)
        }
        if (timeoutDiff.wordUpdates.isEmpty() && timeoutDiff.newMistakes.isEmpty()) return
        applyStepDiff(timeoutDiff)
        val (marks, flags) = currentMarksAndFlags()
        _uiState.update { it.copy(activeMarks = marks, shownFlags = flags) }
        signalNewMistakes(marks)
    }

    // The timers only ask for the stop, which cancels them.
    private fun startIdentifyTimeout() {
        timeoutJob?.cancel()
        timeoutJob = scope.launch {
            delay(IDENTIFY_TIMEOUT_MS)
            if (_activeMode.value == ActiveRecitationMode.IDENTIFY && _identifyState.value.matched == null) {
                stopWhichAyah(HifzStopReason.NOT_FOUND)
            }
        }
    }

    /** Ends a practice take in which nothing was placed. */
    private fun startPracticePlacementTimer(timeoutMs: Long) {
        practicePlacementJob?.cancel()
        practicePlacementJob = scope.launch {
            delay(timeoutMs)
            if (_activeMode.value == ActiveRecitationMode.PRACTICE && !isPracticePlaced) {
                stopPractice(HifzStopReason.NOT_FOUND)
            }
        }
    }

    private fun startPracticeMaxTimer() {
        timeoutJob?.cancel()
        timeoutJob = scope.launch {
            delay(PRACTICE_MAX_MS)
            if (_activeMode.value == ActiveRecitationMode.PRACTICE) {
                stopPractice(HifzStopReason.COMPLETED)
            }
        }
    }

    private fun handleCaptureEvent(event: AudioCaptureEvent) {
        when (event) {
            AudioCaptureEvent.FocusLost -> handlePermanentFocusLoss()
            AudioCaptureEvent.FocusLostTransient -> handleTransientInterruptionBegan()
            AudioCaptureEvent.FocusGained -> handleTransientInterruptionEnded()
            is AudioCaptureEvent.StreamError -> handleCaptureError(event.message)
            AudioCaptureEvent.Stopped -> Unit
        }
    }

    /** A microphone that died ends the session like a silent one: what was heard is kept and saved. */
    private fun handleCaptureError(message: String) {
        when (_activeMode.value) {
            ActiveRecitationMode.FOLLOW_ALONG -> {
                _uiState.update { it.copy(errorMessage = message) }
                stopRecitation(HifzStopReason.MIC_SILENT)
            }
            ActiveRecitationMode.IDENTIFY -> stopWhichAyah(HifzStopReason.MIC_SILENT)
            ActiveRecitationMode.PRACTICE -> stopPractice(HifzStopReason.MIC_SILENT)
            ActiveRecitationMode.NONE ->
                if (bootingMode == ActiveRecitationMode.NONE) releaseMicExclusion(superseded = false)
        }
    }

    /**
     * Handles permanent Android audio focus loss (`AUDIOFOCUS_LOSS`):
     * immediately stops hardware capture & drains buffered PCM, notifies Rust lifecycle, and
     * stops the active session cleanly with [HifzStopReason.INTERRUPTION] (never stuck in `PAUSED`).
     */
    private fun handlePermanentFocusLoss() {
        if (stoppingSession.get()) return
        if (_activeMode.value == ActiveRecitationMode.NONE) {
            // A call while the models load: the microphone must not open under it.
            stopActiveSessionForSystemReason(HifzStopReason.INTERRUPTION)
            return
        }
        isInterrupted.set(true)
        audioCapture.stop()
        drainPcmChannel()
        if (engine.isLoaded) {
            val nowMs = elapsedSessionMs()
            runCatchingNonCancellation { engine.onInterruptionBegan(nowMs) }
            runCatchingNonCancellation { engine.onInterruptionEnded(nowMs, micResumed = false) }
        }
        stopActiveSessionForSystemReason(HifzStopReason.INTERRUPTION)
    }

    /**
     * Handles transient Android audio focus loss (`AUDIOFOCUS_LOSS_TRANSIENT`, e.g. incoming call):
     * immediately stops hardware capture, drops queued/in-flight PCM frames via [isInterrupted],
     * notifies Rust `onInterruptionBegan`, and moves UI to `PAUSED`.
     */
    private fun handleTransientInterruptionBegan() {
        val mode = _activeMode.value
        if (stoppingSession.get()) return
        if (mode == ActiveRecitationMode.NONE) {
            // A call while the models load: the microphone must not open under it.
            if (micExclusionHeld.get()) stopActiveSessionForSystemReason(HifzStopReason.INTERRUPTION)
            return
        }
        if (!isInterrupted.compareAndSet(false, true)) return
        audioCapture.stop()
        drainPcmChannel()
        if (engine.isLoaded) {
            runCatchingNonCancellation { engine.onInterruptionBegan(elapsedSessionMs()) }
        }
        when (mode) {
            ActiveRecitationMode.FOLLOW_ALONG -> _uiState.update {
                it.copy(
                    phase = HifzRecitationPhase.PAUSED,
                    lifecycleState = HifzLifecycleState.PAUSED,
                    isSpeechActive = false,
                    micLevel = 0f,
                )
            }
            ActiveRecitationMode.PRACTICE -> {
                practicePlacementJob?.cancel()
                _practiceState.update { it.copy(isPaused = true, isListening = false) }
            }
            ActiveRecitationMode.IDENTIFY -> {
                timeoutJob?.cancel()
                _identifyState.update { it.copy(isPaused = true, isListening = false) }
            }
            ActiveRecitationMode.NONE -> Unit
        }
    }

    /**
     * Handles Android audio focus regain (`AUDIOFOCUS_GAIN`) after a transient interruption:
     * attempts to restart capture, reports the real `micResumed` result to Rust `onInterruptionEnded`,
     * and either resumes `LISTENING` (or `HELD`) or stops cleanly with [HifzStopReason.INTERRUPTION].
     */
    private fun handleTransientInterruptionEnded() {
        val mode = _activeMode.value
        if (mode == ActiveRecitationMode.NONE || stoppingSession.get()) {
            isInterrupted.set(false)
            return
        }
        if (!isInterrupted.get() || !resumingFromInterruption.compareAndSet(false, true)) return
        try {
            // Keep `isInterrupted == true` until BOTH hardware capture restarts AND Rust's
            // `onInterruptionEnded` returns `null`, so zero PCM frames can race ahead of Rust's
            // lifecycle transition or leak if Rust returns a stop reason.
            val micResumed = if (!closed.get() && isRecitationAvailable() && audioCapture.hasPermission()) {
                startCaptureForActiveMode() == AudioCaptureStartResult.Started
            } else {
                false
            }
            if (!micResumed) {
                audioCapture.stop()
                drainPcmChannel()
            }

            val stopReason = if (engine.isLoaded) {
                runCatchingNonCancellation {
                    engine.onInterruptionEnded(elapsedSessionMs(), micResumed)
                }
            } else {
                null
            }
            if (stopReason != null || !micResumed) {
                audioCapture.stop()
                drainPcmChannel()
                stopActiveSessionForSystemReason(stopReason ?: HifzStopReason.INTERRUPTION)
                return
            }
            if (_activeMode.value == ActiveRecitationMode.NONE || stoppingSession.get() || closed.get()) {
                audioCapture.stop()
                drainPcmChannel()
                return
            }

            isInterrupted.set(false)

            when (_activeMode.value) {
                ActiveRecitationMode.FOLLOW_ALONG -> _uiState.update {
                    if (isHeld) {
                        it.copy(
                            phase = HifzRecitationPhase.PAUSED,
                            lifecycleState = HifzLifecycleState.HELD,
                        )
                    } else {
                        it.copy(
                            phase = HifzRecitationPhase.LISTENING,
                            lifecycleState = HifzLifecycleState.LISTENING,
                        )
                    }
                }
                ActiveRecitationMode.PRACTICE -> {
                    _practiceState.update { it.copy(isPaused = false, isListening = true) }
                    if (!isPracticePlaced) {
                        startPracticePlacementTimer(_practiceState.value.target?.timeoutMs ?: PRACTICE_TIMEOUT_MS)
                    }
                }
                ActiveRecitationMode.IDENTIFY -> {
                    _identifyState.update { it.copy(isPaused = false, isListening = true) }
                    if (_identifyState.value.matched == null) startIdentifyTimeout()
                }
                ActiveRecitationMode.NONE -> Unit
            }
        } finally {
            resumingFromInterruption.set(false)
        }
    }

    private inline fun <T> runCatchingNonCancellation(block: () -> T): T? =
        try {
            block()
        } catch (ce: CancellationException) {
            throw ce
        } catch (_: Throwable) {
            null
        }

    // ── State Projection & RecitationLog v4 Helpers ───────────────────────────

    /**
     * Brings the words up to date and records them. The engine numbers the words of the passage it is
     * locked onto; words of another place mean that passage has changed, and it is then read whole.
     */
    private fun applyWordUpdates(updates: List<HifzWordState>) {
        if (updates.isEmpty()) return
        synchronized(wordsLock) {
            val shown = _uiState.value.words
            val isOtherPassage = updates.any { update ->
                shown.getOrNull(update.index)?.let { it.isSamePlace(update) } != true
            }
            val words = if (isOtherPassage) {
                runCatchingNonCancellation { engine.snapshot() }.orEmpty().ifEmpty { updates }
            } else {
                mergeWordUpdates(shown, updates)
            }
            if (isOtherPassage) recorder.onPassage(words)
            recorder.onWords(if (isOtherPassage) words else updates, hidden = _uiState.value.hideText)
            val currentWord = recorder.currentWord
            val recitedAyat = recorder.recitedAyat
            _uiState.update { it.copy(words = words, currentWord = currentWord, recitedAyat = recitedAyat) }
        }
    }

    private fun HifzWordState.isSamePlace(other: HifzWordState): Boolean =
        surah == other.surah && ayah == other.ayah && wordInAyah == other.wordInAyah

    /** The marks as the page shows them now. */
    private fun currentMarksAndFlags(): Pair<List<HifzWordMark>, List<RecitationShownFlag>> {
        if (!checkMistakesForTake) return emptyList<HifzWordMark>() to emptyList()
        val marks = filterDismissedMarks(runCatchingNonCancellation { engine.activeMarks() }.orEmpty())
        val skippedAyat = skippedAyatOf(marks)
        if (skippedAyat.isEmpty()) return marks to emptyList()
        return marks.filterNot { it.isOfSkippedAyah(skippedAyat) } to shownFlagsOf(skippedAyat)
    }

    private fun shownFlagsOf(skippedAyat: Set<HifzVerseRef>): List<RecitationShownFlag> =
        skippedAyat.map { it.toSkippedAyahFlag() }.filterNot { it.key in dismissedFlagKeys }

    /** Ayat of which every word was left out. They show as one flag, not as marks (`shownV1`). */
    private fun skippedAyatOf(marks: List<HifzWordMark>): Set<HifzVerseRef> = marks
        .filter { it.kind == HifzWordMarkKind.MISSED && it.status == HifzWordMarkStatus.MISTAKE }
        .groupBy { HifzVerseRef(it.surah, it.ayah) }
        .filterValues { missed -> missed.distinctBy { it.word }.size >= missed.first().totalWords }
        .keys

    private fun HifzWordMark.isOfSkippedAyah(skipped: Set<HifzVerseRef>): Boolean =
        kind == HifzWordMarkKind.MISSED && HifzVerseRef(surah, ayah) in skipped

    private fun HifzVerseRef.toSkippedAyahFlag() = RecitationShownFlag(
        key = "$SHOWN_SKIPPED_AYAH:$surah:$ayah:0",
        kind = SHOWN_SKIPPED_AYAH,
        surah = surah.toUShort(),
        ayah = ayah.toUShort(),
        word = 0u,
        totalWords = null,
    )

    /** One vibration for the mistakes that have just shown; none for those a stop brings out. */
    private fun signalNewMistakes(marks: List<HifzWordMark>) {
        val keys = marks.filter { it.status == HifzWordMarkStatus.MISTAKE }
            .map { markKey(it.surah, it.ayah, it.wordPosition1Based, it.kind) }
        val isNew = synchronized(shownMistakeKeys) {
            val hasNew = keys.any { it !in shownMistakeKeys }
            shownMistakeKeys.clear()
            shownMistakeKeys.addAll(keys)
            hasNew
        }
        if (isNew && _uiState.value.mistakeHapticsEnabled &&
            _activeMode.value == ActiveRecitationMode.FOLLOW_ALONG && !stoppingSession.get()
        ) {
            _mistakeHaptics.tryEmit(Unit)
        }
    }

    private fun clearDismissals() {
        synchronized(dismissedMarkIds) {
            dismissedMarkIds.clear()
            dismissedOutsideEngine.clear()
        }
        synchronized(shownMistakeKeys) { shownMistakeKeys.clear() }
    }

    private fun applyStepDiff(diff: HifzStepDiffLe) {
        applyWordUpdates(diff.wordUpdates)
        _uiState.update { state ->
            val latestMistake = if (checkMistakesForTake) {
                diff.newMistakes.lastOrNull { !it.resolved && !it.dismissed }
            } else {
                null
            }
            val nextBanner = if (latestMistake != null) {
                val markKey = markKey(
                    latestMistake.surah,
                    latestMistake.ayah,
                    latestMistake.wordPosition1Based,
                    latestMistake.kind.toMarkKind(),
                )
                val isDismissed = synchronized(dismissedMarkIds) { markKey in dismissedMarkIds }
                if (!isDismissed) {
                    val wordText = state.words.getOrNull(latestMistake.index)?.arabicText.orEmpty()
                    bannerCounter += 1L
                    HifzMistakeBanner(
                        id = bannerCounter,
                        surah = latestMistake.surah,
                        ayah = latestMistake.ayah,
                        wordInAyah = latestMistake.wordInAyah,
                        arabicText = wordText,
                        kind = latestMistake.kind,
                    )
                } else {
                    state.activeBanner
                }
            } else {
                state.activeBanner
            }
            state.copy(
                summary = diff.summary,
                activeBanner = nextBanner,
            )
        }
    }

    private fun applyIdentifyUpdate(update: IdentifyUpdate) {
        val placed = update.matched ?: update.current
        if (placed != null) {
            identifyAnalytics?.matched(placed.surah, monotonicNowMs()) // @ai
            timeoutJob?.cancel()
            timeoutJob = null
            _identifyState.update { state ->
                state.copy(
                    status = IdentifyStatus.FOUND,
                    candidates = update.verseCandidates,
                    wordProgress = update.wordProgress,
                    matched = state.matched ?: placed,
                    current = update.current ?: placed,
                    // Those of the ayah recited now, which often has none.
                    twins = update.twins,
                )
            }
        } else {
            _identifyState.update { state ->
                state.copy(
                    status = update.status,
                    candidates = update.verseCandidates,
                    wordProgress = update.wordProgress,
                )
            }
            if (update.status == IdentifyStatus.NOT_FOUND) {
                stopWhichAyah(HifzStopReason.NOT_FOUND)
            }
        }
    }

    private fun applyPracticeWords(updates: List<HifzWordState>) {
        recorder.onWords(updates, hidden = true)
        val words = _practiceState.updateAndGet {
            it.copy(words = mergeWordUpdates(it.words, updates))
        }.words
        if (updates.any { it.status == HifzWordStatus.REVEALED }) onPracticePlaced()
        val target = _practiceState.value.target ?: return
        val surah = target.toSurah ?: target.fromSurah
        val ayah = target.toAyah ?: target.fromAyah
        val lastAyah = words.filter { it.surah == surah && it.ayah == ayah }
        val revealed = lastAyah.count { it.status == HifzWordStatus.REVEALED }
        // Rust's rule for a recited ayah (`PracticeEngine::push_pcm`).
        val isComplete = lastAyah.isNotEmpty() && (
            revealed == lastAyah.size ||
                (revealed * 4 >= lastAyah.size * 3 && lastAyah.last().status == HifzWordStatus.REVEALED)
            )
        if (isComplete) startPracticeGrace()
    }

    private fun onPracticePlaced() {
        isPracticePlaced = true
        practicePlacementJob?.cancel()
        practicePlacementJob = null
    }

    /** After the last ayah the engine gets a moment to settle before the take ends. */
    private fun startPracticeGrace() {
        if (practiceGraceJob != null || stoppingSession.get()) return
        practiceGraceJob = scope.launch {
            delay(PRACTICE_COMPLETE_GRACE_MS)
            if (_activeMode.value == ActiveRecitationMode.PRACTICE) {
                stopPractice(HifzStopReason.COMPLETED)
            }
        }
    }

    private fun applyPracticeUpdate(update: PracticeUpdate) {
        if (update.wordUpdates.isNotEmpty()) applyPracticeWords(update.wordUpdates)
        if (update.current != null) onPracticePlaced()
        _practiceState.update { state ->
            state.copy(
                current = update.current ?: state.current,
                wordProgress = update.wordProgress ?: state.wordProgress,
                flags = if (update.newFlags.isEmpty()) state.flags else state.flags + update.newFlags,
                attempt = maxOf(state.attempt, update.attempt),
            )
        }
        if (update.completedGraceStarted) startPracticeGrace()
        update.shouldStopReason?.let(::stopPracticeAsAsked)
    }

    private fun stopPracticeAsAsked(reason: PracticeStopReason) {
        stopPractice(
            when (reason) {
                PracticeStopReason.COMPLETED -> HifzStopReason.COMPLETED
                PracticeStopReason.NOT_FOUND -> HifzStopReason.NOT_FOUND
                PracticeStopReason.USER -> HifzStopReason.USER
            },
        )
    }

    private fun persistFollowAlongTakeIfNeeded(
        marks: List<HifzWordMark>,
        skippedAyat: Set<HifzVerseRef>,
        dismissedEntries: List<HifzMistakeEntry>,
        reason: HifzStopReason,
    ): String? {
        val log = recitationLog ?: return null
        if (_uiState.value.temporaryPractice) return null
        val takeId = "follow-${UUID.randomUUID()}"
        val endedMs = wallClockNowMs()
        val ayat = recorder.recitedAyat.map {
            // The follower's own confidence is not known here.
            RecitationTakeAyah(surah = it.surah.toUShort(), ayah = it.ayah.toUShort(), confidence = null)
        }
        val judged = recorder.words
        val peeks = recorder.peeks
        if (judged.isEmpty() && marks.isEmpty() && skippedAyat.isEmpty() &&
            peeks.isEmpty() && dismissedEntries.isEmpty()
        ) {
            return null
        }

        val hidden = _uiState.value.hideText
        val judgedByPlace = judged.associateBy { Triple(it.surah, it.ayah, it.word) }
        val wordRowsByPk = LinkedHashMap<String, RecitationWordResult>()
        // Without checking nothing was judged, so nothing is said about any word.
        for (w in if (checkMistakesForTake) judged else emptyList()) {
            if (HifzVerseRef(w.surah, w.ayah) in skippedAyat) continue
            val (resultKind, mistakeKind) = when (w.status) {
                HifzWordStatus.MISTAKE -> RecitationWordResultKind.MISTAKE to RecitationMistakeKind.WRONG
                HifzWordStatus.SKIPPED -> RecitationWordResultKind.MISTAKE to RecitationMistakeKind.MISSED
                HifzWordStatus.REVEALED, HifzWordStatus.PENDING, HifzWordStatus.CURRENT ->
                    RecitationWordResultKind.CORRECT to null
            }
            val position = mushafWordPosition(w.surah, w.ayah, w.word)
            val pk = "${w.surah}:${w.ayah}:$position:0"
            if (wordRowsByPk[pk]?.result == RecitationWordResultKind.MISTAKE) continue
            wordRowsByPk[pk] = RecitationWordResult(
                takeId = takeId,
                surah = w.surah.toUShort(),
                ayah = w.ayah.toUShort(),
                word = position.toUShort(),
                result = resultKind,
                kind = mistakeKind,
                hidden = w.hidden,
                atMs = w.atMs,
                added = false,
            )
        }
        // A mark says more than the word's status, which is plain again once the word was corrected.
        for (m in marks.sortedBy { it.status == HifzWordMarkStatus.MISTAKE }) {
            val added = m.kind == HifzWordMarkKind.ADDED
            val pk = "${m.surah}:${m.ayah}:${m.wordPosition1Based}:${if (added) 1 else 0}"
            val word = judgedByPlace[Triple(m.surah, m.ayah, m.word)]
            wordRowsByPk[pk] = RecitationWordResult(
                takeId = takeId,
                surah = m.surah.toUShort(),
                ayah = m.ayah.toUShort(),
                word = m.wordPosition1Based.toUShort(),
                result = when (m.status) {
                    HifzWordMarkStatus.CORRECTED -> RecitationWordResultKind.CORRECTED
                    HifzWordMarkStatus.MISTAKE -> RecitationWordResultKind.MISTAKE
                    HifzWordMarkStatus.SUSPECT, HifzWordMarkStatus.CHECKING, HifzWordMarkStatus.NOTED -> continue
                },
                kind = when (m.kind) {
                    HifzWordMarkKind.MISSED -> RecitationMistakeKind.MISSED
                    HifzWordMarkKind.WRONG -> RecitationMistakeKind.WRONG
                    HifzWordMarkKind.ADDED -> RecitationMistakeKind.ADDED
                },
                hidden = word?.hidden ?: hidden,
                atMs = word?.atMs ?: endedMs,
                added = added,
            )
        }
        for (entry in dismissedEntries) {
            val added = entry.kind == HifzMistakeKind.ADDED
            val pk = "${entry.surah}:${entry.ayah}:${entry.wordPosition1Based}:${if (added) 1 else 0}"
            wordRowsByPk[pk] = RecitationWordResult(
                takeId = takeId,
                surah = entry.surah.toUShort(),
                ayah = entry.ayah.toUShort(),
                word = entry.wordPosition1Based.toUShort(),
                result = RecitationWordResultKind.DISMISSED,
                kind = when (entry.kind) {
                    HifzMistakeKind.WRONG -> RecitationMistakeKind.WRONG
                    HifzMistakeKind.OMITTED -> RecitationMistakeKind.MISSED
                    HifzMistakeKind.ADDED -> RecitationMistakeKind.ADDED
                },
                hidden = judgedByPlace[Triple(entry.surah, entry.ayah, entry.wordInAyah)]?.hidden ?: hidden,
                atMs = endedMs,
                added = added,
            )
        }

        val record = RecitationTakeRecord(
            id = takeId,
            purpose = RecitationPurpose.FOLLOW,
            startedAtMs = if (sessionWallStartMs > 0L) sessionWallStartMs else endedMs,
            endedAtMs = endedMs,
            hidden = recorder.isHiddenAtStart,
            stopReason = reason.wireValue,
            expectedJson = null,
            ayat = ayat,
            flags = skippedAyat.map {
                RecitationTakeFlag(
                    kind = SKIPPED_AYAH,
                    surah = it.surah.toUShort(),
                    ayah = it.ayah.toUShort(),
                    word = 0u,
                    source = "ayah_order",
                )
            },
            peeks = peeks,
            stalls = recorder.stalls,
            words = wordRowsByPk.values.toList(),
        )
        return if (runCatching { log.logRecitationTakeV4(record) }.getOrDefault(false)) {
            takeId
        } else {
            null
        }
    }

    private fun persistPracticeTakeIfNeeded(summary: PracticeSummary, reason: HifzStopReason) {
        val log = recitationLog ?: return
        val endedMs = wallClockNowMs()
        val target = _practiceState.value.target
        val expectedJson = if (target?.fromSurah != null && target.fromAyah != null) {
            """{"surah":${target.fromSurah},"ayah":${target.fromAyah},"ayahEnd":${target.toAyah ?: target.fromAyah}}"""
        } else {
            null
        }
        val record = RecitationTakeRecord(
            id = "practice-${UUID.randomUUID()}",
            purpose = RecitationPurpose.PRACTICE,
            startedAtMs = if (sessionWallStartMs > 0L) sessionWallStartMs else endedMs,
            endedAtMs = endedMs,
            hidden = true,
            stopReason = reason.wireValue,
            expectedJson = expectedJson,
            ayat = summary.recited.map {
                RecitationTakeAyah(
                    surah = it.surah.toUShort(),
                    ayah = it.ayah.toUShort(),
                    confidence = it.confidence.toDouble(),
                )
            },
            flags = summary.flags.map { f ->
                RecitationTakeFlag(
                    kind = f.kind.wireValue,
                    surah = f.surah.toUShort(),
                    ayah = f.ayah.toUShort(),
                    word = f.word.toUShort(),
                    source = f.source.wireValue,
                )
            },
            peeks = emptyList(),
            stalls = recorder.stalls,
            words = emptyList(),
        )
        runCatching { log.logRecitationTakeV4(record) }
    }

    private fun failIdentify(message: String, code: RecitationErrorCode) {
        _identifyState.value = IdentifyUiState(errorMessage = message, errorCode = code)
    }

    private fun failPractice(message: String, code: RecitationErrorCode) {
        _practiceState.update { PracticeUiState(target = it.target, errorMessage = message, errorCode = code) }
    }

    private fun failFollowAlong(message: String, code: RecitationErrorCode = RecitationErrorCode.OTHER) {
        audioCapture.stop()
        _uiState.update {
            it.copy(
                phase = HifzRecitationPhase.ERROR,
                lifecycleState = HifzLifecycleState.ERROR,
                isSpeechActive = false,
                micLevel = 0f,
                errorMessage = message,
                errorCode = code,
                statusText = message,
            )
        }
    }

    private fun filterDismissedMarks(marks: List<HifzWordMark>): List<HifzWordMark> {
        val snapshot = synchronized(dismissedMarkIds) { dismissedMarkIds.toSet() }
        if (snapshot.isEmpty()) return marks
        return marks.filterNot {
            markKey(it.surah, it.ayah, it.wordPosition1Based, it.kind) in snapshot
        }
    }

    private fun markKey(surah: Int, ayah: Int, wordPosition1Based: Int, kind: HifzWordMarkKind): String =
        "$surah:$ayah:$wordPosition1Based:${kind.wireValue}"

    private fun elapsedSessionMs(): Long {
        val start = sessionMonotonicStartMs
        if (start <= 0L) return 0L
        return (monotonicNowMs() - start).coerceAtLeast(0L)
    }

    private fun drainPcmChannel() {
        while (pcmChannel.tryReceive().isSuccess) {
            // drained
        }
    }

    private fun mergeWordUpdates(
        current: List<HifzWordState>,
        updates: List<HifzWordState>,
    ): List<HifzWordState> {
        if (updates.isEmpty()) return current
        if (current.isEmpty()) return updates
        val mutable = current.toMutableList()
        for (u in updates) {
            if (u.index in mutable.indices) {
                val existingText = mutable[u.index].arabicText
                mutable[u.index] = if (u.arabicText.isEmpty()) {
                    u.copy(arabicText = existingText)
                } else {
                    u
                }
            }
        }
        return mutable
    }
}
