// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The sleep timer and the ambient sound. */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerSleepAndAmbientTest : BayaanPlaybackControllerTestBase() {

    // ── 2c. Repeats, Channels, Shown Texts, Sleep Timer & Ambient Sound ───────

    @Test
    fun theSleepTimerFollowsTheClockAndMarksOnlyALengthThatIsNearlyLeft() = runTest {
        TestBayaanRepository().use { repo ->
            var nowMs = 1_000_000L
            val harness = createControllerHarness(repo = repo, clockMs = { nowMs })
            harness.controller.dispatchSuspending(AudioCommand.SetSleepTimer(durationMs = 60 * 60_000L))
            assertEquals("60", harness.controller.uiState.value.sleepTimer.selectedOptionKey)
            harness.controller.tickSleepTimerNow(8 * 60_000L)
            assertNull(harness.controller.uiState.value.sleepTimer.selectedOptionKey)
            harness.controller.tickSleepTimerNow(6 * 60_000L)
            assertEquals("45", harness.controller.uiState.value.sleepTimer.selectedOptionKey)

            harness.controller.dispatchSuspending(AudioCommand.SetSleepTimer(durationMs = 30 * 60_000L))
            nowMs += 1_000L
            advanceTimeBy(1_001L)
            runCurrent()
            assertEquals(30 * 60_000L - 1_000L, harness.controller.uiState.value.sleepTimer.remainingMs)

            // The phone slept: the clock went on and the ticker did not.
            nowMs += 40 * 60_000L
            advanceTimeBy(1_000L)
            runCurrent()
            assertFalse(harness.controller.uiState.value.sleepTimer.isActive)
        }
    }

    @Test
    fun aWaitingAmbientSoundStaysSilentAndTakesNoAudioFocus() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            harness.controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.3f))
            runCurrent()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLost)
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isPausedWithMain)

            harness.controller.dispatchSuspending(AudioCommand.SetSleepTimer(durationMs = 60_000L))
            assertFalse(harness.focusCoordinator.hasAudioFocus.value)
            harness.controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.5f))
            runCurrent()
            assertFalse(harness.focusCoordinator.hasAudioFocus.value)
            assertFalse(harness.controller.uiState.value.ambient.isAudible)
            assertEquals(0.5f, harness.controller.uiState.value.ambient.volume, 0.001f)

            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertTrue(harness.focusCoordinator.hasAudioFocus.value)
            assertTrue(harness.controller.uiState.value.ambient.isAudible)
            assertEquals(0.5f, harness.ambientBackend.lastVolume, 0.001f)
        }
    }

    @Test
    fun theAmbientSoundOfTheRecitationIsSilentUnderAdhkar() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val recitation = AudioCommand.LoadQueue(
                AudioSourceKind.MAIN,
                listOf(sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)),
            )
            harness.controller.dispatchSuspending(recitation)
            harness.controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.3f))
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.ADHKAR, listOf(sampleAdhkarTrack("dhikr-1", "Dhikr"))),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isEnabled)
            assertFalse(harness.controller.uiState.value.ambient.isAudible)

            harness.controller.dispatchSuspending(recitation)
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isAudible)
        }
    }

    // ── 7. Live Rust Sleep Timer Expiry (Minutes & End of Surah) ──────────────

    @Test
    fun sleepTimerTicksDownAndPausesPrimaryAndAmbientOnExpiry() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val mainTrack = sampleSurahTrack(surah = 36, source = AudioSourceKind.MAIN)

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.40f),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isEnabled)

            // Arm 1-minute Rust sleep timer
            harness.controller.dispatchSuspending(
                AudioCommand.SetSleepTimer(durationMs = 60_000L, stopAtEndOfSurah = false),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals(60_000L, harness.controller.uiState.value.sleepTimer.remainingMs)

            // Non-expiring 10 s tick updates remainingMs without pausing playback
            harness.controller.tickSleepTimerNow(10_000L)
            assertTrue(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals(50_000L, harness.controller.uiState.value.sleepTimer.remainingMs)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)

            // Final 50 s tick expires sleep timer -> pauses Quran AND silences ambient
            harness.controller.tickSleepTimerNow(50_000L)
            runCurrent()
            assertFalse(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertTrue(harness.engine.pauseCount >= 1)
            // @ai-start
            // The ambient sound falls silent but stays chosen, so it returns with the recitation.
            assertTrue(harness.controller.uiState.value.ambient.isEnabled)
            assertTrue(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertFalse(harness.controller.uiState.value.ambient.isAudible)
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isAudible)
            // @ai-end

            // End-of-surah sleep timer pauses when track finishes (even with next track queued)
            val queue = listOf(
                sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN),
                sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, queue, startIndex = 0, autoPlay = true),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.SetSleepTimer(durationMs = null, stopAtEndOfSurah = true),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.sleepTimer.stopAtEndOfSurah)

            harness.engine.emitTrackEnded()
            runCurrent()
            assertFalse(harness.controller.uiState.value.sleepTimer.isActive)
            assertNotNull(harness.controller.uiState.value.currentTrack)
            assertTrue(
                "End-of-surah sleep timer must stop advancing playback (status=${harness.controller.uiState.value.status})",
                harness.controller.uiState.value.status == PlaybackStatus.PAUSED ||
                    harness.controller.uiState.value.status == PlaybackStatus.ENDED,
            )
        }
    }

    // ── 8. Single-Sound Ambient + pauseWithMain + MicActive & Focus Ordering ──

    @Test
    fun ambientWaitsForALoadingSurahAndPlaysOnThroughAChangeOfSurah() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo, autoReadyOnLoad = false)
            harness.engine.buffersOnLoad = true
            suspend fun load(surah: Int) {
                val track = sampleSurahTrack(surah = surah, source = AudioSourceKind.MAIN)
                harness.controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track), autoPlay = true),
                )
                runCurrent()
            }
            fun becomeReady() {
                harness.engine.emitBufferingEnded()
                harness.engine.emitTrackReady(45_000L)
                runCurrent()
            }

            load(surah = 1)
            becomeReady()
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.50f),
            )
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isPausedWithMain)

            load(surah = 2)
            assertTrue(harness.controller.uiState.value.ambient.isPausedWithMain)
            becomeReady()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertFalse(harness.controller.uiState.value.ambient.isPausedWithMain)

            val pauses = harness.ambientBackend.pauseCount
            load(surah = 3)
            assertFalse(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertEquals(pauses, harness.ambientBackend.pauseCount)
        }
    }

    @Test
    fun singleSoundAmbientHonorsPauseWithMainAndNeverTouchesLockScreen() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val mainTrack = sampleSurahTrack(surah = 55, source = AudioSourceKind.MAIN)

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            runCurrent()
            harness.lockScreen.clearRecordedHistory()

            // Enable Rain -> loads rain.mp3, zero lock-screen updates
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.50f),
            )
            runCurrent()
            assertEquals(AmbientSound.RAIN, harness.controller.uiState.value.ambient.sound)
            assertTrue(harness.controller.uiState.value.ambient.isAudible)
            assertEquals(AmbientSound.RAIN.assetUri, harness.ambientBackend.lastLoadedUri)
            assertTrue("Ambient must NEVER touch lock screen", harness.lockScreen.updates.isEmpty())

            // Switch to Ocean -> single-sound enforcement switches URI cleanly to ocean.mp3 AND leaves strictly 1 Rust track enabled (R1-MAJOR-3)
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.OCEAN, enabled = true, volume = 0.45f),
            )
            runCurrent()
            assertEquals(AmbientSound.OCEAN, harness.controller.uiState.value.ambient.sound)
            assertEquals(AmbientSound.OCEAN.assetUri, harness.ambientBackend.lastLoadedUri)
            val enabledRustTracks = repo.audioUnifiedSnapshot().ambientMixer.tracks.filter { it.enabled }
            assertEquals(
                "Rust UnifiedAudioState must maintain strictly 1 enabled ambient track on Rain -> Ocean switch",
                listOf(FfiAmbientSoundId.OCEAN),
                enabledRustTracks.map { it.soundId },
            )

            // Default pauseWithMain = true -> pausing Quran pauses ambient hardware while preserving choice
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isEnabled)
            assertTrue(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertFalse(harness.controller.uiState.value.ambient.isAudible)
            assertTrue(harness.ambientBackend.pauseCount >= 1)

            // Resuming Quran automatically resumes ambient hardware
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertFalse(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertTrue(harness.controller.uiState.value.ambient.isAudible)
            assertTrue(harness.ambientBackend.resumeCount >= 1)

            // Setting pauseWithMain = false keeps ambient audible even when primary pauses
            harness.controller.dispatchSuspending(AudioCommand.SetAmbientPauseWithMain(false))
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            assertFalse(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertTrue(harness.controller.uiState.value.ambient.isAudible)

            // Transient focus duck -> primary 0.20f + ambient ducked (0.40x), then FocusGained restores 1.0f
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransientCanDuck)
            runCurrent()
            assertEquals(BayaanPlaybackController.DUCKED_PRIMARY_VOLUME, harness.engine.volume, 0.001f)
            assertEquals(
                0.45f * AmbientAudioMixer.DUCK_MULTIPLIER,
                harness.ambientBackend.lastVolume,
                0.001f,
            )

            // Transient focus loss pauses primary; FocusGained restores volume=1.0f BEFORE resume!
            harness.engine.operationLog.clear()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
            runCurrent()
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)

            harness.engine.operationLog.clear()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusGained)
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            val volIdx = harness.engine.operationLog.indexOf("setVolume:1.0")
            val resumeIdx = harness.engine.operationLog.indexOf("resume")
            assertTrue("Expected setVolume(1.0) BEFORE resume, log=${harness.engine.operationLog}", volIdx in 0 until resumeIdx)

            // StopAmbientSamplingIfPrimaryIdle when primary is paused stops playback in Rust & mixer while preserving selected sound (R1-MAJOR-3)
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            harness.controller.dispatchSuspending(AudioCommand.StopAmbientSamplingIfPrimaryIdle)
            runCurrent()
            assertFalse("Idle preview cleanup must stop ambient playback", harness.controller.uiState.value.ambient.isEnabled)
            assertEquals(
                "Idle preview cleanup must preserve user's selected ambient sound",
                AmbientSound.OCEAN,
                harness.controller.uiState.value.ambient.sound,
            )
            assertTrue(
                "Rust UnifiedAudioState must have zero enabled ambient tracks after idle preview stop",
                repo.audioUnifiedSnapshot().ambientMixer.tracks.none { it.enabled },
            )
        }
    }

    // @ai-start
    @Test
    fun stoppingWhileAnotherAppSpeaksDoesNotKeepTheNextRecitationQuiet() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo, ioDispatcher = StandardTestDispatcher(testScheduler))
            val queue = AudioCommand.LoadQueue(
                AudioSourceKind.MAIN,
                listOf(sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)),
            )
            harness.controller.dispatchSuspending(queue)
            runCurrent()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransientCanDuck)
            runCurrent()
            assertEquals(BayaanPlaybackController.DUCKED_PRIMARY_VOLUME, harness.engine.volume, 0.001f)

            harness.controller.dispatchSuspending(AudioCommand.Dismiss)
            harness.controller.dispatchSuspending(queue)
            runCurrent()
            assertEquals(1f, harness.engine.volume, 0.001f)
        }
    }
    // @ai-end

    @Test
    fun aSleepTimerThatEndsDuringACallKeepsTheRecitationSilentAfterIt() = runTest {
        // Once counted by the running timer, once only when the call ends: the phone slept meanwhile.
        for (isCountedDuringTheCall in listOf(true, false)) {
            TestBayaanRepository().use { repo ->
                var nowMs = 1_000_000L
                val harness = createControllerHarness(repo = repo, clockMs = { nowMs })
                val state = { harness.controller.uiState.value }
                harness.controller.dispatchSuspending(
                    AudioCommand.LoadQueue(
                        AudioSourceKind.MAIN,
                        listOf(sampleSurahTrack(surah = 36, source = AudioSourceKind.MAIN)),
                    ),
                )
                // A sound of its own, which the call pauses by itself.
                harness.controller.dispatchSuspending(AudioCommand.SetAmbientPauseWithMain(false))
                harness.controller.dispatchSuspending(
                    AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.4f),
                )
                harness.controller.dispatchSuspending(AudioCommand.SetSleepTimer(durationMs = 60_000L))
                runCurrent()

                // A shorter call than the timer: both return.
                harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
                runCurrent()
                assertEquals(PlaybackStatus.PAUSED, state().status)
                nowMs += 10_000L
                harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusGained)
                runCurrent()
                assertEquals(PlaybackStatus.PLAYING, state().status)
                assertTrue(state().ambient.isAudible)

                harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
                runCurrent()
                nowMs += 60_000L
                if (isCountedDuringTheCall) {
                    advanceTimeBy(1_001L)
                    runCurrent()
                    assertFalse(state().sleepTimer.isActive)
                }
                harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusGained)
                runCurrent()
                assertFalse(state().sleepTimer.isActive)
                assertEquals("counted during the call: $isCountedDuringTheCall", PlaybackStatus.PAUSED, state().status)
                assertFalse(state().ambient.isAudible)
            }
        }
    }
}
