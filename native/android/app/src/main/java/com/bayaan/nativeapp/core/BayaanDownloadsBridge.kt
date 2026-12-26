package com.bayaan.nativeapp.core

import android.util.Log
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
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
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
        // The repair reads the tafseer database, which exists once the engine is hydrated.
        bridgeScope.launch {
            nativeEngine.isHydrated.first { it }
            runCatching { downloadExecutor.repairStoredEditions() }
                .onFailure { err -> Log.w(TAG, "Could not repair downloaded editions", err) }
        }
    }

    override fun close() {
        bridgeJob.cancel()
    }

    fun refreshInstalledFromRust() {
        _installed.value = nativeEngine.listInstalledEditionIds()
    }

    private val _enqueueFailures = MutableSharedFlow<String>(extraBufferCapacity = 8)
    override val enqueueFailures: Flow<String> = _enqueueFailures.asSharedFlow()

    override fun enqueueEdition(identifier: String) {
        val clean = identifier.trim()
        if (clean.isEmpty()) return
        val wifiOnly = wifiOnlyProvider()
        // Planning 114 tafseer chapters is too slow for the main thread.
        bridgeScope.launch {
            runCatching {
                val isTafseer = nativeEngine.isTafseerEditionId(clean)
                val name = downloadExecutor.editionDisplayName(clean, isTafseer)
                if (isTafseer) {
                    downloadExecutor.enqueueTafseerEdition(
                        editionId = clean,
                        titlePrefix = name ?: "Tafseer $clean",
                        wifiOnlyOverride = wifiOnly,
                    )
                } else {
                    downloadExecutor.enqueueTranslation(
                        editionId = clean,
                        title = name ?: clean,
                        wifiOnlyOverride = wifiOnly,
                    )
                }
            }.onFailure { err ->
                Log.w(TAG, "Could not start the download of edition '$clean'", err)
                _enqueueFailures.tryEmit(clean)
            }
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
        if (matchingTaskIds.isNotEmpty()) downloadExecutor.cancelAll(matchingTaskIds)
        downloadExecutor.removeEdition(clean) { nativeEngine.deleteDownloadedEdition(clean) }
        refreshInstalledFromRust()
    }

    override fun pause(id: String) {
        if (id.startsWith(TAFSEER_GROUP_PREFIX)) {
            val editionId = id.removePrefix(TAFSEER_GROUP_PREFIX)
            val tasks = downloadExecutor.tasks.value
            downloadExecutor.pauseAll(
                tafseerTaskIdsForEdition(editionId).filter { tasks[it]?.isActive == true },
            )
        } else {
            downloadExecutor.pause(id)
        }
    }

    override fun resume(id: String) {
        if (id.startsWith(TAFSEER_GROUP_PREFIX)) {
            val editionId = id.removePrefix(TAFSEER_GROUP_PREFIX)
            val tasks = downloadExecutor.tasks.value
            downloadExecutor.resumeAll(
                tafseerTaskIdsForEdition(editionId).filter {
                    val state = tasks[it]?.state
                    state == RustDownloadState.PAUSED || state == RustDownloadState.FAILED
                },
            )
        } else {
            downloadExecutor.resume(id)
        }
    }

    override fun cancel(id: String) {
        if (id.startsWith(TAFSEER_GROUP_PREFIX)) {
            val editionId = id.removePrefix(TAFSEER_GROUP_PREFIX)
            downloadExecutor.cancelAll(tafseerTaskIdsForEdition(editionId))
            // Waits for an import that may be running, so not on the caller's thread.
            bridgeScope.launch { downloadExecutor.discardStagedTafseer(editionId) }
        } else {
            downloadExecutor.cancel(id)
        }
    }

    private fun tafseerTaskIdsForEdition(editionId: String): List<String> =
        downloadExecutor.tasks.value.values
            .filter { BayaanDownloadExecutor.tafseerEditionIdOf(it) == editionId }
            .map { it.taskId }

    internal companion object {
        const val TAFSEER_GROUP_PREFIX: String = "tafseer_group:"
        private const val TAG = "BayaanDownloadsBridge"
        private const val DEFAULT_CHAPTER_ESTIMATE_BYTES: Long = 24_576L

        internal fun buildUiTasks(items: Map<String, DownloadTaskProjection>): List<DownloadTask> {
            val visible = items.values.filter { it.state != RustDownloadState.CANCELLED }
            val result = mutableListOf<Pair<Long, DownloadTask>>()

            val tafseerByEdition = visible
                .filter { it.kind == DownloadKind.TAFSEER_CHAPTER }
                .groupBy { BayaanDownloadExecutor.tafseerEditionIdOf(it).orEmpty() }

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
            // A download starts with every missing chapter, so an untracked one is already here:
            // an earlier process fetched it.
            val totalChapters = chapters.size.coerceAtLeast(TOTAL_SURAHS)
            val untrackedCount = totalChapters - chapters.size
            val completedCount = completed.size + untrackedCount
            val avgBytes = if (completed.isNotEmpty()) {
                (completed.sumOf { it.bytesDone.coerceAtLeast(0L) } / completed.size).coerceAtLeast(1L)
            } else {
                DEFAULT_CHAPTER_ESTIMATE_BYTES
            }
            val downloadedBytes =
                chapters.sumOf { it.bytesDone.coerceAtLeast(0L) } + untrackedCount * avgBytes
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
