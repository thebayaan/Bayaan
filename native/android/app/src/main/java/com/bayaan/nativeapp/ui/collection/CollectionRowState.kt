package com.bayaan.nativeapp.ui.collection

import androidx.compose.runtime.Immutable
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.uploadId as playedUploadId
import com.bayaan.nativeapp.i18n.BayaanStrings

/** What the player is on, as far as Collection rows care; positions are left out. */
@Immutable
data class CollectionNowPlaying(
    val track: AudioTrack? = null,
    val isPlaying: Boolean = false,
    /** Gradient of the current surah, for the equalizer bars. */
    val palette: List<String> = emptyList(),
) {
    fun isCurrent(uploadId: String?, reciterId: String?, surah: Int, rewayatId: String?): Boolean =
        isCurrentCollectionTrack(track, uploadId, reciterId, surah, rewayatId)
}

/**
 * Whether [current] plays the recitation of a row (`TrackItem.tsx` `isCurrentTrack`). An upload's row is
 * that upload only, and a playing upload never lights up a catalogue row. A rewayah that either side
 * does not name matches.
 */
internal fun isCurrentCollectionTrack(
    current: AudioTrack?,
    uploadId: String?,
    reciterId: String?,
    surah: Int,
    rewayatId: String?,
): Boolean {
    if (current == null || current.source != AudioSourceKind.MAIN) return false
    if (!uploadId.isNullOrBlank()) return current.playedUploadId == uploadId
    if (current.playedUploadId != null || reciterId.isNullOrBlank()) return false
    return current.reciterId == reciterId && current.surah == surah &&
        sameRewayah(rewayatId, current.rewayahId)
}

private fun sameRewayah(first: String?, second: String?): Boolean =
    first.isNullOrBlank() || second.isNullOrBlank() || first == second

/** How far the running download of a row's recitation is, 0..1; null when none is under way. */
internal fun downloadProgressFor(
    active: List<ActiveSurahDownloadTask>,
    reciterId: String?,
    surah: Int,
    rewayatId: String?,
): Float? {
    if (reciterId.isNullOrBlank()) return null
    return active.firstOrNull {
        it.reciterId == reciterId && it.surahNumber == surah && sameRewayah(it.rewayatId, rewayatId) &&
            (
                it.state == DownloadState.PENDING ||
                    it.state == DownloadState.DOWNLOADING ||
                    it.state == DownloadState.VERIFYING
                )
    }?.progress
}

/** "Hafs • Murattal": two recordings in one rewayah differ only by their style. */
internal fun rewayahStyleLabel(strings: BayaanStrings, rewayahName: String?, styleKey: String?): String? =
    listOfNotNull(
        rewayahName?.takeIf { it.isNotBlank() },
        styleKey?.let { key -> strings.get(key).takeIf { it != key } },
    ).joinToString(" • ").takeIf { it.isNotBlank() }
