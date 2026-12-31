// @ai-generated
package com.bayaan.nativeapp.hifz

import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import kotlin.math.roundToLong

// What the recitation events measure (`RecitationTrackingService.ts`, `AyahIdentifyService.ts`).
// Audio, transcripts and recognised words never enter these types.

/** The stop reason React Native gives when other audio takes the microphone. */
internal const val PLAYBACK_STARTED_REASON = "playback_started"

private val URL_IN_ERROR = Regex("""[A-Za-z][A-Za-z0-9+.-]*://\S+""")
private val PATH_IN_ERROR = Regex("""(/[^/\s"'“”]+){2,}/?""")

// Java's network errors name both ends of a connection, the phone's own address among them.
private val IPV4_IN_ERROR = Regex("""(?<![\d.])(\d{1,3}\.){3}\d{1,3}(?![\d.]*\d)""")
private val IPV6_IN_ERROR = Regex("""(?<![\w:])([0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}(%\w+)?(?![\w:])""")

/** An error's message without the file paths, URLs and network addresses that system errors name. */
internal fun analyticsErrorText(message: String?): String = (message ?: "unknown")
    .replace(URL_IN_ERROR, "<url>")
    .replace(PATH_IN_ERROR, "<path>")
    .replace(IPV4_IN_ERROR, "<ip>")
    .replace(IPV6_IN_ERROR, "<ip>")

/** The follower's work during one take (`RecitationStats`). */
internal class RecitationFeedStats {
    private var audioSeconds = 0.0
    private var busyMs = 0.0
    private var longestMs = 0.0

    @Synchronized
    fun reset() {
        audioSeconds = 0.0
        busyMs = 0.0
        longestMs = 0.0
    }

    @Synchronized
    fun fed(byteCount: Int, elapsedMs: Double) {
        audioSeconds += byteCount / BYTES_PER_SECOND
        busyMs += elapsedMs
        longestMs = maxOf(longestMs, elapsedMs)
    }

    /** Engine busy time over audio time, to three places. */
    @get:Synchronized
    val realTimeFactor: Double
        get() = if (audioSeconds > 0) (busyMs / 1_000 / audioSeconds * 1_000).roundToLong() / 1_000.0 else 0.0

    @get:Synchronized
    val maxFeedMs: Long
        get() = longestMs.roundToLong()

    private companion object {
        /** 16 kHz mono PCM16. */
        const val BYTES_PER_SECOND = 32_000.0
    }
}

/** A follow-along take that reached listening. */
internal class FollowTakeAnalytics(
    private val events: BayaanAnalyticsEvents,
    private val hintSurahId: Int?,
    private val startedMs: Long,
) {
    private var locked = false

    fun started(modelLoaded: Boolean) {
        events.recitationTrackingStarted(hintSurahId, modelLoaded)
    }

    /** Only the first lock of a take is sent. */
    @Synchronized
    fun locked(surahId: Int, ayah: Int, nowMs: Long) {
        if (locked) return
        locked = true
        events.recitationTrackingLocked(
            timeToLockMs = (nowMs - startedMs).coerceAtLeast(0L),
            surahId = surahId,
            ayah = ayah,
            pageHintMatched = hintSurahId == surahId,
        )
    }

    /** [stoppedMs] is when the stop was asked for, before the audio still waiting was read. */
    @Synchronized
    fun stopped(reason: String, ayatRecited: Int, stats: RecitationFeedStats, loadMs: Long, stoppedMs: Long) {
        events.recitationTrackingStopped(
            durationMs = (stoppedMs - startedMs).coerceAtLeast(0L),
            locked = locked,
            ayatRecited = ayatRecited,
            stopReason = reason,
            rtf = stats.realTimeFactor,
            maxFeedMs = stats.maxFeedMs,
            loadMs = loadMs,
        )
    }
}

/** A Which Ayah run that reached listening. */
internal class IdentifyRunAnalytics(
    private val events: BayaanAnalyticsEvents,
    private val listeningMs: Long,
) {
    private var matchedMs: Long? = null
    private var matchedSurah: Int? = null

    fun started(modelLoaded: Boolean) {
        events.recitationIdentifyStarted(modelLoaded)
    }

    /** The first ayah placed is the one reported. */
    @Synchronized
    fun matched(surahId: Int, nowMs: Long) {
        if (matchedMs != null) return
        matchedMs = nowMs
        matchedSurah = surahId
    }

    @Synchronized
    fun ended(reason: HifzStopReason, nowMs: Long) {
        events.recitationIdentifyEnded(
            outcome = when {
                matchedSurah != null -> "found"
                reason == HifzStopReason.NOT_FOUND -> "not_found"
                reason == HifzStopReason.MIC_SILENT || reason == HifzStopReason.INTERRUPTION -> "error"
                else -> "cancelled"
            },
            timeToMatchMs = matchedMs?.let { (it - listeningMs).coerceAtLeast(0L) },
            surahId = matchedSurah,
            listenedMs = (nowMs - listeningMs).coerceAtLeast(0L),
        )
    }
}
