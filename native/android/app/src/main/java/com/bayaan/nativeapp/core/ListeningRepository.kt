package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry

/** The listening history and loved tracks. */
interface ListeningRepository {

    // ── Listening History & Loved Tracks (Rust WAL `UserDb`) ──────────────────

    suspend fun recordListeningHistory(
        entry: FfiListeningHistoryEntry,
        incrementPlays: Boolean = true,
    )
    suspend fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    )

    /**
     * Saves the place in an uploaded recitation on its existing history entry, without moving the
     * entry in the list. Writes nothing when the upload has no entry.
     */
    suspend fun updateUploadListeningPosition(
        uploadId: String,
        positionMs: Long,
        durationMs: Long,
    ) {}
    suspend fun listFavoriteSurahs(): List<FfiFavoriteSurah>
    suspend fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean
}
