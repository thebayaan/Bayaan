package com.bayaan.nativeapp.ui.settings

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.emptyFlow

enum class DownloadState { QUEUED, RUNNING, PAUSED, FAILED, COMPLETED }

data class DownloadTask(
    val id: String,
    val title: String,
    val subtitle: String,
    val category: StorageCategory,
    val bytesDownloaded: Long,
    val totalBytes: Long,
    val state: DownloadState,
) {
    val progress: Float get() = if (totalBytes <= 0) 0f else (bytesDownloaded.toFloat() / totalBytes).coerceIn(0f, 1f)
}

/** Seam to the WorkManager-backed download executor (implemented by the data/net layer). */
interface DownloadsController {
    val tasks: StateFlow<List<DownloadTask>>
    /** Identifiers of translation/tafseer editions currently installed on device. */
    val installed: StateFlow<Set<String>>
    /** Identifiers passed to [enqueueEdition] for which no download could be started. */
    val enqueueFailures: Flow<String> get() = emptyFlow()
    fun enqueueEdition(identifier: String)
    fun removeEdition(identifier: String)
    fun pause(id: String)
    fun resume(id: String)
    fun cancel(id: String)
    fun pauseAll() = tasks.value.filter { it.state == DownloadState.RUNNING }.forEach { pause(it.id) }
    fun resumeAll() = tasks.value.filter { it.state == DownloadState.PAUSED }.forEach { resume(it.id) }
}
