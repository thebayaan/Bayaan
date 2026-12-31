package com.bayaan.nativeapp.media

import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.model.AudioTrack

/**
 * Production [PrimaryPlaybackEngine] backed directly by [BayaanMediaService]'s
 * single speech-optimized [ExoPlayer].
 *
 * Enforces exact Android ExoPlayer platform invariants:
 * - Preserves [wantsToPlay] across buffering stalls (`STATE_BUFFERING` only emits buffering when
 *   `wantsToPlay == true`; paused/cued tracks preparing in background never appear buffering).
 * - Enforces queue-end pause-before-seek (`pauseAndResetToStart` calls `exoPlayer.pause()` BEFORE
 *   `exoPlayer.seekTo(0L)` and suppresses the transient reset callback so ended tracks never restart).
 * - Enforces EOF `END_GUARD_MS` (`500L` ms) guard preventing false external pause right before track end.
 * - Re-applies desired playback rate on `STATE_READY` if ExoPlayer reset parameters during prepare.
 */
class ExoPlayerPrimaryEngine(
    private val exoPlayer: ExoPlayer,
    private val urlResolver: BayaanAudioUrlResolver = BayaanAudioUrlResolver(),
) : PrimaryPlaybackEngine {

    private var engineListener: PrimaryPlaybackEngine.Listener? = null

    @Volatile
    private var _wantsToPlay: Boolean = false

    private var desiredPlaybackRate: Float = 1.0f
    private var loadGeneration: Long = 0L

    /** The length measured at the import, for a file of which the player only estimates it. */
    private var importedDurationMs: Long? = null
    private var reportedReadyForGeneration: Boolean = false
    private var reportedEndedForGeneration: Boolean = false
    private var suppressingEndedResetCallback: Boolean = false
    private var lastReportedBuffering: Boolean = false

    private val playerListener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            when (playbackState) {
                Player.STATE_ENDED -> {
                    _wantsToPlay = false
                    if (lastReportedBuffering) {
                        lastReportedBuffering = false
                        engineListener?.onBufferingChanged(false)
                    }
                    if (!reportedEndedForGeneration) {
                        reportedEndedForGeneration = true
                        engineListener?.onTrackEnded()
                    }
                }

                Player.STATE_BUFFERING -> {
                    if (suppressingEndedResetCallback) return
                    // Preserve wantsToPlay: only signal buffering when playback intends to play.
                    if (_wantsToPlay && !lastReportedBuffering) {
                        lastReportedBuffering = true
                        engineListener?.onBufferingChanged(true)
                    }
                }

                Player.STATE_READY -> {
                    if (suppressingEndedResetCallback) return
                    if (lastReportedBuffering) {
                        lastReportedBuffering = false
                        engineListener?.onBufferingChanged(false)
                    }
                    if (exoPlayer.playbackParameters.speed != desiredPlaybackRate) {
                        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
                    }
                    if (!reportedReadyForGeneration) {
                        reportedReadyForGeneration = true
                        engineListener?.onTrackReady(durationMs)
                    }
                }

                Player.STATE_IDLE -> {
                    lastReportedBuffering = false
                }
            }
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            if (suppressingEndedResetCallback) return
            if (!playWhenReady && _wantsToPlay) {
                // EOF END_GUARD_MS (0.5s) guard: never emit a false external pause right before track end.
                if (exoPlayer.playbackState == Player.STATE_ENDED ||
                    isWithinEndGuard(currentPositionMs, durationMs)
                ) {
                    return
                }
                _wantsToPlay = false
                if (lastReportedBuffering) {
                    lastReportedBuffering = false
                    engineListener?.onBufferingChanged(false)
                }
                engineListener?.onExternalPause()
            } else if (playWhenReady) {
                _wantsToPlay = true
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (suppressingEndedResetCallback) return
            if (isPlaying && lastReportedBuffering) {
                lastReportedBuffering = false
                engineListener?.onBufferingChanged(false)
            } else if (!isPlaying &&
                exoPlayer.playbackState == Player.STATE_BUFFERING &&
                _wantsToPlay &&
                !lastReportedBuffering
            ) {
                lastReportedBuffering = true
                engineListener?.onBufferingChanged(true)
            }
        }

        override fun onPlayerError(error: PlaybackException) {
            _wantsToPlay = false
            lastReportedBuffering = false
            val detail = error.localizedMessage ?: error.errorCodeName
            engineListener?.onPlaybackError(detail)
        }
    }

    init {
        exoPlayer.addListener(playerListener)
    }

    override val currentPositionMs: Long
        get() = exoPlayer.currentPosition.coerceAtLeast(0L)

    override val durationMs: Long
        get() = importedDurationMs ?: exoPlayer.duration.takeIf { it > 0L } ?: 0L

    override val isPlaying: Boolean
        get() = exoPlayer.isPlaying

    override val wantsToPlay: Boolean
        get() = _wantsToPlay

    override val hasEnded: Boolean
        get() = exoPlayer.playbackState == Player.STATE_ENDED

    override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) {
        loadAndPlay(track, startPositionMs, autoPlay, desiredPlaybackRate)
    }

    override fun loadAndPlay(
        track: AudioTrack,
        startPositionMs: Long,
        autoPlay: Boolean,
        playbackRate: Float,
    ) {
        loadGeneration += 1L
        reportedReadyForGeneration = false
        reportedEndedForGeneration = false
        suppressingEndedResetCallback = false
        lastReportedBuffering = false
        _wantsToPlay = autoPlay
        desiredPlaybackRate = PlaybackRates.clamp(playbackRate)

        val resolvedUri = urlResolver.resolveTrackUri(track)
        importedDurationMs = track.durationMs?.takeIf {
            it > 0L && resolvedUri.substringAfterLast('.').lowercase() in EXTENSIONS_WITHOUT_LENGTH
        }
        val metadata = MediaMetadata.Builder()
            .setTitle(track.title)
            .setDisplayTitle(track.title)
            .setArtist(track.artist)
            .setAlbumTitle(track.subtitle)
            .setSubtitle(track.subtitle)
            .setArtworkUri(RemoteCapabilitiesMapper.sanitizeArtworkUri(track.artworkUrl))
            .build()

        val mediaItem = MediaItem.Builder()
            .setMediaId(track.id)
            .setUri(resolvedUri)
            .setMediaMetadata(metadata)
            .build()

        exoPlayer.setMediaItem(mediaItem, startPositionMs.coerceAtLeast(0L))
        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
        exoPlayer.prepare()
        exoPlayer.playWhenReady = autoPlay
    }

    override fun pause() {
        _wantsToPlay = false
        lastReportedBuffering = false
        exoPlayer.pause()
    }

    override fun pauseAndResetToStart() {
        // Strict queue-end invariant: pause BEFORE seeking to 0 ms so ExoPlayer never restarts
        // the finished track, and suppress the resulting STATE_READY(paused) callback.
        _wantsToPlay = false
        lastReportedBuffering = false
        suppressingEndedResetCallback = true
        exoPlayer.pause()
        exoPlayer.seekTo(0L)
    }

    override fun resume() {
        _wantsToPlay = true
        suppressingEndedResetCallback = false
        reportedEndedForGeneration = false
        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
        if (exoPlayer.playbackState == Player.STATE_ENDED) {
            exoPlayer.seekTo(0L)
        }
        exoPlayer.play()
        // A player that was already buffering while paused sends no new state callback.
        if (exoPlayer.playbackState == Player.STATE_BUFFERING && !lastReportedBuffering) {
            lastReportedBuffering = true
            engineListener?.onBufferingChanged(true)
        }
    }

    override fun seekTo(positionMs: Long) {
        reportedEndedForGeneration = false
        exoPlayer.seekTo(positionMs.coerceAtLeast(0L))
    }

    override fun stop() {
        _wantsToPlay = false
        lastReportedBuffering = false
        suppressingEndedResetCallback = false
        reportedEndedForGeneration = false
        val hasFailed = exoPlayer.playerError != null
        exoPlayer.stop()
        if (hasFailed) {
            // The lock screen goes on showing where the recitation stopped; the next play loads it again.
            exoPlayer.playWhenReady = false
        } else {
            exoPlayer.clearMediaItems()
        }
    }

    override fun setPlaybackRate(rate: Float) {
        desiredPlaybackRate = PlaybackRates.clamp(rate)
        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
    }

    override fun setVolume(volume: Float) {
        exoPlayer.volume = volume.coerceIn(0f, 1f)
    }

    override fun setListener(listener: PrimaryPlaybackEngine.Listener?) {
        engineListener = listener
    }

    override fun release() {
        exoPlayer.removeListener(playerListener)
        engineListener = null
    }

    companion object {
        /** Authoritative EOF guard matching `END_GUARD_S = 0.5` in `audio_contract_reference.json`. */
        const val END_GUARD_MS: Long = 500L

        fun isWithinEndGuard(positionMs: Long, durationMs: Long): Boolean =
            durationMs > 0L && positionMs >= (durationMs - END_GUARD_MS).coerceAtLeast(0L)
    }
}
