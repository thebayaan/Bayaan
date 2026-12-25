package com.bayaan.nativeapp.core

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS

/** [NativeListeningStore] over the Rust engine. */
internal class UniFfiListeningStore(
    private val engine: BayaanEngine,
) : NativeListeningStore {

    override fun recordListeningHistory(
        entry: FfiListeningHistoryEntry,
        incrementPlays: Boolean,
    ) {
        runCatching { engine.recordListeningHistory(entry, incrementPlays) }
            .onFailure { err -> Log.w(TAG, "recordListeningHistory failed for ${entry.id}", err) }
    }

    override fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    ) {
        runCatching {
            engine.updateListeningPosition(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surahNumber = surahNumber.coerceIn(1, TOTAL_SURAHS).toUShort(),
                positionMs = positionMs.coerceAtLeast(0L).toULong(),
                durationMs = durationMs.coerceAtLeast(0L).toULong(),
                updatedAtMs = updatedAtMs,
            )
        }.onFailure { err -> Log.w(TAG, "updateListeningPosition failed for $reciterId:$surahNumber", err) }
    }

    override fun updateUploadListeningPosition(uploadId: String, positionMs: Long, durationMs: Long) {
        runCatching {
            val entry = engine.listListeningHistory(UPLOAD_HISTORY_LOOKUP_LIMIT)
                .firstOrNull { it.isUserUpload && it.userRecitationId == uploadId }
                ?: return
            engine.recordListeningHistory(
                entry.copy(
                    positionMs = positionMs.coerceAtLeast(0L).toULong(),
                    durationMs = durationMs.coerceAtLeast(0L).toULong(),
                ),
                incrementPlays = false,
            )
        }.onFailure { err -> Log.w(TAG, "updateUploadListeningPosition failed for $uploadId", err) }
    }

    override fun listFavoriteSurahs(): List<FfiFavoriteSurah> =
        runCatching { engine.listFavoriteSurahs() }.getOrDefault(emptyList())

    override fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean = engine.toggleFavoriteSurah(
        surahNumber = surahNumber.coerceIn(1, TOTAL_SURAHS).toUShort(),
        reciterId = reciterId,
        rewayatId = rewayatId,
        userRecitationId = userRecitationId,
        nowMs = nowMs,
    )

    private companion object {
        const val UPLOAD_HISTORY_LOOKUP_LIMIT = 200u
        const val TAG = "UniFfiBayaanEngine"
    }
}
