package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.core.models.RecitationTakeRecord
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.model.MushafScript
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

@OptIn(ExperimentalCoroutinesApi::class)
class HifzRecitationControllerTest {

    @get:Rule
    val tempFolder = TemporaryFolder()

    internal companion object {
        val fatiha1 = listOf(
            HifzPassageWord(1, 1, 0, "بِسْمِ"),
            HifzPassageWord(1, 1, 1, "ٱللَّهِ"),
            HifzPassageWord(1, 1, 2, "ٱلرَّحْمَـٰنِ"),
            HifzPassageWord(1, 1, 3, "ٱلرَّحِيمِ"),
        )

        fun createReadyPaths(dir: File, includeJudge: Boolean = true): TilawaAssetPaths {
            val ref = createSparseFile(dir, "ref-v3.json", 64L)
            val model = createSparseFile(dir, "tilawa-v2-full-c16-l128-int8-1.onnx", 128L)
            val judge = if (includeJudge) createSparseFile(dir, "quran-asr-small.int8.onnx", 96L) else null
            return TilawaAssetPaths(
                referencePath = ref.absolutePath,
                tilawaModelPath = model.absolutePath,
                secondLookModelPath = judge?.absolutePath,
                expectedReferenceBytes = 64L,
                expectedTilawaModelBytes = 128L,
                expectedSecondLookBytes = if (includeJudge) 96L else null,
            )
        }

        private fun createSparseFile(dir: File, name: String, size: Long): File {
            val f = File(dir, name)
            RandomAccessFile(f, "rw").use { raf -> raf.setLength(size) }
            return f
        }
    }

    private fun packFloatsLe(count: Int, value: Float = -1.0f): ByteArray {
        val out = ByteArray(count * 4)
        val fb = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        for (i in 0 until count) fb.put(value)
        return out
    }

    internal class FakeCapture(
        var permitted: Boolean = true,
        override val managesAudioSession: Boolean = false,
    ) : AudioCaptureSource {
        @Volatile
        override var isCapturing: Boolean = false

        @Volatile
        var frameCallback: ((ByteArray) -> Unit)? = null

        @Volatile
        var eventCallback: ((AudioCaptureEvent) -> Unit)? = null

        // @ai-start
        @Volatile
        var errorCallback: ((String) -> Unit)? = null
        // @ai-end

        var startCalls: Int = 0
        var stopCalls: Int = 0
        var failNextStart: Boolean = false
        var onStartEmitFrame: ByteArray? = null

        override fun hasPermission(): Boolean = permitted

        override fun start(
            onFrameLe: (ByteArray) -> Unit,
            onError: (String) -> Unit,
            onEvent: (AudioCaptureEvent) -> Unit,
        ): AudioCaptureStartResult {
            startCalls += 1
            if (!permitted) return AudioCaptureStartResult.PermissionDenied
            if (failNextStart) {
                failNextStart = false
                return AudioCaptureStartResult.HardwareError("Simulated AudioRecord restart failure")
            }
            isCapturing = true
            frameCallback = onFrameLe
            eventCallback = onEvent
            errorCallback = onError // @ai
            onStartEmitFrame?.let { frame -> onFrameLe(frame) }
            return AudioCaptureStartResult.Started
        }

        override fun stop() {
            stopCalls += 1
            isCapturing = false
            frameCallback = null
            eventCallback = null
        }
    }

    internal class FakeInference(
        private val logitsToReturn: TilawaLogitsLe = TilawaLogitsLe(
            logitsF32Le = ByteArray(TilawaTensorSpec.TILAWA_VOCAB_SIZE * 4),
            frames = 1,
            vocab = TilawaTensorSpec.TILAWA_VOCAB_SIZE,
        ),
        private val judgeResultProvider: (frames: Int) -> JudgeLogitsLe? = {
            JudgeLogitsLe(ByteArray(TilawaTensorSpec.JUDGE_VOCAB_SIZE * 4), 1, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
        },
        var judgeGate: CompletableDeferred<Unit>? = null,
        var onJudgeEnter: (() -> Unit)? = null,
    ) : RecitationInferenceBackend {
        override val isAvailable: Boolean = true
        @Volatile
        override var isTilawaLoaded: Boolean = false
        @Volatile
        override var isJudgeLoaded: Boolean = false
        private val tilawaCallsCounter = AtomicInteger(0)
        private val judgeCallsCounter = AtomicInteger(0)
        val tilawaCalls: Int get() = tilawaCallsCounter.get()
        val judgeCalls: Int get() = judgeCallsCounter.get()
        var scheduledUnloadDelays = CopyOnWriteArrayList<Long>()
        var memoryPressureCalls: Int = 0

        // @ai-start
        var judgeLoads: Boolean = true
        var tilawaLoadCalls: Int = 0
        var onLoadTilawa: (() -> Unit)? = null
        // @ai-end

        override fun loadTilawa(modelPath: String, config: OnnxInferenceConfig): Boolean {
            tilawaLoadCalls += 1 // @ai
            onLoadTilawa?.invoke() // @ai
            isTilawaLoaded = true
            return true
        }

        override fun resetTilawaStates() = Unit

        override fun inferTilawaLe(fbankWindowsF32Le: ByteArray, windowCount: Int): TilawaLogitsLe {
            tilawaCallsCounter.incrementAndGet()
            return logitsToReturn
        }

        override fun loadJudge(modelPath: String, config: OnnxInferenceConfig): Boolean {
            isJudgeLoaded = judgeLoads // @ai
            return judgeLoads // @ai
        }

        override fun inferJudgeLe(fbankFeaturesF32Le: ByteArray, frames: Int): JudgeLogitsLe? {
            judgeCallsCounter.incrementAndGet()
            onJudgeEnter?.invoke()
            val gate = judgeGate
            if (gate != null && !gate.isCompleted) {
                while (!gate.isCompleted) {
                    Thread.sleep(5L)
                }
            }
            return judgeResultProvider(frames)
        }

        override fun scheduleIdleUnload(afterMs: Long) {
            scheduledUnloadDelays.add(afterMs)
        }

        override fun handleMemoryPressure() {
            memoryPressureCalls += 1
            isTilawaLoaded = false
            isJudgeLoaded = false
        }

        override fun close() {
            isTilawaLoaded = false
            isJudgeLoaded = false
        }
    }

    internal class ScriptedEngine : HifzEngineAdapter {
        override var isLoaded: Boolean = false
        var words: MutableList<HifzWordState> = mutableListOf()
        var hideText: Boolean = false
        var nextDiff: HifzStepDiffLe? = null
        var nextTailWindows: HifzTailWindowsLe = HifzTailWindowsLe(ByteArray(0), 0)
        var pass1ReturnPadded: HifzJudgeRequestLe? = null
        var judgeOrder = CopyOnWriteArrayList<String>()
        var failOpenChecks = CopyOnWriteArrayList<Triple<Int, Long, Boolean>>()
        var dismissedIndices = CopyOnWriteArrayList<Pair<Int, Boolean>>()
        var drainTailCalls: Int = 0
        var activeMarksList: MutableList<HifzWordMark> = mutableListOf()
        var nextIdentifyUpdate: IdentifyUpdate = IdentifyUpdate(status = IdentifyStatus.LISTENING)
        var nextPracticeUpdate: PracticeUpdate = PracticeUpdate()
        var currentPracticeAttempt: Int = 1
        var currentSummary: HifzSessionSummary = HifzSessionSummary(totalWords = 4)
        val feedPcmCalls = AtomicInteger(0)
        val interruptionBeganCalls = AtomicInteger(0)
        val interruptionEndedArgs = CopyOnWriteArrayList<Boolean>()
        var onInterruptionEndedHook: ((micResumed: Boolean) -> HifzStopReason?)? = null

        // @ai-start
        /** `(page words, hint, checkMistakes)` of each follow-along start, in order. */
        val freeStarts = CopyOnWriteArrayList<Triple<List<HifzPassageWord>, HifzVerseRef?, Boolean>>()
        val calls = CopyOnWriteArrayList<String>()
        val mushafPages = CopyOnWriteArrayList<Int>()
        val pageHints = CopyOnWriteArrayList<Pair<HifzVerseRef?, List<HifzVerseRef>>>()
        var locked: Boolean = true
        var revealed: HifzRevealedThrough? = HifzRevealedThrough(1, 1, 2)
        var nextPageTurn: HifzAutoPageTurn? = null
        var watchdogReason: (nowMs: Long) -> HifzStopReason? = { null }
        var nextTickDiff: HifzStepDiffLe? = null
        var pcmWindows: Int = 1
        var pcmWordUpdates: List<HifzWordState> = emptyList()
        var pendingJudges: Int = 0
        var practiceSummary: PracticeSummary? = null
        /** Raised by the flush at the end of a take, as for a word only half said. */
        var flushedMark: HifzWordMark? = null
        var pcmStopReason: PracticeStopReason? = null
        // @ai-end

        override fun loadReference(refPath: String): Boolean {
            isLoaded = true
            return true
        }

        override fun loadReferenceBytes(refBytes: ByteArray): Boolean {
            isLoaded = true
            return true
        }

        override fun loadSecondLookAlternativesJson(json: String): Int = 0
        override fun loadFollowerConstantsJson(v1ConstantsJson: String, followerConstantsNplJson: String) = Unit
        override fun referenceResidentBytes(): Long = 1024L

        override fun startFollowSessionV1(
            passageWords: List<HifzPassageWord>,
            hideText: Boolean,
            enableSecondLook: Boolean,
            checkMistakes: Boolean,
        ): List<HifzWordState> {
            this.hideText = hideText
            val vis = if (hideText) HifzWordVisibility.HIDDEN else HifzWordVisibility.VISIBLE
            words = passageWords.mapIndexed { idx, w ->
                HifzWordState(idx, w.surah, w.ayah, w.wordInAyah, w.arabicText, HifzWordStatus.PENDING, vis)
            }.toMutableList()
            currentSummary = HifzSessionSummary(totalWords = words.size)
            return words.toList()
        }

        // @ai-start
        override fun startFreeFollowSessionV1(
            pageWords: List<HifzPassageWord>,
            hint: HifzVerseRef?,
            hideText: Boolean,
            enableSecondLook: Boolean,
            checkMistakes: Boolean,
        ): List<HifzWordState> {
            calls.add("startFollow")
            freeStarts.add(Triple(pageWords, hint, checkMistakes))
            val passage = startFollowSessionV1(pageWords, hideText, enableSecondLook, checkMistakes)
            return if (locked) passage else emptyList()
        }

        override fun isFollowLocked(): Boolean = locked
        // @ai-end

        override fun feedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = feedPcmChunkLeAt(pcmI16Le, 0L)

        override fun feedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe {
            feedPcmCalls.incrementAndGet()
            return HifzPcmStepLe(
                level = 0.75f,
                isSpeech = true,
                snrDb = 18f,
                fbankWindowsF32Le = ByteArray(TilawaTensorSpec.TILAWA_WINDOW_BYTES),
                windowCount = pcmWindows, // @ai
                wordUpdates = pcmWordUpdates.also { pcmWordUpdates = emptyList() }, // @ai
                shouldStopReason = pcmStopReason, // @ai
            )
        }

        override fun drainTailWindows(): HifzTailWindowsLe {
            drainTailCalls += 1
            return nextTailWindows
        }

        override fun feedCtcLogitsLe(logitsF32Le: ByteArray, frames: Int, vocab: Int): HifzStepDiffLe =
            feedCtcLogitsLeAt(logitsF32Le, frames, vocab, 0L)

        override fun feedCtcLogitsLeAt(logitsF32Le: ByteArray, frames: Int, vocab: Int, nowMs: Long): HifzStepDiffLe {
            val diff = nextDiff ?: HifzStepDiffLe(summary = currentSummary)
            nextDiff = null
            currentSummary = diff.summary
            return diff
        }

        override fun finishSessionLe(): HifzStepDiffLe {
            calls.add("finishFollow") // @ai
            flushedMark?.let { activeMarksList.add(it) } // @ai
            return HifzStepDiffLe(summary = currentSummary)
        }

        override fun submitJudgeLogitsLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzStepDiffLe =
            HifzStepDiffLe(summary = currentSummary)

        override fun submitJudgeLogitsStepLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzJudgeStepLe =
            submitJudgeLogitsStepForCheckLe(wordIndex, 0L, false, logProbsF32Le, frames, 0L)

        override fun submitJudgeLogitsStepLeAt(
            wordIndex: Int,
            logProbsF32Le: ByteArray,
            frames: Int,
            nowMs: Long,
        ): HifzJudgeStepLe = submitJudgeLogitsStepForCheckLe(wordIndex, 0L, false, logProbsF32Le, frames, nowMs)

        override fun submitJudgeLogitsStepForCheckLe(
            wordIndex: Int,
            checkId: Long,
            isAdded: Boolean,
            logProbsF32Le: ByteArray,
            frames: Int,
            nowMs: Long,
        ): HifzJudgeStepLe {
            judgeOrder.add("P1:$wordIndex:$checkId")
            val padded = pass1ReturnPadded
            if (padded != null && padded.wordIndex == wordIndex) {
                pass1ReturnPadded = null
                return HifzJudgeStepLe(
                    diff = HifzStepDiffLe(summary = currentSummary),
                    answer = HifzJudgeAnswer.NEITHER,
                    perLetter = -2.1,
                    paddedRequest = padded,
                )
            }
            val updated = HifzWordState(wordIndex, 1, 1, wordIndex, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE)
            currentSummary = HifzSessionSummary(
                totalWords = 4,
                attempted = 2,
                correct = 2,
                accuracyPercent = 100f,
                ayahs = listOf(HifzAyahSummary(1, 1, 4, 2, 0, 0)),
            )
            return HifzJudgeStepLe(
                diff = HifzStepDiffLe(wordUpdates = listOf(updated), summary = currentSummary),
                answer = HifzJudgeAnswer.FITS,
            )
        }

        override fun submitPaddedJudgeLogitsLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzStepDiffLe =
            submitPaddedJudgeLogitsForCheckLe(wordIndex, 0L, logProbsF32Le, frames)

        override fun submitPaddedJudgeLogitsForCheckLe(
            wordIndex: Int,
            checkId: Long,
            logProbsF32Le: ByteArray,
            frames: Int,
        ): HifzStepDiffLe {
            judgeOrder.add("P2:$wordIndex:$checkId")
            val updated = HifzWordState(wordIndex, 1, 1, wordIndex, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE)
            currentSummary = HifzSessionSummary(
                totalWords = 4,
                attempted = 2,
                correct = 2,
                accuracyPercent = 100f,
                ayahs = listOf(HifzAyahSummary(1, 1, 4, 2, 0, 0)),
            )
            return HifzStepDiffLe(wordUpdates = listOf(updated), summary = currentSummary)
        }

        override fun judgeFailOpenLe(wordIndex: Int): HifzStepDiffLe =
            judgeFailOpenForCheckLe(wordIndex, 0L, false)

        override fun judgeFailOpenForCheckLe(wordIndex: Int, checkId: Long, isAdded: Boolean): HifzStepDiffLe {
            failOpenChecks.add(Triple(wordIndex, checkId, isAdded))
            val updated = HifzWordState(wordIndex, 1, 1, wordIndex, "", HifzWordStatus.MISTAKE, HifzWordVisibility.VISIBLE)
            currentSummary = HifzSessionSummary(
                totalWords = 4,
                attempted = 2,
                correct = 1,
                wrong = 1,
                accuracyPercent = 50f,
                ayahs = listOf(HifzAyahSummary(1, 1, 4, 1, 1, 0)),
            )
            return HifzStepDiffLe(
                wordUpdates = listOf(updated),
                newMistakes = listOf(HifzMistakeEntry(1, 1, wordIndex, wordIndex, HifzMistakeKind.WRONG, 0.9f)),
                summary = currentSummary,
            )
        }

        override fun tickJudgeTimeoutsLe(elapsedMs: Long): HifzStepDiffLe =
            nextTickDiff.also { nextTickDiff = null } ?: HifzStepDiffLe(summary = currentSummary) // @ai
        override fun failOpenAllPendingJudgesLe(): HifzStepDiffLe = HifzStepDiffLe(summary = currentSummary)
        override fun judgeStats(): HifzJudgeStats = HifzJudgeStats(
            firstPasses = judgeOrder.count { it.startsWith("P1:") },
            paddedLooks = judgeOrder.count { it.startsWith("P2:") },
            failedOpen = failOpenChecks.size,
            pendingCount = pendingJudges, // @ai
        )

        override fun setHideText(hidden: Boolean): List<HifzWordState> {
            this.hideText = hidden
            val vis = if (hidden) HifzWordVisibility.HIDDEN else HifzWordVisibility.VISIBLE
            words = words.map { it.copy(visibility = vis) }.toMutableList()
            return words.toList()
        }

        override fun isCheckMistakes(): Boolean = true

        override fun peekNextWord(): List<HifzWordState> {
            val idx = words.indexOfFirst { !it.peeked }.takeIf { it >= 0 } ?: return emptyList()
            val updated = words[idx].copy(peeked = true, visibility = HifzWordVisibility.VISIBLE)
            words[idx] = updated
            revealed = revealed?.let { it.copy(position = it.position + 1) } // @ai
            return listOf(updated)
        }

        override fun peekNextAyah(): List<HifzWordState> {
            words = words.map { it.copy(peeked = true, visibility = HifzWordVisibility.VISIBLE) }.toMutableList()
            return words.toList()
        }

        override fun snapshot(): List<HifzWordState> = words.toList()
        override fun summary(): HifzSessionSummary = currentSummary
        override fun revealedThrough(): HifzRevealedThrough? = revealed // @ai
        override fun isWordRevealed(surah: Int, ayah: Int, position1Based: Int): Boolean = position1Based <= 2
        override fun activeMarks(): List<HifzWordMark> = activeMarksList.toList()

        override fun dismissMistake(wordIndex: Int): HifzStepDiffLe = dismissMistakeWithKind(wordIndex, false)

        override fun dismissMistakeWithKind(wordIndex: Int, added: Boolean): HifzStepDiffLe {
            dismissedIndices.add(wordIndex to added)
            activeMarksList.removeAll { it.word == wordIndex && (it.kind == HifzWordMarkKind.ADDED) == added }
            return HifzStepDiffLe(summary = currentSummary)
        }

        override fun dismissedMistakes(): List<HifzMistakeEntry> = dismissedIndices.map { (idx, added) ->
            HifzMistakeEntry(
                surah = 1,
                ayah = 1,
                wordInAyah = idx,
                index = idx,
                kind = if (added) HifzMistakeKind.ADDED else HifzMistakeKind.WRONG,
                confidence = 1f,
                dismissed = true,
            )
        }

        // @ai-start
        override fun setCurrentMushafPage(page: Int) {
            mushafPages.add(page)
        }

        override fun setPageHint(hint: HifzVerseRef?, pageAyat: List<HifzVerseRef>) {
            pageHints.add(hint to pageAyat)
        }

        override fun checkAutoPageTurn(script: MushafScript): HifzAutoPageTurn? =
            nextPageTurn.also { nextPageTurn = null }
        // @ai-end
        override fun identicalAyatOf(surah: Int, ayah: Int): List<HifzVerseRef> =
            if (surah == 1 && ayah == 3) listOf(HifzVerseRef(1, 1)) else emptyList()

        override fun markAtChar(
            spans: List<HifzLineWordCharSpan>,
            charIndex: Int,
            marks: List<HifzWordMark>,
        ): HifzWordMark? = null

        override fun onInterruptionBegan(nowMs: Long): Boolean {
            interruptionBeganCalls.incrementAndGet()
            return true
        }

        override fun onInterruptionEnded(nowMs: Long, micResumed: Boolean): HifzStopReason? {
            interruptionEndedArgs.add(micResumed)
            onInterruptionEndedHook?.let { return it(micResumed) }
            return if (micResumed) null else HifzStopReason.INTERRUPTION
        }
        override fun holdSession(): Boolean = true
        override fun releaseSession(nowMs: Long): Boolean = true
        override fun checkWatchdog(nowMs: Long): HifzStopReason? = watchdogReason(nowMs) // @ai
        override fun sessionLifecycleState(): HifzLifecycleState = HifzLifecycleState.LISTENING

        // @ai-start
        override fun startIdentifySession(config: IdentifyConfig) {
            calls.add("startIdentify")
        }
        // @ai-end
        override fun identifyFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = feedPcmChunkLe(pcmI16Le)
        override fun identifyFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe =
            feedPcmChunkLeAt(pcmI16Le, nowMs)
        override fun identifyDrainTailWindows(): HifzTailWindowsLe = HifzTailWindowsLe(ByteArray(0), 0)
        override fun identifyFeedCtcLogitsLe(logitsF32Le: ByteArray, frames: Int, vocab: Int): IdentifyUpdate =
            nextIdentifyUpdate
        override fun finishIdentifySession(): IdentifySummary = IdentifySummary(
            status = if (nextIdentifyUpdate.matched != null) IdentifyStatus.FOUND else IdentifyStatus.STOPPED,
            matched = nextIdentifyUpdate.matched,
            current = nextIdentifyUpdate.current,
            twins = nextIdentifyUpdate.twins,
            recitedAyat = nextIdentifyUpdate.matched?.let { listOf(HifzRecitedAyah(it.surah, it.ayah, 0.95f)) }
                ?: emptyList(),
        )

        override fun startPracticeSession(
            target: PracticeTarget,
            passageWords: List<HifzPassageWord>,
        ): List<HifzWordState> {
            currentPracticeAttempt = 1
            words = passageWords.mapIndexed { idx, w ->
                HifzWordState(idx, w.surah, w.ayah, w.wordInAyah, w.arabicText, HifzWordStatus.PENDING, HifzWordVisibility.HIDDEN)
            }.toMutableList()
            return words.toList()
        }

        override fun practiceFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = feedPcmChunkLe(pcmI16Le)
        override fun practiceFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe =
            feedPcmChunkLeAt(pcmI16Le, nowMs)
        override fun practiceDrainTailWindows(): HifzTailWindowsLe = HifzTailWindowsLe(ByteArray(0), 0)
        override fun practiceFeedCtcLogitsLe(logitsF32Le: ByteArray, frames: Int, vocab: Int): PracticeUpdate =
            nextPracticeUpdate
        override fun practiceRetryAttempt(): List<HifzWordState> {
            currentPracticeAttempt += 1
            return words.toList()
        }
        override fun practiceAttempt(): Int = currentPracticeAttempt
        override fun finishPracticeSession(): PracticeSummary = practiceSummary ?: PracticeSummary( // @ai
            outcome = PracticeOutcome.CLEAN,
            attempt = currentPracticeAttempt,
            totalWords = words.size,
            correctWords = words.size,
            accuracyPercent = 100f,
            recited = listOf(HifzRecitedAyah(1, 1, 0.98f)),
        )

        override fun close() {
            isLoaded = false
        }
    }

    internal class FakeRecitationLogSink : RecitationLogSink { // @ai
        val loggedTakes = CopyOnWriteArrayList<RecitationTakeRecord>()
        val dismissedWords = CopyOnWriteArrayList<String>()

        override fun logRecitationTakeV4(take: RecitationTakeRecord): Boolean {
            loggedTakes.add(take)
            return true
        }

        override fun dismissRecitationWord(
            takeId: String,
            surah: Int,
            ayah: Int,
            wordPosition1Based: Int,
            added: Boolean,
        ): Boolean {
            dismissedWords.add("$takeId:$surah:$ayah:$wordPosition1Based:$added")
            return true
        }

        override fun dismissRecitationFlag(flag: RecitationShownFlag): Boolean = true
        override fun listDismissedRecitationFlags(): List<String> = emptyList()
    }

    @Test
    fun promptsModelDownloadWhenCoreModelsMissing() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val controller = HifzRecitationController(
            audioCapture = FakeCapture(),
            engine = ScriptedEngine(),
            inference = FakeInference(),
            assetPathsProvider = { null },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )
        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = true)
        assertFalse(controller.startRecitation())
        assertEquals(HifzRecitationPhase.MODELS_REQUIRED, controller.uiState.value.phase)
        assertTrue(controller.uiState.value.showModelDownloadSheet)
        controller.close()
    }

    @Test
    fun liveRecitationRunsTwoPassPriorityJudgeDrainsTailAndLogsRecitationTakeV4() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("ready_models"), includeJudge = true)
        val capture = FakeCapture(permitted = true)
        val engine = ScriptedEngine()
        val inference = FakeInference()
        val logSink = FakeRecitationLogSink()
        val micStates = mutableListOf<Boolean>()

        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            setMicActive = { active ->
                micStates.add(active)
                null
            },
            recitationLog = logSink,
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
            wallClockNowMs = { 1_700_000_000_000L + testScheduler.currentTime },
        )
        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = true)
        assertTrue(controller.startRecitation())
        runCurrent()

        assertEquals(HifzRecitationPhase.LISTENING, controller.uiState.value.phase)
        assertTrue(controller.uiState.value.isJudgeEnabled)
        assertEquals(listOf(true), micStates)

        // Pass 1 for word 1 triggers Pass 2 PADDED_WORD, which must preempt queued Pass 1 for word 2!
        engine.pass1ReturnPadded = HifzJudgeRequestLe(
            pass = HifzJudgePass.PADDED_WORD,
            wordIndex = 1,
            surah = 1,
            ayah = 1,
            wordInAyah = 1,
            fbankF32Le = packFloatsLe(80 * 24),
            fbankFrames = 24,
            timeoutMs = HifzRecitationController.JUDGE_TIMEOUT_MS,
            checkId = 101L,
            isAdded = false,
        )
        // @ai-start
        // The engine marks the word it reports as a mistake; a take with neither has no summary.
        engine.activeMarksList += HifzWordMark(
            surah = 1,
            ayah = 1,
            word = 2,
            totalWords = 4,
            kind = HifzWordMarkKind.WRONG,
            status = HifzWordMarkStatus.MISTAKE,
            sinceMs = 0L,
        )
        // @ai-end
        engine.nextDiff = HifzStepDiffLe(
            wordUpdates = listOf(
                HifzWordState(0, 1, 1, 0, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE),
            ),
            newMistakes = listOf(
                HifzMistakeEntry(1, 1, 2, 2, HifzMistakeKind.WRONG, 0.88f),
            ),
            judgeRequests = listOf(
                HifzJudgeRequestLe(
                    pass = HifzJudgePass.FIRST_PASS,
                    wordIndex = 1,
                    surah = 1,
                    ayah = 1,
                    wordInAyah = 1,
                    fbankF32Le = packFloatsLe(80 * 20),
                    fbankFrames = 20,
                    timeoutMs = HifzRecitationController.JUDGE_TIMEOUT_MS,
                    checkId = 101L,
                    isAdded = false,
                ),
                HifzJudgeRequestLe(
                    pass = HifzJudgePass.FIRST_PASS,
                    wordIndex = 2,
                    surah = 1,
                    ayah = 1,
                    wordInAyah = 2,
                    fbankF32Le = packFloatsLe(80 * 20),
                    fbankFrames = 20,
                    timeoutMs = HifzRecitationController.JUDGE_TIMEOUT_MS,
                    checkId = 102L,
                    isAdded = false,
                ),
            ),
            summary = HifzSessionSummary(
                totalWords = 4,
                attempted = 2,
                correct = 1,
                wrong = 1,
                accuracyPercent = 50f,
                ayahs = listOf(HifzAyahSummary(1, 1, 4, 1, 1, 0)),
            ),
        )

        val pcmLe = packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 4000 })
        controller.processPcmFrameLeForTest(pcmLe)
        runCurrent()

        val state = controller.uiState.value
        assertEquals(1, inference.tilawaCalls)
        assertEquals(3, inference.judgeCalls) // P1(word 1) -> P2(word 1) preempts -> P1(word 2)
        assertEquals(listOf("P1:1:101", "P2:1:101", "P1:2:102"), engine.judgeOrder)
        assertEquals(HifzWordStatus.REVEALED, state.words[0].status)
        assertEquals("بِسْمِ", state.words[0].arabicText)
        assertEquals(HifzWordStatus.REVEALED, state.words[1].status)
        assertNotNull(state.activeBanner)
        assertEquals(0.75f, state.waveformBars.last(), 0.001f)

        // Single-boolean hideText toggle + peek + stop drains tail & logs RecitationLog v4 take.
        controller.setHideText(false)
        assertFalse(controller.uiState.value.hideText)
        controller.peekNextWord()
        assertTrue(controller.uiState.value.words.any { it.peeked })

        engine.nextTailWindows = HifzTailWindowsLe(ByteArray(TilawaTensorSpec.TILAWA_WINDOW_BYTES), 1)
        controller.stopRecitationAndAwait()
        advanceUntilIdle()

        assertEquals(1, engine.drainTailCalls)
        assertEquals(2, inference.tilawaCalls)
        assertEquals(HifzRecitationPhase.COMPLETED, controller.uiState.value.phase)
        assertTrue(controller.uiState.value.showSummarySheet)
        assertFalse(capture.isCapturing)
        assertEquals(listOf(true, false), micStates)
        assertEquals(1, logSink.loggedTakes.size)
        assertEquals(1, logSink.loggedTakes.first().peeks.size)

        // Post-take mistake dismissal persists cleanly via RecitationLogSink.
        controller.dismissMistake(2, 1, 1, 3, HifzWordMarkKind.WRONG)
        runCurrent() // @ai
        assertEquals(1, logSink.dismissedWords.size)
        controller.close()
    }

    @Test
    fun judgeQueueOverflowAndFailureFailOpenCleanly() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("ready_models_fail_open"), includeJudge = true)
        val engine = ScriptedEngine()
        val inference = FakeInference(judgeResultProvider = { null })
        val controller = HifzRecitationController(
            audioCapture = FakeCapture(permitted = true),
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )
        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = false)
        assertTrue(controller.startRecitation())
        runCurrent()

        // Enqueue 6 Pass-1 judge requests at once (exceeds JUDGE_QUEUE_CAP = 4); overflow + null judge both fail-open.
        val requests = (0 until 6).map { i ->
            HifzJudgeRequestLe(
                pass = HifzJudgePass.FIRST_PASS,
                wordIndex = i % 4,
                surah = 1,
                ayah = 1,
                wordInAyah = i % 4,
                fbankF32Le = packFloatsLe(80 * 20),
                fbankFrames = 20,
                timeoutMs = HifzRecitationController.JUDGE_TIMEOUT_MS,
                checkId = (200 + i).toLong(),
                isAdded = false,
            )
        }
        engine.nextDiff = HifzStepDiffLe(judgeRequests = requests)
        controller.processPcmFrameLeForTest(packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 3000 }))
        runCurrent()

        // 2 dropped immediately on cap overflow + 4 failed open on null judge output = 6 total fail-opens.
        assertEquals(6, engine.failOpenChecks.size)
        assertEquals(HifzWordStatus.MISTAKE, controller.uiState.value.words[0].status)
        controller.stopRecitationAndAwait()
        advanceUntilIdle()
        controller.close()
    }

    @Test
    fun permissionDeniedSetsErrorStateCleanly() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("perm_denied"), includeJudge = true) // @ai
        val controller = HifzRecitationController(
            audioCapture = FakeCapture(permitted = false),
            engine = ScriptedEngine(),
            inference = FakeInference(),
            assetPathsProvider = { paths },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )
        controller.preparePassage("Al-Fatihah 1:1", fatiha1)
        assertFalse(controller.startRecitation())
        assertEquals(HifzRecitationPhase.ERROR, controller.uiState.value.phase)
        assertNotNull(controller.uiState.value.errorMessage)
        controller.close()
    }

    @Test
    fun playbackSupersedingTransitionStopsActiveRecitationAndLifecycleIdleUnloadSchedules() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val root = tempFolder.newFolder("superseded")
        val paths = createReadyPaths(File(root, "models").apply { mkdirs() }, includeJudge = true)
        val assetsDir = File(root, "assets").apply { mkdirs() }
        val userDb = File(root, "bayaan_user.db")
        val rustCore = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val capture = FakeCapture(permitted = true)
        val inference = FakeInference()
        val coordinator = NoOpAudioFocusCoordinator()
        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = ScriptedEngine(),
            inference = inference,
            assetPathsProvider = { paths },
            audioFocusCoordinator = coordinator,
            setMicActive = { active -> rustCore.setMicActive(active) },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )

        try {
            controller.preparePassage("Al-Fatihah 1:1", fatiha1)
            assertTrue(controller.startRecitation())
            runCurrent()
            assertEquals(ActiveRecitationMode.FOLLOW_ALONG, controller.activeMode.value)
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)

            // Memory pressure mid-session must NOT unload active models.
            controller.handleMemoryPressure()
            assertEquals(0, inference.memoryPressureCalls)

            // Real Rust UnifiedAudioState playback preemption emits FfiUnifiedAudioEffect.StopRecitation.
            val playbackTransition = rustCore.audioPlayWord(
                verseKey = FfiVerseKey(1u, 1u),
                position = 1u,
                urlOverride = "https://example.com/001001001.mp3",
            )
            assertTrue(
                "Rust audioPlayWord while micActive must emit StopRecitation effect",
                playbackTransition.effects.any { it is FfiUnifiedAudioEffect.StopRecitation },
            )
            coordinator.applyTransition(playbackTransition)
            runCurrent()
            assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
            assertEquals(AudioSessionMode.PLAYBACK, coordinator.currentMode.value)
            assertFalse(capture.isCapturing)

            // Leaving Mushaf while idle schedules 60s eviction; entering restores 300s; memory pressure unloads immediately.
            controller.handleDidLeaveMushaf()
            controller.handleDidEnterMushaf()
            assertEquals(
                listOf(
                    RecitationInferenceBackend.LEAVE_MUSHAF_UNLOAD_MS,
                    RecitationInferenceBackend.DEFAULT_IDLE_UNLOAD_MS,
                ),
                inference.scheduledUnloadDelays,
            )
            controller.handleMemoryPressure()
            assertEquals(1, inference.memoryPressureCalls)
        } finally {
            controller.close()
            rustCore.close()
        }
    }

    @Test
    fun identifyAndPracticeFlowsStreamPackedLeAndRetryCleanly() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("identify_practice"), includeJudge = false)
        val engine = ScriptedEngine()
        val inference = FakeInference()
        val controller = HifzRecitationController(
            audioCapture = FakeCapture(permitted = true),
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )

        // 1. Whole-Quran "Which Ayah?" Identify
        engine.nextIdentifyUpdate = IdentifyUpdate(
            status = IdentifyStatus.FOUND,
            matched = HifzVerseRef(1, 3),
            current = HifzVerseRef(1, 3),
            twins = listOf(HifzVerseRef(1, 1)),
        )
        assertTrue(controller.startWhichAyah())
        runCurrent()
        assertEquals(ActiveRecitationMode.IDENTIFY, controller.activeMode.value)

        controller.processPcmFrameLeForTest(packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 2500 }))
        runCurrent()
        assertEquals(IdentifyStatus.FOUND, controller.identifyState.value.status)
        assertEquals(HifzVerseRef(1, 3), controller.identifyState.value.matched)
        assertEquals(listOf(HifzVerseRef(1, 1)), controller.identifyState.value.twins)

        controller.stopWhichAyahAndAwait()
        advanceUntilIdle()
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)

        // 2. Targeted Ayah Practice + retry loop
        val target = PracticeTarget(fromSurah = 1, fromAyah = 1, toSurah = 1, toAyah = 1)
        assertTrue(controller.startPractice(target, fatiha1))
        runCurrent()
        assertEquals(ActiveRecitationMode.PRACTICE, controller.activeMode.value)
        assertEquals(1, controller.practiceState.value.attempt)

        assertTrue(controller.retryPractice())
        runCurrent()
        assertEquals(2, controller.practiceState.value.attempt)

        controller.stopPracticeAndAwait()
        advanceTimeBy(100L)
        advanceUntilIdle()
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertEquals(PracticeOutcome.CLEAN, controller.practiceState.value.summary?.outcome)
        controller.close()
    }

    @Test
    fun dualThreadTilawaStreamingContinuesWhileJudgeInferenceIsBlocked() {
        val paths = createReadyPaths(tempFolder.newFolder("dual_thread_judge_gate"), includeJudge = true)
        val capture = FakeCapture(permitted = true)
        val engine = ScriptedEngine()
        val judgeEntered = CountDownLatch(1)
        val gate = CompletableDeferred<Unit>()
        val inference = FakeInference(
            judgeGate = gate,
            onJudgeEnter = { judgeEntered.countDown() },
        )
        val computeExecutor = Executors.newSingleThreadExecutor { r -> Thread(r, "test-tilawa-stream") }
        val judgeExecutor = Executors.newSingleThreadExecutor { r -> Thread(r, "test-judge-worker") }
        val computeDispatcher = computeExecutor.asCoroutineDispatcher()
        val judgeDispatcher = judgeExecutor.asCoroutineDispatcher()

        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            isRecitationAvailable = { true },
            computeDispatcher = computeDispatcher,
            judgeDispatcher = judgeDispatcher,
        )

        try {
            controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = true)
            assertTrue(controller.startRecitation())
            awaitCondition(2_000L) { controller.uiState.value.phase == HifzRecitationPhase.LISTENING }

            // Frame 1 triggers a Judge Pass-1 request that blocks mid-inferJudgeLe on `judgeGate`.
            engine.nextDiff = HifzStepDiffLe(
                wordUpdates = listOf(
                    HifzWordState(0, 1, 1, 0, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE),
                ),
                judgeRequests = listOf(
                    HifzJudgeRequestLe(
                        pass = HifzJudgePass.FIRST_PASS,
                        wordIndex = 1,
                        surah = 1,
                        ayah = 1,
                        wordInAyah = 1,
                        fbankF32Le = packFloatsLe(80 * 20),
                        fbankFrames = 20,
                        timeoutMs = HifzRecitationController.JUDGE_TIMEOUT_MS,
                        checkId = 501L,
                        isAdded = false,
                    ),
                ),
            )

            val pcmLe = packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 3500 })
            capture.frameCallback!!.invoke(pcmLe)
            assertTrue(
                "Judge worker must enter inferJudgeLe and block on judgeGate",
                judgeEntered.await(2L, TimeUnit.SECONDS),
            )
            assertFalse("judgeGate must still be held while verifying Tilawa streaming", gate.isCompleted)

            // While Judge is blocked, real-time Tilawa streaming frames MUST keep executing and updating UI state!
            engine.nextDiff = HifzStepDiffLe(
                wordUpdates = listOf(
                    HifzWordState(2, 1, 1, 2, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE),
                ),
            )
            repeat(3) {
                capture.frameCallback!!.invoke(pcmLe)
            }
            awaitCondition(2_000L) {
                inference.tilawaCalls >= 4 &&
                    controller.uiState.value.words[2].status == HifzWordStatus.REVEALED
            }
            assertFalse("Tilawa frames completed while Judge was STILL blocked", gate.isCompleted)
            assertEquals(1, inference.judgeCalls)

            // Release Judge gate and verify Judge finishes cleanly without error.
            gate.complete(Unit)
            awaitCondition(2_000L) {
                "P1:1:501" in engine.judgeOrder &&
                    controller.uiState.value.words[1].status == HifzWordStatus.REVEALED
            }
            assertEquals(HifzWordStatus.REVEALED, controller.uiState.value.words[1].status)

            runBlocking { controller.stopRecitationAndAwait() }
        } finally {
            gate.complete(Unit)
            controller.close()
            computeDispatcher.close()
            judgeDispatcher.close()
            computeExecutor.shutdownNow()
            judgeExecutor.shutdownNow()
        }
    }

    @Test
    fun judgeThrowableFailsOpenAndKeepsJudgeWorkerAlive() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("judge_throw_fail_open"), includeJudge = true)
        val engine = ScriptedEngine()
        val callNum = AtomicInteger(0)
        val inference = FakeInference(
            judgeResultProvider = {
                if (callNum.incrementAndGet() == 1) {
                    throw IllegalStateException("Simulated transient ORT judge error")
                }
                JudgeLogitsLe(ByteArray(TilawaTensorSpec.JUDGE_VOCAB_SIZE * 4), 1, TilawaTensorSpec.JUDGE_VOCAB_SIZE)
            },
        )
        val controller = HifzRecitationController(
            audioCapture = FakeCapture(permitted = true),
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )

        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = false)
        assertTrue(controller.startRecitation())
        runCurrent()

        engine.nextDiff = HifzStepDiffLe(
            judgeRequests = listOf(
                HifzJudgeRequestLe(
                    pass = HifzJudgePass.FIRST_PASS,
                    wordIndex = 1,
                    surah = 1,
                    ayah = 1,
                    wordInAyah = 1,
                    fbankF32Le = packFloatsLe(80 * 16),
                    fbankFrames = 16,
                    timeoutMs = HifzRecitationController.JUDGE_TIMEOUT_MS,
                    checkId = 601L,
                    isAdded = false,
                ),
                HifzJudgeRequestLe(
                    pass = HifzJudgePass.FIRST_PASS,
                    wordIndex = 2,
                    surah = 1,
                    ayah = 1,
                    wordInAyah = 2,
                    fbankF32Le = packFloatsLe(80 * 16),
                    fbankFrames = 16,
                    timeoutMs = HifzRecitationController.JUDGE_TIMEOUT_MS,
                    checkId = 602L,
                    isAdded = false,
                ),
            ),
        )
        controller.processPcmFrameLeForTest(packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 3000 }))
        runCurrent()

        assertEquals(
            "Throwing judge call must fail open cleanly",
            listOf(Triple(1, 601L, false)),
            engine.failOpenChecks,
        )
        assertEquals(
            "Judge worker must stay alive after non-cancellation Throwable and process subsequent requests",
            listOf("P1:2:602"),
            engine.judgeOrder,
        )

        controller.stopRecitationAndAwait()
        advanceUntilIdle()
        controller.close()
    }

    @Test
    fun transientFocusLossPausesCaptureDropsPcmAndResumesOrStopsOnFocusGained() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("transient_interruption"), includeJudge = true) // @ai
        val capture = FakeCapture(permitted = true)
        val engine = ScriptedEngine()
        val inference = FakeInference()
        val coordinator = NoOpAudioFocusCoordinator()
        val logSink = FakeRecitationLogSink()
        val micStates = mutableListOf<Boolean>()
        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            audioFocusCoordinator = coordinator,
            setMicActive = { active ->
                micStates.add(active)
                null
            },
            recitationLog = logSink,
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
            wallClockNowMs = { 1_700_000_000_000L + testScheduler.currentTime },
        )

        val pcmLe = packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 2800 })
        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = false)
        assertTrue(controller.startRecitation())
        runCurrent()

        engine.nextDiff = HifzStepDiffLe(
            wordUpdates = listOf(
                HifzWordState(0, 1, 1, 0, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE),
            ),
            summary = HifzSessionSummary(
                totalWords = 4,
                attempted = 1,
                correct = 1,
                accuracyPercent = 100f,
                ayahs = listOf(HifzAyahSummary(1, 1, 4, 1, 0, 0)),
            ),
        )
        controller.processPcmFrameLeForTest(pcmLe)
        runCurrent()
        assertEquals(1, engine.feedPcmCalls.get())
        assertEquals(1, inference.tilawaCalls)
        assertTrue(capture.isCapturing)

        // 1. Transient interruption (e.g. phone call): pauses capture, transitions UI/Rust to PAUSED, and drops PCM!
        val staleFrameCb = capture.frameCallback
        coordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        runCurrent()
        assertFalse("Transient focus loss must stop hardware capture", capture.isCapturing)
        assertEquals(1, capture.stopCalls)
        assertEquals(1, engine.interruptionBeganCalls.get())
        assertEquals(HifzRecitationPhase.PAUSED, controller.uiState.value.phase)
        assertEquals(HifzLifecycleState.PAUSED, controller.uiState.value.lifecycleState)
        assertEquals(listOf(true), micStates)

        // Both direct frames and late callback frames MUST be dropped while interrupted!
        staleFrameCb?.invoke(pcmLe)
        controller.processPcmFrameLeForTest(pcmLe)
        runCurrent()
        assertEquals("No PCM frames may feed Rust while paused for interruption", 1, engine.feedPcmCalls.get())
        assertEquals("No Tilawa inference may run while paused for interruption", 1, inference.tilawaCalls)

        // 2. FocusGained: restarts capture, notifies Rust micResumed=true, resumes LISTENING & PCM ingestion.
        coordinator.emitTestEvent(AudioFocusEvent.FocusGained)
        runCurrent()
        assertTrue("FocusGained must restart hardware capture", capture.isCapturing)
        assertEquals(2, capture.startCalls)
        assertEquals(listOf(true), engine.interruptionEndedArgs)
        assertEquals(HifzRecitationPhase.LISTENING, controller.uiState.value.phase)
        assertEquals(HifzLifecycleState.LISTENING, controller.uiState.value.lifecycleState)

        controller.processPcmFrameLeForTest(pcmLe)
        runCurrent()
        assertEquals("PCM ingestion must resume after FocusGained", 2, engine.feedPcmCalls.get())
        assertEquals(2, inference.tilawaCalls)

        // 3. Second transient interruption where hardware mic restart fails -> stops cleanly with INTERRUPTION!
        coordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        runCurrent()
        assertFalse(capture.isCapturing)
        capture.failNextStart = true
        coordinator.emitTestEvent(AudioFocusEvent.FocusGained)
        advanceUntilIdle()

        assertEquals(listOf(true, false), engine.interruptionEndedArgs)
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertEquals(HifzRecitationPhase.COMPLETED, controller.uiState.value.phase)
        assertEquals(listOf(true, false), micStates)
        assertEquals(1, logSink.loggedTakes.size)
        assertEquals(HifzStopReason.INTERRUPTION.wireValue, logSink.loggedTakes.first().stopReason)
        controller.close()
    }

    @Test
    fun permanentFocusLossStopsFollowAlongIdentifyAndPracticeWithInterruptionReason() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("permanent_focus_loss"), includeJudge = true) // @ai
        val capture = FakeCapture(permitted = true)
        val engine = ScriptedEngine()
        val inference = FakeInference()
        val coordinator = NoOpAudioFocusCoordinator()
        val logSink = FakeRecitationLogSink()
        val micStates = mutableListOf<Boolean>()
        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            audioFocusCoordinator = coordinator,
            setMicActive = { active ->
                micStates.add(active)
                null
            },
            recitationLog = logSink,
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
            wallClockNowMs = { 1_700_000_000_000L + testScheduler.currentTime },
        )

        val pcmLe = packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 2600 })

        // 1. Follow-Along: permanent AUDIOFOCUS_LOSS must stop cleanly (never left stuck PAUSED).
        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = false)
        assertTrue(controller.startRecitation())
        runCurrent()
        engine.nextDiff = HifzStepDiffLe(
            wordUpdates = listOf(
                HifzWordState(0, 1, 1, 0, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE),
            ),
            summary = HifzSessionSummary(
                totalWords = 4,
                attempted = 1,
                correct = 1,
                accuracyPercent = 100f,
                ayahs = listOf(HifzAyahSummary(1, 1, 4, 1, 0, 0)),
            ),
        )
        controller.processPcmFrameLeForTest(pcmLe)
        runCurrent()

        coordinator.emitTestEvent(AudioFocusEvent.FocusLost)
        advanceUntilIdle()

        assertFalse("Permanent FocusLost must stop capture", capture.isCapturing)
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertEquals(HifzRecitationPhase.COMPLETED, controller.uiState.value.phase)
        assertEquals(HifzLifecycleState.IDLE, controller.uiState.value.lifecycleState)
        assertEquals(listOf(true, false), micStates)
        assertEquals(HifzStopReason.INTERRUPTION.wireValue, logSink.loggedTakes.last().stopReason)

        // 2. Identify: permanent FocusLost stops listening cleanly.
        assertTrue(controller.startWhichAyah())
        runCurrent()
        assertEquals(ActiveRecitationMode.IDENTIFY, controller.activeMode.value)
        coordinator.emitTestEvent(AudioFocusEvent.FocusLost)
        advanceUntilIdle()
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertFalse(controller.identifyState.value.isListening)
        assertFalse(capture.isCapturing)

        // 3. Practice: permanent FocusLost stops listening cleanly.
        assertTrue(controller.startPractice(PracticeTarget(fromSurah = 1, fromAyah = 1, toSurah = 1, toAyah = 1), fatiha1))
        runCurrent()
        assertEquals(ActiveRecitationMode.PRACTICE, controller.activeMode.value)
        coordinator.emitTestEvent(AudioFocusEvent.FocusLost)
        advanceUntilIdle()
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertFalse(controller.practiceState.value.isListening)
        assertFalse(controller.practiceState.value.isPaused)
        assertFalse(capture.isCapturing)
        assertEquals(listOf(true, false, true, false, true, false), micStates)

        controller.close()
    }

    @Test
    fun dualAudioFocusOwnershipBetweenCaptureAndControllerIsForbidden() {
        assertThrows(IllegalArgumentException::class.java) {
            HifzRecitationController(
                audioCapture = FakeCapture(permitted = true, managesAudioSession = true),
                engine = ScriptedEngine(),
                inference = FakeInference(),
                audioFocusCoordinator = NoOpAudioFocusCoordinator(),
                isRecitationAvailable = { true },
            )
        }
        assertThrows(IllegalArgumentException::class.java) {
            HifzRecitationController(
                audioCapture = FakeCapture(permitted = true, managesAudioSession = true),
                engine = ScriptedEngine(),
                inference = FakeInference(),
                setMicActive = { null },
                isRecitationAvailable = { true },
            )
        }
    }

    @Test
    fun transientInterruptionEndedKeepsPcmGatedUntilRustReturnsAndStopsIfRustRequestsStop() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = createReadyPaths(tempFolder.newFolder("interruption_resume_order"), includeJudge = true) // @ai
        val capture = FakeCapture(permitted = true)
        val engine = ScriptedEngine()
        val inference = FakeInference()
        val coordinator = NoOpAudioFocusCoordinator()
        val logSink = FakeRecitationLogSink()
        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = engine,
            inference = inference,
            assetPathsProvider = { paths },
            audioFocusCoordinator = coordinator,
            recitationLog = logSink,
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
            wallClockNowMs = { 1_700_000_000_000L + testScheduler.currentTime },
        )

        val pcmLe = packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 2700 })
        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = false)
        assertTrue(controller.startRecitation())
        runCurrent()

        engine.nextDiff = HifzStepDiffLe(
            wordUpdates = listOf(
                HifzWordState(0, 1, 1, 0, "", HifzWordStatus.REVEALED, HifzWordVisibility.VISIBLE),
            ),
            summary = HifzSessionSummary(
                totalWords = 4,
                attempted = 1,
                correct = 1,
                accuracyPercent = 100f,
                ayahs = listOf(HifzAyahSummary(1, 1, 4, 1, 0, 0)),
            ),
        )
        controller.processPcmFrameLeForTest(pcmLe)
        runCurrent()
        assertEquals(1, engine.feedPcmCalls.get())

        // 1. Transient interruption begins; capture emits an early frame synchronously inside start()
        //    on FocusGained BEFORE engine.onInterruptionEnded returns. That early frame MUST be dropped!
        coordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        runCurrent()
        assertFalse(capture.isCapturing)

        var feedCallsObservedDuringOnInterruptionEnded = -1
        capture.onStartEmitFrame = pcmLe
        engine.onInterruptionEndedHook = { micResumed ->
            assertTrue("Hardware capture must have restarted before onInterruptionEnded", micResumed)
            feedCallsObservedDuringOnInterruptionEnded = engine.feedPcmCalls.get()
            null
        }
        coordinator.emitTestEvent(AudioFocusEvent.FocusGained)
        runCurrent()

        assertEquals(
            "Zero early PCM frames may reach Rust before onInterruptionEnded returns null",
            1,
            feedCallsObservedDuringOnInterruptionEnded,
        )
        assertEquals(
            "Early frame emitted before onInterruptionEnded returned must have been dropped",
            1,
            engine.feedPcmCalls.get(),
        )
        assertEquals(HifzRecitationPhase.LISTENING, controller.uiState.value.phase)

        // Subsequent frames after onInterruptionEnded returned null are processed normally.
        capture.frameCallback?.invoke(pcmLe)
        runCurrent()
        assertEquals(2, engine.feedPcmCalls.get())

        // 2. Second transient interruption where hardware restarts (micResumed=true), an early frame
        //    fires synchronously, and Rust onInterruptionEnded returns INTERRUPTION -> zero frames leak
        //    and hardware capture stops cleanly with INTERRUPTION!
        coordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        runCurrent()
        engine.onInterruptionEndedHook = { _ -> HifzStopReason.INTERRUPTION }
        coordinator.emitTestEvent(AudioFocusEvent.FocusGained)
        advanceUntilIdle()

        assertEquals(
            "No frames may leak when Rust onInterruptionEnded returns a stop reason",
            2,
            engine.feedPcmCalls.get(),
        )
        assertFalse(capture.isCapturing)
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertEquals(HifzStopReason.INTERRUPTION.wireValue, logSink.loggedTakes.last().stopReason)
        controller.close()
    }

    @Test
    fun liveRustSetMicActiveFalseTransitionsNoOpCoordinatorToInactiveAndPreservesPlaybackWithoutSetMicActive() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val root = tempFolder.newFolder("noop_live_mic_active")
        val paths = createReadyPaths(File(root, "models").apply { mkdirs() }, includeJudge = true)
        val assetsDir = File(root, "assets").apply { mkdirs() }
        val userDb = File(root, "bayaan_user.db")
        val rustCore = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val coordinator = NoOpAudioFocusCoordinator()
        val capture = FakeCapture(permitted = true)
        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = ScriptedEngine(),
            inference = FakeInference(),
            assetPathsProvider = { paths },
            audioFocusCoordinator = coordinator,
            setMicActive = { active -> rustCore.setMicActive(active) },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )

        try {
            // 1. Normal stop with live rustCore.setMicActive(false) transitions NoOpAudioFocusCoordinator to INACTIVE.
            controller.preparePassage("Al-Fatihah 1:1", fatiha1)
            assertTrue(controller.startRecitation())
            runCurrent()
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            assertTrue(coordinator.hasAudioFocus.value)

            controller.stopRecitationAndAwait(HifzStopReason.USER)
            advanceUntilIdle()
            assertEquals(
                "Live rustCore.setMicActive(false) must transition idle coordinator to INACTIVE (never PLAYBACK)",
                AudioSessionMode.INACTIVE,
                coordinator.currentMode.value,
            )
            assertFalse(coordinator.hasAudioFocus.value)

            // 2. Permanent FocusLost with live rustCore.setMicActive(false) also ends cleanly in INACTIVE.
            assertTrue(controller.startRecitation())
            runCurrent()
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            coordinator.emitTestEvent(AudioFocusEvent.FocusLost)
            advanceUntilIdle()
            assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
        } finally {
            controller.close()
        }

        // 3. StopRecitation preemption with setMicActive == null must observe updated PLAYBACK mode
        //    BEFORE transitionListeners run and never abandon the incoming PLAYBACK focus!
        val noRustSetMicCoordinator = NoOpAudioFocusCoordinator()
        val noRustController = HifzRecitationController(
            audioCapture = FakeCapture(permitted = true),
            engine = ScriptedEngine(),
            inference = FakeInference(),
            assetPathsProvider = { paths },
            audioFocusCoordinator = noRustSetMicCoordinator,
            setMicActive = null,
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )
        var modeSeenInListener: AudioSessionMode? = null
        val unregister = noRustSetMicCoordinator.registerTransitionListener {
            modeSeenInListener = noRustSetMicCoordinator.currentMode.value
        }
        try {
            noRustController.preparePassage("Al-Fatihah 1:1", fatiha1)
            assertTrue(noRustController.startRecitation())
            runCurrent()
            assertEquals(AudioSessionMode.MIC_CAPTURE, noRustSetMicCoordinator.currentMode.value)

            // Put Rust UnifiedAudioState into MicActive, then preempt via live audioPlayWord.
            rustCore.setMicActive(true)
            val playbackTransition = rustCore.audioPlayWord(
                verseKey = FfiVerseKey(1u, 1u),
                position = 1u,
                urlOverride = "https://example.com/001001001.mp3",
            )
            assertTrue(playbackTransition.effects.any { it is FfiUnifiedAudioEffect.StopRecitation })

            noRustSetMicCoordinator.applyTransition(playbackTransition)
            advanceUntilIdle()

            assertEquals(
                "transitionListeners must observe updated PLAYBACK mode (mode update before listeners)",
                AudioSessionMode.PLAYBACK,
                modeSeenInListener,
            )
            assertEquals(ActiveRecitationMode.NONE, noRustController.activeMode.value)
            assertEquals(
                "StopRecitation cleanup must preserve incoming PLAYBACK focus even when setMicActive == null",
                AudioSessionMode.PLAYBACK,
                noRustSetMicCoordinator.currentMode.value,
            )
            assertTrue(noRustSetMicCoordinator.hasAudioFocus.value)
        } finally {
            unregister()
            noRustController.close()
            rustCore.close()
        }
    }

    private fun awaitCondition(timeoutMs: Long, condition: () -> Boolean) {
        val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
        while (System.nanoTime() < deadline) {
            if (condition()) return
            Thread.sleep(10L)
        }
        assertTrue("Condition was not satisfied within ${timeoutMs}ms", condition())
    }
}
