// @ai-generated
package com.bayaan.nativeapp.hifz

import com.bayaan.core.models.RecitationMistakeKind
import com.bayaan.core.models.RecitationWordResultKind
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.Companion.createReadyPaths
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.Companion.fatiha1
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.FakeCapture
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.FakeInference
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.FakeRecitationLogSink
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.ScriptedEngine
import com.bayaan.nativeapp.ui.hifz.toOverlayState
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Rules of a listening session that React Native's sessionRunner and its three services keep. */
@OptIn(ExperimentalCoroutinesApi::class)
class HifzSessionRulesTest {

    @get:Rule
    val tempFolder = TemporaryFolder()

    private val capture = FakeCapture(permitted = true)
    private val engine = ScriptedEngine()
    private val inference = FakeInference()
    private val log = FakeRecitationLogSink()
    private val focus = NoOpAudioFocusCoordinator()
    private val micStates = mutableListOf<Boolean>()
    private val frame = packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 3_000 })
    private val ayah = PracticeTarget(fromSurah = 1, fromAyah = 1, toSurah = 1, toAyah = 1)

    private val opened = mutableListOf<HifzRecitationController>()

    /** Closes the controllers also after a failure: a live session's watchdog never lets runTest go idle. */
    private fun sessionTest(body: suspend TestScope.() -> Unit) = runTest {
        try {
            body()
        } finally {
            opened.forEach { it.close() }
        }
    }

    private fun TestScope.controller(
        paths: () -> TilawaAssetPaths? = createReadyPaths(tempFolder.newFolder()).let { { it } },
        modelDownload: ((Boolean) -> Flow<RecitationDownloadState>)? = null,
        playbackToResume: (() -> (() -> Unit)?)? = null,
        isAudioPlaying: () -> Boolean = { false },
    ): HifzRecitationController {
        val dispatcher = StandardTestDispatcher(testScheduler)
        return HifzRecitationController(
            audioCapture = capture,
            engine = engine,
            inference = inference,
            assetPathsProvider = paths,
            audioFocusCoordinator = focus,
            setMicActive = {
                micStates.add(it)
                null
            },
            recitationLog = log,
            isRecitationAvailable = { true },
            modelDownload = modelDownload,
            playbackToResume = playbackToResume,
            isAudioPlaying = isAudioPlaying,
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { 1L + testScheduler.currentTime },
            wallClockNowMs = { WALL_MS + testScheduler.currentTime },
        ).also { opened += it }.also { it.setOpenPage(1, fatiha1, MushafScript.MADANI_1421) }
    }

    private fun word(index: Int, status: HifzWordStatus, surah: Int = 1, ayah: Int = 1) =
        HifzWordState(index, surah, ayah, index, "", status)

    private fun said(vararg indexes: Int) =
        HifzStepDiffLe(wordUpdates = indexes.map { word(it, HifzWordStatus.REVEALED) })

    private fun mark(
        word: Int,
        kind: HifzWordMarkKind = HifzWordMarkKind.WRONG,
        status: HifzWordMarkStatus = HifzWordMarkStatus.MISTAKE,
    ) = HifzWordMark(1, 1, word, totalWords = 4, kind = kind, status = status, sinceMs = 0L)

    private fun TestScope.listen(controller: HifzRecitationController) {
        assertTrue(controller.startRecitation())
        runCurrent()
        assertEquals(HifzRecitationPhase.LISTENING, controller.uiState.value.phase)
    }

    private fun HifzRecitationController.hear(diff: HifzStepDiffLe) {
        engine.nextDiff = diff
        processPcmFrameLeForTest(frame)
    }

    // ── Where the reader is ───────────────────────────────────────────────────

    @Test
    fun aTakeLooksForTheReaderEverywhereAndTakesOverThePassageItFinds() = sessionTest {
        engine.locked = false
        val controller = controller()
        listen(controller)
        assertEquals(listOf(HifzVerseRef(1, 1)), engine.freeStarts.map { it.second })
        assertEquals(fatiha1, engine.freeStarts.single().first)
        assertFalse(controller.uiState.value.isLocked)
        assertTrue(controller.uiState.value.words.isEmpty())

        // Found in Al-Mulk: the engine's indexes now count from 67:1.
        engine.locked = true
        engine.words = MutableList(5) { word(it, HifzWordStatus.PENDING, surah = 67) }
        engine.words[0] = word(0, HifzWordStatus.REVEALED, surah = 67)
        controller.hear(HifzStepDiffLe(wordUpdates = listOf(engine.words[0])))
        assertTrue(controller.uiState.value.isLocked)
        assertEquals(5, controller.uiState.value.words.size)
        assertTrue(controller.uiState.value.words.all { it.surah == 67 })
        assertEquals(HifzCurrentWord(67, 1, 0, 5), controller.uiState.value.currentWord)

        // Then in Al-Fatihah: same indexes, another place, none of the old words left.
        engine.words = MutableList(4) { word(it, HifzWordStatus.PENDING) }
        engine.words[1] = word(1, HifzWordStatus.REVEALED)
        controller.hear(HifzStepDiffLe(wordUpdates = listOf(engine.words[1])))
        assertEquals(List(4) { 1 }, controller.uiState.value.words.map { it.surah })
    }

    @Test
    fun aTakeStartsWithoutAnOpenPage() = sessionTest {
        val controller = controller()
        controller.setOpenPage(1, emptyList(), MushafScript.MADANI_1421)
        listen(controller)
        assertNull(engine.freeStarts.single().second)
    }

    @Test
    fun peeksBeforeTheReaderIsFoundOnlyShowThePageAndNeverMoveTheEngine() = sessionTest {
        engine.locked = false
        engine.revealed = null
        val controller = controller()
        listen(controller)
        engine.words = MutableList(4) { word(it, HifzWordStatus.PENDING) }

        controller.peekNextWord()
        assertEquals(HifzRevealedThrough(1, 1, 1), controller.uiState.value.revealedThrough)
        controller.peekNextWord()
        assertEquals(HifzRevealedThrough(1, 1, 2), controller.uiState.value.revealedThrough)
        controller.peekNextAyah()
        assertEquals(65_535, controller.uiState.value.revealedThrough?.position)
        assertFalse("the engine must not have been peeked", engine.words.any { it.peeked })

        controller.peekNextAyah()
        controller.stopRecitationAndAwait()
        assertEquals(listOf("word", "word", "ayah"), log.loggedTakes.single().peeks.map { it.kind })
    }

    @Test
    fun theOpenPageReachesTheEngineAtTheStartAndWhenTurnedByHand() = sessionTest {
        val controller = controller()
        controller.setOpenPage(50, fatiha1, MushafScript.MADANI_1421)
        listen(controller)
        assertEquals(listOf(50), engine.mushafPages)
        controller.setOpenPage(52, fatiha1, MushafScript.MADANI_1421)
        runCurrent()
        assertEquals(listOf(50, 52), engine.mushafPages)
        // The take starts with the first page's verses; a page opened later is told on its own.
        val verse = HifzVerseRef(1, 1)
        assertEquals(listOf(verse to listOf(verse)), engine.pageHints)
    }

    @Test
    fun withHiddenTextTheNextPageWaitsForItsFirstWord() = sessionTest {
        val controller = controller()
        controller.setHideText(true)
        listen(controller)
        val turns = mutableListOf<Int>()
        backgroundScope.launch { controller.pageTurns.collect { turns.add(it.toPage) } }
        runCurrent()

        engine.nextPageTurn = HifzAutoPageTurn(50, 51, surah = 1, ayah = 1, wordInAyah = 2)
        controller.hear(said(1))
        runCurrent()
        assertTrue("the next page must not be given away", turns.isEmpty())
        controller.hear(said(2))
        runCurrent()
        assertEquals(listOf(51), turns)

        // A jump elsewhere gives nothing away.
        engine.nextPageTurn = HifzAutoPageTurn(51, 300, surah = 18, ayah = 60, wordInAyah = 0)
        controller.hear(HifzStepDiffLe())
        runCurrent()
        assertEquals(listOf(51, 300), turns)
    }

    // ── Sessions end completely ───────────────────────────────────────────────

    @Test
    fun aSilentMicrophoneFinishesSavesAndExplainsTheTake() = sessionTest {
        val controller = controller()
        listen(controller)
        controller.hear(said(0, 1, 2, 3))
        engine.watchdogReason = { HifzStopReason.MIC_SILENT }
        advanceTimeBy(1_100L)
        runCurrent()
        assertEquals(HifzRecitationPhase.COMPLETED, controller.uiState.value.phase)
        assertEquals(RecitationErrorCode.MIC, controller.uiState.value.errorCode)
        assertTrue(controller.uiState.value.showSummarySheet)
        assertEquals("mic_silent", log.loggedTakes.single().stopReason)
        assertEquals(listOf(true, false), micStates)
    }

    @Test
    fun aMicrophoneErrorKeepsWhatWasRecited() = sessionTest {
        val controller = controller()
        listen(controller)
        controller.hear(said(0, 1))
        capture.errorCallback!!.invoke("dead object")
        runCurrent()
        assertEquals("mic_silent", log.loggedTakes.single().stopReason)
        assertEquals(2, log.loggedTakes.single().words.size)
        assertEquals(RecitationErrorCode.MIC, controller.uiState.value.errorCode)
    }

    @Test
    fun audioRecordedBeforeTheStopIsStillRead() = sessionTest {
        val controller = controller()
        listen(controller)
        // The pipeline does not get to run between these: more frames than the old channel held.
        repeat(30) { capture.frameCallback!!.invoke(frame) }
        controller.stopRecitation()
        advanceUntilIdle()
        assertEquals(30, engine.feedPcmCalls.get())
    }

    @Test
    fun aNewSessionWaitsForTheOldOnesEnd() = sessionTest {
        val controller = controller()
        listen(controller)
        controller.hear(said(0))
        engine.pendingJudges = 1
        controller.stopRecitation()
        runCurrent()
        assertTrue(controller.startWhichAyah())
        runCurrent()
        assertFalse("startIdentify" in engine.calls)
        advanceTimeBy(HifzRecitationController.V1_SETTLE_CHECKS_MS + 100L)
        runCurrent()
        assertEquals(listOf("startFollow", "finishFollow", "startIdentify"), engine.calls)
        assertEquals(ActiveRecitationMode.IDENTIFY, controller.activeMode.value)
        assertTrue(controller.identifyState.value.isListening)
        assertTrue(capture.isCapturing)
        assertEquals(true, micStates.last())
    }

    @Test
    fun leavingTheAppWhileTheModelsLoadNeverOpensTheMicrophone() = sessionTest {
        val gate = Channel<RecitationDownloadState>(Channel.UNLIMITED)
        var paths: TilawaAssetPaths? = null
        val controller = controller(paths = { paths }, modelDownload = { gate.receiveAsFlow() })
        assertTrue(controller.startRecitation(allowDownload = true))
        runCurrent()
        assertEquals(HifzRecitationPhase.DOWNLOADING, controller.uiState.value.phase)
        controller.handleAppBackgrounded()
        runCurrent()
        paths = createReadyPaths(tempFolder.newFolder())
        gate.send(RecitationDownloadState.Ready)
        advanceUntilIdle()
        assertEquals(0, capture.startCalls)
        assertEquals(HifzRecitationPhase.IDLE, controller.uiState.value.phase)
        assertTrue("other audio plays on during a download", micStates.isEmpty())
    }

    @Test
    fun leavingTheMushafEndsTheTakeWithoutASummary() = sessionTest {
        val controller = controller()
        listen(controller)
        controller.hear(said(0, 1, 2, 3))
        controller.handleDidLeaveMushaf()
        advanceUntilIdle()
        assertFalse(capture.isCapturing)
        assertFalse(controller.uiState.value.showSummarySheet)
        assertEquals("mushaf_closed", log.loggedTakes.single().stopReason)
        assertEquals(RecitationInferenceBackend.LEAVE_MUSHAF_UNLOAD_MS, inference.scheduledUnloadDelays.last())
    }

    @Test
    fun aStopWithoutASummaryDoesNotJudgeTheHalfSaidWord() = sessionTest {
        val controller = controller()
        listen(controller)
        controller.hear(said(0, 1, 2))
        engine.flushedMark = mark(3)
        controller.stopRecitationAndAwait(HifzStopReason.BACKGROUND)
        assertTrue(controller.uiState.value.activeMarks.isEmpty())
        assertEquals(0, engine.drainTailCalls)
        assertTrue(log.loggedTakes.single().words.none { it.result == RecitationWordResultKind.MISTAKE })

        // A stop the reader asked for does settle it.
        listen(controller)
        controller.hear(said(0, 1, 2))
        controller.stopRecitationAndAwait()
        assertEquals(1, controller.uiState.value.activeMarks.size)
    }

    // ── Models ────────────────────────────────────────────────────────────────

    @Test
    fun theDownloadLeadsIntoTheTakeWithoutASecondTap() = sessionTest {
        val download = Channel<RecitationDownloadState>(Channel.UNLIMITED)
        var paths: TilawaAssetPaths? = null
        val controller = controller(paths = { paths }, modelDownload = { download.receiveAsFlow() })
        assertFalse(controller.startRecitation())
        assertTrue(controller.uiState.value.showModelDownloadSheet)

        controller.dismissModelDownloadSheet()
        assertTrue(controller.startRecitation(allowDownload = true))
        download.send(RecitationDownloadState.Downloading(0.5f))
        runCurrent()
        assertEquals(HifzRecitationPhase.DOWNLOADING, controller.uiState.value.phase)
        assertEquals(0.5f, controller.uiState.value.downloadProgress, 0f)

        paths = createReadyPaths(tempFolder.newFolder())
        download.send(RecitationDownloadState.Ready)
        runCurrent()
        assertEquals(HifzRecitationPhase.LISTENING, controller.uiState.value.phase)
    }

    @Test
    fun audioStartedDuringTheDownloadPlaysOnAndTheTakeGivesWay() = sessionTest {
        val download = Channel<RecitationDownloadState>(Channel.UNLIMITED)
        var paths: TilawaAssetPaths? = null
        var playing = false
        val controller = controller(
            paths = { paths },
            modelDownload = { download.receiveAsFlow() },
            isAudioPlaying = { playing },
        )
        assertTrue(controller.startRecitation(allowDownload = true))
        download.send(RecitationDownloadState.Downloading(0.5f))
        runCurrent()

        playing = true
        paths = createReadyPaths(tempFolder.newFolder())
        download.send(RecitationDownloadState.Ready)
        runCurrent()
        assertFalse(capture.isCapturing)
        assertTrue("the audio must not be paused", true !in micStates)
        assertEquals(HifzRecitationPhase.IDLE, controller.uiState.value.phase)
        assertNull(controller.uiState.value.errorCode)

        // What already played when the reader asked for the microphone is paused for it.
        listen(controller)
    }

    @Test
    fun aFailedDownloadIsReported() = sessionTest {
        val controller = controller(
            paths = { null },
            modelDownload = { flowOf(RecitationDownloadState.Failed()) }, // @ai
        )
        controller.startRecitation(allowDownload = true)
        runCurrent()
        assertEquals(RecitationErrorCode.DOWNLOAD, controller.uiState.value.errorCode)
        controller.startWhichAyah(allowDownload = true)
        runCurrent()
        assertEquals(RecitationErrorCode.DOWNLOAD, controller.identifyState.value.errorCode)
        assertNull(controller.identifyState.value.downloadProgress)
    }

    @Test
    fun aModelThatDoesNotLoadLetsTheAudioPlayOn() = sessionTest {
        var resumed = 0
        inference.onLoadTilawa = { error("corrupt model") }
        val controller = controller(playbackToResume = { { resumed += 1 } })
        controller.startRecitation()
        runCurrent()
        assertEquals(RecitationErrorCode.OTHER, controller.uiState.value.errorCode)
        assertEquals(1, resumed)
        assertEquals(listOf(true, false), micStates)
    }

    @Test
    fun bayaansAudioStopsBeforeTheModelsLoad() = sessionTest {
        var micStatesAtLoad: List<Boolean>? = null
        inference.onLoadTilawa = { micStatesAtLoad = micStates.toList() }
        val controller = controller()
        listen(controller)
        assertEquals(listOf(true), micStatesAtLoad)
    }

    @Test
    fun withoutTheSecondModelATakeAsksForItAndNeverMarks() = sessionTest {
        val withoutJudge = createReadyPaths(tempFolder.newFolder(), includeJudge = false)
        val missing = controller(paths = { withoutJudge })
        assertFalse(missing.startRecitation())
        assertEquals(HifzRecitationPhase.MODELS_REQUIRED, missing.uiState.value.phase)
        missing.close()

        inference.judgeLoads = false
        val controller = controller()
        listen(controller)
        assertFalse(engine.freeStarts.last().third)
    }

    @Test
    fun theModelStaysForTheWholeSessionAndComesBackIfItWent() = sessionTest {
        val controller = controller()
        listen(controller)
        controller.holdRecitationTracking()
        advanceTimeBy(6 * 60_000L)
        runCurrent()
        assertTrue(inference.scheduledUnloadDelays.size >= 359)

        controller.releaseRecitationTracking()
        inference.isTilawaLoaded = false
        controller.hear(said(0))
        assertEquals(2, inference.tilawaLoadCalls)
        assertEquals(HifzWordStatus.REVEALED, controller.uiState.value.words[0].status)
    }

    // ── Marks ─────────────────────────────────────────────────────────────────

    @Test
    fun newMistakesVibrateOnceAndOnlyWhileListening() = sessionTest {
        val controller = controller()
        listen(controller)
        var vibrations = 0
        backgroundScope.launch { controller.mistakeHaptics.collect { vibrations += 1 } }
        runCurrent()

        engine.activeMarksList += listOf(mark(1), mark(2))
        controller.hear(said(1, 2))
        runCurrent()
        controller.hear(said(3))
        runCurrent()
        assertEquals(1, vibrations)

        controller.setMistakeHapticsEnabled(false)
        engine.activeMarksList += mark(3)
        controller.hear(HifzStepDiffLe())
        runCurrent()
        assertEquals(1, vibrations)

        controller.setMistakeHapticsEnabled(true)
        engine.activeMarksList += mark(0)
        capture.frameCallback!!.invoke(frame)
        controller.stopRecitationAndAwait()
        runCurrent()
        assertEquals("a mark that a stop brings out does not vibrate", 1, vibrations)
    }

    @Test
    fun aDismissalDuringATakeLeavesTheTakeBeforeAlone() = sessionTest {
        val controller = controller()
        listen(controller)
        engine.activeMarksList += mark(2)
        controller.hear(said(0, 1, 2))
        controller.stopRecitationAndAwait()
        assertNotNull(controller.uiState.value.lastTakeId)

        listen(controller)
        engine.activeMarksList += mark(2)
        controller.hear(said(0, 1, 2))
        controller.dismissMistake(-1, 1, 1, 3, HifzWordMarkKind.WRONG)
        runCurrent()
        assertTrue(log.dismissedWords.isEmpty())
        assertTrue(controller.uiState.value.activeMarks.isEmpty())
        assertEquals(listOf(2 to false), engine.dismissedIndices.toList())

        controller.stopRecitationAndAwait()
        val row = log.loggedTakes.last().words.single { it.word.toInt() == 3 }
        assertEquals(RecitationWordResultKind.DISMISSED, row.result)
    }

    @Test
    fun aMarkCanBeDismissedAfterAnotherKindOfSession() = sessionTest {
        val controller = controller()
        listen(controller)
        engine.activeMarksList += mark(2)
        controller.hear(said(0, 1, 2))
        controller.stopRecitationAndAwait()
        controller.startWhichAyah()
        runCurrent()
        controller.stopWhichAyahAndAwait()

        controller.dismissMistake(-1, 1, 1, 3, HifzWordMarkKind.WRONG)
        runCurrent()
        assertTrue("the engine holds another session now", engine.dismissedIndices.isEmpty())
        assertTrue(controller.uiState.value.activeMarks.isEmpty())
        assertEquals(1, log.dismissedWords.size)
    }

    @Test
    fun hidingTheTextAfterATakeKeepsItsMarks() = sessionTest {
        val controller = controller()
        listen(controller)
        engine.activeMarksList += mark(2)
        controller.hear(said(0, 1, 2))
        controller.stopRecitationAndAwait()
        controller.setHideText(true)
        assertTrue(controller.uiState.value.hideText)
        assertEquals(1, controller.uiState.value.activeMarks.size)
        assertTrue(controller.uiState.value.showSummarySheet)
    }

    @Test
    fun aWaitingCheckIsAskedBeforeItsMarkShows() = sessionTest {
        val controller = controller()
        listen(controller)
        val request = HifzJudgeRequestLe(
            pass = HifzJudgePass.FIRST_PASS,
            wordIndex = 1,
            surah = 1,
            ayah = 1,
            wordInAyah = 1,
            fbankF32Le = ByteArray(80 * 16 * 4),
            fbankFrames = 16,
            timeoutMs = 2_000L,
            checkId = 7L,
        )
        engine.nextTickDiff = HifzStepDiffLe(judgeRequests = listOf(request))
        advanceTimeBy(1_100L)
        runCurrent()
        assertEquals(listOf("P1:1:7"), engine.judgeOrder.toList())
    }

    // ── The take on record ────────────────────────────────────────────────────

    @Test
    fun aCorrectedMistakeIsSavedAsCorrectedWithItsKind() = sessionTest {
        val controller = controller()
        listen(controller)
        engine.activeMarksList += mark(1, HifzWordMarkKind.WRONG, HifzWordMarkStatus.CORRECTED)
        engine.activeMarksList += mark(3, HifzWordMarkKind.MISSED, HifzWordMarkStatus.MISTAKE)
        controller.hear(said(0, 1, 2))
        controller.stopRecitationAndAwait()
        val words = log.loggedTakes.single().words.associateBy { it.word.toInt() }
        assertEquals(RecitationWordResultKind.CORRECT, words.getValue(1).result)
        assertEquals(RecitationWordResultKind.CORRECTED, words.getValue(2).result)
        assertEquals(RecitationMistakeKind.WRONG, words.getValue(2).kind)
        // Never reached by the cursor, but marked.
        assertEquals(RecitationWordResultKind.MISTAKE, words.getValue(4).result)
        assertEquals(RecitationMistakeKind.MISSED, words.getValue(4).kind)
    }

    @Test
    fun theRecordKeepsThePausesTheTimesAndWhenTheTextWasHidden() = sessionTest {
        val controller = controller()
        controller.setHideText(true)
        listen(controller)
        controller.hear(said(0))
        controller.setHideText(false)
        advanceTimeBy(5_000L)
        controller.hear(said(1))
        controller.stopRecitationAndAwait()

        val take = log.loggedTakes.single()
        assertTrue(take.hidden)
        assertEquals(listOf(true, false), take.words.map { it.hidden })
        assertEquals(listOf(WALL_MS, WALL_MS + 5_000L), take.words.map { it.atMs })
        assertEquals(listOf(1 to 5_000L), take.stalls.map { it.wordIndex.toInt() to it.durationMs.toLong() })
        assertTrue("two of four words are not a recited ayah", take.ayat.isEmpty())
    }

    @Test
    fun withoutCheckingTheWordsAreNotCalledCorrect() = sessionTest {
        val controller = controller()
        controller.setCheckMistakesEnabled(false)
        listen(controller)
        controller.hear(said(0, 1, 2, 3))
        controller.stopRecitationAndAwait()
        val take = log.loggedTakes.single()
        assertTrue(take.words.isEmpty())
        assertEquals(1, take.ayat.size)
        assertNull(take.ayat.single().confidence)
        assertFalse(controller.uiState.value.showSummarySheet)
    }

    @Test
    fun nothingRecitedMeansNoSummary() = sessionTest {
        val controller = controller()
        listen(controller)
        controller.stopRecitationAndAwait()
        assertFalse(controller.uiState.value.showSummarySheet)
        assertTrue(log.loggedTakes.isEmpty())
    }

    @Test
    fun aWholeAyahLeftOutIsAFlagAndNotFourMarks() = sessionTest {
        val controller = controller()
        listen(controller)
        engine.activeMarksList += List(4) { mark(it, HifzWordMarkKind.MISSED) }
        controller.hear(HifzStepDiffLe())
        assertTrue(controller.uiState.value.activeMarks.isEmpty())
        assertEquals("the page tints it at once", setOf("1:1"), controller.uiState.value.toOverlayState().flaggedVerseKeys)
        controller.stopRecitationAndAwait()
        val flag = controller.uiState.value.shownFlags.single()
        assertEquals("skippedAyah:1:1:0", flag.key)
        assertTrue(controller.uiState.value.showSummarySheet)
        assertEquals("possible_skipped_ayah", log.loggedTakes.single().flags.single().kind)

        controller.dismissShownFlag(flag)
        assertTrue(controller.uiState.value.shownFlags.isEmpty())
    }

    @Test
    fun theLastWordOf37130HasAPlaceOnThePage() {
        val last = HifzWordMark(
            37, 130, 3, totalWords = 4, kind = HifzWordMarkKind.WRONG, status = HifzWordMarkStatus.MISTAKE, sinceMs = 0L,
        )
        assertEquals(3, last.wordPosition1Based)
        assertEquals(3, last.copy(word = 2).wordPosition1Based)
        assertEquals(4, last.copy(ayah = 129).wordPosition1Based)
    }

    // ── Which ayah? ───────────────────────────────────────────────────────────

    @Test
    fun whichAyahEndsAsNotFoundAfterTwentySecondsAndLetsTheMicrophoneGo() = sessionTest {
        val controller = controller()
        controller.startWhichAyah()
        runCurrent()
        assertTrue(controller.identifyState.value.isListening)
        advanceTimeBy(HifzRecitationController.IDENTIFY_TIMEOUT_MS + 100L)
        runCurrent()
        assertEquals(IdentifyStatus.NOT_FOUND, controller.identifyState.value.status)
        assertFalse(controller.identifyState.value.isListening)
        assertEquals(listOf(true, false), micStates)
    }

    @Test
    fun aCallPausesWhichAyahAndGivesItTwentyFreshSeconds() = sessionTest {
        val controller = controller()
        controller.startWhichAyah()
        runCurrent()
        advanceTimeBy(5_000L)
        focus.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        advanceTimeBy(20_000L)
        runCurrent()
        assertEquals(ActiveRecitationMode.IDENTIFY, controller.activeMode.value)
        assertTrue(controller.identifyState.value.isPaused)

        focus.emitTestEvent(AudioFocusEvent.FocusGained)
        advanceTimeBy(19_000L)
        runCurrent()
        assertTrue(controller.identifyState.value.isListening)
        advanceTimeBy(1_100L)
        runCurrent()
        assertEquals(IdentifyStatus.NOT_FOUND, controller.identifyState.value.status)
    }

    @Test
    fun aCallWhileTheModelsLoadKeepsTheMicrophoneClosed() = sessionTest {
        var paths: TilawaAssetPaths? = null
        val finished = CompletableDeferred<Unit>()
        val controller = controller(
            paths = { paths },
            modelDownload = {
                flow {
                    emit(RecitationDownloadState.Downloading(0.5f))
                    finished.await()
                    emit(RecitationDownloadState.Ready)
                }
            },
        )
        controller.startWhichAyah()
        runCurrent()
        assertFalse(capture.isCapturing)

        focus.emitTestEvent(AudioFocusEvent.FocusLost)
        runCurrent()
        paths = createReadyPaths(tempFolder.newFolder())
        finished.complete(Unit)
        advanceTimeBy(1_000L)
        runCurrent()
        assertFalse("the call must not be recorded", capture.isCapturing)
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
    }

    @Test
    fun aRingingCallWhileTheModelsLoadKeepsTheMicrophoneClosed() = sessionTest {
        inference.onLoadTilawa = { focus.emitTestEvent(AudioFocusEvent.FocusLostTransient) }
        val controller = controller()
        controller.startWhichAyah()
        runCurrent()
        assertFalse("the call must not be recorded", capture.isCapturing)
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertEquals(listOf(true, false), micStates)
    }

    @Test
    fun anInterruptionThatLastsEndsWhichAyahAndPractice() = sessionTest {
        val controller = controller()
        controller.startWhichAyah()
        runCurrent()
        focus.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        runCurrent()
        engine.watchdogReason = { nowMs -> HifzStopReason.INTERRUPTION.takeIf { nowMs >= 60_000L } }
        advanceTimeBy(61_500L)
        runCurrent()
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
        assertEquals(RecitationErrorCode.INTERRUPTED, controller.identifyState.value.errorCode)

        controller.startPractice(ayah, fatiha1)
        runCurrent()
        focus.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        advanceTimeBy(61_500L)
        runCurrent()
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
    }

    @Test
    fun theTwinsAreThoseOfTheAyahRecitedNow() = sessionTest {
        val controller = controller()
        controller.startWhichAyah()
        runCurrent()
        // The fake engine knows a twin of 1:3, the ayah found first.
        engine.nextIdentifyUpdate = IdentifyUpdate(
            status = IdentifyStatus.FOUND,
            matched = HifzVerseRef(1, 3),
            current = HifzVerseRef(1, 4),
        )
        controller.processPcmFrameLeForTest(frame)
        assertEquals(HifzVerseRef(1, 4), controller.identifyState.value.current)
        assertTrue(controller.identifyState.value.twins.isEmpty())
    }

    @Test
    fun aFoundAyahOutlivesTheMicrophoneAndIsNotTheReadersOwnHistory() = sessionTest {
        val controller = controller()
        controller.startWhichAyah()
        runCurrent()
        engine.nextIdentifyUpdate = IdentifyUpdate(
            status = IdentifyStatus.FOUND,
            matched = HifzVerseRef(2, 255),
            current = HifzVerseRef(2, 255),
        )
        controller.processPcmFrameLeForTest(frame)
        capture.errorCallback!!.invoke("dead object")
        runCurrent()
        val state = controller.identifyState.value
        assertEquals(IdentifyStatus.FOUND, state.status)
        assertEquals(HifzVerseRef(2, 255), state.current)
        assertFalse(state.isListening)
        assertNull(state.errorCode)
        assertTrue(log.loggedTakes.isEmpty())

        controller.closeWhichAyah().join()
        assertEquals(IdentifyUiState(), controller.identifyState.value)
    }

    // ── Practice ──────────────────────────────────────────────────────────────

    @Test
    fun practiceEndsAfterTwentyFiveSilentSeconds() = sessionTest {
        engine.pcmWindows = 0
        val controller = controller()
        controller.startPractice(ayah, fatiha1)
        runCurrent()
        advanceTimeBy(24_900L)
        assertTrue(controller.practiceState.value.isListening)
        advanceTimeBy(200L)
        runCurrent()
        assertFalse(controller.practiceState.value.isListening)
        assertNotNull(controller.practiceState.value.summary)
    }

    @Test
    fun onlyTheAppCountsTheSecondsOfPractice() = sessionTest {
        engine.pcmWindows = 0
        val controller = controller()
        controller.startPractice(ayah, fatiha1)
        runCurrent()
        // The engine's clock goes on over an interruption; the app gives a fresh 25 seconds after it.
        assertEquals(Long.MAX_VALUE, engine.practiceTarget?.timeoutMs)
        advanceTimeBy(20_000L)
        focus.emitTestEvent(AudioFocusEvent.FocusLostTransient)
        runCurrent()
        focus.emitTestEvent(AudioFocusEvent.FocusGained)
        runCurrent()
        advanceTimeBy(24_900L)
        assertTrue(controller.practiceState.value.isListening)
        advanceTimeBy(200L)
        runCurrent()
        assertFalse(controller.practiceState.value.isListening)
    }

    @Test
    fun practiceStopsWhenTheAudioStepSaysSo() = sessionTest {
        engine.pcmWindows = 0
        val controller = controller()
        controller.startPractice(ayah, fatiha1)
        runCurrent()
        engine.pcmStopReason = PracticeStopReason.NOT_FOUND
        controller.processPcmFrameLeForTest(frame)
        runCurrent()
        assertFalse(controller.practiceState.value.isListening)
        assertEquals("not_found", log.loggedTakes.single().stopReason)
    }

    @Test
    fun practiceEndsSoonAfterTheLastWordSettlesOnAPause() = sessionTest {
        engine.pcmWindows = 0
        val controller = controller()
        controller.startPractice(ayah, fatiha1)
        runCurrent()
        engine.pcmWordUpdates = List(4) { word(it, HifzWordStatus.REVEALED) }
        controller.processPcmFrameLeForTest(frame)
        advanceTimeBy(HifzRecitationController.PRACTICE_COMPLETE_GRACE_MS + 100L)
        runCurrent()
        assertFalse(controller.practiceState.value.isListening)
        assertEquals(PracticeOutcome.CLEAN, controller.practiceState.value.summary?.outcome)
        assertEquals("completed", log.loggedTakes.single().stopReason)
    }

    @Test
    fun practiceEndsWhenAPauseSettlesItsLastWordWrong() = sessionTest {
        engine.pcmWindows = 0
        val controller = controller()
        controller.startPractice(ayah, fatiha1)
        runCurrent()
        engine.nextPracticeUpdate = PracticeUpdate(completedGraceStarted = true)
        controller.processPcmFrameLeForTest(frame)
        advanceTimeBy(HifzRecitationController.PRACTICE_COMPLETE_GRACE_MS + 100L)
        runCurrent()
        assertFalse(controller.practiceState.value.isListening)
        assertEquals("completed", log.loggedTakes.single().stopReason)
    }

    @Test
    fun anotherPracticeKeepsTheFirstTakeAndShowsNothingOfIt() = sessionTest {
        val controller = controller()
        controller.startPractice(ayah, fatiha1)
        runCurrent()
        engine.nextPracticeUpdate = PracticeUpdate(
            current = HifzVerseRef(1, 1),
            newFlags = listOf(skippedWord()),
        )
        controller.processPcmFrameLeForTest(frame)
        assertEquals(1, controller.practiceState.value.flags.size)
        engine.nextPracticeUpdate = PracticeUpdate()

        controller.startPractice(ayah.copy(fromAyah = 2, toAyah = 2), fatiha1)
        runCurrent()
        assertEquals("superseded", log.loggedTakes.single().stopReason)
        val state = controller.practiceState.value
        assertTrue(state.isListening)
        assertTrue(state.flags.isEmpty())
        assertNull(state.current)
    }

    @Test
    fun aPracticeTakeWithOnlyAFlagIsSaved() = sessionTest {
        engine.practiceSummary = PracticeSummary(PracticeOutcome.FLAGGED, flags = listOf(skippedWord()))
        val controller = controller()
        controller.startPractice(ayah, fatiha1)
        runCurrent()
        controller.stopPracticeAndAwait()
        assertEquals("possible_omission", log.loggedTakes.single().flags.single().kind)
    }

    private fun skippedWord() = PracticeCorrectionFlag(
        kind = PracticeCorrectionKind.POSSIBLE_OMISSION,
        shownKind = "skippedWord",
        surah = 1,
        ayah = 1,
        word = 2,
        totalWords = 4,
        source = PracticeCorrectionSource.WORD,
        key = "skippedWord:1:1:2",
    )

    private companion object {
        const val WALL_MS = 1_700_000_000_000L
    }
}
