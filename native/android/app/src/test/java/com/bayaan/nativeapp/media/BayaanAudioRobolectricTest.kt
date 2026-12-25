package com.bayaan.nativeapp.media

import android.app.Application
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Looper
import androidx.media3.session.MediaLibraryService
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.LayoutDirection
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AndroidAudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.player.PlayerFormat
import com.bayaan.nativeapp.ui.player.PlayerScrubber
import com.bayaan.nativeapp.ui.player.PlayerTransportControls
import com.bayaan.nativeapp.ui.player.formatDigits
import com.bayaan.nativeapp.ui.player.sheets.AmbientMixerSheet
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import java.io.File
import java.lang.reflect.Proxy
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config

/**
 * Robolectric 4.16.1 platform & UI behavior tests covering exact Android A4 invariants:
 * 1. Media3/ExoPlayer queue-end pause-before-seek ordering & reset callback suppression.
 * 2. ExoPlayer buffering `wantsToPlay` preservation (vs paused background cue).
 * 3. `AudioManager.ACTION_AUDIO_BECOMING_NOISY` broadcast on [BayaanMediaService] pausing Rust audio.
 * 4. Adhkar `COMMAND_SEEK_TO_NEXT` (Play-All vs single-dhikr) & Car Mode on real [BayaanForwardingPlayer].
 * 5. [AmbientMixerSheet] dismiss stopping preview sampling when primary audio is idle (and preserving when playing).
 * 6. Forced visual LTR transport controls & scrubber direction inside Arabic RTL (`LanguageCode.AR`).
 */
@OptIn(ExperimentalCoroutinesApi::class)
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanAudioRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    // ── 1. Media3 / ExoPlayer Queue-End Pause-Before-Seek Invariant ──────────

    @Test
    fun exoPlayerPrimaryEnginePauseBeforeSeekAndSuppressesResetCallbackOnQueueEnd() = runTest {
        TestBayaanRepository().use { repo ->
            val exoHarness = ProxyExoPlayerHarness()
            val primaryEngine = ExoPlayerPrimaryEngine(exoPlayer = exoHarness.proxy)
            val lockScreen = NoOpLockScreenSink
            val ambientMixer = AmbientAudioMixer(
                backend = NoOpAmbientBackend,
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = primaryEngine,
                lockScreenSink = lockScreen,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = NoOpAudioFocusCoordinator(),
            )

            val track = sampleSurahTrack(1)
            controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track), startIndex = 0, autoPlay = true),
            )
            exoHarness.durationMs = 45_000L
            exoHarness.emitPlaybackState(Player.STATE_READY)
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)

            // Queue end: emit STATE_ENDED on ExoPlayer -> Rust transitions to ENDED ->
            // controller calls primaryEngine.pauseAndResetToStart() -> pause() MUST precede seekTo(0L)!
            exoHarness.callLog.clear()
            exoHarness.emitPlaybackState(Player.STATE_ENDED)
            runCurrent()

            val pauseIndex = exoHarness.callLog.indexOf("pause")
            val seekZeroIndex = exoHarness.callLog.indexOf("seekTo:0")
            assertTrue(
                "Expected pause() strictly BEFORE seekTo(0L) on queue end, log=${exoHarness.callLog}",
                pauseIndex >= 0 && seekZeroIndex > pauseIndex,
            )
            assertFalse("wantsToPlay must be false after queue end", primaryEngine.wantsToPlay)
            assertEquals(PlaybackStatus.ENDED, controller.uiState.value.status)

            // Transient STATE_READY + onPlayWhenReadyChanged(false) emitted by ExoPlayer during seekTo(0L)
            // MUST be suppressed so ENDED is never overwritten with PAUSED or PLAYING!
            exoHarness.emitPlaybackState(Player.STATE_READY)
            exoHarness.emitPlayWhenReady(false)
            runCurrent()
            assertEquals(PlaybackStatus.ENDED, controller.uiState.value.status)

            primaryEngine.release()
        }
    }

    // ── 2. ExoPlayer Buffering `wantsToPlay` Preservation ────────────────────

    @Test
    fun exoPlayerPrimaryEnginePreservesWantsToPlayAcrossBufferingAndSuppressesPausedCueBuffering() {
        val exoHarness = ProxyExoPlayerHarness()
        val primaryEngine = ExoPlayerPrimaryEngine(exoPlayer = exoHarness.proxy)

        val bufferingEvents = mutableListOf<Boolean>()
        var readyCount = 0
        primaryEngine.setListener(
            object : PrimaryPlaybackEngine.Listener {
                override fun onTrackReady(durationMs: Long) {
                    readyCount++
                }

                override fun onBufferingChanged(buffering: Boolean) {
                    bufferingEvents += buffering
                }
            },
        )

        // Case A: autoPlay = true -> wantsToPlay == true across STATE_BUFFERING stalls
        primaryEngine.loadAndPlay(sampleSurahTrack(1), startPositionMs = 0L, autoPlay = true)
        assertTrue(primaryEngine.wantsToPlay)

        exoHarness.emitPlaybackState(Player.STATE_BUFFERING)
        assertTrue("wantsToPlay must remain true while buffering", primaryEngine.wantsToPlay)
        assertEquals(listOf(true), bufferingEvents)

        exoHarness.durationMs = 42_000L
        exoHarness.emitPlaybackState(Player.STATE_READY)
        assertTrue(primaryEngine.wantsToPlay)
        assertEquals(listOf(true, false), bufferingEvents)
        assertEquals(1, readyCount)

        // Case B: cued paused (autoPlay = false) -> STATE_BUFFERING must NOT report buffering!
        bufferingEvents.clear()
        primaryEngine.loadAndPlay(sampleSurahTrack(2), startPositionMs = 0L, autoPlay = false)
        assertFalse(primaryEngine.wantsToPlay)

        exoHarness.emitPlaybackState(Player.STATE_BUFFERING)
        assertFalse(primaryEngine.wantsToPlay)
        assertTrue("Paused cue preparing in background must not emit buffering", bufferingEvents.isEmpty())

        primaryEngine.release()
    }

    // ── 2b. EOF END_GUARD_MS (500 ms) Guard vs Mid-Track External Pause ──────

    @Test
    fun exoPlayerPrimaryEngineEndGuardSuppressesFalseEofPauseAndAllowsMidTrackExternalPause() = runTest {
        TestBayaanRepository().use { repo ->
            val exoHarness = ProxyExoPlayerHarness()
            val primaryEngine = ExoPlayerPrimaryEngine(exoPlayer = exoHarness.proxy)
            val ambientMixer = AmbientAudioMixer(
                backend = RecordingAmbientBackend(),
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = primaryEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = NoOpAudioFocusCoordinator(),
            )

            try {
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(1)), autoPlay = true),
                )
                exoHarness.durationMs = 45_000L
                exoHarness.emitPlaybackState(Player.STATE_READY)
                runCurrent()
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertTrue(primaryEngine.wantsToPlay)

                // Inside 500 ms EOF END_GUARD_MS window (44_700 ms / 45_000 ms) -> spurious pause MUST be ignored!
                exoHarness.currentPositionMs = 44_700L
                exoHarness.emitPlayWhenReady(false)
                runCurrent()
                assertTrue("wantsToPlay must stay true inside END_GUARD_MS (300ms before EOF)", primaryEngine.wantsToPlay)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)

                // Exact END_GUARD_MS boundary (duration - 500 ms = 44_500 ms) -> still guarded!
                exoHarness.currentPositionMs = 45_000L - ExoPlayerPrimaryEngine.END_GUARD_MS
                exoHarness.emitPlayWhenReady(false)
                runCurrent()
                assertTrue("wantsToPlay must stay true at exact END_GUARD_MS boundary", primaryEngine.wantsToPlay)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)

                // Mid-track position (20_000 ms, outside 500 ms guard) -> genuine external pause MUST pause Rust!
                exoHarness.currentPositionMs = 20_000L
                exoHarness.emitPlayWhenReady(false)
                runCurrent()
                assertFalse("Mid-track external pause must clear wantsToPlay", primaryEngine.wantsToPlay)
                assertEquals(
                    "Mid-track external pause outside END_GUARD_MS must transition Rust to PAUSED",
                    PlaybackStatus.PAUSED,
                    controller.uiState.value.status,
                )

                // Resume and reach STATE_ENDED -> onPlayWhenReadyChanged(false) while STATE_ENDED must not clobber ENDED
                controller.dispatchSuspending(AudioCommand.Play)
                runCurrent()
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                exoHarness.currentPositionMs = 45_000L
                exoHarness.emitPlaybackState(Player.STATE_ENDED)
                exoHarness.emitPlayWhenReady(false)
                runCurrent()
                assertEquals(PlaybackStatus.ENDED, controller.uiState.value.status)
            } finally {
                primaryEngine.release()
            }
        }
    }

    // ── 3. ACTION_AUDIO_BECOMING_NOISY on BayaanMediaService (Real AudioFocusCoordinator) ─

    @Test
    fun mediaServiceBecomingNoisyBroadcastPausesActivePlaybackViaRust() = runTest {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val shadowAudioManager = Shadows.shadowOf(audioManager)
        shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)

        val previousRepo = BayaanAudioRuntime.repository
        val previousController = BayaanAudioRuntime.controller
        val previousFocus = BayaanAudioRuntime.audioFocusCoordinator

        TestBayaanRepository().use { repo ->
            val focusCoordinator = AndroidAudioFocusCoordinator(context)
            val ambientBackend = RecordingAmbientBackend()
            val ambientMixer = AmbientAudioMixer(
                backend = ambientBackend,
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = NoOpPrimaryPlaybackEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = focusCoordinator,
            )
            BayaanAudioRuntime.configure(
                repository = repo,
                controller = controller,
                audioFocusCoordinator = focusCoordinator,
            )

            val serviceController = Robolectric.buildService(BayaanMediaService::class.java).create()
            try {
                // Verify BayaanMediaService registered an ACTION_AUDIO_BECOMING_NOISY receiver
                val registeredReceivers = Shadows.shadowOf(context as Application).registeredReceivers
                val noisyRegistered = registeredReceivers.any { wrapper ->
                    wrapper.intentFilter.hasAction(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
                }
                assertTrue(
                    "BayaanMediaService must register ACTION_AUDIO_BECOMING_NOISY BroadcastReceiver",
                    noisyRegistered,
                )

                // Start playing Quran audio AND standalone ambient (pauseWithMain = false)
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(1)), autoPlay = true),
                )
                controller.dispatchSuspending(AudioCommand.SetAmbientPauseWithMain(false))
                controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.45f))
                runCurrent()
                assertTrue(controller.uiState.value.isActivelyPlaying || controller.uiState.value.isLoadingTrack)
                assertTrue(focusCoordinator.hasAudioFocus.value)
                assertEquals(
                    AudioManager.AUDIOFOCUS_GAIN,
                    shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest?.focusGain,
                )
                assertTrue(controller.uiState.value.ambient.isAudible)

                // Broadcast headphones unplugged (ACTION_AUDIO_BECOMING_NOISY) through real BayaanMediaService
                // receiver -> real AndroidAudioFocusCoordinator -> real BayaanPlaybackController -> Rust!
                context.sendBroadcast(Intent(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
                Shadows.shadowOf(Looper.getMainLooper()).idle()
                runCurrent()

                assertEquals(
                    "ACTION_AUDIO_BECOMING_NOISY must pause active playback via Rust UnifiedAudioState",
                    PlaybackStatus.PAUSED,
                    controller.uiState.value.status,
                )
                assertFalse(
                    "ACTION_AUDIO_BECOMING_NOISY must pause standalone ambient too (R1-MINOR-3)",
                    controller.uiState.value.ambient.isAudible,
                )
                assertFalse(controller.uiState.value.ambient.isEnabled)
                assertEquals(
                    "Becoming-noisy pause must preserve user's selected ambient sound",
                    AmbientSound.RAIN,
                    controller.uiState.value.ambient.sound,
                )
                assertTrue(
                    "Rust UnifiedAudioState must have zero enabled ambient tracks after becoming-noisy pause",
                    repo.audioUnifiedSnapshot().ambientMixer.tracks.none { it.enabled },
                )
                assertTrue(ambientBackend.pauseCount + ambientBackend.stopCount >= 1)
            } finally {
                serviceController.destroy()
                focusCoordinator.abandonFocus()
                BayaanAudioRuntime.repository = previousRepo
                BayaanAudioRuntime.controller = previousController
                BayaanAudioRuntime.audioFocusCoordinator = previousFocus
            }
        }
    }

    // ── 3b. Real AndroidAudioFocusCoordinator + ShadowAudioManager Re-Acquisition (R1-MAJOR-1) ─

    @Test
    fun androidAudioFocusCoordinatorReacquiresFocusAfterPermanentLossAndResumesAfterTransientLoss() = runTest {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val shadowAudioManager = Shadows.shadowOf(audioManager)
        shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)

        TestBayaanRepository().use { repo ->
            val focusCoordinator = AndroidAudioFocusCoordinator(context)
            val exoHarness = ProxyExoPlayerHarness()
            val primaryEngine = ExoPlayerPrimaryEngine(exoPlayer = exoHarness.proxy)
            val ambientBackend = RecordingAmbientBackend()
            val ambientMixer = AmbientAudioMixer(
                backend = ambientBackend,
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = primaryEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = focusCoordinator,
            )

            try {
                // 1. Initial Play acquires AUDIOFOCUS_GAIN (USAGE_MEDIA / CONTENT_TYPE_SPEECH)
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(1)), autoPlay = true),
                )
                exoHarness.durationMs = 45_000L
                exoHarness.emitPlaybackState(Player.STATE_READY)
                runCurrent()

                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertEquals(AudioSessionMode.PLAYBACK, focusCoordinator.currentMode.value)
                assertTrue(focusCoordinator.hasAudioFocus.value)
                val firstRequest = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest
                assertNotNull("Expected initial AudioFocusRequest on ShadowAudioManager", firstRequest)
                assertEquals(AudioManager.AUDIOFOCUS_GAIN, firstRequest!!.focusGain)
                assertEquals(AudioAttributes.USAGE_MEDIA, firstRequest.audioAttributes.usage)
                assertEquals(AudioAttributes.CONTENT_TYPE_SPEECH, firstRequest.audioAttributes.contentType)

                // 2. Permanent AUDIOFOCUS_LOSS pauses playback & clears hasAudioFocus without stealing focus back
                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_LOSS)
                runCurrent()
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)
                assertFalse("hasAudioFocus must be false after AUDIOFOCUS_LOSS", focusCoordinator.hasAudioFocus.value)
                assertEquals(AudioSessionMode.PLAYBACK, focusCoordinator.currentMode.value)
                assertSame(
                    "Pausing after AUDIOFOCUS_LOSS must NOT re-request audio focus",
                    firstRequest,
                    shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest,
                )

                // 3. Subsequent Play MUST re-request a fresh AUDIOFOCUS_GAIN even though currentMode == PLAYBACK (R1-MAJOR-1)
                controller.dispatchSuspending(AudioCommand.Play)
                runCurrent()
                val secondRequest = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest
                assertNotNull(secondRequest)
                assertNotSame(
                    "Resuming after permanent AUDIOFOCUS_LOSS must submit a fresh AUDIOFOCUS_GAIN request",
                    firstRequest,
                    secondRequest,
                )
                assertEquals(AudioManager.AUDIOFOCUS_GAIN, secondRequest!!.focusGain)
                assertTrue("hasAudioFocus must be true after re-acquiring focus", focusCoordinator.hasAudioFocus.value)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)

                // 4. AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK ducks primary (0.20f) and ambient (0.40x)
                controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.50f))
                runCurrent()
                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)
                runCurrent()
                assertTrue(focusCoordinator.isDucked.value)
                assertEquals(BayaanPlaybackController.DUCKED_PRIMARY_VOLUME, exoHarness.volume, 0.001f)
                assertEquals(0.50f * AmbientAudioMixer.DUCK_MULTIPLIER, ambientBackend.lastVolume, 0.001f)

                // 5. AUDIOFOCUS_LOSS_TRANSIENT pauses playback; AUDIOFOCUS_GAIN restores 1.0f volume BEFORE resume
                exoHarness.callLog.clear()
                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
                runCurrent()
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)
                assertFalse(focusCoordinator.hasAudioFocus.value)

                exoHarness.callLog.clear()
                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_GAIN)
                runCurrent()
                assertTrue(focusCoordinator.hasAudioFocus.value)
                assertFalse(focusCoordinator.isDucked.value)
                assertEquals(1.0f, exoHarness.volume, 0.001f)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                val volIdx = exoHarness.callLog.indexOf("setVolume:1.0")
                val playIdx = exoHarness.callLog.indexOf("play")
                assertTrue(
                    "Expected setVolume(1.0) BEFORE play() on FocusGained, log=${exoHarness.callLog}",
                    volIdx >= 0 && playIdx > volIdx,
                )
            } finally {
                primaryEngine.release()
                focusCoordinator.abandonFocus()
            }
        }
    }

    // ── 3c. Delayed & Denied Audio Focus Gain (R2-MINOR-3) ────────────────────

    @Test
    fun delayedAudioFocusHoldsBackPrimaryMushafAndAmbientUntilFocusGainAndAbandonsOnCancel() = runTest {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val shadowAudioManager = Shadows.shadowOf(audioManager)

        TestBayaanRepository().use { repo ->
            val tsDb = File(tempFolder.newFolder("delayed_focus_ts"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(tsDb.absolutePath)
            val surah1Json = (1..7).joinToString(separator = ",", prefix = "[", postfix = "]") { ayah ->
                val start = (ayah - 1L) * 2_000L
                """{"ayah":$ayah,"timestamp_from":$start,"timestamp_to":${start + 2_000L}}"""
            }
            assertEquals(7, repo.timestampsCacheSurahJson("alafasy-hafs", 1, surah1Json, "r2"))

            val focusCoordinator = AndroidAudioFocusCoordinator(context)
            val exoHarness = ProxyExoPlayerHarness()
            val primaryEngine = ExoPlayerPrimaryEngine(exoPlayer = exoHarness.proxy)
            val ambientBackend = RecordingAmbientBackend()
            val ambientMixer = AmbientAudioMixer(
                backend = ambientBackend,
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = primaryEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = focusCoordinator,
            )

            try {
                // 1. Start Main during an active phone call (AUDIOFOCUS_REQUEST_DELAYED):
                //    ExoPlayer MUST be cued paused without calling play() until AUDIOFOCUS_GAIN fires.
                shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_DELAYED)
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(1)), autoPlay = true),
                )
                runCurrent()

                assertEquals(AudioSessionMode.PLAYBACK, focusCoordinator.currentMode.value)
                assertFalse("hasAudioFocus must be false while delayed", focusCoordinator.hasAudioFocus.value)
                assertTrue("isFocusDelayed must be true on AUDIOFOCUS_REQUEST_DELAYED", focusCoordinator.isFocusDelayed.value)
                val delayedMainReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest
                assertNotNull(delayedMainReq)
                assertTrue(delayedMainReq!!.acceptsDelayedFocusGain())
                assertNull("Delayed AudioFocusRequest must remain registered with OS", shadowAudioManager.lastAbandonedAudioFocusRequest)
                assertFalse("ExoPlayer playWhenReady must stay false while focus is delayed", exoHarness.playWhenReady)
                assertFalse("wantsToPlay must stay false while focus is delayed", primaryEngine.wantsToPlay)
                assertFalse("play() must never run while focus is delayed", "play" in exoHarness.callLog)
                assertFalse("setPlayWhenReady:true must never run while focus is delayed", "setPlayWhenReady:true" in exoHarness.callLog)
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)

                // Track finishing prepare (STATE_READY) during the phone call must keep playback paused.
                exoHarness.durationMs = 45_000L
                exoHarness.emitPlaybackState(Player.STATE_READY)
                runCurrent()
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)
                assertFalse(exoHarness.playWhenReady)
                assertTrue(focusCoordinator.isFocusDelayed.value)

                // Phone call ends -> OS delivers AUDIOFOCUS_GAIN -> volume restored BEFORE play() starts!
                exoHarness.callLog.clear()
                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_GAIN)
                runCurrent()

                assertFalse(focusCoordinator.isFocusDelayed.value)
                assertTrue(focusCoordinator.hasAudioFocus.value)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertTrue(primaryEngine.wantsToPlay)
                assertTrue(exoHarness.playWhenReady)
                val volIdx = exoHarness.callLog.indexOf("setVolume:1.0")
                val playIdx = exoHarness.callLog.indexOf("play")
                assertTrue(
                    "Expected setVolume(1.0) BEFORE play() when delayed focus resolves, log=${exoHarness.callLog}",
                    volIdx >= 0 && playIdx > volIdx,
                )

                // 2. Explicit user Pause while delayed focus is pending abandons the pending request
                //    so a later AUDIOFOCUS_GAIN does NOT unexpectedly auto-resume.
                controller.dispatchSuspending(AudioCommand.Stop)
                runCurrent()
                shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_DELAYED)
                exoHarness.callLog.clear()
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(2)), autoPlay = true),
                )
                runCurrent()
                val cancelledDelayedReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest!!
                assertTrue(focusCoordinator.isFocusDelayed.value)
                assertFalse(exoHarness.playWhenReady)

                controller.dispatchSuspending(AudioCommand.Pause)
                runCurrent()
                assertFalse("Explicit user Pause must clear delayed focus state", focusCoordinator.isFocusDelayed.value)
                assertEquals(AudioSessionMode.INACTIVE, focusCoordinator.currentMode.value)
                assertSame(
                    "Explicit user Pause must abandon pending delayed AudioFocusRequest",
                    cancelledDelayedReq,
                    shadowAudioManager.lastAbandonedAudioFocusRequest,
                )
                exoHarness.callLog.clear()
                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_GAIN)
                runCurrent()
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)
                assertFalse("Cancelled delayed focus must NOT auto-play on later FocusGained", exoHarness.playWhenReady)
                assertFalse("play" in exoHarness.callLog)

                // 3. Standalone Ambient during AUDIOFOCUS_REQUEST_DELAYED stays silent until AUDIOFOCUS_GAIN.
                controller.dispatchSuspending(AudioCommand.Stop)
                runCurrent()
                shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_DELAYED)
                controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.40f))
                runCurrent()
                assertTrue(focusCoordinator.isFocusDelayed.value)
                assertEquals(AmbientSound.RAIN, controller.uiState.value.ambient.sound)
                assertFalse("Ambient must NOT play audibly while focus is delayed", controller.uiState.value.ambient.isAudible)
                assertNull("Ambient backend must not load/play while focus is delayed", ambientBackend.lastLoadedUri)

                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_GAIN)
                runCurrent()
                assertTrue(focusCoordinator.hasAudioFocus.value)
                assertFalse(focusCoordinator.isFocusDelayed.value)
                assertTrue("Ambient must start cleanly once delayed focus is granted", controller.uiState.value.ambient.isAudible)
                assertEquals(AmbientSound.RAIN.assetUri, ambientBackend.lastLoadedUri)

                // 4. Cached Mushaf started during AUDIOFOCUS_REQUEST_DELAYED stays paused until AUDIOFOCUS_GAIN.
                controller.dispatchSuspending(AudioCommand.StopAllAmbient)
                runCurrent()
                shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_DELAYED)
                exoHarness.callLog.clear()
                controller.dispatchSuspending(
                    AudioCommand.StartMushafPlayback(
                        FfiMushafPlaybackRequest(
                            rewayatId = "alafasy-hafs",
                            reciterName = "Mishary Alafasy",
                            serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                            surah = 1u,
                            startAyah = 2u,
                            rangeStartSurah = null,
                            rangeStartAyah = null,
                            rangeEndSurah = null,
                            rangeEndAyah = null,
                            verseRepeat = 1u,
                            rangeRepeat = 1u,
                            rate = 1.0f,
                            reciterRewayahName = "Hafs A'n Assem",
                            mushafRewayah = RewayahId.HAFS.toFfi(),
                            reciterId = "alafasy",
                        ),
                    ),
                )
                runCurrent()
                assertTrue(focusCoordinator.isFocusDelayed.value)
                assertEquals(FfiAudioChannel.MUSHAF, controller.uiState.value.activeChannel)
                assertEquals(true, controller.uiState.value.mushafState?.paused)
                assertFalse(exoHarness.playWhenReady)
                assertFalse("play" in exoHarness.callLog)
                assertFalse("setPlayWhenReady:true" in exoHarness.callLog)

                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_GAIN)
                runCurrent()
                assertTrue(focusCoordinator.hasAudioFocus.value)
                assertFalse(focusCoordinator.isFocusDelayed.value)
                assertEquals(false, controller.uiState.value.mushafState?.paused)
                assertTrue(exoHarness.playWhenReady)

                // 5. Hard AUDIOFOCUS_REQUEST_FAILED holds ExoPlayer paused, retries cleanly on next
                //    user Play once focus is granted, and does NOT arm delayed auto-resume.
                controller.dispatchSuspending(AudioCommand.MushafStop)
                controller.dispatchSuspending(AudioCommand.ClearQueue(AudioSourceKind.MAIN))
                runCurrent()
                assertEquals(FfiAudioChannel.IDLE, controller.uiState.value.activeChannel)
                assertFalse(focusCoordinator.hasAudioFocus.value)
                shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_FAILED)
                exoHarness.callLog.clear()
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(1)), autoPlay = true),
                )
                runCurrent()
                assertFalse(focusCoordinator.hasAudioFocus.value)
                assertFalse(focusCoordinator.isFocusDelayed.value)
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)
                assertFalse(exoHarness.playWhenReady)

                // Subsequent user Play once OS grants focus acquires a fresh AudioFocusRequest and plays.
                val failedReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest
                shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
                controller.dispatchSuspending(AudioCommand.Play)
                runCurrent()
                assertNotSame(
                    "Play after hard focus denial must submit a fresh AudioFocusRequest",
                    failedReq,
                    shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest,
                )
                assertTrue(focusCoordinator.hasAudioFocus.value)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertTrue(exoHarness.playWhenReady)

                // Verify hard denial never arms delayed auto-resume on a stray AUDIOFOCUS_GAIN.
                controller.dispatchSuspending(AudioCommand.ClearQueue(AudioSourceKind.MAIN))
                runCurrent()
                assertEquals(FfiAudioChannel.IDLE, controller.uiState.value.activeChannel)
                assertFalse(focusCoordinator.hasAudioFocus.value)
                shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_FAILED)
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(1)), autoPlay = true),
                )
                runCurrent()
                assertFalse(focusCoordinator.hasAudioFocus.value)
                assertFalse(focusCoordinator.isFocusDelayed.value)
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)

                focusCoordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_GAIN)
                runCurrent()
                assertEquals(PlaybackStatus.PAUSED, controller.uiState.value.status)
                assertFalse("Hard focus denial must NOT arm delayed auto-resume", exoHarness.playWhenReady)
            } finally {
                primaryEngine.release()
                focusCoordinator.abandonFocus()
            }
        }
    }

    // ── 3d. Service Teardown Re-Bind & Cold-Start Pre-Bind Replay (R2-MINOR-2) ─

    @Test
    fun detachServiceBackendsClearsMediaControllerFutureAndAttachReplaysPreBindTrack() = runTest {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        Shadows.shadowOf(audioManager).setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)

        val previousRepo = BayaanAudioRuntime.repository
        val previousController = BayaanAudioRuntime.controller
        val previousFocus = BayaanAudioRuntime.audioFocusCoordinator

        TestBayaanRepository().use { repo ->
            val focusCoordinator = AndroidAudioFocusCoordinator(context)
            val ambientMixer = AmbientAudioMixer(
                backend = RecordingAmbientBackend(),
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            // Cold-start state: controller starts with NoOpPrimaryPlaybackEngine BEFORE service binds.
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = NoOpPrimaryPlaybackEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = focusCoordinator,
            )
            BayaanAudioRuntime.configure(
                repository = repo,
                controller = controller,
                audioFocusCoordinator = focusCoordinator,
            )

            try {
                // 1. Cold-start pre-bind race: dispatch LoadQueue + SeekTo + SetRate BEFORE attachServiceBackends!
                val track1 = sampleSurahTrack(1)
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track1), autoPlay = true),
                )
                controller.dispatchSuspending(AudioCommand.SeekTo(12_500L))
                controller.dispatchSuspending(AudioCommand.SetRate(1.25f))
                runCurrent()
                assertEquals(PlaybackStatus.LOADING, controller.uiState.value.status)

                // Now attach live ExoPlayer backend (simulating BayaanMediaService.onCreate() completing).
                val exoHarness1 = ProxyExoPlayerHarness()
                val primaryEngine1 = ExoPlayerPrimaryEngine(exoPlayer = exoHarness1.proxy)
                controller.attachServiceBackends(primaryEngine1, NoOpLockScreenSink)

                assertEquals("attachServiceBackends must replay in-flight pre-bind track onto ExoPlayer", track1.id, exoHarness1.lastMediaId)
                assertEquals(12_500L, exoHarness1.currentPositionMs)
                assertEquals(1.25f, exoHarness1.playbackParameters.speed, 0.001f)
                assertTrue("Pre-bind autoPlay track must start playing once service attaches", exoHarness1.playWhenReady)
                assertTrue(primaryEngine1.wantsToPlay)

                exoHarness1.durationMs = 45_000L
                exoHarness1.emitPlaybackState(Player.STATE_READY)
                runCurrent()
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)

                // 2. Real BayaanMediaService bind -> destroy (detachServiceBackends()) ->
                //    mediaControllerFuture MUST be cleared so next MainActivity.onCreate() rebinds cleanly!
                val serviceComponent = ComponentName(context, BayaanMediaService::class.java)
                val shadowApp = Shadows.shadowOf(context as Application)
                val serviceController1 = Robolectric.buildService(BayaanMediaService::class.java).create()
                val binder1 = serviceController1.get().onBind(Intent(MediaLibraryService.SERVICE_INTERFACE))
                assertNotNull("BayaanMediaService must expose MediaLibraryService IBinder", binder1)
                shadowApp.setComponentNameAndServiceForBindService(serviceComponent, binder1)

                controller.bindToMediaService(context)
                val firstFuture = controller.activeMediaControllerFutureForTest
                assertNotNull("bindToMediaService must create a MediaController future", firstFuture)

                // Idempotent while bind is active/in-flight
                controller.bindToMediaService(context)
                assertSame(firstFuture, controller.activeMediaControllerFutureForTest)

                // Destroy real BayaanMediaService -> invokes activeController?.detachServiceBackends()
                serviceController1.destroy()
                Shadows.shadowOf(Looper.getMainLooper()).idle()

                assertNull(
                    "detachServiceBackends must clear mediaControllerFuture on BayaanMediaService teardown",
                    controller.activeMediaControllerFutureForTest,
                )

                // Subsequent MainActivity.onCreate() calls bindToMediaService() -> creates a FRESH bind future!
                val serviceController2 = Robolectric.buildService(BayaanMediaService::class.java).create()
                try {
                    val binder2 = serviceController2.get().onBind(Intent(MediaLibraryService.SERVICE_INTERFACE))
                    shadowApp.setComponentNameAndServiceForBindService(serviceComponent, binder2)
                    controller.bindToMediaService(context)
                    val secondFuture = controller.activeMediaControllerFutureForTest
                    assertNotNull("Re-binding after service teardown must create a fresh MediaController future", secondFuture)
                    assertNotSame(
                        "Re-binding after service teardown must not return early with the stale future",
                        firstFuture,
                        secondFuture,
                    )
                } finally {
                    serviceController2.destroy()
                    Shadows.shadowOf(Looper.getMainLooper()).idle()
                }

                // 3. Paused-before-attach replays cued paused (NEVER auto-starts playback)
                controller.detachServiceBackends()
                controller.dispatchSuspending(AudioCommand.Pause)
                runCurrent()
                val exoHarness2 = ProxyExoPlayerHarness()
                val primaryEngine2 = ExoPlayerPrimaryEngine(exoPlayer = exoHarness2.proxy)
                controller.attachServiceBackends(primaryEngine2, NoOpLockScreenSink)

                assertEquals(track1.id, exoHarness2.lastMediaId)
                assertFalse("Paused track replayed on attach must stay paused", exoHarness2.playWhenReady)
                assertFalse(primaryEngine2.wantsToPlay)

                primaryEngine1.release()
                primaryEngine2.release()
            } finally {
                controller.detachServiceBackends()
                focusCoordinator.abandonFocus()
                BayaanAudioRuntime.repository = previousRepo
                BayaanAudioRuntime.controller = previousController
                BayaanAudioRuntime.audioFocusCoordinator = previousFocus
            }
        }
    }

    // ── 4. Adhkar COMMAND_SEEK_TO_NEXT on Real BayaanForwardingPlayer ────────

    @Test
    fun forwardingPlayerExposesAdhkarPlayAllNextSuppressesSingleDhikrAndCarModeSeek10s() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val realExo = ExoPlayer.Builder(context).build()
        val remoteCommands = mutableListOf<AudioCommand>()
        val forwarding = BayaanForwardingPlayer(
            player = realExo,
            onRemoteCommand = { remoteCommands += it },
        )

        try {
            val adhkarMeta = LockScreenMetadata(
                source = AudioSourceKind.ADHKAR,
                title = "Ayat al-Kursi",
                artist = "Hisnul Muslim",
                album = "Morning Adhkar",
                artworkUrl = null,
                durationMs = 20_000L,
                positionMs = 0L,
                isPlaying = true,
                playbackRate = 1.0f,
                canSkipNext = true,
                canSkipPrevious = false,
            )
            val caps = RemoteCapabilities(
                canPlay = true,
                canPause = true,
                canSeek = true,
                canSkipNext = true,
                canSkipPrevious = false,
                canStop = true,
            )

            // Play-All Adhkar (adhkarTrackControls != null): exposes COMMAND_SEEK_TO_NEXT & routes SkipNext
            forwarding.updateLockScreen(
                metadata = adhkarMeta,
                newCapabilities = caps,
                channel = FfiAudioChannel.ADHKAR,
                newAdhkarTrackControls = AdhkarTrackControls(previous = false, next = true),
                newCarMode = false,
            )
            assertTrue(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT))
            assertTrue(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM))
            assertTrue(forwarding.hasNextMediaItem())
            assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_PREVIOUS))
            assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_FORWARD))

            forwarding.seekToNext()
            assertEquals(listOf<AudioCommand>(AudioCommand.SkipNext), remoteCommands)

            // Single-dhikr Adhkar (adhkarTrackControls == null): hides COMMAND_SEEK_TO_NEXT and ignores seekToNext()
            remoteCommands.clear()
            forwarding.updateLockScreenContext(
                channel = FfiAudioChannel.ADHKAR,
                newAdhkarTrackControls = null,
                newCarMode = false,
            )
            assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT))
            assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM))
            assertFalse(forwarding.hasNextMediaItem())
            forwarding.seekToNext()
            assertTrue("Single-dhikr must ignore seekToNext()", remoteCommands.isEmpty())

            // Main channel exposes ±10s seek normally, suppresses ±10s when carMode = true
            forwarding.updateLockScreen(
                metadata = adhkarMeta.copy(source = AudioSourceKind.MAIN, title = "Al-Fatihah"),
                newCapabilities = caps,
                channel = FfiAudioChannel.MAIN,
                newAdhkarTrackControls = null,
                newCarMode = false,
            )
            assertEquals(10_000L, forwarding.seekBackIncrement)
            assertEquals(10_000L, forwarding.seekForwardIncrement)
            assertTrue(forwarding.isCommandAvailable(Player.COMMAND_SEEK_BACK))
            assertTrue(forwarding.isCommandAvailable(Player.COMMAND_SEEK_FORWARD))

            forwarding.updateLockScreenContext(
                channel = FfiAudioChannel.MAIN,
                newAdhkarTrackControls = null,
                newCarMode = true,
            )
            assertFalse("Car mode must suppress ±10s seek back", forwarding.isCommandAvailable(Player.COMMAND_SEEK_BACK))
            assertFalse("Car mode must suppress ±10s seek forward", forwarding.isCommandAvailable(Player.COMMAND_SEEK_FORWARD))
        } finally {
            realExo.release()
        }
    }

    // ── 5. AmbientMixerSheet Dismiss Over Real BayaanPlaybackController + AmbientAudioMixer ─

    @Test
    fun ambientMixerSheetDismissStopsPreviewWhenPrimaryIdleAndPreservesWhenPlaying() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        Shadows.shadowOf(audioManager).setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)

        TestBayaanRepository(ioDispatcher = Dispatchers.Unconfined).use { repo ->
            val exoHarness = ProxyExoPlayerHarness()
            val primaryEngine = ExoPlayerPrimaryEngine(exoPlayer = exoHarness.proxy)
            val ambientBackend = RecordingAmbientBackend()
            val controllerScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
            val ambientMixer = AmbientAudioMixer(
                backend = ambientBackend,
                scope = controllerScope,
                fadeDurationMs = 0L,
            )
            val focusCoordinator = AndroidAudioFocusCoordinator(context)
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = primaryEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = controllerScope,
                ownsScope = true,
                audioFocusCoordinator = focusCoordinator,
                pollIntervalMs = 60_000L,
            )

            try {
                // Switch Rain -> Ocean through real controller -> Rust UnifiedAudioState must hold strictly 1 enabled track!
                controller.dispatch(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.40f))
                controller.dispatch(AudioCommand.SetAmbient(AmbientSound.OCEAN, enabled = true, volume = 0.45f))
                Shadows.shadowOf(Looper.getMainLooper()).idle()

                assertTrue(controller.uiState.value.ambient.isEnabled)
                assertEquals(AmbientSound.OCEAN, controller.uiState.value.ambient.sound)
                assertEquals(AmbientSound.OCEAN.assetUri, ambientBackend.lastLoadedUri)
                assertEquals(
                    "Rain -> Ocean switch through real BayaanPlaybackController must leave strictly 1 Rust track enabled",
                    listOf(FfiAmbientSoundId.OCEAN),
                    repo.nativeEngine.audioUnifiedSnapshot().ambientMixer.tracks
                        .filter { it.enabled }
                        .map { it.soundId },
                )

                var showSheet by mutableStateOf(true)
                val actions = controller.createActions()

                composeRule.setContent {
                    val uiState by controller.uiState.collectAsState()
                    BayaanTheme {
                        if (showSheet) {
                            AmbientMixerSheet(
                                ambient = uiState.ambient,
                                isPrimaryActive = uiState.isActivelyPlaying || uiState.isLoadingTrack,
                                actions = actions,
                                onDismiss = { showSheet = false },
                            )
                        }
                    }
                }
                composeRule.waitForIdle()
                assertTrue(controller.uiState.value.ambient.isEnabled)

                // Dismiss sheet while primary is IDLE -> real BayaanPlaybackController + AmbientAudioMixer
                // MUST stop ambient preview hardware & Rust enabled tracks WHILE PRESERVING Ocean selection (R1-MAJOR-3)!
                val stopsBeforeDismiss = ambientBackend.stopCount
                showSheet = false
                composeRule.waitForIdle()
                Shadows.shadowOf(Looper.getMainLooper()).idle()

                assertFalse(
                    "Ambient preview must stop when AmbientMixerSheet dismisses while primary audio is idle",
                    controller.uiState.value.ambient.isEnabled,
                )
                assertFalse(controller.uiState.value.ambient.isAudible)
                assertEquals(
                    "Dismissing preview while idle must preserve user's selected ambient sound",
                    AmbientSound.OCEAN,
                    controller.uiState.value.ambient.sound,
                )
                assertTrue("Ambient backend hardware must stop on idle dismiss", ambientBackend.stopCount > stopsBeforeDismiss)
                assertTrue(
                    "Rust UnifiedAudioState must have zero enabled ambient tracks after idle dismiss",
                    repo.nativeEngine.audioUnifiedSnapshot().ambientMixer.tracks.none { it.enabled },
                )

                // Re-open with primary PLAYING & Rain active -> dismissing MUST keep Rain playing!
                controller.dispatch(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(sampleSurahTrack(1)), autoPlay = true),
                )
                exoHarness.durationMs = 45_000L
                exoHarness.emitPlaybackState(Player.STATE_READY)
                controller.dispatch(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.40f))
                Shadows.shadowOf(Looper.getMainLooper()).idle()
                assertTrue(controller.uiState.value.isActivelyPlaying)
                assertTrue(controller.uiState.value.ambient.isAudible)

                showSheet = true
                composeRule.waitForIdle()

                showSheet = false
                composeRule.waitForIdle()
                Shadows.shadowOf(Looper.getMainLooper()).idle()

                assertTrue(
                    "Active ambient must remain enabled alongside active recitation when sheet dismisses",
                    controller.uiState.value.ambient.isEnabled,
                )
                assertTrue(controller.uiState.value.ambient.isAudible)
                assertEquals(AmbientSound.RAIN, controller.uiState.value.ambient.sound)
                assertEquals(
                    listOf(FfiAmbientSoundId.RAIN),
                    repo.nativeEngine.audioUnifiedSnapshot().ambientMixer.tracks
                        .filter { it.enabled }
                        .map { it.soundId },
                )
            } finally {
                controller.release()
                primaryEngine.release()
                focusCoordinator.abandonFocus()
            }
        }
    }

    // ── 6. LTR Transport & Scrubber Direction Inside Arabic RTL ──────────────

    @Test
    fun transportControlsAndScrubberStayPhysicallyLtrInsideArabicRtl() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("rtl_transport"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.AR,
            )
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val strings = i18n.strings.value
            val uiState = PlayerUiState(
                activeSource = AudioSourceKind.MAIN,
                status = PlaybackStatus.PLAYING,
                currentTrack = sampleSurahTrack(1, durationMs = 180_000L),
                positionMs = 45_000L,
                durationMs = 180_000L,
                capabilities = RemoteCapabilities(
                    canPlay = true,
                    canPause = true,
                    canSeek = true,
                    canSkipNext = true,
                    canSkipPrevious = true,
                    canStop = true,
                ),
            )
            var capturedRootDir: LayoutDirection? = null

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(
                            readingTheme = theme,
                            language = LanguageCode.AR,
                            themeCatalog = session.repository.getReadingThemeCatalog(),
                        ) {
                            capturedRootDir = LocalLayoutDirection.current
                            androidx.compose.foundation.layout.Column {
                                PlayerScrubber(
                                    positionMs = { 45_000L },
                                    durationMs = 180_000L,
                                    onSeekTo = {},
                                    numbering = NumberingSystem.ARAB,
                                )
                                PlayerTransportControls(
                                    state = uiState,
                                    actions = PlayerActions(),
                                    numbering = NumberingSystem.ARAB,
                                )
                            }
                        }
                    }
                }
            }
            composeRule.waitForIdle()

            // Outer Arabic app shell is strictly RTL
            assertEquals(LayoutDirection.Rtl, capturedRootDir)

            // Scrubber clocks stay physically LTR: elapsed ("٠:٤٥") strictly left of remaining ("- ٢:١٥")
            val elapsedText = PlayerFormat.clock(45_000L, NumberingSystem.ARAB)
            val remainingText = PlayerFormat.remaining(45_000L, 180_000L, NumberingSystem.ARAB)
            assertEquals("٠:٤٥", elapsedText)
            assertEquals("- ٢:١٥", remainingText)
            val elapsedBounds = composeRule.onNodeWithText(elapsedText).getUnclippedBoundsInRoot()
            val remainingBounds = composeRule.onNodeWithText(remainingText).getUnclippedBoundsInRoot()
            assertTrue(
                "Elapsed clock (${elapsedBounds.left}) must remain physically LEFT of remaining (${remainingBounds.left}) in Arabic RTL",
                elapsedBounds.left < remainingBounds.left,
            )

            // Transport 5-button row stays physically LTR: [-15s] < [Prev] < [Pause] < [Next] < [+15s]
            val digits15 = NumberingSystem.ARAB.formatDigits(15)
            val back15Desc = strings.format(
                "player:a11y.skipBack",
                mapOf("seconds" to digits15),
                fallback = "Back $digits15 seconds",
            )
            val prevDesc = strings.get("player:a11y.previous", fallback = "Previous")
            val pauseDesc = strings.get("common:actions.pause", fallback = "Pause")
            val nextDesc = strings.get("player:a11y.next", fallback = "Next")
            val fwd15Desc = strings.format(
                "player:a11y.skipForward",
                mapOf("seconds" to digits15),
                fallback = "Forward $digits15 seconds",
            )

            val xBack15 = composeRule.onNodeWithContentDescription(back15Desc).getUnclippedBoundsInRoot().left
            val xPrev = composeRule.onNodeWithContentDescription(prevDesc).getUnclippedBoundsInRoot().left
            val xPause = composeRule.onNodeWithContentDescription(pauseDesc).getUnclippedBoundsInRoot().left
            val xNext = composeRule.onNodeWithContentDescription(nextDesc).getUnclippedBoundsInRoot().left
            val xFwd15 = composeRule.onNodeWithContentDescription(fwd15Desc).getUnclippedBoundsInRoot().left

            assertTrue(
                "Transport controls must stay strictly LTR inside Arabic RTL: " +
                    "back15=$xBack15, prev=$xPrev, pause=$xPause, next=$xNext, fwd15=$xFwd15",
                xBack15 < xPrev && xPrev < xPause && xPause < xNext && xNext < xFwd15,
            )
        }
    }

    // ── Test Doubles ──────────────────────────────────────────────────────────

    private fun sampleSurahTrack(
        surah: Int,
        durationMs: Long = 45_000L,
    ): AudioTrack = AudioTrack(
        id = "main-surah-$surah",
        source = AudioSourceKind.MAIN,
        title = "Surah $surah",
        subtitle = "Hafs 'an 'Asim",
        artist = "Mishary Rashid Alafasy",
        url = "https://cdn.bayaan.app/audio/alafasy/${surah.toString().padStart(3, '0')}.mp3",
        durationMs = durationMs,
        surah = surah,
        ayah = 1,
        reciterId = "alafasy",
        rewayahId = "alafasy-hafs",
    )

    private class RecordingAmbientBackend : AmbientAudioBackend {
        var lastLoadedUri: String? = null
        var lastVolume: Float = 0f
        var pauseCount: Int = 0
        var resumeCount: Int = 0
        var stopCount: Int = 0

        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) {
            lastLoadedUri = uri
            lastVolume = initialVolume
        }

        override fun setVolume(volume: Float) {
            lastVolume = volume
        }

        override fun pause() {
            pauseCount++
        }

        override fun resume() {
            resumeCount++
        }

        override fun stop() {
            stopCount++
        }

        override fun release() = Unit
    }

    private object NoOpAmbientBackend : AmbientAudioBackend {
        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) = Unit
        override fun setVolume(volume: Float) = Unit
        override fun pause() = Unit
        override fun resume() = Unit
        override fun stop() = Unit
        override fun release() = Unit
    }

    /**
     * Deterministic dynamic-proxy [ExoPlayer] capturing exact call order (`pause` vs `seekTo`)
     * and dispatching [Player.Listener] callbacks into the real production [ExoPlayerPrimaryEngine].
     */
    private class ProxyExoPlayerHarness {
        private val listeners = CopyOnWriteArrayList<Player.Listener>()
        val callLog = mutableListOf<String>()

        var playbackState: Int = Player.STATE_IDLE
        var playWhenReady: Boolean = false
        var currentPositionMs: Long = 0L
        var durationMs: Long = 0L
        var volume: Float = 1.0f
        var playbackParameters: PlaybackParameters = PlaybackParameters.DEFAULT
        var lastMediaId: String? = null

        val proxy: ExoPlayer = Proxy.newProxyInstance(
            ExoPlayer::class.java.classLoader,
            arrayOf(ExoPlayer::class.java),
        ) { _, method, args ->
            when (method.name) {
                "addListener" -> {
                    (args?.firstOrNull() as? Player.Listener)?.let(listeners::add)
                    Unit
                }
                "removeListener" -> {
                    (args?.firstOrNull() as? Player.Listener)?.let(listeners::remove)
                    Unit
                }
                "setMediaItem" -> {
                    callLog += "setMediaItem"
                    (args?.firstOrNull() as? MediaItem)?.let { lastMediaId = it.mediaId }
                    if (args != null && args.size >= 2 && args[1] is Long) {
                        currentPositionMs = args[1] as Long
                    }
                    Unit
                }
                "prepare" -> {
                    callLog += "prepare"
                    Unit
                }
                "setPlayWhenReady" -> {
                    val value = args?.firstOrNull() as? Boolean ?: false
                    playWhenReady = value
                    callLog += "setPlayWhenReady:$value"
                    Unit
                }
                "getPlayWhenReady" -> playWhenReady
                "play" -> {
                    playWhenReady = true
                    callLog += "play"
                    Unit
                }
                "pause" -> {
                    playWhenReady = false
                    callLog += "pause"
                    Unit
                }
                "seekTo" -> {
                    val pos = args?.lastOrNull() as? Long ?: 0L
                    currentPositionMs = pos
                    callLog += "seekTo:$pos"
                    Unit
                }
                "stop" -> {
                    playWhenReady = false
                    playbackState = Player.STATE_IDLE
                    callLog += "stop"
                    Unit
                }
                "clearMediaItems" -> {
                    callLog += "clearMediaItems"
                    Unit
                }
                "setPlaybackSpeed" -> {
                    val speed = args?.firstOrNull() as? Float ?: 1.0f
                    playbackParameters = PlaybackParameters(speed)
                    callLog += "setPlaybackSpeed:$speed"
                    Unit
                }
                "getPlaybackParameters" -> playbackParameters
                "setVolume" -> {
                    volume = args?.firstOrNull() as? Float ?: 1.0f
                    callLog += "setVolume:$volume"
                    Unit
                }
                "getVolume" -> volume
                "getPlaybackState" -> playbackState
                "getCurrentPosition" -> currentPositionMs
                "getDuration" -> durationMs
                "isPlaying" -> playbackState == Player.STATE_READY && playWhenReady
                "release" -> {
                    callLog += "release"
                    Unit
                }
                "hashCode" -> System.identityHashCode(this)
                "equals" -> false
                "toString" -> "ProxyExoPlayerHarness"
                else -> when (method.returnType) {
                    java.lang.Boolean.TYPE -> false
                    java.lang.Integer.TYPE -> 0
                    java.lang.Long.TYPE -> 0L
                    java.lang.Float.TYPE -> 0f
                    java.lang.Double.TYPE -> 0.0
                    else -> null
                }
            }
        } as ExoPlayer

        fun emitPlaybackState(state: Int) {
            playbackState = state
            listeners.forEach { it.onPlaybackStateChanged(state) }
        }

        fun emitPlayWhenReady(playWhenReady: Boolean, reason: Int = Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST) {
            this.playWhenReady = playWhenReady
            listeners.forEach { it.onPlayWhenReadyChanged(playWhenReady, reason) }
        }
    }
}
