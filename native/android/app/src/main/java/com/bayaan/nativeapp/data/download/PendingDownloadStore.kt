package com.bayaan.nativeapp.data.download

import android.util.Log
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import java.io.File
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/** What to do with a [PendingDownload] when the next process reads it back. */
@Serializable
internal enum class PendingDownloadState { LIVE, PAUSED, FAILED }

/** One unfinished download with everything needed to register it again. */
@Serializable
internal data class PendingDownload(
    val taskId: String,
    val kind: String,
    val url: String,
    val partPath: String,
    val finalPath: String,
    val relativePath: String,
    val expectedBytes: Long? = null,
    val expectedSha256: String? = null,
    val allowCellular: Boolean = true,
    val metadataJson: String = "{}",
    val title: String,
    val subtitle: String = "",
    val requireUnmetered: Boolean = false,
    val state: PendingDownloadState = PendingDownloadState.LIVE,
    val bytesTotal: Long? = null,
    val isInBatch: Boolean = false,
) {
    fun toSpec(): DownloadSpec? {
        val specKind = DownloadKind.entries.firstOrNull { it.name == kind } ?: return null
        return DownloadSpec(
            taskId = taskId,
            kind = specKind,
            url = url,
            partPath = partPath,
            finalPath = finalPath,
            relativePath = relativePath,
            expectedBytes = expectedBytes?.toULong(),
            expectedSha256 = expectedSha256,
            allowCellular = allowCellular,
            metadataJson = metadataJson,
        )
    }

    companion object {
        fun of(
            spec: DownloadSpec,
            title: String,
            subtitle: String,
            requireUnmetered: Boolean,
            state: PendingDownloadState,
            bytesTotal: Long?,
            isInBatch: Boolean = false,
        ): PendingDownload = PendingDownload(
            taskId = spec.taskId,
            kind = spec.kind.name,
            url = spec.url,
            partPath = spec.partPath,
            finalPath = spec.finalPath,
            relativePath = spec.relativePath,
            expectedBytes = spec.expectedBytes?.toLong(),
            expectedSha256 = spec.expectedSha256,
            allowCellular = spec.allowCellular,
            metadataJson = spec.metadataJson,
            title = title,
            subtitle = subtitle,
            requireUnmetered = requireUnmetered,
            state = state,
            bytesTotal = bytesTotal,
            isInBatch = isInBatch,
        )
    }
}

/**
 * Keeps the unfinished downloads across process death. Rust's `DownloadCoordinator` is in memory
 * only, and WorkManager neither exposes the input of queued work nor keeps paused work.
 */
internal class PendingDownloadStore(private val file: File) {

    fun load(): List<PendingDownload> {
        if (!file.isFile) return emptyList()
        return runCatching { json.decodeFromString(serializer, file.readText(Charsets.UTF_8)) }
            .onFailure { err -> Log.w(TAG, "Could not read the pending downloads", err) }
            .getOrDefault(emptyList())
    }

    fun save(downloads: List<PendingDownload>) {
        runCatching {
            if (downloads.isEmpty()) {
                file.delete()
                return
            }
            file.parentFile?.mkdirs()
            val staged = File("${file.path}.tmp")
            staged.writeText(json.encodeToString(serializer, downloads), Charsets.UTF_8)
            if (!staged.renameTo(file)) staged.delete()
        }.onFailure { err -> Log.w(TAG, "Could not save the pending downloads", err) }
    }

    private companion object {
        const val TAG = "PendingDownloadStore"
        val json = Json { ignoreUnknownKeys = true }
        val serializer = ListSerializer(PendingDownload.serializer())
    }
}
