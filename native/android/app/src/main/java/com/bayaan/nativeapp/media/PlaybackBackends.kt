package com.bayaan.nativeapp.media

import androidx.media3.exoplayer.ExoPlayer
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus

/**
 * Low-level primary audio engine seam executed by [BayaanPlaybackController].
 *
 * Production binds directly to [BayaanMediaService]'s single primary [ExoPlayer]
 * (bypassing [BayaanForwardingPlayer] to prevent command recursion). JVM tests
 * substitute a deterministic fake.
 */
interface PrimaryPlaybackEngine {
    interface Listener {
        fun onTrackReady(durationMs: Long) {}
        fun onBufferingChanged(buffering: Boolean) {}
        fun onExternalPause() {}
        fun onPlaybackStateChanged(status: PlaybackStatus, durationMs: Long) {}
        fun onTrackEnded() {}
        fun onPlaybackError(message: String) {}
    }

    val currentPositionMs: Long
    val durationMs: Long
    val isPlaying: Boolean
    val wantsToPlay: Boolean
        get() = isPlaying

    /** The loaded track was played to its end and not moved since. */
    val hasEnded: Boolean
        get() = false

    fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean)

    fun loadAndPlay(
        track: AudioTrack,
        startPositionMs: Long,
        autoPlay: Boolean,
        playbackRate: Float,
    ) {
        loadAndPlay(track, startPositionMs, autoPlay)
        setPlaybackRate(playbackRate)
    }

    fun pause()

    /**
     * Queue-end pause-before-seek invariant: pauses hardware playback BEFORE seeking to 0 ms
     * so ExoPlayer never auto-restarts an ended track or emits a spurious `PAUSED` overwrite.
     */
    fun pauseAndResetToStart() {
        pause()
        seekTo(0L)
    }

    fun resume()
    fun seekTo(positionMs: Long)
    fun stop()
    fun setPlaybackRate(rate: Float)
    fun setVolume(volume: Float) {}
    fun setListener(listener: Listener?)
    fun release()
}

/**
 * Sink receiving authoritative lock-screen updates from Rust's `UnifiedAudioState`
 * (`FfiAudioEffect.UpdateLockScreen` and `FfiAudioEffect.ClearLockScreen`).
 */
interface LockScreenSink {
    fun updateLockScreen(metadata: LockScreenMetadata, capabilities: RemoteCapabilities)

    fun updateLockScreen(
        metadata: LockScreenMetadata,
        capabilities: RemoteCapabilities,
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {
        updateLockScreen(metadata, capabilities)
    }

    fun updateLockScreenContext(
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {}

    fun clearLockScreen()
}

/**
 * Isolated secondary audio player for ephemeral single-word pronunciation clips
 * (`FfiUnifiedAudioEffect.PlayWord` / `StopWord`). Never registers a `MediaSession`
 * and never requests OS audio focus independently.
 */
interface WordPlaybackBackend {
    fun play(uri: String)
    fun stop()
    fun setOnWordEndedListener(listener: (() -> Unit)?)
    fun setOnWordPlayingListener(listener: (() -> Unit)?) = Unit
    /** Without this listener a clip that fails counts as ended. */
    fun setOnWordFailedListener(listener: (() -> Unit)?) = Unit
    fun release()
}

/** No-op engine used safely before [BayaanMediaService] attaches its live [ExoPlayer]. */
object NoOpPrimaryPlaybackEngine : PrimaryPlaybackEngine {
    override val currentPositionMs: Long = 0L
    override val durationMs: Long = 0L
    override val isPlaying: Boolean = false
    override val wantsToPlay: Boolean = false
    override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) = Unit
    override fun pause() = Unit
    override fun pauseAndResetToStart() = Unit
    override fun resume() = Unit
    override fun seekTo(positionMs: Long) = Unit
    override fun stop() = Unit
    override fun setPlaybackRate(rate: Float) = Unit
    override fun setVolume(volume: Float) = Unit
    override fun setListener(listener: PrimaryPlaybackEngine.Listener?) = Unit
    override fun release() = Unit
}

/** No-op lock-screen sink used safely before [BayaanMediaService] attaches. */
object NoOpLockScreenSink : LockScreenSink {
    override fun updateLockScreen(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) = Unit
    override fun clearLockScreen() = Unit
}

/** No-op word playback backend for pure-JVM tests. */
object NoOpWordPlaybackBackend : WordPlaybackBackend {
    override fun play(uri: String) = Unit
    override fun stop() = Unit
    override fun setOnWordEndedListener(listener: (() -> Unit)?) = Unit
    override fun release() = Unit
}
