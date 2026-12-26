package com.bayaan.nativeapp.hifz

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
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

@OptIn(ExperimentalCoroutinesApi::class)
class HifzRecitationControllerTest : HifzRecitationControllerTestBase() {

    private fun packFloatsLe(count: Int, value: Float = -1.0f): ByteArray {
        val out = ByteArray(count * 4)
        val fb = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        for (i in 0 until count) fb.put(value)
        return out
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

    private fun awaitCondition(timeoutMs: Long, condition: () -> Boolean) {
        val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
        while (System.nanoTime() < deadline) {
            if (condition()) return
            Thread.sleep(10L)
        }
        assertTrue("Condition was not satisfied within ${timeoutMs}ms", condition())
    }
}
