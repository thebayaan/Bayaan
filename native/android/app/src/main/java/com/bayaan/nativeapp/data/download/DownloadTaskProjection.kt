package com.bayaan.nativeapp.data.download

import androidx.compose.runtime.Immutable
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.DownloadStatus

/**
 * Thin Compose-stable projection over Rust's canonical [DownloadStatus] + display label.
 * Zero download state-machine or URL/path rules live in Kotlin.
 */
@Immutable
data class DownloadTaskProjection(
    val taskId: String,
    val kind: DownloadKind,
    val state: DownloadState,
    val bytesDone: Long,
    val bytesTotal: Long?,
    val attempt: Int,
    val retryAfterMs: Long?,
    val errorCode: String?,
    val errorMessage: String?,
    val finalPath: String,
    val updatedAtMs: Long,
    val title: String = taskId,
    val subtitle: String = "",
    val metadataJson: String = "",
    val isInBatch: Boolean = false,
) {
    val progress: Float
        get() = when {
            state == DownloadState.COMPLETED -> 1f
            bytesTotal != null && bytesTotal > 0L ->
                (bytesDone.toFloat() / bytesTotal.toFloat()).coerceIn(0f, 1f)
            else -> 0f
        }

    val isActive: Boolean
        get() = state == DownloadState.PENDING ||
            state == DownloadState.DOWNLOADING ||
            state == DownloadState.VERIFYING

    /** Queued with many others and not begun: it can still be chosen by itself, to come first. */
    val waitsInBatch: Boolean
        get() = isInBatch && state == DownloadState.PENDING

    val isTerminal: Boolean
        get() = state == DownloadState.COMPLETED ||
            state == DownloadState.FAILED ||
            state == DownloadState.CANCELLED

    companion object {
        fun fromFfi(
            status: DownloadStatus,
            title: String = status.taskId,
            subtitle: String = "",
            metadataJson: String = "",
            isInBatch: Boolean = false,
        ): DownloadTaskProjection = DownloadTaskProjection(
            taskId = status.taskId,
            kind = status.kind,
            state = status.state,
            bytesDone = status.bytesDone.toLong(),
            bytesTotal = status.bytesTotal?.toLong(),
            attempt = status.attempt.toInt(),
            retryAfterMs = status.retryAfterMs?.toLong(),
            errorCode = status.errorCode,
            // Rust puts its own words before a final failure; this message is for the user.
            errorMessage = status.errorMessage?.removePrefix("non-retryable error (offline): "),
            finalPath = status.finalPath,
            updatedAtMs = status.updatedAtMs,
            title = title,
            subtitle = subtitle,
            metadataJson = metadataJson,
            isInBatch = isInBatch,
        )
    }
}
