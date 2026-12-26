package com.bayaan.nativeapp.ui.collection

/** The playable entries of a list, and where to start among them. */
internal data class PlayableQueue<T>(val tracks: List<T>, val startIndex: Int)

/**
 * The queue of a list in which some rows could not be turned into tracks (null), starting at the row
 * [startIndex] of the list (`utils/queueFromIndex.ts`). The list's order is kept and does not wrap, so
 * Previous still reaches the rows above. When that row cannot be played the next playable one starts,
 * else the first; a tap on a row must check its own entry first.
 */
internal fun <T : Any> queueFromIndex(items: List<T?>, startIndex: Int): PlayableQueue<T> {
    val tracks = items.filterNotNull()
    val start = items.take(startIndex.coerceAtLeast(0)).count { it != null }
    return PlayableQueue(tracks, if (start < tracks.size) start else 0)
}
