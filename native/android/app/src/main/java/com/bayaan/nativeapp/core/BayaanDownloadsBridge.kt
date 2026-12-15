package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState as RustDownloadState
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.ui.settings.DownloadState
import com.bayaan.nativeapp.ui.settings.DownloadTask
import com.bayaan.nativeapp.ui.settings.DownloadsController
import com.bayaan.nativeapp.ui.settings.StorageCategory
import java.io.Closeable
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/**
 * Thin adapter projecting Rust's `DownloadCoordinator` (executed via [BayaanDownloadExecutor]
 * + WorkManager + OkHttp) onto the Settings UI [DownloadsController] seam.
 *
 * Contains ZERO URL construction, R2 cache-busting, or SHA-256 rules — every plan and
 * verification call delegates straight into Rust `BayaanEngine`.
 */
class BayaanDownloadsBridge(
    private val downloadExecutor: BayaanDownloadExecutor,
    private val nativeEngine: BayaanNativeEngine,
    private val wifiOnlyProvider: () -> Boolean = { false },
    scope: CoroutineScope? = null,
) : DownloadsController, Closeable {

    private val bridgeJob = SupervisorJob(scope?.coroutineContext?.get(Job))
    private val bridgeScope = CoroutineScope(
        bridgeJob + (scope?.coroutineContext?.minusKey(Job) ?: Dispatchers.IO),
    )

    override val tasks: StateFlow<List<DownloadTask>> = downloadExecutor.tasks
        .map { items -> buildUiTasks(items) }
        .stateIn(bridgeScope, SharingStarted.Eagerly, emptyList())

    private val _installed = MutableStateFlow(nativeEngine.listInstalledEditionIds())
    override val installed: StateFlow<Set<String>> = _installed.asStateFlow()

    init {
        bridgeScope.launch(start = CoroutineStart.UNDISPATCHED) {
            nativeEngine.engineEvents.collect { event ->
                when (event) {
                    is FfiEngineEvent.AssetsHydrated -> refreshInstalledFromRust()
                    is FfiEngineEvent.UserDataChanged -> {
                        if (FfiUserDataDomain.DOWNLOADS in event.domains) {
                            refreshInstalledFromRust()
                        }
                    }
                    is FfiEngineEvent.DownloadProgress -> {
                        if (event.state == RustDownloadState.COMPLETED) {
                            refreshInstalledFromRust()
                        }
                    }
                    else -> Unit
                }
            }
        }
    }

    override fun close() {
        bridgeJob.cancel()
    }

    fun refreshInstalledFromRust() {
        _installed.value = nativeEngine.listInstalledEditionIds()
    }

    override fun enqueueEdition(identifier: String) {
        val clean = identifier.trim()
        if (clean.isEmpty()) return
        val wifiOnly = wifiOnlyProvider()
        if (nativeEngine.isTafseerEditionId(clean)) {
            downloadExecutor.enqueueTafseerEdition(
                editionId = clean,
                wifiOnlyOverride = wifiOnly,
            )
        } else {
            downloadExecutor.enqueueTranslation(
                editionId = clean,
                wifiOnlyOverride = wifiOnly,
            )
        }
    }

    override fun removeEdition(identifier: String) {
        val clean = identifier.trim()
        if (clean.isEmpty()) return
        val matchingTaskIds = downloadExecutor.tasks.value.values
            .filter { projection ->
                val edition = BayaanDownloadExecutor.parseMetadataString(projection.metadataJson, "edition_id")
                edition == clean ||
                    projection.taskId == "translation:$clean" ||
                    projection.taskId.startsWith("tafseer:$clean:")
            }
            .map { it.taskId }
        matchingTaskIds.forEach { downloadExecutor.cancel(it) }
        nativeEngine.deleteDownloadedEdition(clean)
        refreshInstalledFromRust()
    }

    override fun pause(id: String) {
        if (id.startsWith(TAFSEER_GROUP_PREFIX)) {
            val editionId = id.removePrefix(TAFSEER_GROUP_PREFIX)
            tafseerTaskIdsForEdition(editionId)
                .filter { downloadExecutor.tasks.value[it]?.isActive == true }
                .forEach { downloadExecutor.pause(it) }
        } else {
            downloadExecutor.pause(id)
        }
    }

    override fun resume(id: String) {
        if (id.startsWith(TAFSEER_GROUP_PREFIX)) {
            val editionId = id.removePrefix(TAFSEER_GROUP_PREFIX)
            tafseerTaskIdsForEdition(editionId)
                .filter {
                    val state = downloadExecutor.tasks.value[it]?.state
                    state == RustDownloadState.PAUSED || state == RustDownloadState.FAILED
                }
                .forEach { downloadExecutor.resume(it) }
        } else {
            downloadExecutor.resume(id)
        }
    }

    override fun cancel(id: String) {
        if (id.startsWith(TAFSEER_GROUP_PREFIX)) {
            val editionId = id.removePrefix(TAFSEER_GROUP_PREFIX)
            tafseerTaskIdsForEdition(editionId).forEach { downloadExecutor.cancel(it) }
        } else {
            downloadExecutor.cancel(id)
        }
    }

    private fun tafseerTaskIdsForEdition(editionId: String): List<String> =
        downloadExecutor.tasks.value.values
            .filter { projection ->
                projection.kind == DownloadKind.TAFSEER_CHAPTER &&
                    (
                        BayaanDownloadExecutor.parseMetadataString(projection.metadataJson, "edition_id") == editionId ||
                            projection.taskId.startsWith("tafseer:$editionId:")
                        )
            }
            .map { it.taskId }

    internal companion object {
        const val TAFSEER_GROUP_PREFIX: String = "tafseer_group:"
        private const val DEFAULT_CHAPTER_ESTIMATE_BYTES: Long = 24_576L

        internal fun buildUiTasks(items: Map<String, DownloadTaskProjection>): List<DownloadTask> {
            val visible = items.values.filter { it.state != RustDownloadState.CANCELLED }
            val result = mutableListOf<Pair<Long, DownloadTask>>()

            val tafseerByEdition = visible
                .filter { it.kind == DownloadKind.TAFSEER_CHAPTER }
                .groupBy { projection ->
                    BayaanDownloadExecutor.parseMetadataString(projection.metadataJson, "edition_id")
                        ?: projection.taskId.removePrefix("tafseer:").substringBefore(':')
                }

            for ((editionId, chapters) in tafseerByEdition) {
                val updatedAt = chapters.maxOfOrNull { it.updatedAtMs } ?: 0L
                result += updatedAt to aggregateTafseerGroup(editionId, chapters)
            }

            visible
                .filter { it.kind != DownloadKind.TAFSEER_CHAPTER }
                .forEach { projection ->
                    result += projection.updatedAtMs to DownloadTask(
                        id = projection.taskId,
                        title = projection.title,
                        subtitle = projection.subtitle,
                        category = projection.kind.toStorageCategory(),
                        bytesDownloaded = projection.bytesDone,
                        totalBytes = (projection.bytesTotal ?: 0L).coerceAtLeast(0L),
                        state = projection.state.toUiState(),
                    )
                }

            return result.sortedByDescending { it.first }.map { it.second }
        }

        private fun aggregateTafseerGroup(
            editionId: String,
            chapters: List<DownloadTaskProjection>,
        ): DownloadTask {
            val completed = chapters.filter { it.state == RustDownloadState.COMPLETED }
            val completedCount = completed.size
            val totalChapters = chapters.size.coerceAtLeast(TOTAL_SURAHS)
            val downloadedBytes = chapters.sumOf { it.bytesDone.coerceAtLeast(0L) }
            val avgBytes = if (completedCount > 0) {
                (completed.sumOf { it.bytesDone.coerceAtLeast(0L) } / completedCount).coerceAtLeast(1L)
            } else {
                DEFAULT_CHAPTER_ESTIMATE_BYTES
            }
            val remaining = (totalChapters - completedCount).coerceAtLeast(0)
            val totalBytes = if (remaining == 0 && downloadedBytes > 0L) {
                downloadedBytes
            } else {
                maxOf(downloadedBytes + remaining * avgBytes, totalChapters.toLong())
            }

            val aggregateState = when {
                completedCount == totalChapters -> DownloadState.COMPLETED
                chapters.any { it.state == RustDownloadState.DOWNLOADING || it.state == RustDownloadState.VERIFYING } ->
                    DownloadState.RUNNING
                chapters.any { it.state == RustDownloadState.PENDING } -> DownloadState.QUEUED
                chapters.any { it.state == RustDownloadState.PAUSED } -> DownloadState.PAUSED
                chapters.any { it.state == RustDownloadState.FAILED } -> DownloadState.FAILED
                else -> DownloadState.QUEUED
            }

            return DownloadTask(
                id = "$TAFSEER_GROUP_PREFIX$editionId",
                title = "Tafseer $editionId",
                subtitle = "$completedCount/$totalChapters",
                category = StorageCategory.TRANSLATIONS,
                bytesDownloaded = downloadedBytes,
                totalBytes = totalBytes,
                state = aggregateState,
            )
        }
    }
}

private fun DownloadKind.toStorageCategory(): StorageCategory = when (this) {
    DownloadKind.SURAH_AUDIO, DownloadKind.ADHKAR_AUDIO -> StorageCategory.AUDIO
    DownloadKind.QCF_FONT, DownloadKind.MUSHAF_DB -> StorageCategory.MUSHAF
    DownloadKind.TRANSLATION, DownloadKind.TAFSEER_CHAPTER -> StorageCategory.TRANSLATIONS
    DownloadKind.WBW_OVERLAY, DownloadKind.TIMESTAMPS -> StorageCategory.STUDY
    DownloadKind.TILAWA_MODEL, DownloadKind.TILAWA_REFERENCE, DownloadKind.TILAWA_SECOND_LOOK_MODEL ->
        StorageCategory.MUSHAF
}

private fun RustDownloadState.toUiState(): DownloadState = when (this) {
    RustDownloadState.PENDING -> DownloadState.QUEUED
    RustDownloadState.DOWNLOADING, RustDownloadState.VERIFYING -> DownloadState.RUNNING
    RustDownloadState.PAUSED -> DownloadState.PAUSED
    RustDownloadState.COMPLETED -> DownloadState.COMPLETED
    RustDownloadState.FAILED, RustDownloadState.CANCELLED -> DownloadState.FAILED
}
