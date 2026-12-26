package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** [ListeningRepository] over [BayaanNativeEngine]. */
internal class RustListeningRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val ioDispatcher: CoroutineDispatcher,
) : ListeningRepository {

    // ── Listening History & Loved Tracks (Rust WAL `UserDb`) ──────────────────

    override suspend fun recordListeningHistory(
        entry: FfiListeningHistoryEntry,
        incrementPlays: Boolean,
    ) = withContext(ioDispatcher) {
        nativeEngine.recordListeningHistory(entry, incrementPlays)
    }

    override suspend fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    ) = withContext(ioDispatcher) {
        nativeEngine.updateListeningPosition(
            reciterId,
            rewayatId,
            surahNumber,
            positionMs,
            durationMs,
            updatedAtMs,
        )
    }

    override suspend fun updateUploadListeningPosition(
        uploadId: String,
        positionMs: Long,
        durationMs: Long,
    ) = withContext(ioDispatcher) {
        nativeEngine.updateUploadListeningPosition(uploadId, positionMs, durationMs)
    }

    override suspend fun listFavoriteSurahs(): List<FfiFavoriteSurah> = withContext(ioDispatcher) {
        nativeEngine.listFavoriteSurahs()
    }

    override suspend fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean = withContext(ioDispatcher) {
        nativeEngine.toggleFavoriteSurah(surahNumber, reciterId, rewayatId, userRecitationId, nowMs)
    }
}
