// @ai-generated
package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Playback and calls that take the audio away from a recitation. */
@OptIn(ExperimentalCoroutinesApi::class)
class HifzRecitationControllerInterruptionTest : HifzRecitationControllerTestBase() {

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
}
