// @ai-generated
package com.bayaan.nativeapp.hifz

import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.core.models.RecitationTakeRecord
import com.bayaan.nativeapp.core.model.MushafScript
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.RandomAccessFile
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger

/** The recitation controller with a fake microphone, inference and scripted engine. */
@OptIn(ExperimentalCoroutinesApi::class)
abstract class HifzRecitationControllerTestBase {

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

        fun createSparseFile(dir: File, name: String, size: Long): File {
            val f = File(dir, name)
            RandomAccessFile(f, "rw").use { raf -> raf.setLength(size) }
            return f
        }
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
        var practiceTarget: PracticeTarget? = null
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
            practiceTarget = target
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
}
