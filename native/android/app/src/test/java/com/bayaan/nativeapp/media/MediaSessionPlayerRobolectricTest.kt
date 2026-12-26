// @ai-generated
package com.bayaan.nativeapp.media

import android.app.Application
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi
import androidx.media3.common.util.Util
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.MediaSession
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.nativeapp.core.AndroidAudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.media.car.CarArtworkForwardingPlayer
import java.time.Duration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowSystemClock

/** What the media session and its controllers (notification, headset, car) see of the player. */
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class MediaSessionPlayerRobolectricTest {

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val commands = mutableListOf<AudioCommand>()
    private lateinit var exo: ExoPlayer
    private lateinit var forwarding: BayaanForwardingPlayer
    private lateinit var sessionPlayer: CarArtworkForwardingPlayer

    @Before
    fun setUp() {
        exo = ExoPlayer.Builder(context).build()
        forwarding = BayaanForwardingPlayer(player = exo, onRemoteCommand = { commands += it })
        sessionPlayer = CarArtworkForwardingPlayer(
            player = forwarding,
            isCarModeActive = { false },
            nowPlayingArtworkProvider = { null as FfiCarArtwork? },
        )
    }

    @After
    fun tearDown() {
        exo.release()
    }

    @Test
    fun playerEventsReachTheSessionThroughBothWrappers() {
        val events = mutableListOf<String>()
        sessionPlayer.addListener(
            object : Player.Listener {
                override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                    events += "playWhenReady=$playWhenReady"
                }

                override fun onPlaybackStateChanged(playbackState: Int) {
                    events += "state=$playbackState"
                }

                override fun onTimelineChanged(timeline: Timeline, reason: Int) {
                    events += "windows=${timeline.windowCount}"
                }
            },
        )

        exo.setMediaItem(queueItem("a"))
        exo.playWhenReady = true
        exo.prepare()

        assertTrue("events=$events", "windows=1" in events)
        assertTrue("events=$events", "playWhenReady=true" in events)
        assertTrue("events=$events", "state=${Player.STATE_BUFFERING}" in events)
    }

    @Test
    fun idlePlayerOffersOnlyPlaySoThatPlaybackCanBeResumed() {
        assertTrue(forwarding.isCommandAvailable(Player.COMMAND_PLAY_PAUSE))
        assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT))
        assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_PREVIOUS))
        assertFalse(forwarding.isCommandAvailable(Player.COMMAND_STOP))

        for (channel in listOf(FfiAudioChannel.WORD, FfiAudioChannel.MIC_ACTIVE)) {
            assertEquals(
                emptySet<Int>(),
                RemoteCapabilitiesMapper.resolveTransportCommandIds(RemoteCapabilities(), channel),
            )
        }
    }

    @Test
    fun adhkarPlayAllKeepsNextAndPreviousWhileACarIsConnected() {
        showLockScreen(
            source = AudioSourceKind.ADHKAR,
            capabilities = CAPABILITIES.copy(canSkipNext = true, canSkipPrevious = false),
            carMode = true,
        )
        assertTrue(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT))
        assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_PREVIOUS))
        forwarding.seekToNext()
        assertEquals(listOf<AudioCommand>(AudioCommand.SkipNext), commands)

        // A single dhikr has nothing to skip to.
        showLockScreen(
            source = AudioSourceKind.ADHKAR,
            capabilities = CAPABILITIES.copy(canSkipNext = false, canSkipPrevious = false),
            carMode = true,
        )
        assertFalse(forwarding.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT))
    }

    /** Media3 rewinds an ended track before every Play from the notification, the lock screen or a headset. */
    @Test
    fun playFromOutsideDoesNotRewindVerseAudioThatHasEnded() {
        exo.prepare()
        assertEquals("a player without tracks is at its end", Player.STATE_ENDED, sessionPlayer.playbackState)

        showLockScreen(source = AudioSourceKind.MUSHAF)
        Util.handlePlayButtonAction(sessionPlayer)
        assertEquals(listOf<AudioCommand>(AudioCommand.Play), commands)

        commands.clear()
        showLockScreen(source = AudioSourceKind.MAIN)
        Util.handlePlayButtonAction(sessionPlayer)
        assertEquals(listOf(AudioCommand.SeekTo(0L), AudioCommand.Play), commands)
    }

    @Test
    fun repeatRequestsGoToTheAppAndItsModeIsReported() {
        val reported = mutableListOf<Int>()
        sessionPlayer.addListener(
            object : Player.Listener {
                override fun onRepeatModeChanged(repeatMode: Int) {
                    reported += repeatMode
                }
            },
        )

        sessionPlayer.repeatMode = Player.REPEAT_MODE_ONE
        sessionPlayer.shuffleModeEnabled = true

        assertEquals(listOf<AudioCommand>(AudioCommand.SetRepeatMode(RepeatMode.ONE)), commands)
        assertEquals(Player.REPEAT_MODE_OFF, exo.repeatMode)
        assertFalse(exo.shuffleModeEnabled)

        forwarding.updateRepeatMode(RepeatMode.ONE)
        assertEquals(Player.REPEAT_MODE_ONE, sessionPlayer.repeatMode)
        assertEquals(listOf(Player.REPEAT_MODE_ONE), reported)
        assertEquals(Player.REPEAT_MODE_OFF, exo.repeatMode)
    }

    @Test
    fun verseAudioHasNoAlbumButASurahDoes() {
        val verse = RemoteCapabilitiesMapper.toMediaMetadata(lockScreen(AudioSourceKind.MUSHAF))
        assertNull(verse.albumTitle)
        assertNull(verse.subtitle)

        val surah = RemoteCapabilitiesMapper.toMediaMetadata(lockScreen(AudioSourceKind.MAIN))
        assertEquals("album", surah.albumTitle)
        assertEquals("album", surah.subtitle)
    }

    @Test
    fun sessionShowsTheQueueAndJumpsInIt() {
        val items = listOf("a", "b", "c").map(::queueItem)
        exo.setMediaItem(items[1])
        showLockScreen(source = AudioSourceKind.MAIN)
        forwarding.updateQueue(items, 1)

        assertEquals(3, sessionPlayer.mediaItemCount)
        assertEquals(1, sessionPlayer.currentMediaItemIndex)
        assertEquals(1, sessionPlayer.currentPeriodIndex)
        assertEquals(2, sessionPlayer.nextMediaItemIndex)
        assertEquals(0, sessionPlayer.previousMediaItemIndex)
        assertEquals("c", sessionPlayer.getMediaItemAt(2).mediaId)

        sessionPlayer.seekToDefaultPosition(2)
        sessionPlayer.seekTo(1, 5_000L)
        sessionPlayer.seekToDefaultPosition(9)
        assertEquals(
            listOf(AudioCommand.SelectQueueIndex(2), AudioCommand.SeekTo(5_000L)),
            commands,
        )

        // The index follows the loaded surah before the app confirms it.
        exo.setMediaItem(items[2])
        assertEquals(2, sessionPlayer.currentMediaItemIndex)
        assertEquals(1, exo.mediaItemCount)

        // Verse audio and an unloaded player show no queue.
        showLockScreen(source = AudioSourceKind.MUSHAF)
        assertEquals(1, sessionPlayer.mediaItemCount)
        showLockScreen(source = AudioSourceKind.MAIN)
        assertEquals(3, sessionPlayer.mediaItemCount)
        exo.clearMediaItems()
        assertTrue(sessionPlayer.currentTimeline.isEmpty)
    }

    @Test
    fun aControllerOnTheSessionSeesPlaybackAndTheQueue() {
        val session = MediaSession.Builder(context, sessionPlayer).setId("queue-test").build()
        val future = MediaController.Builder(context, session.token).buildAsync()
        idleMainLooper()
        val controller = future.get()
        try {
            val items = listOf("a", "b", "c").map(::queueItem)
            exo.setMediaItem(items[0])
            showLockScreen(source = AudioSourceKind.MAIN)
            forwarding.updateQueue(items, 0)
            exo.playWhenReady = true
            idleMainLooper()

            assertTrue(controller.playWhenReady)
            assertEquals(3, controller.mediaItemCount)
            assertEquals(0, controller.currentMediaItemIndex)

            exo.setMediaItem(items[1])
            forwarding.updateQueue(items, 1)
            idleMainLooper()
            assertEquals(1, controller.currentMediaItemIndex)
            assertEquals("b", controller.currentMediaItem?.mediaId)
        } finally {
            controller.release()
            session.release()
        }
    }

    @Test
    fun pausedServiceKeepsTheForegroundUntilPlaybackStops() {
        withService { service, controller ->
            val shadow = Shadows.shadowOf(service)
            val session = service.sessions.single()
            controller.dispatch(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track(1)), autoPlay = false),
            )
            idleMainLooper()

            // Loaded but never played: the app being open is no reason to hold the foreground.
            assertFalse(service.isPlaybackOngoing)

            service.onUpdateNotification(session, /* startInForegroundRequired = */ true)
            idleMainLooper()
            assertTrue(service.isPlaybackOngoing)
            assertNotNull(shadow.lastForegroundNotification)

            // Media3's ten minute pause timeout.
            service.onUpdateNotification(session, /* startInForegroundRequired = */ false)
            idleMainLooper()
            assertTrue(service.isPlaybackOngoing)

            controller.dispatch(AudioCommand.Stop)
            idleMainLooper()
            service.onUpdateNotification(session, /* startInForegroundRequired = */ false)
            idleMainLooper()
            assertFalse(service.isPlaybackOngoing)
        }
    }

    @Test
    fun playThatWaitsForACallToEndHoldsTheForeground() {
        withService(focusResponse = AudioManager.AUDIOFOCUS_REQUEST_DELAYED) { service, controller ->
            controller.dispatch(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track(1)), autoPlay = true),
            )
            idleMainLooper()

            assertFalse(controller.uiState.value.isActivelyPlaying)
            assertTrue(service.isPlaybackOngoing)
        }
    }

    @Test
    fun aFailedTrackStaysOnTheLockScreenUntilTheSessionEnds() {
        val engine = ExoPlayerPrimaryEngine(exo)
        engine.loadAndPlay(track(surah = 2).copy(url = "file:///missing/002.mp3"), startPositionMs = 60_000L, autoPlay = true)
        // The player's own thread waits on the clock of the test.
        repeat(500) {
            if (exo.playerError == null) {
                ShadowSystemClock.advanceBy(Duration.ofMillis(100))
                idleMainLooper()
                Thread.sleep(10L)
            }
        }
        assertNotNull(exo.playerError)

        engine.stop()
        assertEquals(1, sessionPlayer.mediaItemCount)
        assertEquals(60_000L, sessionPlayer.currentPosition)
        assertFalse(sessionPlayer.playWhenReady)

        // What ends a session stops the player again and then clears the lock screen.
        engine.stop()
        forwarding.clearLockScreen()
        assertEquals(0, sessionPlayer.mediaItemCount)
    }

    @Test
    fun remotePlayEntersTheForegroundBeforeTheAppHandlesIt() {
        withService { service, controller ->
            controller.dispatch(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track(1)), autoPlay = false),
            )
            idleMainLooper()
            assertFalse(service.isPlaybackOngoing)

            service.sessions.single().player.play()

            assertTrue(service.isPlaybackOngoing)
        }
    }

    @Test
    fun swipingThePausedAppAwayGivesUpTheForeground() {
        withService { service, controller ->
            controller.dispatch(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track(1)), autoPlay = false),
            )
            idleMainLooper()
            service.onUpdateNotification(service.sessions.single(), true)
            idleMainLooper()
            assertTrue(service.isPlaybackOngoing)

            service.onTaskRemoved(Intent())
            idleMainLooper()

            assertFalse(service.isPlaybackOngoing)
            assertTrue(Shadows.shadowOf(service).isStoppedBySelf)
        }
    }

    private fun withService(
        focusResponse: Int = AudioManager.AUDIOFOCUS_REQUEST_GRANTED,
        block: (BayaanMediaService, BayaanPlaybackController) -> Unit,
    ) {
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        Shadows.shadowOf(audioManager).setNextFocusRequestResponse(focusResponse)
        val previousRepository = BayaanAudioRuntime.repository
        val previousController = BayaanAudioRuntime.controller
        val previousFocus = BayaanAudioRuntime.audioFocusCoordinator

        TestBayaanRepository(ioDispatcher = Dispatchers.Unconfined).use { repo ->
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
            val focus = AndroidAudioFocusCoordinator(context)
            val controller = BayaanPlaybackController(
                repository = repo,
                ambientMixer = AmbientAudioMixer(backend = SilentBackend, scope = scope, fadeDurationMs = 0L),
                scope = scope,
                ownsScope = true,
                audioFocusCoordinator = focus,
                pollIntervalMs = 60_000L,
            )
            BayaanAudioRuntime.configure(repo, controller, focus)
            val serviceController = Robolectric.buildService(BayaanMediaService::class.java).create()
            try {
                // Binding as a media browser registers the session with the service.
                serviceController.get().onBind(Intent("android.media.browse.MediaBrowserService"))
                idleMainLooper()
                block(serviceController.get(), controller)
            } finally {
                serviceController.destroy()
                controller.release()
                focus.abandonFocus()
                BayaanAudioRuntime.repository = previousRepository
                BayaanAudioRuntime.controller = previousController
                BayaanAudioRuntime.audioFocusCoordinator = previousFocus
            }
        }
    }

    private fun idleMainLooper() = Shadows.shadowOf(Looper.getMainLooper()).idle()

    private fun showLockScreen(
        source: AudioSourceKind,
        capabilities: RemoteCapabilities = CAPABILITIES,
        carMode: Boolean = false,
    ) = forwarding.updateLockScreen(
        metadata = lockScreen(source),
        newCapabilities = capabilities,
        newAdhkarTrackControls = null,
        newCarMode = carMode,
    )

    private fun lockScreen(source: AudioSourceKind) = LockScreenMetadata(
        source = source,
        title = "title",
        artist = "artist",
        album = "album",
        artworkUrl = null,
        durationMs = 60_000L,
        positionMs = 0L,
        isPlaying = true,
        playbackRate = 1f,
        canSkipNext = true,
        canSkipPrevious = true,
    )

    private fun queueItem(id: String): MediaItem = MediaItem.Builder()
        .setMediaId(id)
        .setUri(Uri.parse("asset:///missing/$id.mp3"))
        .setMediaMetadata(MediaMetadata.Builder().setTitle(id).build())
        .build()

    private fun track(surah: Int) = AudioTrack(
        id = "main-surah-$surah",
        source = AudioSourceKind.MAIN,
        title = "Surah $surah",
        subtitle = "",
        artist = "Reciter",
        url = "asset:///missing/$surah.mp3",
        durationMs = 45_000L,
        surah = surah,
        reciterId = "alafasy",
        rewayahId = "alafasy-hafs",
    )

    private object SilentBackend : AmbientAudioBackend {
        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) = Unit
        override fun setVolume(volume: Float) = Unit
        override fun pause() = Unit
        override fun resume() = Unit
        override fun stop() = Unit
        override fun release() = Unit
    }

    private companion object {
        val CAPABILITIES = RemoteCapabilities(
            canPlay = true,
            canPause = true,
            canSeek = true,
            canSkipNext = true,
            canSkipPrevious = true,
            canStop = true,
        )
    }
}
