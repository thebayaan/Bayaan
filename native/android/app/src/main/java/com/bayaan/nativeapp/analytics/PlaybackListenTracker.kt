package com.bayaan.nativeapp.analytics

import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus

/**
 * Turns the player state into listening events for the main recitation player
 * (`ExpoAudioProvider.tsx`). Uploads, Mushaf verses and adhkar send nothing.
 *
 * Feed every state to [onState]. The state cannot tell a finished track from a skipped one, so the
 * player calls [onTrackEnded] and [onSkipped] BEFORE it moves on.
 */
class PlaybackListenTracker(
    events: ListenSessionEvents,
    onMeaningfulListen: (ListenTrack) -> Unit,
    private val nowMs: () -> Long = { System.currentTimeMillis() },
    /** The catalogue's English name: events name a reciter alike in every app language. */
    private val englishReciterName: (reciterId: String) -> String? = { null },
) {
    private val session = ListenSession(events, nowMs)
    private val meaningful = MeaningfulListenTracker(onMeaningfulListen)
    private var trackId: String? = null
    private var lastPosition = ListenPosition(positionMs = 0L, durationMs = 0L)

    /** [onTrackEnded] or [onSkipped] closed the session and the player has not moved on yet. */
    private var awaitingNextStart = false
    private var closedAtMs = 0L

    @Synchronized
    fun onState(state: PlayerUiState) {
        if (state.activeSource != null && state.activeSource != AudioSourceKind.MAIN) {
            // Another player took over; the main one stays where it was, paused.
            session.playingChanged(playing = false, at = lastPosition.copy(isBuffering = false))
            if (!session.isOpen) session.cancelAutoplay()
            return
        }
        val track = state.currentTrack
        val isSameTrack = track?.id == trackId
        if (!isSameTrack) {
            session.end(ListenEnd.Replaced)
            trackId = track?.id
        }

        val isPlaying = state.status == PlaybackStatus.PLAYING
        val isWaiting = state.status == PlaybackStatus.BUFFERING || state.status == PlaybackStatus.LOADING
        // A source that failed stopped by itself: like a stall, that is not the listener's pause.
        val isUnloaded = state.status == PlaybackStatus.ERROR || state.status == PlaybackStatus.IDLE
        if (awaitingNextStart) {
            // A state read just before the end can arrive after it. It must not start a session.
            // The time limit is for a track that plays on, such as after a skip that failed.
            val isOldState = isSameTrack && isPlaying && lastPosition.positionMs > 0L &&
                state.positionMs >= lastPosition.positionMs &&
                nowMs() - closedAtMs < OLD_STATE_LIMIT_MS
            if (isOldState) return
            awaitingNextStart = false
        }
        lastPosition = ListenPosition(
            positionMs = state.positionMs,
            durationMs = state.durationMs,
            isBuffering = isWaiting || isUnloaded,
        )
        session.playingChanged(playing = isPlaying, at = lastPosition)

        if (!isPlaying) {
            if (!isWaiting && !session.isOpen) session.cancelAutoplay()
            return
        }
        if (!session.isOpen && state.durationMs > 0L) {
            val listenTrack = track?.toListenTrack() ?: return
            meaningful.startTracking(listenTrack, state.durationMs)
            session.start(listenTrack, state.positionMs)
        }
        if (session.isOpen) meaningful.updateProgress(state.positionMs)
    }

    /** The main track played to its end. */
    @Synchronized
    fun onTrackEnded(durationMs: Long) {
        if (!session.isOpen) return
        // When nothing follows, the ENDED or PAUSED state takes the autoplay back.
        session.end(ListenEnd.Completed(durationMs = durationMs, autoplayNext = true))
        awaitNextStart()
    }

    /** The listener pressed next with a track to go to, or previous (also when it only rewinds). */
    @Synchronized
    fun onSkipped(direction: SkipDirection, positionMs: Long) {
        if (!session.isOpen) return
        session.end(ListenEnd.Skipped(direction = direction, positionMs = positionMs))
        awaitNextStart()
    }

    private fun awaitNextStart() {
        awaitingNextStart = true
        closedAtMs = nowMs()
    }

    private fun AudioTrack.toListenTrack(): ListenTrack? {
        val surahId = surah ?: return null
        if (id.startsWith("upload-") || id.startsWith("upload:")) return null
        return ListenTrack(
            surahId = surahId,
            reciterId = reciterId.orEmpty(),
            // The player's track carries the name in the app's language.
            reciterName = reciterId?.let(englishReciterName) ?: artist,
            rewayahId = rewayahId.orEmpty(),
        )
    }

    private companion object {
        const val OLD_STATE_LIMIT_MS = 2_000L
    }
}
