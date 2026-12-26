package com.bayaan.nativeapp.hifz

import android.util.Log
import com.bayaan.core.ffi.FfiHifzEngine
import com.bayaan.core.ffi.FfiHifzEngineInterface
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.hifzMarkAtChar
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

    override fun takeWordStates(): List<HifzWordState> = synchronized(lock) {
        // The recorder needs places and results, not the words' text.
        requireEngineLocked().takeWordStates().map { it.toAppModel(emptyList()) }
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

    override fun setPageHint(hint: HifzVerseRef?, pageAyat: List<HifzVerseRef>) = synchronized(lock) {
        requireEngineLocked().setPageHint(
            hintSurah = hint?.surah?.toUShort(),
            hintAyah = hint?.ayah?.toUShort(),
            pageAyat = pageAyat.map { it.toFfi() },
        )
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

internal fun HifzWordMarkKind.toFfi(): FfiHifzWordMarkKind = when (this) {
    HifzWordMarkKind.MISSED -> FfiHifzWordMarkKind.MISSED
    HifzWordMarkKind.WRONG -> FfiHifzWordMarkKind.WRONG
    HifzWordMarkKind.ADDED -> FfiHifzWordMarkKind.ADDED
}
