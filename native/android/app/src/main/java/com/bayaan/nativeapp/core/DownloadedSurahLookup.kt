package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import java.io.File

/**
 * The downloaded file to play for a recitation, or null when it has to be streamed.
 *
 * Only a download record counts, never a file that merely has the expected name: an interrupted
 * download can leave a cut-off file without a record, and a record's file can carry another reciter
 * id in its name.
 *
 * A record without a rewayah holds the reciter's first recitation in catalogue order, so it serves
 * only that one (or a request that names none).
 */
fun findDownloadedSurahFile(
    engine: BayaanEngine,
    documentsDir: File,
    reciterId: String,
    rewayatId: String?,
    surahId: Int,
): File? = runCatching {
    if (surahId !in 1..TOTAL_SURAHS) return@runCatching null
    val reciter = runCatching { engine.getReciter(reciterId) }.getOrNull()
    val records = engine.downloadsForReciterSorted(reciter?.id ?: reciterId)
        .filter { it.surahNumber.toInt() == surahId }
    if (records.isEmpty()) return@runCatching null

    val withoutRewayah = records.firstOrNull { it.rewayatId.isBlank() }
    val requested = rewayatId?.takeIf { it.isNotBlank() }
    val record = if (requested == null) {
        val fallbackStream = reciter?.streamForSurah(surahId)?.id
        withoutRewayah ?: records.firstOrNull { it.rewayatId == fallbackStream }
    } else {
        records.firstOrNull { it.rewayatId == requested }
            ?: withoutRewayah?.takeIf { requested == reciter?.rewayat?.firstOrNull()?.id }
    }
    record?.let { downloadedSurahFile(documentsDir, it.localPath) }
        ?.takeIf { it.isFile && it.length() > 0L }
}.getOrNull()

/** Old records hold an absolute path from another install; only its file name is still valid. */
internal fun downloadedSurahFile(documentsDir: File, storedPath: String): File {
    val path = storedPath.trim()
    return if (path.startsWith("file://") || path.startsWith("/")) {
        File(documentsDir, path.substringAfterLast('/'))
    } else {
        File(documentsDir, path)
    }
}
