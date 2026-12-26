// @ai-generated
package com.bayaan.nativeapp.hifz

import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.Companion.createReadyPaths
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.Companion.fatiha1
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.FakeCapture
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.FakeInference
import com.bayaan.nativeapp.hifz.HifzRecitationControllerTestBase.ScriptedEngine
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** When the controller sends the recitation events, and with what. */
@OptIn(ExperimentalCoroutinesApi::class)
class HifzRecitationAnalyticsTest {

    @get:Rule
    val tempFolder = TemporaryFolder()

    private val capture = FakeCapture(permitted = true)
    private val engine = ScriptedEngine()
    private val inference = FakeInference()
    private val frame = packPcm16Le(ShortArray(TilawaTensorSpec.FRAME_SAMPLES) { 3_000 })
    private val sent = mutableListOf<Pair<String, Map<String, Any?>>>()
    private val opened = mutableListOf<HifzRecitationController>()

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
    ): HifzRecitationController {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val events = BayaanAnalyticsEvents { event, properties -> sent += event to properties }
        return HifzRecitationController(
            audioCapture = capture,
            engine = engine,
            inference = inference,
            assetPathsProvider = paths,
            isRecitationAvailable = { true },
            modelDownload = modelDownload,
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { 1L + testScheduler.currentTime },
            analytics = { events },
        ).also { opened += it }.also { it.setOpenPage(1, fatiha1, MushafScript.MADANI_1421) }
    }

    private fun names() = sent.map { it.first }

    private fun properties(event: String) = sent.single { it.first == event }.second

    private fun TestScope.say() {
        capture.frameCallback?.invoke(frame)
        runCurrent()
    }

    private fun TestScope.settle() {
        advanceTimeBy(5_000L)
        runCurrent()
    }

    @Test
    fun aTakeSendsStartedTheFirstLockAndStopped() = sessionTest {
        engine.locked = false
        val controller = controller()
        assertTrue(controller.startRecitation())
        runCurrent()
        assertEquals(listOf("recitation_tracking_started"), names())
        assertEquals(mapOf("hint_surah_id" to 1, "model_loaded" to false), sent.single().second)

        say()
        assertEquals("nothing is found yet", 1, sent.size)
        advanceTimeBy(800L)
        engine.locked = true
        engine.nextDiff = HifzStepDiffLe(wordUpdates = engine.snapshot())
        say()
        say()
        assertEquals(
            mapOf("time_to_lock_ms" to 800L, "surah_id" to 1, "ayah" to 1, "page_hint_matched" to true),
            properties("recitation_tracking_locked"),
        )

        advanceTimeBy(200L)
        controller.stopRecitation()
        settle()
        val stopped = properties("recitation_tracking_stopped")
        assertEquals(1_000L, stopped["duration_ms"])
        assertEquals(true, stopped["locked"])
        assertEquals(0, stopped["ayat_recited"])
        assertEquals("user", stopped["stop_reason"])
        assertEquals(0L, stopped["load_ms"])
        assertTrue((stopped["rtf"] as Double) >= 0.0)

        sent.clear()
        assertTrue(controller.startRecitation())
        runCurrent()
        assertEquals(true, properties("recitation_tracking_started")["model_loaded"])
    }

    @Test
    fun aTakeThatOtherAudioStopsSaysSo() = sessionTest {
        val controller = controller()
        assertTrue(controller.startRecitation())
        runCurrent()
        controller.stopForOtherAudio("playback_started")
        settle()
        assertEquals("playback_started", properties("recitation_tracking_stopped")["stop_reason"])
        assertEquals(false, properties("recitation_tracking_stopped")["locked"])
    }

    @Test
    fun leavingTheMushafIsNamed() = sessionTest {
        val controller = controller()
        assertTrue(controller.startRecitation())
        runCurrent()
        controller.handleDidLeaveMushaf()
        settle()
        assertEquals("mushaf_closed", properties("recitation_tracking_stopped")["stop_reason"])
    }

    @Test
    fun aRefusedMicrophoneIsAPermissionError() = sessionTest {
        capture.permitted = false
        val controller = controller()
        controller.startRecitation()
        runCurrent()
        assertEquals(listOf("recitation_tracking_error"), names())
        assertEquals(mapOf("stage" to "permission", "error_message" to "denied"), sent.single().second)
    }

    @Test
    fun aMicrophoneThatDoesNotOpenIsAMicError() = sessionTest {
        capture.failNextStart = true
        val controller = controller()
        controller.startRecitation()
        runCurrent()
        assertEquals(listOf("recitation_tracking_error"), names())
        assertEquals("mic", sent.single().second["stage"])
    }

    @Test
    fun aModelThatDoesNotLoadIsAModelLoadError() = sessionTest {
        inference.onLoadTilawa = { error("corrupt model at /data/user/0/com.bayaan.app/files/m.onnx") }
        val controller = controller()
        controller.startRecitation()
        runCurrent()
        assertEquals(
            mapOf("stage" to "model_load", "error_message" to "corrupt model at <path>"),
            properties("recitation_tracking_error"),
        )
    }

    @Test
    fun aFailedDownloadSendsBothEventsAndOnlyTheFollowerATrackingError() = sessionTest {
        val controller = controller(
            paths = { null },
            modelDownload = {
                flow {
                    delay(300L)
                    emit(RecitationDownloadState.Failed("HTTP 404"))
                }
            },
        )
        controller.startRecitation(allowDownload = true)
        advanceTimeBy(300L)
        runCurrent()
        assertEquals(listOf("recitation_model_downloaded", "recitation_tracking_error"), names())
        assertEquals(
            mapOf("outcome" to "failed", "duration_ms" to 300L, "error_message" to "HTTP 404"),
            sent.first().second,
        )
        assertEquals(mapOf("stage" to "download", "error_message" to "HTTP 404"), sent.last().second)

        sent.clear()
        controller.startWhichAyah(allowDownload = true)
        advanceTimeBy(300L)
        runCurrent()
        assertEquals(listOf("recitation_model_downloaded"), names())
    }

    @Test
    fun aFinishedDownloadIsReportedOnce() = sessionTest {
        val ready = createReadyPaths(tempFolder.newFolder())
        var isDownloaded = false
        val controller = controller(
            paths = { if (isDownloaded) ready else null },
            modelDownload = {
                isDownloaded = true
                flowOf(RecitationDownloadState.Ready)
            },
        )
        controller.startRecitation(allowDownload = true)
        runCurrent()
        assertEquals(listOf("recitation_model_downloaded", "recitation_tracking_started"), names())
        assertEquals("completed", sent.first().second["outcome"])
    }

    // @ai-start
    @Test
    fun aDownloadThatOutlivesItsStartIsStillReported() = sessionTest {
        var finished = 0
        val controller = controller(
            paths = { null },
            modelDownload = {
                flow {
                    delay(1_000L)
                    finished += 1
                    emit(RecitationDownloadState.Ready)
                }
            },
        )
        assertTrue(controller.startRecitation(allowDownload = true))
        advanceTimeBy(300L)
        controller.stopRecitation()
        runCurrent()
        assertEquals(HifzRecitationPhase.IDLE, controller.uiState.value.phase)
        assertEquals(emptyList<String>(), names())

        advanceTimeBy(700L)
        runCurrent()
        assertEquals("the download goes on", 1, finished)
        assertEquals(listOf("recitation_model_downloaded"), names())
        assertEquals(
            mapOf("outcome" to "completed", "duration_ms" to 1_000L, "error_message" to null),
            sent.single().second,
        )
        assertEquals("the stopped take stays stopped", 0, capture.startCalls)
    }

    @Test
    fun aStartDuringADownloadWaitsForThatOne() = sessionTest {
        val ready = createReadyPaths(tempFolder.newFolder())
        var isDownloaded = false
        var downloads = 0
        val controller = controller(
            paths = { if (isDownloaded) ready else null },
            modelDownload = {
                downloads += 1
                flow {
                    delay(1_000L)
                    isDownloaded = true
                    emit(RecitationDownloadState.Ready)
                }
            },
        )
        controller.startRecitation(allowDownload = true)
        advanceTimeBy(300L)
        controller.stopRecitation()
        runCurrent()
        assertTrue(controller.startRecitation(allowDownload = true))
        advanceTimeBy(700L)
        runCurrent()
        assertEquals(1, downloads)
        assertEquals(listOf("recitation_model_downloaded", "recitation_tracking_started"), names())
        assertEquals(1_000L, properties("recitation_model_downloaded")["duration_ms"])
    }

    @Test
    fun filesThatAFollowAlongDownloadBringsAreNotCountedTwice() = sessionTest {
        var downloads = 0
        val controller = controller(
            paths = { null },
            modelDownload = {
                downloads += 1
                flow {
                    delay(1_000L)
                    emit(RecitationDownloadState.Failed("HTTP 404"))
                }
            },
        )
        controller.startRecitation(allowDownload = true)
        runCurrent()
        controller.startWhichAyah(allowDownload = true)
        advanceTimeBy(1_000L)
        runCurrent()
        assertEquals("one with the second model, one without", 2, downloads)
        assertEquals(listOf("recitation_model_downloaded"), names())
    }
    // @ai-end

    @Test
    fun whichAyahSendsStartedAndWhatItFound() = sessionTest {
        val controller = controller()
        assertTrue(controller.startWhichAyah())
        runCurrent()
        assertEquals(mapOf("model_loaded" to false), properties("recitation_identify_started"))

        advanceTimeBy(400L)
        engine.nextIdentifyUpdate = IdentifyUpdate(status = IdentifyStatus.FOUND, matched = HifzVerseRef(36, 1))
        say()
        advanceTimeBy(600L)
        controller.stopWhichAyah()
        settle()
        assertEquals(
            mapOf("outcome" to "found", "time_to_match_ms" to 400L, "surah_id" to 36, "listened_ms" to 1_000L),
            properties("recitation_identify_ended"),
        )
    }

    @Test
    fun whichAyahThatHearsNothingIsNotFound() = sessionTest {
        val controller = controller()
        assertTrue(controller.startWhichAyah())
        runCurrent()
        advanceTimeBy(HifzRecitationController.IDENTIFY_TIMEOUT_MS)
        settle()
        assertEquals("not_found", properties("recitation_identify_ended")["outcome"])
    }

    @Test
    fun nothingIsSentForPractice() = sessionTest {
        val controller = controller()
        assertTrue(controller.startPractice(PracticeTarget(fromSurah = 1, fromAyah = 1), fatiha1))
        runCurrent()
        controller.stopPractice()
        settle()
        assertEquals(emptyList<String>(), names())
    }

    @Test
    fun aDownloadThatPracticeAsksForIsNotReported() = sessionTest {
        var downloads = 0
        val controller = controller(
            paths = { null },
            modelDownload = {
                downloads += 1
                flowOf(RecitationDownloadState.Failed("HTTP 404"))
            },
        )
        controller.startPractice(PracticeTarget(fromSurah = 1, fromAyah = 1), fatiha1, allowDownload = true)
        runCurrent()
        assertEquals(1, downloads)
        assertEquals(emptyList<String>(), names())
    }
}
