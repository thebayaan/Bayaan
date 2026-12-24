package com.bayaan.nativeapp.analytics

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The recitation a listening event is about. */
data class ListenTrack(
    val surahId: Int,
    val reciterId: String,
    val reciterName: String,
    val rewayahId: String,
)

/** Where the player is. */
data class ListenPosition(
    val positionMs: Long,
    val durationMs: Long,
    /** The player waits for data: a stall, not listened time. */
    val isBuffering: Boolean = false,
)

enum class SkipDirection(val wireName: String) {
    NEXT("next"),
    PREVIOUS("prev"),
}

/** Why a [ListenSession] ended. */
sealed interface ListenEnd {
    /** [autoplayNext]: the queue goes on by itself, with a repeat or the next track. */
    data class Completed(val durationMs: Long, val autoplayNext: Boolean) : ListenEnd
    data class Skipped(val direction: SkipDirection, val positionMs: Long) : ListenEnd

    /** Another queue or track took over. Sends nothing. */
    data object Replaced : ListenEnd
}

/** Receives what a [ListenSession] reports. */
interface ListenSessionEvents {
    fun started(track: ListenTrack, isAutoplay: Boolean, positionMs: Long)
    fun paused(track: ListenTrack, positionMs: Long, listenedMs: Long)
    fun resumed(track: ListenTrack, positionMs: Long)
    fun completed(track: ListenTrack, durationMs: Long, listenedMs: Long, completionPct: Int)
    fun skipped(track: ListenTrack, positionMs: Long, listenedMs: Long, direction: SkipDirection)

    /** One listened segment. Each segment comes here once, for the totals. */
    fun listened(ms: Long, track: ListenTrack)
}

/**
 * The listening session of one track: from its start to its completion, a skip or a replacement
 * (`services/analytics/ListenSession.ts`). Not thread-safe; [PlaybackListenTracker] guards it.
 */
class ListenSession(
    private val events: ListenSessionEvents,
    private val nowMs: () -> Long = { System.currentTimeMillis() },
) {
    private var track: ListenTrack? = null
    private var segmentStartedAtMs: Long? = null
    private var listenedMs = 0L

    /** A pause was reported, so the next play is a resume. */
    private var paused = false
    private var buffering = false
    private var nextIsAutoplay = false

    val isOpen: Boolean get() = track != null

    fun start(track: ListenTrack, positionMs: Long) {
        end(ListenEnd.Replaced)
        this.track = track
        listenedMs = 0L
        paused = false
        segmentStartedAtMs = if (buffering) null else nowMs()
        val isAutoplay = nextIsAutoplay
        nextIsAutoplay = false
        events.started(track, isAutoplay, positionMs)
    }

    /** The player started or stopped, or its buffering changed. Repeating a state does nothing. */
    fun playingChanged(playing: Boolean, at: ListenPosition) {
        buffering = at.isBuffering
        val track = track ?: return
        if (playing && !buffering) {
            if (segmentStartedAtMs != null) return
            segmentStartedAtMs = nowMs()
            if (!paused) return
            paused = false
            events.resumed(track, at.positionMs)
            return
        }
        if (segmentStartedAtMs == null) return
        val segmentMs = closeSegment(track)
        val isTrackEnd = at.durationMs > 0 && at.durationMs - at.positionMs < TRACK_END_WINDOW_MS
        // A stall sends nothing, and neither does a pause during a stall.
        if (isTrackEnd || buffering) return
        paused = true
        events.paused(track, at.positionMs, segmentMs)
    }

    /** The queue did not go on by itself after all, so the next start is the listener's own. */
    fun cancelAutoplay() {
        nextIsAutoplay = false
    }

    /** Ends the session. A session ends once: a later end sends nothing. */
    fun end(reason: ListenEnd) {
        val track = track ?: return
        closeSegment(track)
        this.track = null
        when (reason) {
            is ListenEnd.Completed -> {
                nextIsAutoplay = reason.autoplayNext
                val completionPct = if (reason.durationMs > 0) {
                    (listenedMs * 100.0 / reason.durationMs).roundToInt()
                } else {
                    100
                }
                events.completed(track, reason.durationMs, listenedMs, completionPct)
            }
            is ListenEnd.Skipped -> events.skipped(track, reason.positionMs, listenedMs, reason.direction)
            ListenEnd.Replaced -> Unit
        }
    }

    private fun closeSegment(track: ListenTrack): Long {
        val startedAt = segmentStartedAtMs ?: return 0L
        val ms = max(0L, nowMs() - startedAt)
        segmentStartedAtMs = null
        listenedMs += ms
        events.listened(ms, track)
        return ms
    }

    private companion object {
        /** A stop this close to the end of the track is the track end, not a pause. */
        const val TRACK_END_WINDOW_MS = 2_000L
    }
}

/** Reports a track once it was played past 30 s or 10 % (`MeaningfulListenTracker.ts`). */
class MeaningfulListenTracker(private val onMeaningfulListen: (ListenTrack) -> Unit) {
    private var track: ListenTrack? = null
    private var thresholdMs = 0L

    fun startTracking(track: ListenTrack, durationMs: Long) {
        this.track = track
        thresholdMs = min(30_000L, durationMs / 10)
    }

    fun updateProgress(positionMs: Long) {
        val track = track ?: return
        if (positionMs < thresholdMs) return
        this.track = null
        onMeaningfulListen(track)
    }
}
