package com.bayaan.nativeapp.data.download

import android.content.Context
import android.util.Log
import androidx.compose.runtime.Immutable
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.models.DownloadCommitAction
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadPlan
import com.bayaan.core.models.DownloadRetryDecision
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.DownloadStatus
import com.bayaan.core.models.OrphanSweepPlan
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import java.io.Closeable
import java.io.File
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient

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
        ): DownloadTaskProjection = DownloadTaskProjection(
            taskId = status.taskId,
            kind = status.kind,
            state = status.state,
            bytesDone = status.bytesDone.toLong(),
            bytesTotal = status.bytesTotal?.toLong(),
            attempt = status.attempt.toInt(),
            retryAfterMs = status.retryAfterMs?.toLong(),
            errorCode = status.errorCode,
            errorMessage = status.errorMessage,
            finalPath = status.finalPath,
            updatedAtMs = status.updatedAtMs,
            title = title,
            subtitle = subtitle,
            metadataJson = metadataJson,
        )
    }
}

/** Unique-work conflict policy for [DownloadWorkScheduler.enqueue]. */
enum class DownloadEnqueuePolicy {
    /** Keep any existing queued or running unique work for the task. */
    KEEP,
    /** Replace existing unique work (explicit user resume/re-enqueue). */
    REPLACE,
    /**
     * Chain delayed retry work after the currently executing worker returns cleanly so
     * re-scheduling a retry from inside [AssetDownloadWorker.doWork] never self-cancels.
     */
    APPEND_OR_REPLACE,
}

/** Abstraction over AndroidX [WorkManager] so [BayaanDownloadExecutor] is 100% unit-testable on JVM. */
interface DownloadWorkScheduler {
    fun enqueue(
        spec: DownloadSpec,
        title: String,
        requireUnmetered: Boolean,
        initialDelayMs: Long = 0L,
        policy: DownloadEnqueuePolicy = DownloadEnqueuePolicy.KEEP,
        subtitle: String = "",
    )

    fun cancel(taskId: String)
}

/** Production [DownloadWorkScheduler] dispatching [AssetDownloadWorker] via [WorkManager]. */
class WorkManagerDownloadScheduler(
    context: Context,
) : DownloadWorkScheduler {
    private val appContext: Context = context.applicationContext
    private val workManager: WorkManager by lazy { WorkManager.getInstance(appContext) }

    override fun enqueue(
        spec: DownloadSpec,
        title: String,
        requireUnmetered: Boolean,
        initialDelayMs: Long,
        policy: DownloadEnqueuePolicy,
        subtitle: String,
    ) {
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(
                if (requireUnmetered) NetworkType.UNMETERED else NetworkType.CONNECTED,
            )
            .build()

        val requestBuilder = OneTimeWorkRequestBuilder<AssetDownloadWorker>()
            .setConstraints(constraints)
            .addTag(AssetDownloadWorker.WORK_TAG_ALL)
            .addTag(spec.kind.name)
            .setInputData(
                AssetDownloadWorker.buildInputData(
                    spec = spec,
                    title = title,
                    subtitle = subtitle,
                    requireUnmetered = requireUnmetered,
                ),
            )

        if (initialDelayMs > 0L) {
            requestBuilder.setInitialDelay(initialDelayMs, TimeUnit.MILLISECONDS)
        }

        val existingPolicy = when (policy) {
            DownloadEnqueuePolicy.KEEP -> ExistingWorkPolicy.KEEP
            DownloadEnqueuePolicy.REPLACE -> ExistingWorkPolicy.REPLACE
            DownloadEnqueuePolicy.APPEND_OR_REPLACE -> ExistingWorkPolicy.APPEND_OR_REPLACE
        }

        workManager.enqueueUniqueWork(
            AssetDownloadWorker.uniqueWorkName(spec.taskId),
            existingPolicy,
            requestBuilder.build(),
        )
    }

    override fun cancel(taskId: String) {
        workManager.cancelUniqueWork(AssetDownloadWorker.uniqueWorkName(taskId))
    }
}

/**
 * Thin Android WorkManager + OkHttp download executor strictly driven by Rust's
 * `DownloadCoordinator` (`crates/bayaan-content/src/downloads.rs`).
 *
 * - **Zero** URL construction, R2 `?v=2` cache-busting, local filename conventions,
 *   SHA-256 verification, retry backoff math, or orphan-sweep heuristics live in Kotlin.
 * - Rust `BayaanEngine.downloadPlan*` produces authoritative [DownloadPlan]/[DownloadSpec]
 *   directives; Kotlin streams bytes into `spec.partPath` via WorkManager + OkHttp and calls
 *   back into Rust `downloadOnProgress` / `downloadOnCompleted` / `downloadOnFailed`.
 */
class BayaanDownloadExecutor(
    private val engineProvider: () -> BayaanEngine,
    val documentsDir: File,
    val cachesDir: File,
    private val scheduler: DownloadWorkScheduler,
    private val okHttpClient: OkHttpClient,
    engineEvents: SharedFlow<FfiEngineEvent>? = null,
    private val onFileCommitted: ((spec: DownloadSpec, finalPath: String) -> Unit)? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    scope: CoroutineScope? = null,
) : DownloadCoordinatorBridge, Closeable {

    private val executorJob = SupervisorJob(scope?.coroutineContext?.get(Job))
    private val executorScope = CoroutineScope(
        executorJob + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )

    private val specsByTaskId = ConcurrentHashMap<String, DownloadSpec>()
    private val titlesByTaskId = ConcurrentHashMap<String, Pair<String, String>>()
    private val wifiOverrideByTaskId = ConcurrentHashMap<String, Boolean>()
    private val pausedTaskIds: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())
    private val cancelledTaskIds: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())
    private val retryScheduledTaskIds: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())

    private val stateLock = Any()

    private val _tasks = MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap())
    val tasks: StateFlow<Map<String, DownloadTaskProjection>> = _tasks.asStateFlow()

    init {
        if (engineEvents != null) {
            executorScope.launch(start = CoroutineStart.UNDISPATCHED) {
                engineEvents.collect { event ->
                    when (event) {
                        is FfiEngineEvent.DownloadProgress -> applyProgressEvent(event)
                        else -> Unit
                    }
                }
            }
        }
    }

    override fun close() {
        executorJob.cancel()
    }

    /** Refreshes [tasks] snapshot directly from Rust `engine.downloadListTasks()`. */
    fun refreshFromRust(): List<DownloadStatus> = synchronized(stateLock) {
        val statuses = runCatching { engineProvider().downloadListTasks() }.getOrDefault(emptyList())
        _tasks.value = statuses.associate { st ->
            val labels = titlesByTaskId[st.taskId]
            val spec = specsByTaskId[st.taskId]
            st.taskId to DownloadTaskProjection.fromFfi(
                status = st,
                title = labels?.first ?: st.taskId,
                subtitle = labels?.second.orEmpty(),
                metadataJson = spec?.metadataJson.orEmpty(),
            )
        }
        statuses
    }

    // ── Plan & Enqueue Entry Points (100% Delegated to Rust DownloadCoordinator) ─

    fun enqueuePlan(
        plan: DownloadPlan,
        wifiOnlyOverride: Boolean? = null,
        labelsByTaskId: Map<String, Pair<String, String>> = emptyMap(),
    ): List<DownloadStatus> {
        val engine = engineProvider()
        val statuses = engine.downloadEnqueuePlan(plan)
        for (spec in plan.specs) {
            specsByTaskId[spec.taskId] = spec
            labelsByTaskId[spec.taskId]?.let { titlesByTaskId[spec.taskId] = it }
            val requireUnmetered = wifiOnlyOverride ?: !spec.allowCellular
            wifiOverrideByTaskId[spec.taskId] = requireUnmetered
            pausedTaskIds.remove(spec.taskId)
            cancelledTaskIds.remove(spec.taskId)
            retryScheduledTaskIds.remove(spec.taskId)
        }
        refreshFromRust()
        for (spec in plan.specs) {
            val status = statuses.firstOrNull { it.taskId == spec.taskId }
            if (status != null && status.state == DownloadState.PENDING) {
                val labels = titlesByTaskId[spec.taskId]
                val title = labels?.first ?: spec.taskId
                val subtitle = labels?.second.orEmpty()
                val requireUnmetered = wifiOverrideByTaskId[spec.taskId] ?: !spec.allowCellular
                scheduler.enqueue(
                    spec = spec,
                    title = title,
                    requireUnmetered = requireUnmetered,
                    policy = DownloadEnqueuePolicy.KEEP,
                    subtitle = subtitle,
                )
            }
        }
        return statuses
    }

    fun enqueueQcfFont(page: Int): List<DownloadStatus> {
        val plan = engineProvider().downloadPlanQcfFont(page.toUShort(), documentsDir.absolutePath)
        val labels = plan.specs.associate { it.taskId to ("Mushaf Page $page" to "QCF V4 Font") }
        return enqueuePlan(plan, labelsByTaskId = labels)
    }

    fun enqueueQcfFontBatch(pages: List<Int>): List<DownloadStatus> {
        val plan = engineProvider().downloadPlanQcfFontBatch(
            pages.map { it.toUShort() },
            documentsDir.absolutePath,
        )
        return enqueuePlan(plan)
    }

    fun enqueueSurah(
        reciterId: String,
        rewayatId: String?,
        surah: Int,
        title: String? = null,
        subtitle: String? = null,
        wifiOnlyOverride: Boolean? = null,
    ): List<DownloadStatus> {
        val plan = engineProvider().downloadPlanSurah(
            reciterId = reciterId,
            rewayatId = rewayatId,
            surah = surah.toUShort(),
            docsDir = documentsDir.absolutePath,
        )
        val labels = plan.specs.associate { spec ->
            spec.taskId to ((title ?: "Surah $surah") to (subtitle ?: "Audio recitation"))
        }
        return enqueuePlan(plan, wifiOnlyOverride = wifiOnlyOverride, labelsByTaskId = labels)
    }

    fun enqueueTranslation(
        editionId: String,
        title: String = editionId,
        wifiOnlyOverride: Boolean? = null,
    ): List<DownloadStatus> {
        val plan = engineProvider().downloadPlanTranslation(editionId, documentsDir.absolutePath)
        val labels = plan.specs.associate { it.taskId to (title to "Translation edition") }
        return enqueuePlan(plan, wifiOnlyOverride = wifiOnlyOverride, labelsByTaskId = labels)
    }

    fun enqueueTafseerChapter(
        editionId: String,
        surah: Int,
        title: String = "Tafseer $editionId · Surah $surah",
        wifiOnlyOverride: Boolean? = null,
    ): List<DownloadStatus> {
        val plan = engineProvider().downloadPlanTafseerChapter(
            editionId = editionId,
            surah = surah.toUShort(),
            docsDir = documentsDir.absolutePath,
        )
        val labels = plan.specs.associate { it.taskId to (title to "Tafseer edition") }
        return enqueuePlan(plan, wifiOnlyOverride = wifiOnlyOverride, labelsByTaskId = labels)
    }

    fun enqueueTafseerEdition(
        editionId: String,
        titlePrefix: String = "Tafseer $editionId",
        wifiOnlyOverride: Boolean? = null,
    ): List<DownloadStatus> {
        val all = mutableListOf<DownloadStatus>()
        for (surah in 1..TOTAL_SURAHS) {
            all += enqueueTafseerChapter(
                editionId = editionId,
                surah = surah,
                title = "$titlePrefix · Surah $surah",
                wifiOnlyOverride = wifiOnlyOverride,
            )
        }
        return all
    }

    fun enqueueTilawaV1Bundle(
        includeSecondLook: Boolean,
        wifiOnlyOverride: Boolean? = null,
    ): List<DownloadStatus> {
        val plan = engineProvider().downloadPlanTilawaV1Bundle(
            docsDir = documentsDir.absolutePath,
            includeSecondLook = includeSecondLook,
        )
        return enqueuePlan(plan, wifiOnlyOverride = wifiOnlyOverride)
    }

    // ── Control Operations (Pause / Resume / Cancel / Orphan Sweep) ───────────

    fun pause(taskId: String): DownloadStatus? {
        pausedTaskIds.add(taskId)
        scheduler.cancel(taskId)
        val status = runCatching { engineProvider().downloadPause(taskId) }.getOrNull()
        refreshFromRust()
        return status
    }

    fun resume(taskId: String): DownloadStatus? {
        pausedTaskIds.remove(taskId)
        cancelledTaskIds.remove(taskId)
        retryScheduledTaskIds.remove(taskId)
        val engine = engineProvider()
        val spec = specsByTaskId[taskId]
        var status = runCatching { engine.downloadResume(taskId) }.getOrNull()
        // Rust DownloadCoordinator::resume only transitions Paused -> Pending; re-enqueue Failed tasks.
        if (status?.state == DownloadState.FAILED && spec != null) {
            status = runCatching { engine.downloadEnqueue(spec) }.getOrNull() ?: status
        }
        refreshFromRust()
        if (spec != null && status != null && status.state == DownloadState.PENDING) {
            val labels = titlesByTaskId[taskId]
            val title = labels?.first ?: spec.taskId
            val subtitle = labels?.second.orEmpty()
            val requireUnmetered = wifiOverrideByTaskId[taskId] ?: !spec.allowCellular
            scheduler.enqueue(
                spec = spec,
                title = title,
                requireUnmetered = requireUnmetered,
                policy = DownloadEnqueuePolicy.APPEND_OR_REPLACE,
                subtitle = subtitle,
            )
        }
        return status
    }

    fun cancel(taskId: String): DownloadStatus? {
        cancelledTaskIds.add(taskId)
        pausedTaskIds.remove(taskId)
        retryScheduledTaskIds.remove(taskId)
        scheduler.cancel(taskId)
        val status = runCatching { engineProvider().downloadCancel(taskId) }.getOrNull()
        specsByTaskId.remove(taskId)
        wifiOverrideByTaskId.remove(taskId)
        refreshFromRust()
        return status
    }

    /**
     * Executes Rust's safe orphan sweep plan (`downloadPlanOrphanSweep`), deleting ONLY the exact
     * paths planned by Rust (legacy `QCF2\d{3}.ttf(.download)?`, inactive `.part`s) while leaving
     * every protected cache entry untouched.
     */
    fun sweepOrphans(): Int {
        val plan: OrphanSweepPlan = runCatching {
            engineProvider().downloadPlanOrphanSweep(
                docsDir = documentsDir.absolutePath,
                cachesDir = cachesDir.absolutePath,
            )
        }.getOrNull() ?: return 0

        var deleted = 0
        for (path in plan.pathsToDelete) {
            val file = File(path)
            if (file.isFile && file.delete()) {
                deleted++
            }
        }
        return deleted
    }

    /**
     * Executes a single Rust [DownloadSpec] directly (useful for foreground QCF page fetch or
     * deterministic host-JNI integration tests without WorkManager reflection).
     */
    suspend fun executeSpecDirectly(spec: DownloadSpec): DownloadCommitAction {
        specsByTaskId[spec.taskId] = spec
        pausedTaskIds.remove(spec.taskId)
        cancelledTaskIds.remove(spec.taskId)
        retryScheduledTaskIds.remove(spec.taskId)
        val engine = engineProvider()
        engine.downloadEnqueue(spec)
        onWorkerStarted(spec.taskId)

        val downloader = ResumableFileDownloader(okHttpClient = okHttpClient)
        return when (
            val transfer = downloader.downloadToPart(
                url = spec.url,
                partFile = File(spec.partPath),
                isPaused = { isPaused(spec.taskId) },
                onProgress = { done, total -> onWorkerProgress(spec.taskId, done, total) },
            )
        ) {
            is TransferResult.Staged -> onWorkerStaged(spec.taskId, transfer.headerExpectedBytes)
            is TransferResult.Paused -> {
                onWorkerPaused(spec.taskId)
                DownloadCommitAction.DeleteCorruptAndFail(spec.partPath, "Paused")
            }
            is TransferResult.Failed -> {
                onWorkerFailed(
                    taskId = spec.taskId,
                    errorCode = transfer.errorCode,
                    errorMessage = transfer.message,
                    httpStatusCode = transfer.httpStatusCode,
                )
                DownloadCommitAction.DeleteCorruptAndFail(spec.partPath, transfer.message)
            }
        }
    }

    // ── DownloadCoordinatorBridge Implementation (Invoked by AssetDownloadWorker)

    override fun isPaused(taskId: String): Boolean = pausedTaskIds.contains(taskId)

    override fun isRetryScheduled(taskId: String): Boolean = retryScheduledTaskIds.contains(taskId)

    override fun isCancelled(taskId: String): Boolean = cancelledTaskIds.contains(taskId)

    override fun ensureTaskRegistered(
        spec: DownloadSpec,
        title: String,
        subtitle: String,
        requireUnmetered: Boolean,
    ) {
        cancelledTaskIds.remove(spec.taskId)
        specsByTaskId.putIfAbsent(spec.taskId, spec)
        titlesByTaskId.putIfAbsent(spec.taskId, title to subtitle)
        wifiOverrideByTaskId.putIfAbsent(spec.taskId, requireUnmetered)
        runCatching { engineProvider().downloadEnqueue(spec) }
            .onFailure { err ->
                Log.w(TAG, "Failed to re-register download task '${spec.taskId}' in Rust", err)
            }
    }

    override fun onWorkerStarted(taskId: String) {
        retryScheduledTaskIds.remove(taskId)
        runCatching { engineProvider().downloadMarkStarted(taskId) }
            .onFailure { err ->
                Log.w(TAG, "downloadMarkStarted failed for '$taskId'", err)
            }
        refreshFromRust()
    }

    override fun onWorkerProgress(taskId: String, bytesDone: Long, bytesTotal: Long?) {
        runCatching {
            engineProvider().downloadOnProgress(
                taskId = taskId,
                bytesDone = bytesDone.coerceAtLeast(0L).toULong(),
                bytesTotal = bytesTotal?.takeIf { it > 0L }?.toULong(),
            )
        }.onFailure { err ->
            Log.w(TAG, "downloadOnProgress failed for '$taskId'", err)
        }
    }

    override fun onWorkerStaged(taskId: String, headerExpectedBytes: Long?): DownloadCommitAction {
        pausedTaskIds.remove(taskId)
        cancelledTaskIds.remove(taskId)
        retryScheduledTaskIds.remove(taskId)
        val action = engineProvider().downloadOnCompleted(
            taskId = taskId,
            headerExpectedBytes = headerExpectedBytes?.takeIf { it > 0L }?.toULong(),
        )
        refreshFromRust()
        val finalPath = when (action) {
            is DownloadCommitAction.CommitAtomicRename -> action.finalPath
            is DownloadCommitAction.AlreadyComplete -> action.finalPath
            is DownloadCommitAction.DeleteCorruptAndFail -> null
        }
        val spec = specsByTaskId[taskId]
        if (finalPath != null && spec != null) {
            val importError = importCommittedAssetIntoRustIfApplicable(spec, finalPath)
            if (importError != null) {
                val corruptFile = File(finalPath)
                if (corruptFile.exists()) {
                    corruptFile.delete()
                }
                runCatching {
                    engineProvider().downloadOnFailed(
                        taskId = taskId,
                        errorCode = "import_failed",
                        errorMessage = importError,
                        httpStatus = 422u,
                    )
                }.onFailure { err ->
                    Log.w(TAG, "Failed to record import_failed in Rust for '$taskId'", err)
                }
                refreshFromRust()
                return DownloadCommitAction.DeleteCorruptAndFail(
                    partPath = finalPath,
                    reason = importError,
                )
            }
            onFileCommitted?.invoke(spec, finalPath)
        }
        return action
    }

    override fun onWorkerPaused(taskId: String) {
        retryScheduledTaskIds.remove(taskId)
        runCatching { engineProvider().downloadPause(taskId) }
            .onFailure { err -> Log.w(TAG, "downloadPause failed for '$taskId'", err) }
        refreshFromRust()
    }

    override fun onWorkerPreempted(taskId: String) {
        if (pausedTaskIds.contains(taskId) || cancelledTaskIds.contains(taskId)) return
        retryScheduledTaskIds.remove(taskId)
        synchronized(stateLock) {
            runCatching {
                val engine = engineProvider()
                engine.downloadPause(taskId)
                if (!pausedTaskIds.contains(taskId) && !cancelledTaskIds.contains(taskId)) {
                    engine.downloadResume(taskId)
                }
            }.onFailure { err ->
                Log.w(TAG, "Failed to requeue preempted download '$taskId'", err)
            }
            refreshFromRust()
        }
    }

    override fun onWorkerFailed(
        taskId: String,
        errorCode: String,
        errorMessage: String,
        httpStatusCode: Int?,
    ): DownloadRetryDecision {
        val decision = engineProvider().downloadOnFailed(
            taskId = taskId,
            errorCode = errorCode,
            errorMessage = errorMessage,
            httpStatus = httpStatusCode?.takeIf { it in 100..599 }?.toUShort(),
        )
        if (decision is DownloadRetryDecision.GiveUp) {
            retryScheduledTaskIds.remove(taskId)
        }
        refreshFromRust()
        return decision
    }

    override fun onWorkerCancelled(taskId: String) {
        pausedTaskIds.remove(taskId)
        cancelledTaskIds.remove(taskId)
        retryScheduledTaskIds.remove(taskId)
        specsByTaskId.remove(taskId)
        wifiOverrideByTaskId.remove(taskId)
        runCatching { engineProvider().downloadCancel(taskId) }
            .onFailure { err -> Log.w(TAG, "downloadCancel failed for '$taskId'", err) }
        refreshFromRust()
    }

    override fun scheduleRetry(taskId: String, delayMs: Long) {
        val spec = specsByTaskId[taskId] ?: return
        retryScheduledTaskIds.add(taskId)
        val labels = titlesByTaskId[taskId]
        val title = labels?.first ?: spec.taskId
        val subtitle = labels?.second.orEmpty()
        val requireUnmetered = wifiOverrideByTaskId[taskId] ?: !spec.allowCellular
        scheduler.enqueue(
            spec = spec,
            title = title,
            requireUnmetered = requireUnmetered,
            initialDelayMs = delayMs.coerceAtLeast(0L),
            policy = DownloadEnqueuePolicy.APPEND_OR_REPLACE,
            subtitle = subtitle,
        )
    }

    private fun applyProgressEvent(event: FfiEngineEvent.DownloadProgress) {
        synchronized(stateLock) {
            val existing = _tasks.value[event.taskId]
            // Fast-path monotonic byte updates strictly while both local snapshot and event are DOWNLOADING.
            // Any state transition event (or out-of-order stale event such as a queued PAUSED emitted
            // during onWorkerPreempted pause->resume) reconciles directly from authoritative Rust state
            // so stale async engineEvents can never overwrite a newer Rust DownloadState.
            if (existing != null &&
                existing.state == DownloadState.DOWNLOADING &&
                event.state == DownloadState.DOWNLOADING
            ) {
                val updated = existing.copy(
                    bytesDone = maxOf(existing.bytesDone, event.bytesDone.toLong()),
                    bytesTotal = event.bytesTotal?.toLong() ?: existing.bytesTotal,
                )
                _tasks.update { current -> current + (event.taskId to updated) }
            } else {
                refreshFromRust()
            }
        }
    }

    /**
     * Imports committed translation/tafseer JSON payloads into Rust's SQLite stores.
     *
     * @return `null` on success (or when [spec.kind] requires no SQLite import), or a diagnostic
     * error message when import fails so the caller deletes the corrupt file and fails the task.
     */
    private fun importCommittedAssetIntoRustIfApplicable(spec: DownloadSpec, finalPath: String): String? {
        val file = File(finalPath)
        return when (spec.kind) {
            DownloadKind.TRANSLATION -> {
                if (!file.isFile) {
                    val msg = "Committed translation file missing at $finalPath"
                    Log.e(TAG, msg)
                    return msg
                }
                val editionId = parseMetadataString(spec.metadataJson, "edition_id")?.takeIf { it.isNotBlank() }
                if (editionId == null) {
                    val msg = "Missing edition_id metadata for translation task '${spec.taskId}'"
                    Log.e(TAG, msg)
                    return msg
                }
                runCatching {
                    val payload = file.readText(Charsets.UTF_8)
                    engineProvider().importTranslationJson(editionId, payload)
                }.fold(
                    onSuccess = { null },
                    onFailure = { err ->
                        val msg = "Failed to import translation '$editionId': ${err.message ?: err::class.simpleName}"
                        Log.e(TAG, msg, err)
                        msg
                    },
                )
            }

            DownloadKind.TAFSEER_CHAPTER -> {
                if (!file.isFile) {
                    val msg = "Committed tafseer chapter file missing at $finalPath"
                    Log.e(TAG, msg)
                    return msg
                }
                val editionId = parseMetadataString(spec.metadataJson, "edition_id")?.takeIf { it.isNotBlank() }
                val surah = parseMetadataInt(spec.metadataJson, "surah")
                if (editionId == null || surah == null) {
                    val msg = "Missing edition_id/surah metadata for tafseer task '${spec.taskId}'"
                    Log.e(TAG, msg)
                    return msg
                }
                runCatching {
                    val payload = file.readText(Charsets.UTF_8)
                    engineProvider().importTafseerChapterJson(editionId, surah.toUShort(), payload)
                }.fold(
                    onSuccess = { null },
                    onFailure = { err ->
                        val msg = "Failed to import tafseer '$editionId' surah $surah: ${err.message ?: err::class.simpleName}"
                        Log.e(TAG, msg, err)
                        msg
                    },
                )
            }

            else -> null
        }
    }

    companion object {
        private const val TAG = "BayaanDownloadExecutor"
        private val metadataJsonParser = Json { ignoreUnknownKeys = true; isLenient = true }

        fun create(
            context: Context,
            engineProvider: () -> BayaanEngine,
            okHttpClient: OkHttpClient = BayaanOkHttpFactory.createClient(context.cacheDir),
            engineEvents: SharedFlow<FfiEngineEvent>? = null,
            onFileCommitted: ((spec: DownloadSpec, finalPath: String) -> Unit)? = null,
            scope: CoroutineScope? = null,
        ): BayaanDownloadExecutor {
            val appCtx = context.applicationContext
            return BayaanDownloadExecutor(
                engineProvider = engineProvider,
                documentsDir = appCtx.filesDir,
                cachesDir = appCtx.cacheDir,
                scheduler = WorkManagerDownloadScheduler(appCtx),
                okHttpClient = okHttpClient,
                engineEvents = engineEvents,
                onFileCommitted = onFileCommitted,
                scope = scope,
            )
        }

        internal fun parseMetadataString(metadataJson: String, key: String): String? =
            runCatching {
                metadataJsonParser.parseToJsonElement(metadataJson)
                    .jsonObject[key]
                    ?.jsonPrimitive
                    ?.content
            }.getOrNull()

        internal fun parseMetadataInt(metadataJson: String, key: String): Int? =
            runCatching {
                metadataJsonParser.parseToJsonElement(metadataJson)
                    .jsonObject[key]
                    ?.jsonPrimitive
                    ?.intOrNull
            }.getOrNull()
    }
}
