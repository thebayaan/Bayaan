package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.ui.uploads.UserUpload

/** Continue Listening shows at most this many cards (`recentlyPlayedStore.ts` `slice(0, 10)`). */
internal const val MAX_RECENT_CARDS = 10

/** A saved position this close to the end counts as finished (`playerStore.ts` `END_OF_TRACK_SECONDS`). */
private const val END_OF_TRACK_MS = 500L

/** Start of the current and the legacy upload track ids. */
private val UPLOAD_TRACK_PREFIXES = UserUpload.trackIdsFor("")

/**
 * Identity of a Continue Listening card: one per reciter whatever the surah or rewayah, and one per
 * upload. An upload never shares a card with a catalogue row, whoever it is tagged with.
 */
internal fun recentCardKey(entry: FfiListeningHistoryEntry): String =
    if (entry.isUserUpload) {
        "upload:${entry.userRecitationId ?: entry.id}"
    } else {
        "reciter:${entry.reciterId}"
    }

/**
 * Collapses the per-surah history [rows] (newest first) to the cards of the Continue Listening
 * shelf, matching `recentlyPlayedStore.ts` `startNewChain` / `startUploadChain`.
 */
internal fun collapseRecents(
    rows: List<FfiListeningHistoryEntry>,
    limit: Int = MAX_RECENT_CARDS,
): List<FfiListeningHistoryEntry> = rows.distinctBy(::recentCardKey).take(limit)

/**
 * Keeps the scroll offset of a row when its items change, as RN's `FlatList` does. A keyed lazy row
 * stays on the card that was first instead, which hides a card that moves to the front.
 */
@Composable
internal fun KeepScrollOffsetOnReorder(state: LazyListState, keys: List<Any>) {
    // Written and read only in the effect, so a change does not recompose.
    val lastKeys = remember(state) { mutableStateOf(keys) }
    SideEffect {
        if (lastKeys.value != keys) {
            lastKeys.value = keys
            state.requestScrollToItem(state.firstVisibleItemIndex, state.firstVisibleItemScrollOffset)
        }
    }
}

/** Deletes every history row behind the card of [entry], so no older surah takes the card's place. */
internal fun removeRecentCard(engine: HomeFeedEngine, entry: FfiListeningHistoryEntry) {
    val key = recentCardKey(entry)
    runCatching { engine.listListeningHistory(UInt.MAX_VALUE) }
        .getOrDefault(listOf(entry))
        .filter { recentCardKey(it) == key }
        .forEach { row -> runCatching { engine.removeListeningHistoryEntry(row.id) } }
}

/** True when [track] is the recitation that the card of [entry] shows. */
internal fun historyEntryMatchesTrack(entry: FfiListeningHistoryEntry, track: AudioTrack): Boolean {
    if (track.source != AudioSourceKind.MAIN) return false
    if (entry.isUserUpload) {
        val uploadId = entry.userRecitationId ?: return false
        return UserUpload.isTrackFor(track.id, uploadId)
    }
    // An upload tagged with this reciter and surah is another recitation.
    if (UPLOAD_TRACK_PREFIXES.any(track.id::startsWith)) return false
    val entrySurah = entry.surahNumber?.toInt() ?: return false
    val sameRewayah = entry.rewayatId == null || track.rewayahId == null || track.rewayahId == entry.rewayatId
    return track.reciterId == entry.reciterId && track.surah == entrySurah && sameRewayah
}

/** Position to seek to when resuming, or null to start from the beginning. */
internal fun resumeSeekPositionMs(positionMs: Long, durationMs: Long): Long? =
    positionMs.takeIf { it > 0L && (durationMs <= 0L || it < durationMs - END_OF_TRACK_MS) }

/**
 * The player's adhkar session while it can still be played or stopped. Rust keeps the session after
 * Stop (no active source) and after the last dhikr (`ENDED` with the adhkar source still active).
 */
internal fun liveAdhkarSession(
    session: FfiAdhkarSessionState?,
    activeSource: AudioSourceKind?,
    status: PlaybackStatus,
): FfiAdhkarSessionState? = session.takeIf {
    activeSource == AudioSourceKind.ADHKAR &&
        status != PlaybackStatus.ENDED &&
        status != PlaybackStatus.IDLE
}
