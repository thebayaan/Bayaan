package com.bayaan.nativeapp.media

import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.uploadId

/**
 * Counts how long each catalogue surah of the main player is really heard, for the car's "On repeat"
 * list. By the clock, so speed and seeks do not change it; buffering and pauses do not count.
 *
 * Feed it every player state from one coroutine. The time stays on the device.
 */
class SurahListeningRecorder(
    /** A clock that never jumps, such as `SystemClock.elapsedRealtime`. */
    private val nowMs: () -> Long,
    private val record: (surah: Int, listenedMs: Long) -> Unit,
) {
    private var trackId: String? = null
    private var surah: Int = 0
    private var countedAtMs: Long = 0L

    fun onState(state: PlayerUiState) {
        val track = state.currentTrack?.takeIf {
            state.status == PlaybackStatus.PLAYING &&
                state.activeSource == AudioSourceKind.MAIN &&
                it.uploadId == null &&
                it.surah in 1..SURAH_COUNT
        }
        if (track?.id != trackId) {
            flush()
            trackId = track?.id
            surah = track?.surah ?: 0
            countedAtMs = nowMs()
        } else if (track != null && nowMs() - countedAtMs >= SAVE_INTERVAL_MS) {
            // The process can end without a pause.
            flush()
        }
    }

    private fun flush() {
        if (trackId == null) return
        val now = nowMs()
        val listenedMs = now - countedAtMs
        countedAtMs = now
        if (listenedMs > 0L) record(surah, listenedMs)
    }

    private companion object {
        const val SURAH_COUNT = 114
        const val SAVE_INTERVAL_MS = 30_000L
    }
}
