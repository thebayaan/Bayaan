package com.bayaan.nativeapp.media

import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi

/**
 * The whole recitation queue as media controllers see it, although the wrapped player holds only
 * the item at [currentIndex]: that window takes its duration and seekability from [playing], the
 * others have an unknown duration. One period per window.
 */
@androidx.annotation.OptIn(UnstableApi::class)
internal class SessionQueueTimeline(
    val items: List<MediaItem>,
    val currentIndex: Int,
    playing: Timeline,
) : Timeline() {

    private val playingWindow: Window? =
        if (playing.isEmpty) null else playing.getWindow(0, Window())

    override fun getWindowCount(): Int = items.size

    override fun getWindow(
        windowIndex: Int,
        window: Window,
        defaultPositionProjectionUs: Long,
    ): Window {
        val source = playingWindow.takeIf { windowIndex == currentIndex }
        window.set(
            /* uid = */ uidOf(windowIndex),
            /* mediaItem = */ items[windowIndex],
            /* manifest = */ null,
            /* presentationStartTimeMs = */ C.TIME_UNSET,
            /* windowStartTimeMs = */ C.TIME_UNSET,
            /* elapsedRealtimeEpochOffsetMs = */ C.TIME_UNSET,
            /* isSeekable = */ source?.isSeekable ?: false,
            /* isDynamic = */ source?.isDynamic ?: false,
            /* liveConfiguration = */ null,
            /* defaultPositionUs = */ source?.defaultPositionUs ?: 0L,
            /* durationUs = */ source?.durationUs ?: C.TIME_UNSET,
            /* firstPeriodIndex = */ windowIndex,
            /* lastPeriodIndex = */ windowIndex,
            /* positionInFirstPeriodUs = */ 0L,
        )
        window.isPlaceholder = source?.isPlaceholder ?: true
        return window
    }

    override fun getPeriodCount(): Int = items.size

    override fun getPeriod(periodIndex: Int, period: Period, setIds: Boolean): Period {
        val uid = if (setIds) uidOf(periodIndex) else null
        val durationUs = playingWindow?.durationUs?.takeIf { periodIndex == currentIndex }
        return period.set(
            /* id = */ uid,
            /* uid = */ uid,
            /* windowIndex = */ periodIndex,
            /* durationUs = */ durationUs ?: C.TIME_UNSET,
            /* positionInWindowUs = */ 0L,
        )
    }

    override fun getIndexOfPeriod(uid: Any): Int =
        items.indices.firstOrNull { uidOf(it) == uid } ?: C.INDEX_UNSET

    override fun getUidOfPeriod(periodIndex: Int): Any = uidOf(periodIndex)

    private fun uidOf(index: Int): String = "queue:$index"
}
