package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry

/** The listening history and loved tracks, kept in the Rust `UserDb`. */
interface NativeListeningStore {
    fun recordListeningHistory(entry: FfiListeningHistoryEntry, incrementPlays: Boolean)
    fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    )
    fun updateUploadListeningPosition(uploadId: String, positionMs: Long, durationMs: Long)
    fun listFavoriteSurahs(): List<FfiFavoriteSurah>
    fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean
}
