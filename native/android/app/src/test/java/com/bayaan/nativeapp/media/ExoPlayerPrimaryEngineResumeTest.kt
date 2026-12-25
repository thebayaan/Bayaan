// @ai-generated
package com.bayaan.nativeapp.media

import android.app.Application
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.ExoPlayer
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class ExoPlayerPrimaryEngineResumeTest {

    private var listener: Player.Listener? = null
    private var playbackState: Int = Player.STATE_IDLE
    private val bufferingEvents = mutableListOf<Boolean>()
    private var playerError: ExoPlaybackException? = null
    private val calls = mutableListOf<String>()

    private val player = Proxy.newProxyInstance(
        ExoPlayer::class.java.classLoader,
        arrayOf(ExoPlayer::class.java),
    ) { _, method, args ->
        calls += method.name
        when (method.name) {
            "getPlayerError" -> playerError
            "addListener" -> {
                listener = args?.firstOrNull() as? Player.Listener
                null
            }
            "getPlaybackState" -> playbackState
            "getPlaybackParameters" -> PlaybackParameters.DEFAULT
            else -> when (method.returnType) {
                java.lang.Boolean.TYPE -> false
                java.lang.Integer.TYPE -> 0
                java.lang.Long.TYPE -> 0L
                java.lang.Float.TYPE -> 0f
                else -> null
            }
        }
    } as ExoPlayer

    private fun engineWithPausedTrack(): ExoPlayerPrimaryEngine {
        val engine = ExoPlayerPrimaryEngine(player)
        engine.setListener(
            object : PrimaryPlaybackEngine.Listener {
                override fun onBufferingChanged(buffering: Boolean) {
                    bufferingEvents += buffering
                }
            },
        )
        engine.loadAndPlay(
            track = AudioTrack(
                id = "main-surah-1",
                source = AudioSourceKind.MAIN,
                title = "Surah 1",
                subtitle = "",
                artist = "",
                url = "https://cdn.bayaan.app/audio/alafasy/001.mp3",
            ),
            startPositionMs = 0L,
            autoPlay = false,
        )
        return engine
    }

    private fun emitState(state: Int) {
        playbackState = state
        listener?.onPlaybackStateChanged(state)
    }

    @Test
    fun playingATrackThatIsStillLoadingReportsBufferingUntilItIsReady() {
        val engine = engineWithPausedTrack()
        emitState(Player.STATE_BUFFERING)
        assertEquals(emptyList<Boolean>(), bufferingEvents)

        engine.resume()
        assertEquals(listOf(true), bufferingEvents)

        emitState(Player.STATE_READY)
        assertEquals(listOf(true, false), bufferingEvents)
    }

    @Test
    fun aTrackThatFailedStaysInThePlayerSoItsPlaceStaysOnTheLockScreen() {
        val engine = engineWithPausedTrack()
        calls.clear()
        playerError = ExoPlaybackException.createForUnexpected(RuntimeException("offline"))
        engine.stop()
        assertTrue("stop" in calls && "setPlayWhenReady" in calls && "clearMediaItems" !in calls)

        playerError = null
        engine.stop()
        assertTrue("clearMediaItems" in calls)
    }

    @Test
    fun playingAReadyTrackReportsNoBuffering() {
        val engine = engineWithPausedTrack()
        emitState(Player.STATE_READY)
        engine.resume()
        assertEquals(emptyList<Boolean>(), bufferingEvents)
    }
}
