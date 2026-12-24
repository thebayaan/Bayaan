package com.bayaan.nativeapp.media

import android.content.Context
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer

/**
 * Production secondary [ExoPlayer] dedicated strictly to single-word pronunciation clips
 * (`handleAudioFocus = false`, `handleAudioBecomingNoisy = false`, zero `MediaSession`).
 */
class ExoPlayerWordBackend(
    private val context: Context,
) : WordPlaybackBackend {
    private var player: ExoPlayer? = null
    private var onWordEnded: (() -> Unit)? = null
    private var onWordPlaying: (() -> Unit)? = null
    private var onWordFailed: (() -> Unit)? = null

    private val listener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            if (playbackState == Player.STATE_ENDED) {
                onWordEnded?.invoke()
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (isPlaying) onWordPlaying?.invoke()
        }

        override fun onPlayerError(error: PlaybackException) {
            (onWordFailed ?: onWordEnded)?.invoke()
        }
    }

    private fun ensurePlayer(): ExoPlayer {
        player?.let { return it }
        val attrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
            .build()
        return ExoPlayer.Builder(context.applicationContext)
            .setAudioAttributes(attrs, /* handleAudioFocus = */ false)
            .setHandleAudioBecomingNoisy(false)
            .build()
            .apply { addListener(listener) }
            .also { player = it }
    }

    override fun play(uri: String) {
        val exo = ensurePlayer()
        exo.setMediaItem(MediaItem.fromUri(uri))
        exo.prepare()
        exo.playWhenReady = true
    }

    override fun stop() {
        player?.let { exo ->
            exo.playWhenReady = false
            exo.stop()
            exo.clearMediaItems()
        }
    }

    override fun setOnWordEndedListener(listener: (() -> Unit)?) {
        onWordEnded = listener
    }

    override fun setOnWordPlayingListener(listener: (() -> Unit)?) {
        onWordPlaying = listener
    }

    override fun setOnWordFailedListener(listener: (() -> Unit)?) {
        onWordFailed = listener
    }

    override fun release() {
        player?.removeListener(listener)
        player?.release()
        player = null
        onWordEnded = null
        onWordPlaying = null
        onWordFailed = null
    }
}
