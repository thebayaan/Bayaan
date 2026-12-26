package com.bayaan.nativeapp.ui.reciters

import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import java.util.Locale

/**
 * Canonical Rust `surah_task_id` matching `crates/bayaan-content/src/downloads.rs:1152-1153`
 * (`surah:{reciterId}:{rewayatId}:{%03d}` when non-blank, `surah:{reciterId}:{%03d}` when blank; `B-02`, `R2-m4`).
 */
internal fun canonicalSurahTaskId(
    reciterId: String,
    rewayatId: String,
    surahId: Int,
): String {
    val padded = String.format(Locale.US, "%03d", surahId)
    return if (rewayatId.isBlank()) {
        "surah:$reciterId:$padded"
    } else {
        "surah:$reciterId:$rewayatId:$padded"
    }
}

/**
 * Strictly scopes a [DownloadTaskProjection] to `(reciterId, rewayatId, surahId)` honoring Rust's
 * 3-digit zero-padded task IDs (`001`..`114`) and empty-`rewayatId` format so surahs 1–99 show
 * progress accurately and never bleed across Rewayat tabs (`B-02`, `R2-m4`).
 */
internal fun matchesSurahDownloadTask(
    task: DownloadTaskProjection,
    reciterId: String,
    rewayatId: String,
    surahId: Int,
): Boolean {
    val padded = String.format(Locale.US, "%03d", surahId)
    val exact = canonicalSurahTaskId(reciterId, rewayatId, surahId)
    if (task.taskId == exact) return true
    val prefix = if (rewayatId.isBlank()) {
        "surah:$reciterId:"
    } else {
        "surah:$reciterId:$rewayatId:"
    }
    if (!task.taskId.startsWith(prefix)) return false
    val remainder = task.taskId.removePrefix(prefix)
    return remainder == padded || remainder == surahId.toString()
}
