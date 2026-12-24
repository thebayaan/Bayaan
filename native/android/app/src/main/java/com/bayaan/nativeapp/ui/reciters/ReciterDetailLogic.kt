package com.bayaan.nativeapp.ui.reciters

import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.bayaan.nativeapp.ui.uploads.queueIndicesToRemove
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

private const val QUEUE_REMOVAL_TIMEOUT_MS = 2_000L

private fun List<FfiCatalogRewayahStream>.namedStream(rewayat: String?): FfiCatalogRewayahStream? =
    if (rewayat.isNullOrBlank()) {
        null
    } else {
        firstOrNull { it.id == rewayat || it.slug.equals(rewayat, ignoreCase = true) }
    }

/**
 * The stream a recitation link plays, or null when it names nothing playable
 * (`app/reciter/[slug]/[surah].tsx` `resolveLinkedTrack`). A rewayah named by the link is never swapped
 * for another one; without a known rewayah the first stream in catalogue order that has the surah is used.
 */
internal fun resolveLinkedStream(
    catalogRewayat: List<FfiCatalogRewayahStream>,
    initialRewayatId: String?,
    surahId: Int,
): FfiCatalogRewayahStream? {
    val named = catalogRewayat.namedStream(initialRewayatId)
    if (named != null) return named.takeIf { streamHasSurah(it, surahId) }
    return catalogRewayat.firstOrNull { streamHasSurah(it, surahId) }
}

/** Tab to open first: 0 is My Uploads, 1..N are [streams]. A link opens the tab of the stream it plays. */
internal fun computeInitialTabIndex(
    streams: List<FfiCatalogRewayahStream>,
    catalogRewayat: List<FfiCatalogRewayahStream>,
    initialRewayatId: String?,
    initialSurahId: Int?,
    savedRewayahPref: String?,
): Int {
    if (streams.isEmpty()) return 0
    val targetId = catalogRewayat.namedStream(initialRewayatId)?.id
        ?: initialSurahId?.let { resolveLinkedStream(catalogRewayat, null, it)?.id }
        ?: savedRewayahPref
    return streams.indexOfFirst { it.id == targetId }.coerceAtLeast(0) + 1
}

/**
 * Catalogue stream id for the rewayah an upload is tagged with (`utils/track.ts` `createUserUploadTrack`),
 * the raw rewayah name when the reciter has no such stream, or null when the upload has no rewayah.
 */
internal fun resolveUploadRewayahId(
    upload: FfiUserUpload,
    streams: List<FfiCatalogRewayahStream>,
): String? {
    val rewayah = upload.rewayah?.takeIf { it.isNotBlank() } ?: return null
    val style = upload.style?.takeIf { it.isNotBlank() }
    return streams.firstOrNull {
        it.rawName == rewayah && (style == null || it.rawStyle.equals(style, ignoreCase = true))
    }?.id ?: rewayah
}

/** Title shown for an upload on this page, in its menu and in the player (`getUploadDisplayTitle`). */
internal fun uploadDisplayTitle(upload: FfiUserUpload, surah: SurahMeta?, isRtl: Boolean): String =
    UserUpload.fromFfi(upload).displayTitle(surah?.let { surahDisplayName(it, isRtl) })

/**
 * Takes an upload that is about to be deleted out of the play queue. The player moves on to the next
 * track, or stops when nothing is left. Commands are handled asynchronously and in no guaranteed order,
 * so each removal is confirmed before the next index is computed from the fresh queue.
 */
internal suspend fun removeUploadFromQueue(playerBridge: PlayerBridge, uploadId: String) {
    while (true) {
        val state = playerBridge.uiState.value
        // RemoveQueueItem acts on the active source, and only that source's queue is in PlayerUiState.
        if ((state.activeSource ?: AudioSourceKind.MAIN) != AudioSourceKind.MAIN) return
        val index = queueIndicesToRemove(state.queue, state.queueIndex, setOf(uploadId)).firstOrNull() ?: return
        playerBridge.dispatch(
            if (state.queue.size == 1) {
                AudioCommand.ClearQueue(AudioSourceKind.MAIN)
            } else {
                AudioCommand.RemoveQueueItem(index)
            },
        )
        withTimeoutOrNull(QUEUE_REMOVAL_TIMEOUT_MS) {
            playerBridge.uiState.first { it.queue.size < state.queue.size }
        } ?: return
    }
}
