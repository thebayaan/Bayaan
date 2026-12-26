package com.bayaan.nativeapp.ui.reciters

import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.text.font.FontWeight
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * One "Download all" run of a rewayah (`ReciterProfile.tsx` `handleDownloadAll`). Saved with the page,
 * because the downloads go on after it is left.
 *
 * A task the executor no longer lists is done when its surah is in the downloads (the process was
 * restarted since), and cancelled otherwise.
 */
internal data class ReciterDownloadBatch(
    val rewayatId: String,
    val taskIds: List<String>,
    val cancelled: Boolean = false,
    /** Surahs that could not be queued at all; they count as failed. */
    val unqueued: Int = 0,
    /** Those of [taskIds] that the user had started one by one before: stopping the batch leaves them. */
    val joined: Set<String> = emptySet(),
) {
    /** What is left of the batch when it is stopped. */
    fun stopped(): ReciterDownloadBatch =
        copy(taskIds = taskIds.filterNot { it in joined }, cancelled = true, joined = emptySet())

    fun encode(): String = listOf(
        rewayatId,
        cancelled.toString(),
        unqueued.toString(),
        taskIds.joinToString(","),
        joined.joinToString(","),
    ).joinToString("\t")

    companion object {
        fun decode(value: String): ReciterDownloadBatch? {
            val parts = value.split('\t')
            if (parts.size != 5) return null
            return ReciterDownloadBatch(
                rewayatId = parts[0],
                taskIds = parts[3].split(',').filter { it.isNotEmpty() },
                cancelled = parts[1].toBoolean(),
                unqueued = parts[2].toIntOrNull() ?: 0,
                joined = parts[4].split(',').filterTo(LinkedHashSet()) { it.isNotEmpty() },
            )
        }
    }
}

internal data class ReciterBatchSummary(
    val downloaded: Int,
    val failed: Int,
    val cancelled: Boolean,
    val isFinished: Boolean,
    val isRunning: Boolean,
)

private fun DownloadState?.isFinal(): Boolean =
    this == DownloadState.COMPLETED || this == DownloadState.FAILED || this == DownloadState.CANCELLED

private fun taskState(
    tasks: Map<String, DownloadTaskProjection>,
    taskId: String,
    downloadedTaskIds: Set<String>,
): DownloadState = tasks[taskId]?.state
    ?: if (taskId in downloadedTaskIds) DownloadState.COMPLETED else DownloadState.CANCELLED

/** Share of the batch that is dealt with, 0..1: surahs that are over, plus how far the others have got. */
internal fun batchProgress(
    tasks: Map<String, DownloadTaskProjection>,
    batch: ReciterDownloadBatch,
    downloadedTaskIds: Set<String> = emptySet(),
): Float {
    val total = batch.taskIds.size + batch.unqueued
    if (total == 0) return 0f
    val done = batch.taskIds.sumOf { taskId ->
        if (taskState(tasks, taskId, downloadedTaskIds).isFinal()) {
            1.0
        } else {
            tasks[taskId]?.progress?.toDouble()?.coerceIn(0.0, 1.0) ?: 0.0
        }
    } + batch.unqueued
    return (done / total).toFloat().coerceIn(0f, 1f)
}

internal fun batchSummary(
    tasks: Map<String, DownloadTaskProjection>,
    batch: ReciterDownloadBatch,
    downloadedTaskIds: Set<String> = emptySet(),
): ReciterBatchSummary {
    val states = batch.taskIds.map { taskState(tasks, it, downloadedTaskIds) }
    return ReciterBatchSummary(
        downloaded = states.count { it == DownloadState.COMPLETED },
        // Rust keeps a task that will be retried as PENDING, so FAILED is final.
        failed = states.count { it == DownloadState.FAILED } + batch.unqueued,
        cancelled = batch.cancelled || DownloadState.CANCELLED in states,
        isFinished = states.all { it.isFinal() },
        isRunning = batch.taskIds.any { tasks[it]?.isActive == true },
    )
}

/** Title and message that close a finished batch, or null when there is nothing to tell. */
internal fun batchNotice(
    summary: ReciterBatchSummary,
    reciterName: String,
    strings: BayaanStrings,
): Pair<String, String>? {
    val prefix = "player:reciterProfile.downloadAll"
    return when {
        summary.cancelled -> strings.get("$prefix.stoppedTitle") to strings.plural(
            "$prefix.stoppedMessage",
            summary.downloaded.toLong(),
            mapOf("count" to strings.formatNumber(summary.downloaded)),
        )
        summary.failed > 0 -> strings.get("$prefix.finishedTitle") to strings.format(
            "$prefix.finishedMessage",
            mapOf(
                "downloaded" to strings.formatNumber(summary.downloaded),
                "failed" to strings.formatNumber(summary.failed),
            ),
        )
        summary.downloaded > 0 -> strings.get("$prefix.completeTitle") to
            strings.format("$prefix.completeMessage", mapOf("reciter" to reciterName))
        else -> null
    }
}

/** One-button notice, styled like [com.bayaan.nativeapp.ui.collection.CollectionDestructiveDialog]. */
@Composable
internal fun ReciterNoticeDialog(title: String, message: String, onDismiss: () -> Unit) {
    val colors = Bayaan.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.background,
        titleContentColor = colors.text,
        textContentColor = colors.textSecondary,
        title = {
            Text(text = title, style = Bayaan.type.style(17f, FontWeight.Bold), color = colors.text)
        },
        text = {
            Text(
                text = message,
                style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
                color = colors.textSecondary,
            )
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text(
                    text = bayaanString("common:actions.ok"),
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                )
            }
        },
    )
}
