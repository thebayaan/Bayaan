package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.models.RecitationMistakeKind
import com.bayaan.core.models.RecitationPurpose
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.core.models.RecitationTakeAyah
import com.bayaan.core.models.RecitationTakeFlag
import com.bayaan.core.models.RecitationTakePeek
import com.bayaan.core.models.RecitationTakeRecord
import com.bayaan.core.models.RecitationWordResult
import com.bayaan.core.models.RecitationWordResultKind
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
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

/** Lifecycle stage of an offline follow-along recitation take. */
enum class HifzRecitationPhase {
    IDLE,
    UNAVAILABLE,
    MODELS_REQUIRED,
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
    val checkTashkeelEnabled: Boolean = false,
    val checkTajweedEnabled: Boolean = false,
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
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is HifzUiState) return false
        return phase == other.phase &&
            lifecycleState == other.lifecycleState &&
            passageTitle == other.passageTitle &&
            hideText == other.hideText &&
            checkMistakesEnabled == other.checkMistakesEnabled &&
            checkTashkeelEnabled == other.checkTashkeelEnabled &&
            checkTajweedEnabled == other.checkTajweedEnabled &&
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
            isHeld == other.isHeld
    }

    override fun hashCode(): Int {
        var result = phase.hashCode()
        result = 31 * result + lifecycleState.hashCode()
        result = 31 * result + passageTitle.hashCode()
        result = 31 * result + hideText.hashCode()
        result = 31 * result + checkMistakesEnabled.hashCode()
        result = 31 * result + checkTashkeelEnabled.hashCode()
        result = 31 * result + checkTajweedEnabled.hashCode()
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
    private val onRequestModelDownload: ((includeSecondLook: Boolean) -> Unit)? = null,
    private val onAutoPageTurn: ((HifzAutoPageTurn) -> Unit)? = null,
    private val computeDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val judgeDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val monotonicNowMs: () -> Long = { System.nanoTime() / 1_000_000L },
    private val wallClockNowMs: () -> Long = { System.currentTimeMillis() },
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
    }

    private val scope = CoroutineScope(SupervisorJob() + computeDispatcher)

    private val _activeMode = MutableStateFlow(ActiveRecitationMode.NONE)
    val activeMode: StateFlow<ActiveRecitationMode> = _activeMode.asStateFlow()

    private val _uiState = MutableStateFlow(HifzUiState())
    val uiState: StateFlow<HifzUiState> = _uiState.asStateFlow()

    private val _identifyState = MutableStateFlow(IdentifyUiState())
    val identifyState: StateFlow<IdentifyUiState> = _identifyState.asStateFlow()

    private val _practiceState = MutableStateFlow(PracticeUiState())
    val practiceState: StateFlow<PracticeUiState> = _practiceState.asStateFlow()

    private val pcmChannel = Channel<ByteArray>(capacity = 16)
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

    private val dismissedMarkIds = LinkedHashSet<String>()
    private val recordedPeeks = ArrayList<RecitationTakePeek>()
    private var bannerCounter: Long = 0L

    private var bootJob: Job? = null
    private var pipelineJob: Job? = null
    private var judgeJob: Job? = null
    private var watchdogJob: Job? = null
    private var timeoutJob: Job? = null
    private var practiceGraceJob: Job? = null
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
                val stopEffect = transition.effects.any { it is FfiUnifiedAudioEffect.StopRecitation }
                if (stopEffect && _activeMode.value != ActiveRecitationMode.NONE) {
                    stopActiveSessionForSystemReason(HifzStopReason.SUPERSEDED)
                }
            }
            focusEventsJob = scope.launch {
                coordinator.events.collect { event ->
                    if (_activeMode.value == ActiveRecitationMode.NONE) return@collect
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
        if (currentPage != null && engine.isLoaded) {
            runCatching { engine.setCurrentMushafPage(currentPage) }
        }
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
        synchronized(dismissedMarkIds) { dismissedMarkIds.clear() }
        synchronized(recordedPeeks) { recordedPeeks.clear() }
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

    fun setCheckMistakesEnabled(enabled: Boolean) {
        _uiState.update { it.copy(checkMistakesEnabled = enabled) }
    }

    fun setCheckTashkeelEnabled(enabled: Boolean) {
        _uiState.update { it.copy(checkTashkeelEnabled = enabled) }
    }

    fun setCheckTajweedEnabled(enabled: Boolean) {
        _uiState.update { it.copy(checkTajweedEnabled = enabled) }
    }

    fun setMistakeHapticsEnabled(enabled: Boolean) {
        _uiState.update { it.copy(mistakeHapticsEnabled = enabled) }
    }

    fun setHideText(hidden: Boolean) {
        if (_activeMode.value == ActiveRecitationMode.FOLLOW_ALONG && engine.isLoaded) {
            val updates = engine.setHideText(hidden)
            val revealed = engine.revealedThrough()
            _uiState.update { state ->
                state.copy(
                    hideText = hidden,
                    words = mergeWordUpdates(state.words, updates),
                    revealedThrough = revealed,
                )
            }
        } else {
            preparePassage(_uiState.value.passageTitle, activePassage, hideText = hidden)
        }
    }

    fun peekNextWord() {
        if (_activeMode.value != ActiveRecitationMode.FOLLOW_ALONG || !engine.isLoaded) return
        val updates = engine.peekNextWord()
        val revealed = engine.revealedThrough()
        val peekRef = revealed?.let { HifzVerseRef(it.surah, it.ayah) }
            ?: updates.lastOrNull()?.let { HifzVerseRef(it.surah, it.ayah) }
        if (peekRef != null) {
            synchronized(recordedPeeks) {
                recordedPeeks.add(
                    RecitationTakePeek(
                        surah = peekRef.surah.toUShort(),
                        ayah = peekRef.ayah.toUShort(),
                        kind = "word",
                        atMs = wallClockNowMs(),
                    ),
                )
            }
        }
        _uiState.update { state ->
            state.copy(
                words = mergeWordUpdates(state.words, updates),
                revealedThrough = revealed,
            )
        }
    }

    fun peekNextAyah() {
        if (_activeMode.value != ActiveRecitationMode.FOLLOW_ALONG || !engine.isLoaded) return
        val updates = engine.peekNextAyah()
        val revealed = engine.revealedThrough()
        val peekRef = revealed?.let { HifzVerseRef(it.surah, it.ayah) }
            ?: updates.lastOrNull()?.let { HifzVerseRef(it.surah, it.ayah) }
        if (peekRef != null) {
            synchronized(recordedPeeks) {
                recordedPeeks.add(
                    RecitationTakePeek(
                        surah = peekRef.surah.toUShort(),
                        ayah = peekRef.ayah.toUShort(),
                        kind = "ayah",
                        atMs = wallClockNowMs(),
                    ),
                )
            }
        }
        _uiState.update { state ->
            state.copy(
                words = mergeWordUpdates(state.words, updates),
                revealedThrough = revealed,
            )
        }
    }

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
        val markKey = markKey(surah, ayah, wordPosition1Based, kind)
        synchronized(dismissedMarkIds) { dismissedMarkIds.add(markKey) }
        if (engine.isLoaded && wordIndex >= 0) {
            val diff = engine.dismissMistakeWithKind(wordIndex, added)
            applyStepDiff(diff)
            val marks = filterDismissedMarks(engine.activeMarks())
            _uiState.update { it.copy(activeMarks = marks) }
        } else {
            _uiState.update { state ->
                state.copy(
                    activeMarks = state.activeMarks.filterNot {
                        it.surah == surah &&
                            it.ayah == ayah &&
                            it.wordPosition1Based == wordPosition1Based &&
                            it.kind == kind
                    },
                )
            }
        }
        if (takeId != null) {
            runCatching {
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
        runCatching { recitationLog?.dismissRecitationFlag(flag) }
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
        _uiState.update { it.copy(showSummarySheet = false, phase = HifzRecitationPhase.IDLE) }
    }

    /** Delegates Tilawa v1 bundle download cleanly to Rust `DownloadCoordinator` / WorkManager. */
    fun requestModelDownload(includeSecondLook: Boolean = true): Boolean {
        if (!isRecitationAvailable()) return false
        val handler = onRequestModelDownload ?: return false
        handler(includeSecondLook)
        return true
    }

    // ── Session Start Entry Points (ALL Guarded Fail-Closed) ──────────────────

    /**
     * Starts a Follow-Along recitation take.
     *
     * Guarded fail-closed by [RecitationAvailability.isRecitationAvailable].
     */
    fun startRecitation(): Boolean {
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
        val paths = assetPathsProvider()
        if (paths == null || !paths.isCoreReady()) {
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
            _uiState.update {
                it.copy(
                    phase = HifzRecitationPhase.ERROR,
                    lifecycleState = HifzLifecycleState.ERROR,
                    errorMessage = "Microphone permission is required for live recitation tracking",
                )
            }
            return false
        }
        if (activePassage.isEmpty()) {
            _uiState.update {
                it.copy(
                    phase = HifzRecitationPhase.ERROR,
                    lifecycleState = HifzLifecycleState.ERROR,
                    errorMessage = "No passage selected",
                )
            }
            return false
        }

        bootJob?.cancel()
        bootJob = scope.launch {
            bootFollowAlongSession(paths)
        }
        return true
    }

    /**
     * Starts a Whole-Quran "Which Ayah?" Identify take.
     *
     * Guarded fail-closed by [RecitationAvailability.isRecitationAvailable].
     */
    fun startWhichAyah(hint: HifzVerseRef? = null): Boolean {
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
        val paths = assetPathsProvider()
        if (paths == null || !paths.isCoreReady()) {
            _identifyState.update {
                it.copy(
                    status = IdentifyStatus.STOPPED,
                    isListening = false,
                    isLoading = false,
                    errorMessage = "Offline recitation models required",
                )
            }
            return false
        }
        if (!audioCapture.hasPermission()) {
            _identifyState.update {
                it.copy(
                    status = IdentifyStatus.STOPPED,
                    isListening = false,
                    isLoading = false,
                    errorMessage = "Microphone permission is required",
                )
            }
            return false
        }

        bootJob?.cancel()
        bootJob = scope.launch {
            bootIdentifySession(paths, hint)
        }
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
        val paths = assetPathsProvider()
        if (paths == null || !paths.isCoreReady()) {
            _practiceState.update {
                it.copy(
                    isListening = false,
                    isLoading = false,
                    errorMessage = "Offline recitation models required",
                )
            }
            return false
        }
        if (!audioCapture.hasPermission()) {
            _practiceState.update {
                it.copy(
                    isListening = false,
                    isLoading = false,
                    errorMessage = "Microphone permission is required",
                )
            }
            return false
        }

        bootJob?.cancel()
        bootJob = scope.launch {
            bootPracticeSession(paths, target, passageWords, isRetry = false)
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

        bootJob?.cancel()
        bootJob = scope.launch {
            bootPracticeSession(paths, target, activePassage, isRetry = true)
        }
        return true
    }

    // ── Session Stop Entry Points ─────────────────────────────────────────────

    fun stopRecitation(reason: HifzStopReason = HifzStopReason.USER) {
        scope.launch { stopRecitationAndAwait(reason) }
    }

    suspend fun stopRecitationAndAwait(reason: HifzStopReason = HifzStopReason.USER) {
        cancelExternalBootJobIfNeeded()
        if (_activeMode.value != ActiveRecitationMode.FOLLOW_ALONG &&
            _uiState.value.phase != HifzRecitationPhase.LISTENING &&
            _uiState.value.phase != HifzRecitationPhase.PAUSED &&
            _uiState.value.phase != HifzRecitationPhase.LOADING_ENGINE
        ) {
            releaseMicExclusion(superseded = reason == HifzStopReason.SUPERSEDED)
            return
        }
        if (!stoppingSession.compareAndSet(false, true)) return
        try {
            stopFollowAlongInternal(reason)
        } finally {
            stoppingSession.set(false)
        }
    }

    fun stopWhichAyah(reason: HifzStopReason = HifzStopReason.USER) {
        scope.launch { stopWhichAyahAndAwait(reason) }
    }

    suspend fun stopWhichAyahAndAwait(reason: HifzStopReason = HifzStopReason.USER) {
        cancelExternalBootJobIfNeeded()
        if (_activeMode.value != ActiveRecitationMode.IDENTIFY) {
            _identifyState.update { it.copy(isListening = false, isLoading = false) }
            releaseMicExclusion(superseded = reason == HifzStopReason.SUPERSEDED)
            return
        }
        if (!stoppingSession.compareAndSet(false, true)) return
        try {
            stopIdentifyInternal(reason)
        } finally {
            stoppingSession.set(false)
        }
    }

    fun stopPractice(reason: HifzStopReason = HifzStopReason.USER) {
        scope.launch { stopPracticeAndAwait(reason) }
    }

    suspend fun stopPracticeAndAwait(reason: HifzStopReason = HifzStopReason.USER) {
        cancelExternalBootJobIfNeeded()
        if (_activeMode.value != ActiveRecitationMode.PRACTICE) {
            _practiceState.update { it.copy(isListening = false, isLoading = false, isPaused = false) }
            releaseMicExclusion(superseded = reason == HifzStopReason.SUPERSEDED)
            return
        }
        if (!stoppingSession.compareAndSet(false, true)) return
        try {
            stopPracticeInternal(reason)
        } finally {
            stoppingSession.set(false)
        }
    }

    private suspend fun cancelExternalBootJobIfNeeded() {
        val current = currentCoroutineContext()[Job]
        val activeBoot = bootJob
        if (activeBoot != null && activeBoot !== current && activeBoot.isActive) {
            activeBoot.cancel()
        }
    }

    // ── App / Mushaf Lifecycle & Memory Pressure ──────────────────────────────

    fun handleMemoryPressure() {
        if (_activeMode.value == ActiveRecitationMode.NONE) {
            inference.handleMemoryPressure()
        }
    }

    fun handleDidLeaveMushaf() {
        if (_activeMode.value == ActiveRecitationMode.NONE) {
            inference.scheduleIdleUnload(RecitationInferenceBackend.LEAVE_MUSHAF_UNLOAD_MS)
        }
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

    private suspend fun bootFollowAlongSession(paths: TilawaAssetPaths) {
        stopCompetingModesIfNeeded(ActiveRecitationMode.FOLLOW_ALONG)

        val checkMistakes = _uiState.value.checkMistakesEnabled
        checkMistakesForTake = checkMistakes
        _uiState.update {
            it.copy(
                phase = HifzRecitationPhase.LOADING_ENGINE,
                lifecycleState = HifzLifecycleState.LOADING,
                activeTakeChecksMistakes = checkMistakes,
                errorMessage = null,
                activeBanner = null,
                showSummarySheet = false,
            )
        }

        try {
            val loaded = ensureModelsLoaded(paths, loadJudge = checkMistakes)
            if (!loaded) {
                failFollowAlong("Failed to initialize offline recitation engine")
                return
            }

            val useJudge = checkMistakes && paths.isJudgeReady() && inference.isJudgeLoaded
            val initialWords = engine.startFollowSessionV1(
                passageWords = activePassage,
                hideText = _uiState.value.hideText,
                enableSecondLook = useJudge,
                checkMistakes = checkMistakes,
            )
            val revealed = engine.revealedThrough()
            val marks = if (checkMistakes) engine.activeMarks() else emptyList()

            synchronized(dismissedMarkIds) { dismissedMarkIds.clear() }
            synchronized(recordedPeeks) { recordedPeeks.clear() }
            drainPcmChannel()

            // Lock Hierarchy Rule 7: acquire mic exclusion strictly outside FfiHifzEngine calls.
            acquireMicExclusion()

            sessionMonotonicStartMs = monotonicNowMs()
            sessionWallStartMs = wallClockNowMs()
            isHeld = false
            isInterrupted.set(false)
            _activeMode.value = ActiveRecitationMode.FOLLOW_ALONG
            if (useJudge) {
                secondLookQueue.activate()
            } else {
                secondLookQueue.deactivate()
            }

            when (val captureResult = startCaptureForActiveMode()) {
                AudioCaptureStartResult.Started -> {
                    startWorkers(useJudge)
                    startWatchdog()
                    _uiState.update {
                        it.copy(
                            phase = HifzRecitationPhase.LISTENING,
                            lifecycleState = HifzLifecycleState.LISTENING,
                            words = mergeWordUpdates(it.words, initialWords),
                            revealedThrough = revealed,
                            activeMarks = marks,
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
                    failFollowAlong("Microphone permission was denied")
                }
                is AudioCaptureStartResult.HardwareError -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    secondLookQueue.deactivate()
                    releaseMicExclusion(superseded = false)
                    failFollowAlong(captureResult.message)
                }
            }
        } catch (ce: CancellationException) {
            audioCapture.stop()
            secondLookQueue.deactivate()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            throw ce
        } catch (t: Throwable) {
            audioCapture.stop()
            secondLookQueue.deactivate()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            failFollowAlong(t.message ?: "Recitation start failed")
        }
    }

    private suspend fun bootIdentifySession(paths: TilawaAssetPaths, hint: HifzVerseRef?) {
        stopCompetingModesIfNeeded(ActiveRecitationMode.IDENTIFY)

        _identifyState.value = IdentifyUiState(
            status = IdentifyStatus.LISTENING,
            isLoading = true,
        )

        try {
            val loaded = ensureModelsLoaded(paths, loadJudge = false)
            if (!loaded) {
                _identifyState.update {
                    it.copy(
                        status = IdentifyStatus.STOPPED,
                        isLoading = false,
                        errorMessage = "Failed to initialize offline recitation engine",
                    )
                }
                return
            }

            engine.startIdentifySession(
                IdentifyConfig(
                    hintSurah = hint?.surah,
                    hintAyah = hint?.ayah,
                    timeoutMs = IDENTIFY_TIMEOUT_MS,
                    engineVersion = TilawaEngineVersion.V1,
                ),
            )
            drainPcmChannel()

            acquireMicExclusion()
            sessionMonotonicStartMs = monotonicNowMs()
            sessionWallStartMs = wallClockNowMs()
            isInterrupted.set(false)
            _activeMode.value = ActiveRecitationMode.IDENTIFY

            when (val captureResult = startCaptureForActiveMode()) {
                AudioCaptureStartResult.Started -> {
                    startWorkers(useJudge = false)
                    startIdentifyTimeout()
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
                    _identifyState.update {
                        it.copy(
                            status = IdentifyStatus.STOPPED,
                            isListening = false,
                            isLoading = false,
                            errorMessage = "Microphone permission was denied",
                        )
                    }
                }
                is AudioCaptureStartResult.HardwareError -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    _identifyState.update {
                        it.copy(
                            status = IdentifyStatus.STOPPED,
                            isListening = false,
                            isLoading = false,
                            errorMessage = captureResult.message,
                        )
                    }
                }
            }
        } catch (ce: CancellationException) {
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            throw ce
        } catch (t: Throwable) {
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            _identifyState.update {
                it.copy(
                    status = IdentifyStatus.STOPPED,
                    isListening = false,
                    isLoading = false,
                    errorMessage = t.message ?: "Identify start failed",
                )
            }
        }
    }

    private suspend fun bootPracticeSession(
        paths: TilawaAssetPaths,
        target: PracticeTarget,
        passageWords: List<HifzPassageWord>,
        isRetry: Boolean,
    ) {
        if (!isRetry) {
            stopCompetingModesIfNeeded(ActiveRecitationMode.PRACTICE)
        } else if (_activeMode.value == ActiveRecitationMode.PRACTICE) {
            audioCapture.stop()
            pipelineJob?.cancel()
            pipelineJob?.join()
            pipelineJob = null
        }
        practiceGraceJob?.cancel()
        practiceGraceJob = null
        timeoutJob?.cancel()
        timeoutJob = null

        _practiceState.update {
            it.copy(
                target = target,
                isLoading = true,
                isListening = false,
                isPaused = false,
                summary = null,
                errorMessage = null,
            )
        }

        try {
            val loaded = ensureModelsLoaded(paths, loadJudge = false)
            if (!loaded) {
                _practiceState.update {
                    it.copy(
                        isLoading = false,
                        errorMessage = "Failed to initialize offline recitation engine",
                    )
                }
                return
            }

            val dismissedKeys = runCatchingNonCancellation {
                recitationLog?.listDismissedRecitationFlags().orEmpty()
            }.orEmpty()
            val enrichedTarget = target.copy(
                timeoutMs = if (target.timeoutMs <= 0L) PRACTICE_TIMEOUT_MS else target.timeoutMs,
                dismissedFlagKeys = (target.dismissedFlagKeys + dismissedKeys).distinct(),
            )

            val words = if (isRetry) {
                engine.practiceRetryAttempt()
            } else {
                engine.startPracticeSession(enrichedTarget, passageWords)
            }
            val attempt = engine.practiceAttempt().coerceAtLeast(1)
            drainPcmChannel()

            acquireMicExclusion()
            sessionMonotonicStartMs = monotonicNowMs()
            sessionWallStartMs = wallClockNowMs()
            isInterrupted.set(false)
            _activeMode.value = ActiveRecitationMode.PRACTICE

            when (val captureResult = startCaptureForActiveMode()) {
                AudioCaptureStartResult.Started -> {
                    startWorkers(useJudge = false)
                    startPracticeMaxTimer()
                    _practiceState.update {
                        it.copy(
                            target = enrichedTarget,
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
                    _practiceState.update {
                        it.copy(
                            isListening = false,
                            isLoading = false,
                            errorMessage = "Microphone permission was denied",
                        )
                    }
                }
                is AudioCaptureStartResult.HardwareError -> {
                    _activeMode.value = ActiveRecitationMode.NONE
                    releaseMicExclusion(superseded = false)
                    _practiceState.update {
                        it.copy(
                            isListening = false,
                            isLoading = false,
                            errorMessage = captureResult.message,
                        )
                    }
                }
            }
        } catch (ce: CancellationException) {
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            throw ce
        } catch (t: Throwable) {
            audioCapture.stop()
            _activeMode.value = ActiveRecitationMode.NONE
            releaseMicExclusion(superseded = false)
            _practiceState.update {
                it.copy(
                    isListening = false,
                    isLoading = false,
                    errorMessage = t.message ?: "Practice start failed",
                )
            }
        }
    }

    // ── Session Stop Internals ────────────────────────────────────────────────

    private suspend fun stopFollowAlongInternal(reason: HifzStopReason) {
        watchdogJob?.cancel()
        watchdogJob = null
        val wasListening = _activeMode.value == ActiveRecitationMode.FOLLOW_ALONG
        _activeMode.value = ActiveRecitationMode.NONE
        isHeld = false
        isInterrupted.set(false)
        // Stop hardware capture synchronously FIRST before draining Rust state.
        audioCapture.stop()
        drainPcmChannel()

        pipelineJob?.cancel()
        pipelineJob?.join()
        pipelineJob = null

        val shouldSettleJudges = wasListening &&
            checkMistakesForTake &&
            reason.triggersSummary &&
            _uiState.value.isJudgeEnabled

        var finalDiff: HifzStepDiffLe? = null
        var pendingDiff: HifzStepDiffLe? = null
        var finalMarks: List<HifzWordMark> = emptyList()
        var finalDismissed: List<HifzMistakeEntry> = emptyList()
        var finalStats = HifzJudgeStats()

        if (wasListening && engine.isLoaded) {
            // 1. Drain trailing padded Tilawa windows (~320-450 ms) before finishSessionLe().
            val tailDiff = runCatchingNonCancellation {
                val tail = engine.drainTailWindows()
                if (tail.windowCount > 0 && inference.isTilawaLoaded) {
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
            finalDiff = runCatchingNonCancellation { engine.finishSessionLe() }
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
        val authoritativeSummary = pendingDiff?.summary?.takeIf { it.totalWords > 0 }
            ?: finalDiff?.summary
            ?: _uiState.value.summary
        val visibleMarks = if (checkMistakesForTake) filterDismissedMarks(finalMarks) else emptyList()

        val takeId = if (wasListening) {
            persistFollowAlongTakeIfNeeded(
                summary = authoritativeSummary,
                marks = visibleMarks,
                dismissedEntries = if (checkMistakesForTake) finalDismissed else emptyList(),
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
                lastTakeId = takeId ?: it.lastTakeId,
                isSpeechActive = false,
                micLevel = 0f,
                isHeld = false,
                waveformBars = FloatArray(HifzUiState.WAVEFORM_BAR_COUNT),
                showSummarySheet = wasListening && checkMistakesForTake && reason.triggersSummary,
            )
        }
    }

    private suspend fun stopIdentifyInternal(reason: HifzStopReason) {
        timeoutJob?.cancel()
        timeoutJob = null
        _activeMode.value = ActiveRecitationMode.NONE
        isInterrupted.set(false)
        audioCapture.stop()
        drainPcmChannel()

        pipelineJob?.cancel()
        pipelineJob?.join()
        pipelineJob = null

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
            val found = summary?.matched ?: summary?.current
            state.copy(
                status = when {
                    found != null -> IdentifyStatus.FOUND
                    reason == HifzStopReason.NOT_FOUND -> IdentifyStatus.NOT_FOUND
                    else -> IdentifyStatus.STOPPED
                },
                isListening = false,
                isLoading = false,
                matched = state.matched ?: found,
                current = summary?.current ?: found ?: state.current,
                twins = summary?.twins ?: state.twins,
                candidates = summary?.candidates ?: state.candidates,
                summary = summary,
            )
        }

        if (summary != null && summary.recitedAyat.isNotEmpty()) {
            persistIdentifyTakeIfNeeded(summary, reason)
        }
    }

    private suspend fun stopPracticeInternal(reason: HifzStopReason) {
        practiceGraceJob?.cancel()
        practiceGraceJob = null
        timeoutJob?.cancel()
        timeoutJob = null
        _activeMode.value = ActiveRecitationMode.NONE
        isInterrupted.set(false)
        audioCapture.stop()
        drainPcmChannel()

        pipelineJob?.cancel()
        pipelineJob?.join()
        pipelineJob = null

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

        if (summary != null && summary.recited.isNotEmpty()) {
            persistPracticeTakeIfNeeded(summary, reason)
        }
    }

    private suspend fun stopCompetingModesIfNeeded(incoming: ActiveRecitationMode) {
        when (_activeMode.value) {
            ActiveRecitationMode.FOLLOW_ALONG ->
                if (incoming != ActiveRecitationMode.FOLLOW_ALONG) {
                    stopRecitationAndAwait(HifzStopReason.SUPERSEDED)
                }
            ActiveRecitationMode.IDENTIFY ->
                if (incoming != ActiveRecitationMode.IDENTIFY) {
                    stopWhichAyahAndAwait(HifzStopReason.SUPERSEDED)
                }
            ActiveRecitationMode.PRACTICE ->
                if (incoming != ActiveRecitationMode.PRACTICE) {
                    stopPracticeAndAwait(HifzStopReason.SUPERSEDED)
                }
            ActiveRecitationMode.NONE -> Unit
        }
    }

    private fun stopActiveSessionForSystemReason(reason: HifzStopReason) {
        when (_activeMode.value) {
            ActiveRecitationMode.FOLLOW_ALONG -> stopRecitation(reason)
            ActiveRecitationMode.IDENTIFY -> stopWhichAyah(reason)
            ActiveRecitationMode.PRACTICE -> stopPractice(reason)
            ActiveRecitationMode.NONE -> Unit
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

    private fun handlePcmFrameLe(pcmI16Le: ByteArray, useJudge: Boolean) {
        val mode = _activeMode.value
        if (mode == ActiveRecitationMode.NONE || isHeld || isInterrupted.get() || pcmI16Le.isEmpty()) return
        val nowMs = elapsedSessionMs()

        when (mode) {
            ActiveRecitationMode.FOLLOW_ALONG -> {
                val pcmStep = engine.feedPcmChunkLeAt(pcmI16Le, nowMs)
                var diff: HifzStepDiffLe? = null
                var autoTurn: HifzAutoPageTurn? = null

                if (pcmStep.windowCount > 0 && inference.isTilawaLoaded) {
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

                val judgeRequests = pcmStep.judgeRequests + diff?.judgeRequests.orEmpty()
                for (req in judgeRequests) {
                    enqueueJudgeRequest(req, useJudge)
                }

                val revealed = engine.revealedThrough()
                val marks = if (checkMistakesForTake) filterDismissedMarks(engine.activeMarks()) else emptyList()
                val stats = engine.judgeStats()

                _uiState.update { state ->
                    val nextBars = FloatArray(HifzUiState.WAVEFORM_BAR_COUNT)
                    val prev = state.waveformBars
                    if (prev.size == nextBars.size) {
                        prev.copyInto(nextBars, destinationOffset = 0, startIndex = 1, endIndex = prev.size)
                    }
                    nextBars[nextBars.lastIndex] = pcmStep.level.coerceIn(0f, 1f)
                    val mergedFromPcm = mergeWordUpdates(state.words, pcmStep.wordUpdates)
                    state.copy(
                        isSpeechActive = pcmStep.isSpeech,
                        micLevel = pcmStep.level,
                        waveformBars = nextBars,
                        words = mergedFromPcm,
                        revealedThrough = revealed,
                        activeMarks = marks,
                        judgeStats = stats,
                    )
                }
                if (diff != null) {
                    applyStepDiff(diff)
                }
                if (autoTurn != null) {
                    onAutoPageTurn?.invoke(autoTurn)
                }
            }

            ActiveRecitationMode.IDENTIFY -> {
                val step = engine.identifyFeedPcmChunkLeAt(pcmI16Le, nowMs)
                if (step.windowCount <= 0 || !inference.isTilawaLoaded) return
                val out = inference.inferTilawaLe(step.fbankWindowsF32Le, step.windowCount) ?: return
                if (out.frames <= 0 || out.logitsF32Le.isEmpty()) return
                val update = engine.identifyFeedCtcLogitsLe(out.logitsF32Le, out.frames, out.vocab)
                applyIdentifyUpdate(update)
            }

            ActiveRecitationMode.PRACTICE -> {
                val step = engine.practiceFeedPcmChunkLeAt(pcmI16Le, nowMs)
                if (step.windowCount <= 0 || !inference.isTilawaLoaded) return
                val out = inference.inferTilawaLe(step.fbankWindowsF32Le, step.windowCount) ?: return
                if (out.frames <= 0 || out.logitsF32Le.isEmpty()) return
                val update = engine.practiceFeedCtcLogitsLe(out.logitsF32Le, out.frames, out.vocab)
                applyPracticeUpdate(update)
            }

            ActiveRecitationMode.NONE -> Unit
        }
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
                    if (logits != null && logits.frames > 0 && logits.logProbsF32Le.isNotEmpty()) {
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
                    val marks = if (checkMistakesForTake) {
                        filterDismissedMarks(runCatchingNonCancellation { engine.activeMarks() }.orEmpty())
                    } else {
                        emptyList()
                    }
                    val stats = runCatchingNonCancellation { engine.judgeStats() } ?: _uiState.value.judgeStats
                    _uiState.update { it.copy(activeMarks = marks, judgeStats = stats) }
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

        if (!inference.isAvailable) {
            return@withContext true
        }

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

    private fun startWatchdog() {
        watchdogJob?.cancel()
        watchdogJob = scope.launch {
            while (isActive && _activeMode.value == ActiveRecitationMode.FOLLOW_ALONG) {
                delay(WATCHDOG_POLL_MS)
                if (_activeMode.value != ActiveRecitationMode.FOLLOW_ALONG || !engine.isLoaded) break
                val nowMs = elapsedSessionMs()
                val timeoutDiff = runCatchingNonCancellation { engine.tickJudgeTimeoutsLe(nowMs) }
                if (timeoutDiff != null &&
                    (timeoutDiff.wordUpdates.isNotEmpty() || timeoutDiff.newMistakes.isNotEmpty())
                ) {
                    applyStepDiff(timeoutDiff)
                    val marks = if (checkMistakesForTake) filterDismissedMarks(engine.activeMarks()) else emptyList()
                    _uiState.update { it.copy(activeMarks = marks) }
                }
                val stopReason = runCatchingNonCancellation { engine.checkWatchdog(nowMs) }
                if (stopReason != null) {
                    stopRecitationAndAwait(stopReason)
                    break
                }
            }
        }
    }

    private fun startIdentifyTimeout() {
        timeoutJob?.cancel()
        timeoutJob = scope.launch {
            delay(IDENTIFY_TIMEOUT_MS)
            if (_activeMode.value == ActiveRecitationMode.IDENTIFY && _identifyState.value.matched == null) {
                stopWhichAyahAndAwait(HifzStopReason.NOT_FOUND)
            }
        }
    }

    private fun startPracticeMaxTimer() {
        timeoutJob?.cancel()
        timeoutJob = scope.launch {
            delay(PRACTICE_MAX_MS)
            if (_activeMode.value == ActiveRecitationMode.PRACTICE) {
                stopPracticeAndAwait(HifzStopReason.COMPLETED)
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

    private fun handleCaptureError(message: String) {
        isInterrupted.set(false)
        when (_activeMode.value) {
            ActiveRecitationMode.FOLLOW_ALONG -> {
                audioCapture.stop()
                _activeMode.value = ActiveRecitationMode.NONE
                secondLookQueue.deactivate()
                pipelineJob?.cancel()
                judgeJob?.cancel()
                watchdogJob?.cancel()
                releaseMicExclusion(superseded = false)
                failFollowAlong(message)
            }
            ActiveRecitationMode.IDENTIFY -> {
                audioCapture.stop()
                _activeMode.value = ActiveRecitationMode.NONE
                pipelineJob?.cancel()
                timeoutJob?.cancel()
                releaseMicExclusion(superseded = false)
                _identifyState.update {
                    it.copy(
                        status = IdentifyStatus.STOPPED,
                        isListening = false,
                        isLoading = false,
                        errorMessage = message,
                    )
                }
            }
            ActiveRecitationMode.PRACTICE -> {
                audioCapture.stop()
                _activeMode.value = ActiveRecitationMode.NONE
                pipelineJob?.cancel()
                timeoutJob?.cancel()
                practiceGraceJob?.cancel()
                releaseMicExclusion(superseded = false)
                _practiceState.update {
                    it.copy(
                        isListening = false,
                        isLoading = false,
                        isPaused = false,
                        errorMessage = message,
                    )
                }
            }
            ActiveRecitationMode.NONE -> {
                releaseMicExclusion(superseded = false)
            }
        }
    }

    /**
     * Handles permanent Android audio focus loss (`AUDIOFOCUS_LOSS`):
     * immediately stops hardware capture & drains buffered PCM, notifies Rust lifecycle, and
     * stops the active session cleanly with [HifzStopReason.INTERRUPTION] (never stuck in `PAUSED`).
     */
    private fun handlePermanentFocusLoss() {
        val mode = _activeMode.value
        if (mode == ActiveRecitationMode.NONE || stoppingSession.get()) return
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
        if (mode == ActiveRecitationMode.NONE || stoppingSession.get()) return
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
            ActiveRecitationMode.PRACTICE -> _practiceState.update {
                it.copy(isPaused = true, isListening = false)
            }
            ActiveRecitationMode.IDENTIFY -> _identifyState.update {
                it.copy(isListening = false)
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
                ActiveRecitationMode.PRACTICE -> _practiceState.update {
                    it.copy(isPaused = false, isListening = true)
                }
                ActiveRecitationMode.IDENTIFY -> _identifyState.update {
                    it.copy(isListening = true)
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

    private fun applyStepDiff(diff: HifzStepDiffLe) {
        _uiState.update { state ->
            val updatedWords = mergeWordUpdates(state.words, diff.wordUpdates)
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
                    val wordText = updatedWords.getOrNull(latestMistake.index)?.arabicText.orEmpty()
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
                words = updatedWords,
                summary = diff.summary,
                activeBanner = nextBanner,
            )
        }
    }

    private fun applyIdentifyUpdate(update: IdentifyUpdate) {
        val placed = update.matched ?: update.current
        if (placed != null) {
            timeoutJob?.cancel()
            timeoutJob = null
            val twins = if (update.twins.isEmpty() && engine.isLoaded) {
                engine.identicalAyatOf(placed.surah, placed.ayah)
            } else {
                update.twins
            }
            _identifyState.update { state ->
                state.copy(
                    status = IdentifyStatus.FOUND,
                    candidates = update.verseCandidates,
                    wordProgress = update.wordProgress,
                    matched = state.matched ?: placed,
                    current = update.current ?: placed,
                    twins = twins,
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

    private fun applyPracticeUpdate(update: PracticeUpdate) {
        _practiceState.update { state ->
            state.copy(
                words = mergeWordUpdates(state.words, update.wordUpdates),
                current = update.current ?: state.current,
                wordProgress = update.wordProgress ?: state.wordProgress,
                flags = if (update.newFlags.isEmpty()) state.flags else state.flags + update.newFlags,
                attempt = maxOf(state.attempt, update.attempt),
            )
        }
        if (update.completedGraceStarted && practiceGraceJob == null) {
            practiceGraceJob = scope.launch {
                delay(PRACTICE_COMPLETE_GRACE_MS)
                if (_activeMode.value == ActiveRecitationMode.PRACTICE) {
                    stopPracticeAndAwait(HifzStopReason.COMPLETED)
                }
            }
        }
        val stop = update.shouldStopReason
        if (stop != null) {
            val mapped = when (stop) {
                PracticeStopReason.COMPLETED -> HifzStopReason.COMPLETED
                PracticeStopReason.NOT_FOUND -> HifzStopReason.NOT_FOUND
                PracticeStopReason.USER -> HifzStopReason.USER
            }
            stopPractice(mapped)
        }
    }

    private fun persistFollowAlongTakeIfNeeded(
        summary: HifzSessionSummary,
        marks: List<HifzWordMark>,
        dismissedEntries: List<HifzMistakeEntry>,
        reason: HifzStopReason,
    ): String? {
        val log = recitationLog ?: return null
        if (_uiState.value.temporaryPractice) return null
        val takeId = "follow-${UUID.randomUUID()}"
        val endedMs = wallClockNowMs()
        val ayat = summary.ayahs.mapNotNull { a ->
            if (a.correct == 0 && a.mistakes == 0 && a.peeked == 0) return@mapNotNull null
            RecitationTakeAyah(
                surah = a.surah.toUShort(),
                ayah = a.ayah.toUShort(),
                confidence = if (a.words > 0) a.correct.toDouble() / a.words.toDouble() else null,
            )
        }
        val peeksSnapshot = synchronized(recordedPeeks) { recordedPeeks.toList() }
        if (ayat.isEmpty() && marks.isEmpty() && peeksSnapshot.isEmpty() && dismissedEntries.isEmpty()) {
            return null
        }

        val wordRowsByPk = LinkedHashMap<String, RecitationWordResult>()
        val hidden = _uiState.value.hideText
        for (w in _uiState.value.words) {
            val (resultKind, mistakeKind) = when (w.status) {
                HifzWordStatus.REVEALED -> RecitationWordResultKind.CORRECT to null
                HifzWordStatus.MISTAKE ->
                    if (checkMistakesForTake) RecitationWordResultKind.MISTAKE to RecitationMistakeKind.WRONG else continue
                HifzWordStatus.SKIPPED ->
                    if (checkMistakesForTake) RecitationWordResultKind.MISTAKE to RecitationMistakeKind.MISSED else continue
                HifzWordStatus.PENDING,
                HifzWordStatus.CURRENT,
                -> continue
            }
            val pk = "${w.surah}:${w.ayah}:${w.wordPosition1Based}:0"
            wordRowsByPk[pk] = RecitationWordResult(
                takeId = takeId,
                surah = w.surah.toUShort(),
                ayah = w.ayah.toUShort(),
                word = w.wordPosition1Based.toUShort(),
                result = resultKind,
                kind = mistakeKind,
                hidden = hidden,
                atMs = endedMs,
                added = false,
            )
        }
        for (m in marks) {
            if (m.kind != HifzWordMarkKind.ADDED) continue
            val pk = "${m.surah}:${m.ayah}:${m.wordPosition1Based}:1"
            wordRowsByPk[pk] = RecitationWordResult(
                takeId = takeId,
                surah = m.surah.toUShort(),
                ayah = m.ayah.toUShort(),
                word = m.wordPosition1Based.toUShort(),
                result = if (m.status == HifzWordMarkStatus.CORRECTED) {
                    RecitationWordResultKind.CORRECTED
                } else {
                    RecitationWordResultKind.MISTAKE
                },
                kind = RecitationMistakeKind.ADDED,
                hidden = hidden,
                atMs = endedMs,
                added = true,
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
                hidden = hidden,
                atMs = endedMs,
                added = added,
            )
        }

        val record = RecitationTakeRecord(
            id = takeId,
            purpose = RecitationPurpose.FOLLOW,
            startedAtMs = if (sessionWallStartMs > 0L) sessionWallStartMs else endedMs,
            endedAtMs = endedMs,
            hidden = hidden,
            stopReason = reason.wireValue,
            expectedJson = null,
            ayat = ayat,
            flags = emptyList(),
            peeks = peeksSnapshot,
            stalls = emptyList(),
            words = wordRowsByPk.values.toList(),
        )
        return if (runCatching { log.logRecitationTakeV4(record) }.getOrDefault(false)) {
            takeId
        } else {
            null
        }
    }

    private fun persistIdentifyTakeIfNeeded(summary: IdentifySummary, reason: HifzStopReason) {
        val log = recitationLog ?: return
        val endedMs = wallClockNowMs()
        val record = RecitationTakeRecord(
            id = "identify-${UUID.randomUUID()}",
            purpose = RecitationPurpose.IDENTIFY,
            startedAtMs = if (sessionWallStartMs > 0L) sessionWallStartMs else endedMs,
            endedAtMs = endedMs,
            hidden = false,
            stopReason = reason.wireValue,
            expectedJson = null,
            ayat = summary.recitedAyat.map {
                RecitationTakeAyah(
                    surah = it.surah.toUShort(),
                    ayah = it.ayah.toUShort(),
                    confidence = it.confidence.toDouble(),
                )
            },
            flags = emptyList(),
            peeks = emptyList(),
            stalls = emptyList(),
            words = emptyList(),
        )
        runCatching { log.logRecitationTakeV4(record) }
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
            stalls = emptyList(),
            words = emptyList(),
        )
        runCatching { log.logRecitationTakeV4(record) }
    }

    private fun failFollowAlong(message: String) {
        audioCapture.stop()
        _uiState.update {
            it.copy(
                phase = HifzRecitationPhase.ERROR,
                lifecycleState = HifzLifecycleState.ERROR,
                isSpeechActive = false,
                micLevel = 0f,
                errorMessage = message,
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
