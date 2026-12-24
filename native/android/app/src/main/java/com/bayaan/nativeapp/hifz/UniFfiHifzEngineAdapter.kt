package com.bayaan.nativeapp.hifz

import android.util.Log
import com.bayaan.core.ffi.FfiHifzAutoPageTurn
import com.bayaan.core.ffi.FfiHifzAyahSummary
import com.bayaan.core.ffi.FfiHifzEngine
import com.bayaan.core.ffi.FfiHifzEngineInterface
import com.bayaan.core.ffi.FfiHifzJudgeAnswer
import com.bayaan.core.ffi.FfiHifzJudgePass
import com.bayaan.core.ffi.FfiHifzJudgeRequestLe
import com.bayaan.core.ffi.FfiHifzJudgeStats
import com.bayaan.core.ffi.FfiHifzJudgeStep
import com.bayaan.core.ffi.FfiHifzLifecycleState
import com.bayaan.core.ffi.FfiHifzLineWordCharSpan
import com.bayaan.core.ffi.FfiHifzMistakeKind
import com.bayaan.core.ffi.FfiHifzMistakeLogEntry
import com.bayaan.core.ffi.FfiHifzPcmStepLe
import com.bayaan.core.ffi.FfiHifzRecitedAyah
import com.bayaan.core.ffi.FfiHifzRevealedThrough
import com.bayaan.core.ffi.FfiHifzSessionSummary
import com.bayaan.core.ffi.FfiHifzStepDiffLe
import com.bayaan.core.ffi.FfiHifzStopReason
import com.bayaan.core.ffi.FfiHifzTailWindows
import com.bayaan.core.ffi.FfiHifzVerseRef
import com.bayaan.core.ffi.FfiHifzWordMark
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.core.ffi.FfiHifzWordState
import com.bayaan.core.ffi.FfiHifzWordStatus
import com.bayaan.core.ffi.FfiHifzWordVisibility
import com.bayaan.core.ffi.FfiIdentifyCandidate
import com.bayaan.core.ffi.FfiIdentifyConfig
import com.bayaan.core.ffi.FfiIdentifyStatus
import com.bayaan.core.ffi.FfiIdentifySummary
import com.bayaan.core.ffi.FfiIdentifyUpdate
import com.bayaan.core.ffi.FfiIdentifyWordProgress
import com.bayaan.core.ffi.FfiPracticeCorrectionFlag
import com.bayaan.core.ffi.FfiPracticeCorrectionKind
import com.bayaan.core.ffi.FfiPracticeCorrectionSource
import com.bayaan.core.ffi.FfiPracticeMode
import com.bayaan.core.ffi.FfiPracticeOutcome
import com.bayaan.core.ffi.FfiPracticeStopReason
import com.bayaan.core.ffi.FfiPracticeSummary
import com.bayaan.core.ffi.FfiPracticeTarget
import com.bayaan.core.ffi.FfiPracticeUpdate
import com.bayaan.core.ffi.FfiTilawaEngineVersion
import com.bayaan.core.ffi.hifzMarkAtChar
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.nativeapp.core.model.MushafScript
import java.io.Closeable

/**
 * Concrete Android [HifzEngineAdapter] wired 1:1 to M3's zero-boxing packed Little-Endian
 * [ByteArray] methods on Rust [FfiHifzEngine]:
 * - Follow-Along (`startFollowSessionV1`, `feedPcmChunkLe*`, `drainTailWindows`, `feedCtcLogitsLe*`, `finishSessionLe`)
 * - Full 2-pass `secondLook` Judge (`submitJudgeLogitsStepForCheckLe`, `submitPaddedJudgeLogitsForCheckLe`,
 *   `judgeFailOpenForCheckLe`, `tickJudgeTimeoutsLe`, `failOpenAllPendingJudgesLe`, `judgeStats`)
 * - Whole-Quran "Which Ayah?" Identify (`startIdentifySession`, `identifyFeedPcmChunkLe*`,
 *   `identifyDrainTailWindows`, `identifyFeedCtcLogitsLe`, `finishIdentifySession`)
 * - Targeted Ayah Practice (`startPracticeSession`, `practiceFeedPcmChunkLe*`,
 *   `practiceDrainTailWindows`, `practiceFeedCtcLogitsLe`, `practiceRetryAttempt`, `finishPracticeSession`)
 * - Reveal cursor, live canvas marks, dismissal (`dismissMistakeWithKind`), auto page-turn,
 *   identical ayat, top-level `hifzMarkAtChar`, and interruption/hold/watchdog lifecycle.
 *
 * Strictly fail-closed with ZERO fallback simulation, ZERO boxed short/float lists,
 * and Lock Hierarchy Rule 7 compliance (holds NO reference to `BayaanEngine` or
 * `AudioFocusCoordinator`).
 */
class UniFfiHifzEngineAdapter(
    initialEngine: FfiHifzEngineInterface? = null,
) : HifzEngineAdapter, Closeable {

    private val lock = Any()

    @Volatile
    private var rustEngine: FfiHifzEngineInterface? = initialEngine

    @Volatile
    private var passageWords: List<HifzPassageWord> = emptyList()

    override val isLoaded: Boolean
        get() = rustEngine != null

    // ── Reference & Threshold Loading ─────────────────────────────────────────

    override fun loadReference(refPath: String): Boolean = synchronized(lock) {
        if (refPath.isBlank()) return@synchronized false
        val loaded = try {
            FfiHifzEngine.newFromRefJson(refPath)
        } catch (err: UnsatisfiedLinkError) {
            Log.e(TAG, "libbayaan_ffi.so unavailable when loading Hifz reference ($refPath)", err)
            return@synchronized false
        } catch (err: Throwable) {
            Log.e(TAG, "Failed to load Rust Hifz reference from disk ($refPath)", err)
            return@synchronized false
        }
        replaceEngineLocked(loaded)
        true
    }

    override fun loadReferenceBytes(refBytes: ByteArray): Boolean = synchronized(lock) {
        if (refBytes.isEmpty()) return@synchronized false
        val loaded = try {
            FfiHifzEngine.newFromRefBytes(refBytes)
        } catch (err: UnsatisfiedLinkError) {
            Log.e(TAG, "libbayaan_ffi.so unavailable when loading Hifz reference bytes", err)
            return@synchronized false
        } catch (err: Throwable) {
            Log.e(TAG, "Failed to load Rust Hifz reference from bytes (${refBytes.size} B)", err)
            return@synchronized false
        }
        replaceEngineLocked(loaded)
        true
    }

    override fun loadSecondLookAlternativesJson(json: String): Int = synchronized(lock) {
        requireEngineLocked().loadSecondLookAlternativesJson(json).toInt()
    }

    override fun loadFollowerConstantsJson(
        v1ConstantsJson: String,
        followerConstantsNplJson: String,
    ) = synchronized(lock) {
        requireEngineLocked().loadFollowerConstantsJson(v1ConstantsJson, followerConstantsNplJson)
    }

    override fun referenceResidentBytes(): Long = synchronized(lock) {
        rustEngine?.referenceResidentBytes()?.toLong() ?: 0L
    }

    // ── Follow-Along (Packed-LE ByteArray) ────────────────────────────────────

    override fun startFollowSessionV1(
        passageWords: List<HifzPassageWord>,
        hideText: Boolean,
        enableSecondLook: Boolean,
        checkMistakes: Boolean,
    ): List<HifzWordState> = synchronized(lock) {
        require(passageWords.isNotEmpty()) { "Follow-along passageWords must not be empty" }
        val engine = requireEngineLocked()
        this.passageWords = passageWords
        val first = passageWords.first()
        val last = passageWords.last()
        engine.startFollowSessionV1(
            fromSurah = first.surah.toUShort(),
            fromAyah = first.ayah.toUShort(),
            toSurah = last.surah.toUShort(),
            toAyah = last.ayah.toUShort(),
            hideText = hideText,
            enableSecondLook = enableSecondLook,
            checkMistakes = checkMistakes,
        ).map { it.toAppModel(passageWords) }
    }

    override fun startFreeFollowSessionV1(
        pageWords: List<HifzPassageWord>,
        hint: HifzVerseRef?,
        hideText: Boolean,
        enableSecondLook: Boolean,
        checkMistakes: Boolean,
    ): List<HifzWordState> = synchronized(lock) {
        passageWords = pageWords
        requireEngineLocked().startFreeFollowSessionV1(
            hintSurah = hint?.surah?.toUShort(),
            hintAyah = hint?.ayah?.toUShort(),
            pageAyat = pageWords.map { HifzVerseRef(it.surah, it.ayah) }.distinct().map { it.toFfi() },
            hideText = hideText,
            enableSecondLook = enableSecondLook,
            checkMistakes = checkMistakes,
        ).map { it.toAppModel(pageWords) }
    }

    override fun isFollowLocked(): Boolean = synchronized(lock) {
        requireEngineLocked().isFollowLocked()
    }

    override fun feedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = synchronized(lock) {
        requireEvenPcmBytes(pcmI16Le)
        requireEngineLocked().feedPcmChunkLe(pcmI16Le).toAppModel(passageWords)
    }

    override fun feedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe =
        synchronized(lock) {
            requireEvenPcmBytes(pcmI16Le)
            requireEngineLocked()
                .feedPcmChunkLeAt(pcmI16Le, nowMs.coerceAtLeast(0L).toULong())
                .toAppModel(passageWords)
        }

    override fun drainTailWindows(): HifzTailWindowsLe = synchronized(lock) {
        requireEngineLocked().drainTailWindows().toAppModel()
    }

    override fun feedCtcLogitsLe(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int,
    ): HifzStepDiffLe = synchronized(lock) {
        requireAlignedF32Logits(logitsF32Le, frames, vocab)
        requireEngineLocked()
            .feedCtcLogitsLe(
                logitsF32Le = logitsF32Le,
                frames = frames.toUInt(),
                vocab = vocab.toUInt(),
            )
            .toAppModel(passageWords)
    }

    override fun feedCtcLogitsLeAt(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int,
        nowMs: Long,
    ): HifzStepDiffLe = synchronized(lock) {
        requireAlignedF32Logits(logitsF32Le, frames, vocab)
        requireEngineLocked()
            .feedCtcLogitsLeAt(
                logitsF32Le = logitsF32Le,
                frames = frames.toUInt(),
                vocab = vocab.toUInt(),
                nowMs = nowMs.coerceAtLeast(0L).toULong(),
            )
            .toAppModel(passageWords)
    }

    override fun finishSessionLe(): HifzStepDiffLe = synchronized(lock) {
        requireEngineLocked().finishSessionLe().toAppModel(passageWords)
    }

    // ── 2-Pass `secondLook` Judge (Packed-LE ByteArray) ───────────────────────

    override fun submitJudgeLogitsLe(
        wordIndex: Int,
        logProbsF32Le: ByteArray,
        frames: Int,
    ): HifzStepDiffLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireAlignedF32Logits(logProbsF32Le, frames, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
        requireEngineLocked()
            .submitJudgeLogitsLe(
                wordIndex = wordIndex.toUInt(),
                logProbsF32Le = logProbsF32Le,
                frames = frames.toUInt(),
            )
            .toAppModel(passageWords)
    }

    override fun submitJudgeLogitsStepLe(
        wordIndex: Int,
        logProbsF32Le: ByteArray,
        frames: Int,
    ): HifzJudgeStepLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireAlignedF32Logits(logProbsF32Le, frames, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
        requireEngineLocked()
            .submitJudgeLogitsStepLe(
                wordIndex = wordIndex.toUInt(),
                logProbsF32Le = logProbsF32Le,
                frames = frames.toUInt(),
            )
            .toAppModel(passageWords)
    }

    override fun submitJudgeLogitsStepLeAt(
        wordIndex: Int,
        logProbsF32Le: ByteArray,
        frames: Int,
        nowMs: Long,
    ): HifzJudgeStepLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireAlignedF32Logits(logProbsF32Le, frames, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
        requireEngineLocked()
            .submitJudgeLogitsStepLeAt(
                wordIndex = wordIndex.toUInt(),
                logProbsF32Le = logProbsF32Le,
                frames = frames.toUInt(),
                nowMs = nowMs.coerceAtLeast(0L).toULong(),
            )
            .toAppModel(passageWords)
    }

    override fun submitJudgeLogitsStepForCheckLe(
        wordIndex: Int,
        checkId: Long,
        isAdded: Boolean,
        logProbsF32Le: ByteArray,
        frames: Int,
        nowMs: Long,
    ): HifzJudgeStepLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireAlignedF32Logits(logProbsF32Le, frames, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
        requireEngineLocked()
            .submitJudgeLogitsStepForCheckLe(
                wordIndex = wordIndex.toUInt(),
                checkId = checkId.coerceAtLeast(0L).toULong(),
                isAdded = isAdded,
                logProbsF32Le = logProbsF32Le,
                frames = frames.toUInt(),
                nowMs = nowMs.coerceAtLeast(0L).toULong(),
            )
            .toAppModel(passageWords)
    }

    override fun submitPaddedJudgeLogitsLe(
        wordIndex: Int,
        logProbsF32Le: ByteArray,
        frames: Int,
    ): HifzStepDiffLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireAlignedF32Logits(logProbsF32Le, frames, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
        requireEngineLocked()
            .submitPaddedJudgeLogitsLe(
                wordIndex = wordIndex.toUInt(),
                logProbsF32Le = logProbsF32Le,
                frames = frames.toUInt(),
            )
            .toAppModel(passageWords)
    }

    override fun submitPaddedJudgeLogitsForCheckLe(
        wordIndex: Int,
        checkId: Long,
        logProbsF32Le: ByteArray,
        frames: Int,
    ): HifzStepDiffLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireAlignedF32Logits(logProbsF32Le, frames, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
        requireEngineLocked()
            .submitPaddedJudgeLogitsForCheckLe(
                wordIndex = wordIndex.toUInt(),
                checkId = checkId.coerceAtLeast(0L).toULong(),
                logProbsF32Le = logProbsF32Le,
                frames = frames.toUInt(),
            )
            .toAppModel(passageWords)
    }

    override fun judgeFailOpenLe(wordIndex: Int): HifzStepDiffLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireEngineLocked().judgeFailOpenLe(wordIndex.toUInt()).toAppModel(passageWords)
    }

    override fun judgeFailOpenForCheckLe(
        wordIndex: Int,
        checkId: Long,
        isAdded: Boolean,
    ): HifzStepDiffLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireEngineLocked()
            .judgeFailOpenForCheckLe(
                wordIndex = wordIndex.toUInt(),
                checkId = checkId.coerceAtLeast(0L).toULong(),
                isAdded = isAdded,
            )
            .toAppModel(passageWords)
    }

    override fun tickJudgeTimeoutsLe(elapsedMs: Long): HifzStepDiffLe = synchronized(lock) {
        requireEngineLocked()
            .tickJudgeTimeoutsLe(elapsedMs.coerceAtLeast(0L).toULong())
            .toAppModel(passageWords)
    }

    override fun failOpenAllPendingJudgesLe(): HifzStepDiffLe = synchronized(lock) {
        requireEngineLocked().failOpenAllPendingJudgesLe().toAppModel(passageWords)
    }

    override fun judgeStats(): HifzJudgeStats = synchronized(lock) {
        requireEngineLocked().judgeStats().toAppModel()
    }

    // ── Hide/Reveal, Marks, Dismissal, Auto Page-Turn & Hit-Testing ───────────

    override fun setHideText(hidden: Boolean): List<HifzWordState> = synchronized(lock) {
        requireEngineLocked().setHideText(hidden).map { it.toAppModel(passageWords) }
    }

    override fun isCheckMistakes(): Boolean = synchronized(lock) {
        requireEngineLocked().isCheckMistakes()
    }

    override fun peekNextWord(): List<HifzWordState> = synchronized(lock) {
        requireEngineLocked().peekNextWord().map { it.toAppModel(passageWords) }
    }

    override fun peekNextAyah(): List<HifzWordState> = synchronized(lock) {
        requireEngineLocked().peekNextAyah().map { it.toAppModel(passageWords) }
    }

    override fun snapshot(): List<HifzWordState> = synchronized(lock) {
        requireEngineLocked().snapshot().map { it.toAppModel(passageWords) }
    }

    override fun summary(): HifzSessionSummary = synchronized(lock) {
        requireEngineLocked().summary().toAppModel()
    }

    override fun revealedThrough(): HifzRevealedThrough? = synchronized(lock) {
        requireEngineLocked().revealedThrough()?.toAppModel()
    }

    override fun isWordRevealed(surah: Int, ayah: Int, position1Based: Int): Boolean =
        synchronized(lock) {
            requireEngineLocked().isWordRevealed(
                surah = surah.toUShort(),
                ayah = ayah.toUShort(),
                position1based = position1Based.toUShort(),
            )
        }

    override fun activeMarks(): List<HifzWordMark> = synchronized(lock) {
        requireEngineLocked().activeMarks().map { it.toAppModel() }
    }

    override fun dismissMistake(wordIndex: Int): HifzStepDiffLe = synchronized(lock) {
        require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
        requireEngineLocked().dismissMistake(wordIndex.toUInt()).toAppModel(passageWords)
    }

    override fun dismissMistakeWithKind(wordIndex: Int, added: Boolean): HifzStepDiffLe =
        synchronized(lock) {
            require(wordIndex >= 0) { "wordIndex must be >= 0 (got $wordIndex)" }
            requireEngineLocked()
                .dismissMistakeWithKind(wordIndex.toUInt(), added)
                .toAppModel(passageWords)
        }

    override fun dismissedMistakes(): List<HifzMistakeEntry> = synchronized(lock) {
        requireEngineLocked().dismissedMistakes().map { it.toAppModel() }
    }

    override fun setCurrentMushafPage(page: Int) = synchronized(lock) {
        requireEngineLocked().setCurrentMushafPage(page.coerceIn(1, 604).toUShort())
    }

    override fun checkAutoPageTurn(script: MushafScript): HifzAutoPageTurn? = synchronized(lock) {
        requireEngineLocked().checkAutoPageTurn(script.toFfi())?.toAppModel()
    }

    override fun identicalAyatOf(surah: Int, ayah: Int): List<HifzVerseRef> = synchronized(lock) {
        requireEngineLocked()
            .identicalAyatOf(surah.toUShort(), ayah.toUShort())
            .map { it.toAppModel() }
    }

    override fun markAtChar(
        spans: List<HifzLineWordCharSpan>,
        charIndex: Int,
        marks: List<HifzWordMark>,
    ): HifzWordMark? {
        if (spans.isEmpty() || marks.isEmpty() || charIndex < 0) return null
        return hifzMarkAtChar(
            spans = spans.map { it.toFfi() },
            charIndex = charIndex.toUInt(),
            marks = marks.map { it.toFfi() },
        )?.toAppModel()
    }

    // ── Interruption / Hold / Watchdog Lifecycle ──────────────────────────────

    override fun onInterruptionBegan(nowMs: Long): Boolean = synchronized(lock) {
        requireEngineLocked().onInterruptionBegan(nowMs.coerceAtLeast(0L).toULong())
    }

    override fun onInterruptionEnded(nowMs: Long, micResumed: Boolean): HifzStopReason? =
        synchronized(lock) {
            requireEngineLocked()
                .onInterruptionEnded(nowMs.coerceAtLeast(0L).toULong(), micResumed)
                ?.toAppModel()
        }

    override fun holdSession(): Boolean = synchronized(lock) {
        requireEngineLocked().holdSession()
    }

    override fun releaseSession(nowMs: Long): Boolean = synchronized(lock) {
        requireEngineLocked().releaseSession(nowMs.coerceAtLeast(0L).toULong())
    }

    override fun checkWatchdog(nowMs: Long): HifzStopReason? = synchronized(lock) {
        requireEngineLocked().checkWatchdog(nowMs.coerceAtLeast(0L).toULong())?.toAppModel()
    }

    override fun sessionLifecycleState(): HifzLifecycleState = synchronized(lock) {
        rustEngine?.sessionLifecycleState()?.toAppModel() ?: HifzLifecycleState.IDLE
    }

    // ── Whole-Quran "Which Ayah?" Identify Streaming ──────────────────────────

    override fun startIdentifySession(config: IdentifyConfig) = synchronized(lock) {
        requireEngineLocked().startIdentifySession(config.toFfi())
    }

    override fun identifyFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = synchronized(lock) {
        requireEvenPcmBytes(pcmI16Le)
        requireEngineLocked().identifyFeedPcmChunkLe(pcmI16Le).toAppModel(emptyList())
    }

    override fun identifyFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe =
        synchronized(lock) {
            requireEvenPcmBytes(pcmI16Le)
            requireEngineLocked()
                .identifyFeedPcmChunkLeAt(pcmI16Le, nowMs.coerceAtLeast(0L).toULong())
                .toAppModel(emptyList())
        }

    override fun identifyDrainTailWindows(): HifzTailWindowsLe = synchronized(lock) {
        requireEngineLocked().identifyDrainTailWindows().toAppModel()
    }

    override fun identifyFeedCtcLogitsLe(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int,
    ): IdentifyUpdate = synchronized(lock) {
        requireAlignedF32Logits(logitsF32Le, frames, vocab)
        requireEngineLocked()
            .identifyFeedCtcLogitsLe(
                logitsF32Le = logitsF32Le,
                frames = frames.toUInt(),
                vocab = vocab.toUInt(),
            )
            .toAppModel()
    }

    override fun finishIdentifySession(): IdentifySummary = synchronized(lock) {
        requireEngineLocked().finishIdentifySession().toAppModel()
    }

    // ── Targeted Ayah Practice Streaming ──────────────────────────────────────

    override fun startPracticeSession(
        target: PracticeTarget,
        passageWords: List<HifzPassageWord>,
    ): List<HifzWordState> = synchronized(lock) {
        this.passageWords = passageWords
        requireEngineLocked()
            .startPracticeSession(target.toFfi())
            .map { it.toAppModel(passageWords) }
    }

    override fun practiceFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = synchronized(lock) {
        requireEvenPcmBytes(pcmI16Le)
        requireEngineLocked().practiceFeedPcmChunkLe(pcmI16Le).toAppModel(passageWords)
    }

    override fun practiceFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe =
        synchronized(lock) {
            requireEvenPcmBytes(pcmI16Le)
            requireEngineLocked()
                .practiceFeedPcmChunkLeAt(pcmI16Le, nowMs.coerceAtLeast(0L).toULong())
                .toAppModel(passageWords)
        }

    override fun practiceDrainTailWindows(): HifzTailWindowsLe = synchronized(lock) {
        requireEngineLocked().practiceDrainTailWindows().toAppModel()
    }

    override fun practiceFeedCtcLogitsLe(
        logitsF32Le: ByteArray,
        frames: Int,
        vocab: Int,
    ): PracticeUpdate = synchronized(lock) {
        requireAlignedF32Logits(logitsF32Le, frames, vocab)
        requireEngineLocked()
            .practiceFeedCtcLogitsLe(
                logitsF32Le = logitsF32Le,
                frames = frames.toUInt(),
                vocab = vocab.toUInt(),
            )
            .toAppModel(passageWords)
    }

    override fun practiceRetryAttempt(): List<HifzWordState> = synchronized(lock) {
        requireEngineLocked().practiceRetryAttempt().map { it.toAppModel(passageWords) }
    }

    override fun practiceAttempt(): Int = synchronized(lock) {
        requireEngineLocked().practiceAttempt().toInt()
    }

    override fun finishPracticeSession(): PracticeSummary = synchronized(lock) {
        requireEngineLocked().finishPracticeSession().toAppModel()
    }

    override fun close() = synchronized(lock) {
        replaceEngineLocked(null)
        passageWords = emptyList()
    }

    // ── Internal Validation & Lifecycle Helpers ───────────────────────────────

    private fun requireEngineLocked(): FfiHifzEngineInterface =
        rustEngine ?: throw IllegalStateException(
            "Rust FfiHifzEngine is not loaded; call loadReference() or loadReferenceBytes() first.",
        )

    private fun replaceEngineLocked(next: FfiHifzEngineInterface?) {
        val previous = rustEngine
        rustEngine = next
        if (previous !== next) {
            runCatching { (previous as? AutoCloseable)?.close() }
        }
    }

    private fun requireEvenPcmBytes(pcmI16Le: ByteArray) {
        require(pcmI16Le.size % TilawaTensorSpec.PCM_BYTES_PER_SAMPLE == 0) {
            "Packed i16 LE PCM byte length must be even (got ${pcmI16Le.size})"
        }
    }

    private fun requireAlignedF32Logits(logitsF32Le: ByteArray, frames: Int, vocab: Int) {
        require(frames >= 0 && vocab > 0) {
            "Invalid logits shape: frames=$frames, vocab=$vocab"
        }
        require(logitsF32Le.size % TilawaTensorSpec.FLOAT_BYTES == 0) {
            "Packed f32 LE logits byte length must be a multiple of 4 (got ${logitsF32Le.size})"
        }
        val expectedBytes = frames.toLong() * vocab.toLong() * TilawaTensorSpec.FLOAT_BYTES.toLong()
        require(logitsF32Le.size.toLong() == expectedBytes) {
            "Packed f32 LE logits length mismatch: expected $expectedBytes bytes " +
                "for [$frames, $vocab], got ${logitsF32Le.size}"
        }
    }

    private companion object {
        const val TAG = "UniFfiHifzAdapter"
    }
}

// ── FFI <-> App Model Projections (Zero Boxing) ───────────────────────────────

private fun MushafScript.toFfi(): FfiMushafScript = when (this) {
    MushafScript.MADANI_1405 -> FfiMushafScript.MADANI1405
    MushafScript.MADANI_1421 -> FfiMushafScript.MADANI1421
    MushafScript.MADANI_1441 -> FfiMushafScript.MADANI1441
    MushafScript.INDO_PAK -> FfiMushafScript.INDO_PAK
    MushafScript.QCF_V1 -> FfiMushafScript.QCF_V1
    MushafScript.QCF_V2 -> FfiMushafScript.QCF_V2
}

private fun TilawaEngineVersion.toFfi(): FfiTilawaEngineVersion = when (this) {
    TilawaEngineVersion.V1 -> FfiTilawaEngineVersion.V1
    TilawaEngineVersion.V0 -> FfiTilawaEngineVersion.V0
}

private fun FfiTilawaEngineVersion.toAppModel(): TilawaEngineVersion = when (this) {
    FfiTilawaEngineVersion.V1 -> TilawaEngineVersion.V1
    FfiTilawaEngineVersion.V0 -> TilawaEngineVersion.V0
}

private fun FfiHifzWordStatus.toAppModel(): HifzWordStatus = when (this) {
    FfiHifzWordStatus.PENDING -> HifzWordStatus.PENDING
    FfiHifzWordStatus.REVEALED -> HifzWordStatus.REVEALED
    FfiHifzWordStatus.CURRENT -> HifzWordStatus.CURRENT
    FfiHifzWordStatus.MISTAKE -> HifzWordStatus.MISTAKE
    FfiHifzWordStatus.SKIPPED -> HifzWordStatus.SKIPPED
}

private fun FfiHifzWordVisibility.toAppModel(): HifzWordVisibility = when (this) {
    FfiHifzWordVisibility.HIDDEN -> HifzWordVisibility.HIDDEN
    FfiHifzWordVisibility.BLURRED -> HifzWordVisibility.BLURRED
    FfiHifzWordVisibility.VISIBLE -> HifzWordVisibility.VISIBLE
}

private fun FfiHifzMistakeKind.toAppModel(): HifzMistakeKind = when (this) {
    FfiHifzMistakeKind.WRONG -> HifzMistakeKind.WRONG
    FfiHifzMistakeKind.OMITTED -> HifzMistakeKind.OMITTED
    FfiHifzMistakeKind.ADDED -> HifzMistakeKind.ADDED
}

private fun FfiHifzWordMarkKind.toAppModel(): HifzWordMarkKind = when (this) {
    FfiHifzWordMarkKind.MISSED -> HifzWordMarkKind.MISSED
    FfiHifzWordMarkKind.WRONG -> HifzWordMarkKind.WRONG
    FfiHifzWordMarkKind.ADDED -> HifzWordMarkKind.ADDED
}

private fun HifzWordMarkKind.toFfi(): FfiHifzWordMarkKind = when (this) {
    HifzWordMarkKind.MISSED -> FfiHifzWordMarkKind.MISSED
    HifzWordMarkKind.WRONG -> FfiHifzWordMarkKind.WRONG
    HifzWordMarkKind.ADDED -> FfiHifzWordMarkKind.ADDED
}

private fun FfiHifzWordMarkStatus.toAppModel(): HifzWordMarkStatus = when (this) {
    FfiHifzWordMarkStatus.SUSPECT -> HifzWordMarkStatus.SUSPECT
    FfiHifzWordMarkStatus.CHECKING -> HifzWordMarkStatus.CHECKING
    FfiHifzWordMarkStatus.MISTAKE -> HifzWordMarkStatus.MISTAKE
    FfiHifzWordMarkStatus.CORRECTED -> HifzWordMarkStatus.CORRECTED
    FfiHifzWordMarkStatus.NOTED -> HifzWordMarkStatus.NOTED
}

private fun HifzWordMarkStatus.toFfi(): FfiHifzWordMarkStatus = when (this) {
    HifzWordMarkStatus.SUSPECT -> FfiHifzWordMarkStatus.SUSPECT
    HifzWordMarkStatus.CHECKING -> FfiHifzWordMarkStatus.CHECKING
    HifzWordMarkStatus.MISTAKE -> FfiHifzWordMarkStatus.MISTAKE
    HifzWordMarkStatus.CORRECTED -> FfiHifzWordMarkStatus.CORRECTED
    HifzWordMarkStatus.NOTED -> FfiHifzWordMarkStatus.NOTED
}

private fun FfiHifzJudgePass.toAppModel(): HifzJudgePass = when (this) {
    FfiHifzJudgePass.FIRST_PASS -> HifzJudgePass.FIRST_PASS
    FfiHifzJudgePass.PADDED_WORD -> HifzJudgePass.PADDED_WORD
}

private fun FfiHifzJudgeAnswer.toAppModel(): HifzJudgeAnswer = when (this) {
    FfiHifzJudgeAnswer.FITS -> HifzJudgeAnswer.FITS
    FfiHifzJudgeAnswer.WRONG -> HifzJudgeAnswer.WRONG
    FfiHifzJudgeAnswer.ABSENT -> HifzJudgeAnswer.ABSENT
    FfiHifzJudgeAnswer.NEITHER -> HifzJudgeAnswer.NEITHER
}

private fun FfiHifzLifecycleState.toAppModel(): HifzLifecycleState = when (this) {
    FfiHifzLifecycleState.IDLE -> HifzLifecycleState.IDLE
    FfiHifzLifecycleState.DOWNLOADING -> HifzLifecycleState.DOWNLOADING
    FfiHifzLifecycleState.LOADING -> HifzLifecycleState.LOADING
    FfiHifzLifecycleState.LISTENING -> HifzLifecycleState.LISTENING
    FfiHifzLifecycleState.PAUSED -> HifzLifecycleState.PAUSED
    FfiHifzLifecycleState.HELD -> HifzLifecycleState.HELD
    FfiHifzLifecycleState.STOPPING -> HifzLifecycleState.STOPPING
    FfiHifzLifecycleState.ERROR -> HifzLifecycleState.ERROR
}

private fun FfiHifzStopReason.toAppModel(): HifzStopReason = when (this) {
    FfiHifzStopReason.USER -> HifzStopReason.USER
    FfiHifzStopReason.COMPLETED -> HifzStopReason.COMPLETED
    FfiHifzStopReason.NOT_FOUND -> HifzStopReason.NOT_FOUND
    FfiHifzStopReason.MIC_SILENT -> HifzStopReason.MIC_SILENT
    FfiHifzStopReason.INTERRUPTION -> HifzStopReason.INTERRUPTION
    FfiHifzStopReason.BACKGROUND -> HifzStopReason.BACKGROUND
    FfiHifzStopReason.SUPERSEDED -> HifzStopReason.SUPERSEDED
    FfiHifzStopReason.MODEL_REMOVED -> HifzStopReason.MODEL_REMOVED
}

private fun FfiHifzVerseRef.toAppModel(): HifzVerseRef =
    HifzVerseRef(surah = surah.toInt(), ayah = ayah.toInt())

private fun HifzVerseRef.toFfi(): FfiHifzVerseRef =
    FfiHifzVerseRef(surah = surah.toUShort(), ayah = ayah.toUShort())

private fun FfiHifzWordState.toAppModel(passage: List<HifzPassageWord>): HifzWordState {
    val idx = index.toInt()
    val s = surah.toInt()
    val a = ayah.toInt()
    val w = wordInAyah.toInt()
    val matchedText = passage.getOrNull(idx)
        ?.takeIf { it.surah == s && it.ayah == a && it.wordInAyah == w }
        ?.arabicText
        ?: passage.firstOrNull { it.surah == s && it.ayah == a && it.wordInAyah == w }?.arabicText
        ?: ""
    return HifzWordState(
        index = idx,
        surah = s,
        ayah = a,
        wordInAyah = w,
        arabicText = matchedText,
        status = status.toAppModel(),
        visibility = visibility.toAppModel(),
        peeked = peeked,
    )
}

private fun FfiHifzWordMark.toAppModel(): HifzWordMark = HifzWordMark(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    word = word.toInt(),
    totalWords = totalWords.toInt(),
    kind = kind.toAppModel(),
    status = status.toAppModel(),
    sinceMs = sinceMs.toLong(),
)

private fun HifzWordMark.toFfi(): FfiHifzWordMark = FfiHifzWordMark(
    surah = surah.toUShort(),
    ayah = ayah.toUShort(),
    word = word.toUShort(),
    totalWords = totalWords.toUShort(),
    kind = kind.toFfi(),
    status = status.toFfi(),
    sinceMs = sinceMs.coerceAtLeast(0L).toULong(),
)

private fun HifzLineWordCharSpan.toFfi(): FfiHifzLineWordCharSpan = FfiHifzLineWordCharSpan(
    startChar = startChar.coerceAtLeast(0).toUInt(),
    wordEndChar = wordEndChar.coerceAtLeast(0).toUInt(),
    surah = surah.toUShort(),
    ayah = ayah.toUShort(),
    wordPosition1based = wordPosition1Based.toUShort(),
)

private fun FfiHifzRevealedThrough.toAppModel(): HifzRevealedThrough = HifzRevealedThrough(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    position = position.toInt(),
)

private fun FfiHifzAutoPageTurn.toAppModel(): HifzAutoPageTurn = HifzAutoPageTurn(
    fromPage = fromPage.toInt(),
    toPage = toPage.toInt(),
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordInAyah = wordInAyah.toInt(),
)

private fun FfiHifzMistakeLogEntry.toAppModel(): HifzMistakeEntry = HifzMistakeEntry(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordInAyah = wordInAyah.toInt(),
    index = index.toInt(),
    kind = kind.toAppModel(),
    confidence = confidence,
    resolved = resolved,
    dismissed = dismissed,
)

private fun FfiHifzAyahSummary.toAppModel(): HifzAyahSummary = HifzAyahSummary(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    words = words.toInt(),
    correct = correct.toInt(),
    mistakes = mistakes.toInt(),
    peeked = peeked.toInt(),
)

private fun FfiHifzSessionSummary.toAppModel(): HifzSessionSummary = HifzSessionSummary(
    totalWords = totalWords.toInt(),
    attempted = attempted.toInt(),
    correct = correct.toInt(),
    wrong = wrong.toInt(),
    skipped = skipped.toInt(),
    peeks = peeks.toInt(),
    accuracyPercent = accuracyPercent,
    progress = progress,
    ayahs = ayahs.map { it.toAppModel() },
    mistakeLog = mistakeLog.map { it.toAppModel() },
)

private fun FfiHifzJudgeStats.toAppModel(): HifzJudgeStats = HifzJudgeStats(
    wakes = wakes.toInt(),
    firstPasses = firstPasses.toInt(),
    paddedLooks = paddedLooks.toInt(),
    shown = shown.toInt(),
    cancelled = cancelled.toInt(),
    failedOpen = failedOpen.toInt(),
    timeouts = timeouts.toInt(),
    droppedQueueFull = droppedQueueFull.toInt(),
    pendingCount = pendingCount.toInt(),
)

private fun FfiHifzJudgeRequestLe.toAppModel(): HifzJudgeRequestLe = HifzJudgeRequestLe(
    pass = pass.toAppModel(),
    wordIndex = wordIndex.toInt(),
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordInAyah = wordInAyah.toInt(),
    fbankF32Le = fbankF32Le,
    fbankFrames = fbankFrames.toInt(),
    timeoutMs = timeoutMs.toLong(),
    checkId = checkId.toLong(),
    isAdded = isAdded,
)

private fun FfiHifzPcmStepLe.toAppModel(passage: List<HifzPassageWord>): HifzPcmStepLe =
    HifzPcmStepLe(
        level = level,
        isSpeech = isSpeech,
        snrDb = snrDb,
        fbankWindowsF32Le = fbankWindowsF32Le,
        windowCount = windowCount.toInt(),
        wordUpdates = wordUpdates.map { it.toAppModel(passage) },
        judgeRequests = judgeRequests.map { it.toAppModel() },
        shouldStopReason = shouldStopReason?.toAppModel(),
    )

private fun FfiHifzTailWindows.toAppModel(): HifzTailWindowsLe = HifzTailWindowsLe(
    fbankWindowsF32Le = fbankWindowsF32Le,
    windowCount = windowCount.toInt(),
)

private fun FfiHifzStepDiffLe.toAppModel(passage: List<HifzPassageWord>): HifzStepDiffLe =
    HifzStepDiffLe(
        wordUpdates = wordUpdates.map { it.toAppModel(passage) },
        newMistakes = newMistakes.map { it.toAppModel() },
        judgeRequests = judgeRequests.map { it.toAppModel() },
        restartedAt = restartedAt?.toInt(),
        summary = summary.toAppModel(),
    )

private fun FfiHifzJudgeStep.toAppModel(passage: List<HifzPassageWord>): HifzJudgeStepLe =
    HifzJudgeStepLe(
        diff = diff.toAppModel(passage),
        answer = answer.toAppModel(),
        perLetter = perLetter,
        startFrame = startFrame,
        endFrame = endFrame,
        paddedRequest = paddedRequest?.toAppModel(),
    )

private fun FfiHifzRecitedAyah.toAppModel(): HifzRecitedAyah = HifzRecitedAyah(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    confidence = confidence,
)

private fun IdentifyConfig.toFfi(): FfiIdentifyConfig = FfiIdentifyConfig(
    hintSurah = hintSurah?.toUShort(),
    hintAyah = hintAyah?.toUShort(),
    timeoutMs = timeoutMs.coerceAtLeast(0L).toULong(),
    engineVersion = engineVersion.toFfi(),
)

private fun FfiIdentifyStatus.toAppModel(): IdentifyStatus = when (this) {
    FfiIdentifyStatus.LISTENING -> IdentifyStatus.LISTENING
    FfiIdentifyStatus.FOUND -> IdentifyStatus.FOUND
    FfiIdentifyStatus.NOT_FOUND -> IdentifyStatus.NOT_FOUND
    FfiIdentifyStatus.STOPPED -> IdentifyStatus.STOPPED
}

private fun FfiIdentifyCandidate.toAppModel(): IdentifyCandidate = IdentifyCandidate(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    confidence = confidence,
    matchedWords = matchedWords.toInt(),
    totalWords = totalWords.toInt(),
    twins = twins.map { it.toAppModel() },
)

private fun FfiIdentifyWordProgress.toAppModel(): IdentifyWordProgress = IdentifyWordProgress(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordIndex = wordIndex.toInt(),
    totalWords = totalWords.toInt(),
    matchedIndices = matchedIndices.map { it.toInt() },
)

private fun FfiIdentifyUpdate.toAppModel(): IdentifyUpdate = IdentifyUpdate(
    status = status.toAppModel(),
    verseCandidates = verseCandidates.map { it.toAppModel() },
    wordProgress = wordProgress?.toAppModel(),
    matched = matched?.toAppModel(),
    current = current?.toAppModel(),
    twins = twins.map { it.toAppModel() },
    elapsedMs = elapsedMs.toLong(),
)

private fun FfiIdentifySummary.toAppModel(): IdentifySummary = IdentifySummary(
    status = status.toAppModel(),
    matched = matched?.toAppModel(),
    current = current?.toAppModel(),
    twins = twins.map { it.toAppModel() },
    candidates = candidates.map { it.toAppModel() },
    recitedAyat = recitedAyat.map { it.toAppModel() },
    timeToMatchMs = timeToMatchMs?.toLong(),
    listenedMs = listenedMs.toLong(),
    engineVersion = engineVersion.toAppModel(),
)

private fun PracticeMode.toFfi(): FfiPracticeMode = when (this) {
    PracticeMode.CORRECTION -> FfiPracticeMode.CORRECTION
    PracticeMode.TRACKING -> FfiPracticeMode.TRACKING
}

private fun PracticeTarget.toFfi(): FfiPracticeTarget = FfiPracticeTarget(
    fromSurah = fromSurah?.toUShort(),
    fromAyah = fromAyah?.toUShort(),
    toSurah = toSurah?.toUShort(),
    toAyah = toAyah?.toUShort(),
    mode = mode.toFfi(),
    accept = accept.map { it.toFfi() },
    timeoutMs = timeoutMs.coerceAtLeast(0L).toULong(),
    dismissedFlagKeys = dismissedFlagKeys,
    engineVersion = engineVersion.toFfi(),
)

private fun FfiPracticeOutcome.toAppModel(): PracticeOutcome = when (this) {
    FfiPracticeOutcome.CLEAN -> PracticeOutcome.CLEAN
    FfiPracticeOutcome.FLAGGED -> PracticeOutcome.FLAGGED
    FfiPracticeOutcome.PARTIAL -> PracticeOutcome.PARTIAL
    FfiPracticeOutcome.OTHER -> PracticeOutcome.OTHER
    FfiPracticeOutcome.NOTHING -> PracticeOutcome.NOTHING
}

private fun FfiPracticeStopReason.toAppModel(): PracticeStopReason = when (this) {
    FfiPracticeStopReason.NOT_FOUND -> PracticeStopReason.NOT_FOUND
    FfiPracticeStopReason.COMPLETED -> PracticeStopReason.COMPLETED
    FfiPracticeStopReason.USER -> PracticeStopReason.USER
}

private fun FfiPracticeCorrectionKind.toAppModel(): PracticeCorrectionKind = when (this) {
    FfiPracticeCorrectionKind.POSSIBLE_SKIPPED_AYAH -> PracticeCorrectionKind.POSSIBLE_SKIPPED_AYAH
    FfiPracticeCorrectionKind.POSSIBLE_OMISSION -> PracticeCorrectionKind.POSSIBLE_OMISSION
    FfiPracticeCorrectionKind.POSSIBLE_SUBSTITUTION -> PracticeCorrectionKind.POSSIBLE_SUBSTITUTION
}

private fun FfiPracticeCorrectionSource.toAppModel(): PracticeCorrectionSource = when (this) {
    FfiPracticeCorrectionSource.AYAH_ORDER -> PracticeCorrectionSource.AYAH_ORDER
    FfiPracticeCorrectionSource.SIMILAR_VERSE -> PracticeCorrectionSource.SIMILAR_VERSE
    FfiPracticeCorrectionSource.WORD -> PracticeCorrectionSource.WORD
}

private fun FfiPracticeCorrectionFlag.toAppModel(): PracticeCorrectionFlag = PracticeCorrectionFlag(
    kind = kind.toAppModel(),
    shownKind = shownKind,
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    word = word.toInt(),
    totalWords = totalWords.toInt(),
    source = source.toAppModel(),
    key = key,
)

private fun FfiPracticeUpdate.toAppModel(passage: List<HifzPassageWord>): PracticeUpdate =
    PracticeUpdate(
        wordUpdates = wordUpdates.map { it.toAppModel(passage) },
        current = current?.toAppModel(),
        wordProgress = wordProgress?.toAppModel(),
        verseMatches = verseMatches.map { it.toAppModel() },
        newFlags = newFlags.map { it.toAppModel() },
        attempt = attempt.toInt(),
        completedGraceStarted = completedGraceStarted,
        shouldStopReason = shouldStopReason?.toAppModel(),
        elapsedMs = elapsedMs.toLong(),
    )

private fun FfiPracticeSummary.toAppModel(): PracticeSummary = PracticeSummary(
    outcome = outcome.toAppModel(),
    flags = flags.map { it.toAppModel() },
    recited = recited.map { it.toAppModel() },
    attempt = attempt.toInt(),
    totalWords = totalWords.toInt(),
    correctWords = correctWords.toInt(),
    accuracyPercent = accuracyPercent,
    listenedMs = listenedMs.toLong(),
    engineVersion = engineVersion.toAppModel(),
)
