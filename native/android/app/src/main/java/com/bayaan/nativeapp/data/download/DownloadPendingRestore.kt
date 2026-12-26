package com.bayaan.nativeapp.data.download

import android.util.Log
import androidx.work.WorkManager
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor.Companion.NON_RETRYABLE_HTTP_STATUS
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor.Companion.TAG
import java.io.File

internal fun BayaanDownloadExecutor.pendingStateOf(task: DownloadTaskProjection): PendingDownloadState? = when {
    task.isActive -> PendingDownloadState.LIVE
    task.state == DownloadState.PAUSED -> PendingDownloadState.PAUSED
    // The rest of the edition stays unusable until this chapter is downloaded.
    task.state == DownloadState.FAILED && task.kind == DownloadKind.TAFSEER_CHAPTER ->
        PendingDownloadState.FAILED
    else -> null
}

internal fun BayaanDownloadExecutor.savePendingDownloads() = synchronized(pendingLock) {
    val current = _tasks.value.values.mapNotNull { task ->
        val state = pendingStateOf(task) ?: return@mapNotNull null
        val spec = specsByTaskId[task.taskId] ?: return@mapNotNull null
        PendingDownload.of(
            spec = spec,
            title = task.title,
            subtitle = task.subtitle,
            requireUnmetered = wifiOverrideByTaskId[task.taskId] ?: !spec.allowCellular,
            state = state,
            bytesTotal = task.bytesTotal,
            isInBatch = batchMarks[task.taskId] == true,
        )
    }
    val notYetRestored = if (pendingRestored) {
        emptyList<PendingDownload>()
    } else {
        val known = current.mapTo(HashSet()) { it.taskId }
        pendingStore.load().filter { it.taskId !in known }
    }
    pendingStore.save(notYetRestored + current)
}

/**
 * Registers the downloads an earlier process left unfinished, so they are listed, can be
 * controlled, and keep their `.part` files. Runs once.
 */
internal fun BayaanDownloadExecutor.restorePendingDownloads() {
    val live = mutableListOf<PendingDownload>()
    synchronized(pendingLock) {
        if (pendingRestored) return
        pendingRestored = true
        val documentsPrefix = documentsDir.absolutePath + File.separator
        val stored = pendingStore.load().filter { it.partPath.startsWith(documentsPrefix) }
        if (stored.isEmpty()) return
        for (pending in stored) {
            // Also for one whose worker was faster, but not over a choice made since the start.
            batchMarks.putIfAbsent(pending.taskId, pending.isInBatch)
            if (_tasks.value.containsKey(pending.taskId)) continue
            runCatching { restorePendingDownload(pending) }
                .onSuccess { restored ->
                    if (restored && pending.state == PendingDownloadState.LIVE) live += pending
                }
                .onFailure { err ->
                    Log.w(TAG, "Could not restore download '${pending.taskId}'", err)
                }
        }
    }
    refreshFromRust()
    for (pending in live) {
        // WorkManager normally still has this work; KEEP then changes nothing.
        // It may be in a long pause after finding no network: a network then starts it.
        onWaitingForNetwork(pending.taskId)
        specsByTaskId[pending.taskId]?.let { spec ->
            runCatching { schedule(spec, DownloadEnqueuePolicy.KEEP) }
                .onFailure { err ->
                    Log.w(TAG, "Could not schedule restored download '${pending.taskId}'", err)
                }
        }
    }
}

internal fun BayaanDownloadExecutor.restorePendingDownload(pending: PendingDownload): Boolean {
    val spec = pending.toSpec() ?: return false
    val taskId = spec.taskId
    val engine = engineProvider()
    val status = engine.downloadEnqueue(spec)
    specsByTaskId.putIfAbsent(taskId, spec)
    titlesByTaskId.putIfAbsent(taskId, pending.title to pending.subtitle)
    wifiOverrideByTaskId.putIfAbsent(taskId, pending.requireUnmetered)
    if (status.state != DownloadState.PENDING) return true
    when (pending.state) {
        PendingDownloadState.LIVE -> Unit
        PendingDownloadState.PAUSED -> {
            pausedTaskIds.add(taskId)
            val partBytes = File(spec.partPath).length()
            if (partBytes > 0L) {
                engine.downloadOnProgress(
                    taskId = taskId,
                    bytesDone = partBytes.toULong(),
                    bytesTotal = pending.bytesTotal?.takeIf { it > 0L }?.toULong(),
                )
            }
            engine.downloadPause(taskId)
        }
        PendingDownloadState.FAILED -> engine.downloadOnFailed(
            taskId = taskId,
            errorCode = "download_failed",
            errorMessage = "Failed before the app restarted",
            httpStatus = NON_RETRYABLE_HTTP_STATUS,
        )
    }
    return true
}
