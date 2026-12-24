package com.bayaan.nativeapp.data.download

import android.content.Context
import android.net.ConnectivityManager
import android.util.Log
import androidx.compose.runtime.Immutable
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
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
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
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
            // Rust puts its own words before a final failure; this message is for the user.
            errorMessage = status.errorMessage?.removePrefix("non-retryable error (offline): "),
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
    private val onSurahDownloadStarted: ((surahId: Int, reciterId: String) -> Unit)? = null,
    private val hasNoNetwork: () -> Boolean = { false },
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

    private val runTokens = ConcurrentHashMap<String, Long>()
    private val lastRunToken = AtomicLong(0L)

    private val stateLock = Any()

    /**
     * Held while downloaded text goes into SQLite or its files are removed, so a deleted edition
     * cannot come back from an import that was still running. Taken before [stateLock], never
     * after it, and never on the main thread: importing an edition can take many seconds.
     */
    private val importLock = Any()

    private val _tasks = MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap())
    val tasks: StateFlow<Map<String, DownloadTaskProjection>> = _tasks.asStateFlow()

    private val _failures = MutableSharedFlow<DownloadTaskProjection>(extraBufferCapacity = 64)

    /** Surah downloads that failed for good; retries, pauses and cancels are not reported. */
    val failures: SharedFlow<DownloadTaskProjection> = _failures.asSharedFlow()

    private val createdAtMs: Long = System.currentTimeMillis()
    private val pendingStore =
        PendingDownloadStore(File(documentsDir, "downloads/pending-downloads.json"))
    private val pendingLock = Any()
    private val pendingChanges = Channel<Unit>(Channel.CONFLATED)
    private var pendingStates: Map<String, PendingDownloadState> = emptyMap()
    private var pendingRestored = false

    init {
        executorScope.launch(start = CoroutineStart.UNDISPATCHED) {
            for (change in pendingChanges) savePendingDownloads()
        }
        executorScope.launch { restorePendingDownloads() }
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
        // Without an answer the list is unknown, not empty: an empty one would drop pending downloads.
        val statuses = runCatching { engineProvider().downloadListTasks() }.getOrNull()
            ?: return@synchronized emptyList()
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
        val pending = _tasks.value.values
            .mapNotNull { task -> pendingStateOf(task)?.let { task.taskId to it } }
            .toMap()
        if (pending != pendingStates) {
            pendingStates = pending
            pendingChanges.trySend(Unit)
        }
        statuses
    }

    // ── Unfinished Downloads Across Process Death ─────────────────────────────

    private fun pendingStateOf(task: DownloadTaskProjection): PendingDownloadState? = when {
        task.isActive -> PendingDownloadState.LIVE
        task.state == DownloadState.PAUSED -> PendingDownloadState.PAUSED
        // The rest of the edition stays unusable until this chapter is downloaded.
        task.state == DownloadState.FAILED && task.kind == DownloadKind.TAFSEER_CHAPTER ->
            PendingDownloadState.FAILED
        else -> null
    }

    private fun savePendingDownloads() = synchronized(pendingLock) {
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
    private fun restorePendingDownloads() {
        val live = mutableListOf<PendingDownload>()
        synchronized(pendingLock) {
            if (pendingRestored) return
            pendingRestored = true
            val documentsPrefix = documentsDir.absolutePath + File.separator
            val stored = pendingStore.load().filter { it.partPath.startsWith(documentsPrefix) }
            if (stored.isEmpty()) return
            for (pending in stored) {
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
            specsByTaskId[pending.taskId]?.let { spec ->
                runCatching { schedule(spec, DownloadEnqueuePolicy.KEEP) }
                    .onFailure { err ->
                        Log.w(TAG, "Could not schedule restored download '${pending.taskId}'", err)
                    }
            }
        }
    }

    private fun restorePendingDownload(pending: PendingDownload): Boolean {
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

    private fun schedule(
        spec: DownloadSpec,
        policy: DownloadEnqueuePolicy,
        initialDelayMs: Long = 0L,
    ) {
        val labels = titlesByTaskId[spec.taskId]
        scheduler.enqueue(
            spec = spec,
            title = labels?.first ?: spec.taskId,
            requireUnmetered = wifiOverrideByTaskId[spec.taskId] ?: !spec.allowCellular,
            initialDelayMs = initialDelayMs,
            policy = policy,
            subtitle = labels?.second.orEmpty(),
        )
    }

    /** Makes every worker started before now a leftover that must not touch [taskId] any more. */
    private fun startNewRun(taskId: String) {
        runTokens[taskId] = lastRunToken.incrementAndGet()
    }

    // ── Plan & Enqueue Entry Points (100% Delegated to Rust DownloadCoordinator) ─

    fun enqueuePlan(
        plan: DownloadPlan,
        wifiOnlyOverride: Boolean? = null,
        labelsByTaskId: Map<String, Pair<String, String>> = emptyMap(),
        failNewWhenOffline: Boolean = false,
    ): List<DownloadStatus> {
        val engine = engineProvider()
        val isOffline = failNewWhenOffline && hasNoNetwork()
        val before = _tasks.value
        val statuses = engine.downloadEnqueuePlan(plan)
        for (spec in plan.specs) {
            // Work that is still queued or running keeps its worker (KEEP), so it is the same run.
            if (before[spec.taskId]?.isTerminal != false) startNewRun(spec.taskId)
            specsByTaskId[spec.taskId] = spec
            labelsByTaskId[spec.taskId]?.let { titlesByTaskId[spec.taskId] = it }
            val requireUnmetered = wifiOnlyOverride ?: !spec.allowCellular
            wifiOverrideByTaskId[spec.taskId] = requireUnmetered
            pausedTaskIds.remove(spec.taskId)
            cancelledTaskIds.remove(spec.taskId)
            retryScheduledTaskIds.remove(spec.taskId)
        }
        refreshFromRust()
        val pausedIds = mutableListOf<String>()
        for (spec in plan.specs) {
            when (statuses.firstOrNull { it.taskId == spec.taskId }?.state) {
                DownloadState.PENDING -> {
                    val isNewStart = before[spec.taskId]?.isTerminal != false
                    if (isNewStart && isOffline) {
                        // Its work would wait for a network at 0% without saying why. The
                        // message is shown in the downloads list.
                        val message = engine.translate("sheets:options.downloadOfflineHint")
                        failTask(spec.taskId, spec, "offline", message)
                        announceFailure(spec.taskId)
                    } else {
                        schedule(spec, DownloadEnqueuePolicy.KEEP)
                        if (isNewStart) announceSurahDownloadStarted(spec)
                    }
                }
                DownloadState.PAUSED -> pausedIds += spec.taskId
                else -> Unit
            }
        }
        val resumed = if (pausedIds.isEmpty()) {
            emptyMap()
        } else {
            resumeAll(pausedIds).associateBy { it.taskId }
        }
        val refused = if (isOffline) {
            refreshFromRust().filter { it.state == DownloadState.FAILED }.associateBy { it.taskId }
        } else {
            emptyMap()
        }
        return statuses.map { refused[it.taskId] ?: resumed[it.taskId] ?: it }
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
        return enqueuePlan(
            plan = plan,
            wifiOnlyOverride = wifiOnlyOverride,
            labelsByTaskId = labels,
            failNewWhenOffline = true,
        )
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
        return synchronized(importLock) {
            val isInstalled = runCatching { isTafseerInstalled(editionId) }.getOrDefault(false)
            // Chapters an interrupted download already fetched wait on disk for the others.
            val stagedFiles: Map<Int, File> = if (isInstalled) {
                emptyMap()
            } else {
                stagedChapterFiles(tafseerChapterDir(editionId))
            }
            if (stagedFiles.size == TOTAL_SURAHS) {
                importTafseerEdition(editionId, stagedFiles)
                removeTafseerFiles(editionId)
                onTafseerImported(editionId)
                emptyList()
            } else {
                enqueueTafseerChapters(
                    editionId = editionId,
                    surahs = (1..TOTAL_SURAHS).filter { it !in stagedFiles },
                    title = titlePrefix,
                    wifiOnlyOverride = wifiOnlyOverride,
                )
            }
        }
    }

    private fun enqueueTafseerChapters(
        editionId: String,
        surahs: List<Int>,
        title: String,
        wifiOnlyOverride: Boolean? = null,
    ): List<DownloadStatus> {
        val engine = engineProvider()
        val specs = surahs.flatMap { surah ->
            engine.downloadPlanTafseerChapter(
                editionId = editionId,
                surah = surah.toUShort(),
                docsDir = documentsDir.absolutePath,
            ).specs
        }
        return enqueuePlan(
            plan = DownloadPlan(
                planId = "plan:tafseer:$editionId",
                kind = DownloadKind.TAFSEER_CHAPTER,
                specs = specs,
                totalExpectedBytes = null,
                legacyCleanupPatterns = emptyList(),
            ),
            wifiOnlyOverride = wifiOnlyOverride,
            labelsByTaskId = specs.associate { it.taskId to (title to "Tafseer edition") },
        )
    }

    /** Localized name of a translation or tafseer edition, or `null` when the catalog has none. */
    fun editionDisplayName(editionId: String, isTafseer: Boolean): String? = runCatching {
        val engine = engineProvider()
        if (isTafseer) {
            val key = "home:tafseerNames.$editionId"
            engine.translate(key).takeIf { it.isNotBlank() && !key.endsWith(it) }
                ?: engine.listTafseerCatalog(null).firstOrNull { it.identifier == editionId }
                    ?.let { entry -> entry.name.ifBlank { entry.englishName } }
        } else {
            engine.listTranslationCatalog(null).firstOrNull { it.identifier == editionId }
                ?.let { entry -> entry.name.ifBlank { entry.englishName } }
        }?.takeIf { it.isNotBlank() }
    }.getOrNull()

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

    fun pause(taskId: String): DownloadStatus? = pauseAll(listOf(taskId)).firstOrNull()

    fun resume(taskId: String): DownloadStatus? = resumeAll(listOf(taskId)).firstOrNull()

    fun cancel(taskId: String): DownloadStatus? = cancelAll(listOf(taskId)).firstOrNull()

    /** Pauses many downloads with a single task-list refresh. */
    fun pauseAll(taskIds: List<String>): List<DownloadStatus> {
        val statuses = taskIds.mapNotNull { taskId ->
            pausedTaskIds.add(taskId)
            scheduler.cancel(taskId)
            runCatching { engineProvider().downloadPause(taskId) }.getOrNull()
        }
        refreshFromRust()
        return statuses
    }

    /** Resumes paused or failed downloads with a single task-list refresh. */
    fun resumeAll(taskIds: List<String>): List<DownloadStatus> {
        val engine = engineProvider()
        val current = _tasks.value
        val restarted = mutableListOf<DownloadSpec>()
        val refusedIds = mutableListOf<String>()
        val statuses = taskIds.mapNotNull { taskId ->
            // A download that is still going keeps its worker, so it stays the same run.
            val isUnderWay = current[taskId]?.isActive == true && !pausedTaskIds.contains(taskId)
            if (!isUnderWay) startNewRun(taskId)
            pausedTaskIds.remove(taskId)
            cancelledTaskIds.remove(taskId)
            retryScheduledTaskIds.remove(taskId)
            val spec = specsByTaskId[taskId]
            val hasFailed = current[taskId]?.state == DownloadState.FAILED
            if (hasFailed && spec?.kind == DownloadKind.SURAH_AUDIO && hasNoNetwork()) {
                // A retry is a new start, and its work would wait in the same way.
                refusedIds += taskId
                return@mapNotNull refreshFromRust().firstOrNull { it.taskId == taskId }
            }
            // Rust starts a failed download over.
            val status = runCatching { engine.downloadResume(taskId) }.getOrNull()
            if (hasFailed && spec != null && status?.state == DownloadState.PENDING) restarted += spec
            status
        }
        refreshFromRust()
        for (status in statuses) {
            val spec = specsByTaskId[status.taskId]
            if (spec != null && status.state == DownloadState.PENDING) {
                schedule(spec, DownloadEnqueuePolicy.APPEND_OR_REPLACE)
            }
        }
        restarted.forEach(::announceSurahDownloadStarted)
        refusedIds.forEach(::announceFailure)
        return statuses
    }

    /** Reports a surah download the user started, not one that is resumed, retried or restored. */
    private fun announceSurahDownloadStarted(spec: DownloadSpec) {
        val onStarted = onSurahDownloadStarted ?: return
        if (spec.kind != DownloadKind.SURAH_AUDIO) return
        val surah = parseMetadataInt(spec.metadataJson, "surah") ?: return
        val reciterId = parseMetadataString(spec.metadataJson, "reciter_id") ?: return
        runCatching { onStarted(surah, reciterId) }
            .onFailure { err -> Log.w(TAG, "Could not report the start of '${spec.taskId}'", err) }
    }

    /** Cancels many downloads with a single task-list refresh. */
    fun cancelAll(taskIds: List<String>): List<DownloadStatus> {
        val statuses = taskIds.mapNotNull { taskId ->
            cancelledTaskIds.add(taskId)
            pausedTaskIds.remove(taskId)
            retryScheduledTaskIds.remove(taskId)
            scheduler.cancel(taskId)
            val status = runCatching { engineProvider().downloadCancel(taskId) }.getOrNull()
            specsByTaskId.remove(taskId)
            wifiOverrideByTaskId.remove(taskId)
            status
        }
        refreshFromRust()
        return statuses
    }

    /**
     * Executes Rust's safe orphan sweep plan (`downloadPlanOrphanSweep`), deleting ONLY the exact
     * paths planned by Rust (legacy `QCF2\d{3}.ttf(.download)?`, inactive `.part`s) while leaving
     * every protected cache entry untouched.
     */
    fun sweepOrphans(): Int {
        restorePendingDownloads()
        val plan: OrphanSweepPlan = runCatching {
            engineProvider().downloadPlanOrphanSweep(
                docsDir = documentsDir.absolutePath,
                cachesDir = cachesDir.absolutePath,
            )
        }.getOrNull() ?: return 0

        var deleted = 0
        for (path in plan.pathsToDelete) {
            val file = File(path)
            // MushafFontLoader fetches page fonts without registering them in Rust.
            val isFontInProgress = file.name.endsWith(".part") &&
                file.parentFile?.name == QCF_FONTS_DIR &&
                file.lastModified() >= createdAtMs - FILE_TIME_TOLERANCE_MS
            if (isFontInProgress) continue
            if (file.isFile && file.delete()) {
                deleted++
            }
        }
        return deleted
    }

    // ── Downloaded Text Editions ──────────────────────────────────────────────

    /**
     * Runs [deleteEdition] when no import is writing [editionId], then removes its downloaded
     * files. Cancel the edition's tasks first.
     */
    fun removeEdition(editionId: String, deleteEdition: () -> Unit) = synchronized(importLock) {
        deleteEdition()
        runCatching {
            engineProvider().downloadPlanTranslation(editionId, documentsDir.absolutePath)
                .specs.forEach { File(it.finalPath).delete() }
        }
        runCatching { removeTafseerFiles(editionId) }
        Unit
    }

    /** Removes the chapters a cancelled tafseer download fetched; they are not a usable edition. */
    fun discardStagedTafseer(editionId: String) = synchronized(importLock) {
        runCatching {
            if (!hasPendingTafseerTasks(editionId) && !isTafseerInstalled(editionId)) {
                removeTafseerFiles(editionId)
            }
        }.onFailure { err -> Log.w(TAG, "Could not discard tafseer '$editionId'", err) }
        Unit
    }

    /**
     * Repairs what earlier versions left on disk. They stored only the first API page of each
     * tafseer chapter as the whole chapter, and kept every downloaded file after its import:
     * short and never-fetched chapters of an installed edition are downloaded again, imports that
     * were cut off are finished, and files without a purpose are deleted.
     */
    fun repairStoredEditions() {
        val textDir = File(documentsDir, "downloads")
        if (!textDir.isDirectory) return
        restorePendingDownloads()
        synchronized(importLock) {
            val engine = engineProvider()
            runCatching {
                engine.downloadPlanTranslation(ANY_TRANSLATION_ID, documentsDir.absolutePath)
                    .specs.mapNotNull { File(it.finalPath).parentFile }
                    .flatMap { it.listFiles().orEmpty().toList() }
                    .filter { it.isFile && it.extension == "json" }
                    .forEach { it.delete() }
            }.onFailure { err -> Log.w(TAG, "Could not remove imported translation files", err) }

            val tafseerRoot = runCatching { tafseerChapterDir(ANY_TAFSEER_ID).parentFile }.getOrNull()
            if (tafseerRoot?.listFiles().isNullOrEmpty()) return
            val catalog = runCatching { engine.listTafseerCatalog(null) }
                .onFailure { err -> Log.w(TAG, "Tafseer catalog unavailable; repair skipped", err) }
                .getOrDefault(emptyList())
            for (entry in catalog) {
                runCatching { repairTafseer(entry) }.onFailure { err ->
                    Log.w(TAG, "Could not repair tafseer '${entry.identifier}'", err)
                }
            }
        }
    }

    private fun repairTafseer(entry: FfiTafseerCatalogEntry) {
        val editionId = entry.identifier
        val dir = tafseerChapterDir(editionId)
        val files = chapterFiles(dir)
        if (files.isEmpty()) {
            if (dir.isDirectory && !hasPendingTafseerTasks(editionId)) removeTafseerFiles(editionId)
            return
        }
        val staged = files.filterValues(TafseerChapterPages::isPagesFile)

        if (entry.installState == FfiEditionInstallState.AVAILABLE) {
            if (hasPendingTafseerTasks(editionId)) return
            if (staged.size == TOTAL_SURAHS) {
                importTafseerEdition(editionId, staged)
                onTafseerImported(editionId)
            }
            removeTafseerFiles(editionId)
            return
        }

        // A chapter whose repair failed before is tried again; one in progress is left alone.
        val inProgress = setOf(PendingDownloadState.LIVE, PendingDownloadState.PAUSED)
        if (hasPendingTafseerTasks(editionId, inProgress)) return
        val engine = engineProvider()
        for ((surah, file) in staged) {
            engine.importTafseerChapterPagesJson(
                editionId,
                surah.toUShort(),
                TafseerChapterPages.read(file),
            )
            file.delete()
        }
        val firstPageOnly = files.filter { (surah, file) ->
            surah !in staged && runCatching {
                engine.tafseerChapterNextPage(file.readText(Charsets.UTF_8)) != null
            }.getOrDefault(true)
        }.keys
        // Those versions wrote one file per imported chapter, so no file means no chapter. Once the
        // repair is planned, only the files of chapters it still has to fetch are left.
        val planned = File(dir, REPAIR_PLANNED_FILE)
        val neverFetched = if (
            staged.size == files.size ||
            entry.installState == FfiEditionInstallState.BUNDLED ||
            planned.exists()
        ) {
            emptySet<Int>()
        } else {
            (1..TOTAL_SURAHS).toSet() - files.keys
        }
        val incomplete = (firstPageOnly + neverFetched).sorted()
        if (incomplete.isEmpty()) {
            removeTafseerFiles(editionId)
        } else {
            for (surah in neverFetched) chapterFile(dir, surah).createNewFile()
            planned.createNewFile()
            files.filterKeys { it !in firstPageOnly }.values.forEach { it.delete() }
            enqueueTafseerChapters(
                editionId = editionId,
                surahs = incomplete,
                title = editionDisplayName(editionId, isTafseer = true) ?: "Tafseer $editionId",
            )
        }
    }

    private fun tafseerChapterDir(editionId: String): File {
        val spec = engineProvider()
            .downloadPlanTafseerChapter(editionId, 1u, documentsDir.absolutePath)
            .specs.first()
        return requireNotNull(File(spec.finalPath).parentFile)
    }

    private fun removeTafseerFiles(editionId: String) {
        tafseerChapterDir(editionId).deleteRecursively()
    }

    /** Rust names the chapter files with three digits, `002.json`. */
    private fun chapterFile(dir: File, surah: Int): File =
        File(dir, "${surah.toString().padStart(3, '0')}.json")

    /** Chapter files by surah number. */
    private fun chapterFiles(dir: File): Map<Int, File> =
        dir.listFiles().orEmpty()
            .filter { it.isFile && it.extension == "json" }
            .mapNotNull { file ->
                file.nameWithoutExtension.toIntOrNull()
                    ?.takeIf { it in 1..TOTAL_SURAHS }
                    ?.let { it to file }
            }
            .toMap()

    private fun stagedChapterFiles(dir: File): Map<Int, File> =
        chapterFiles(dir).filterValues(TafseerChapterPages::isPagesFile)

    private fun isTafseerInstalled(editionId: String): Boolean =
        engineProvider().listTafseerCatalog(null).any {
            it.identifier == editionId && it.installState != FfiEditionInstallState.AVAILABLE
        }

    private fun hasPendingTafseerTasks(
        editionId: String,
        states: Set<PendingDownloadState> = PendingDownloadState.entries.toSet(),
    ): Boolean = _tasks.value.values.any { task ->
        pendingStateOf(task) in states && tafseerEditionIdOf(task) == editionId
    }

    /**
     * Imports a whole edition, or nothing: a reader falls back to the nearest earlier ayah, so a
     * partly imported edition would show the wrong commentary.
     */
    private fun importTafseerEdition(
        editionId: String,
        files: Map<Int, File>,
        isCancelled: () -> Boolean = { false },
    ) {
        val engine = engineProvider()
        runCatching {
            for ((surah, file) in files.toSortedMap()) {
                check(!isCancelled()) { "cancelled" }
                val pages = runCatching { TafseerChapterPages.read(file) }.getOrElse { err ->
                    file.delete()
                    throw err
                }
                engine.importTafseerChapterPagesJson(editionId, surah.toUShort(), pages)
            }
        }.onFailure {
            runCatching { engine.deleteDownloadedTafseer(editionId) }
        }.getOrThrow()
    }

    private fun onTafseerImported(editionId: String) {
        runCatching {
            engineProvider()
                .downloadPlanTafseerChapter(editionId, 1u, documentsDir.absolutePath)
                .specs.first()
        }.onSuccess { spec -> onFileCommitted?.invoke(spec, spec.finalPath) }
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
            val transfer = downloader.downloadSpecToPart(
                spec = spec,
                isPaused = { isPaused(spec.taskId) },
                nextTafseerPage = ::nextTafseerPage,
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

    override fun runToken(taskId: String): Long = runTokens[taskId] ?: 0L

    override fun nextTafseerPage(pageJson: String): Int? =
        engineProvider().tafseerChapterNextPage(pageJson)?.toInt()

    override fun languageTag(): String? =
        runCatching { engineProvider().currentLanguage().name.lowercase(Locale.ROOT) }.getOrNull()

    override fun notificationSummary(taskId: String): DownloadNotificationSummary? {
        val all = _tasks.value
        val task = all[taskId] ?: return null
        val editionId = tafseerEditionIdOf(task)
        val activeItems = all.values.filter { it.isActive }.mapTo(HashSet()) { active ->
            tafseerEditionIdOf(active)?.let { "tafseer:$it" } ?: active.taskId
        }
        return DownloadNotificationSummary(
            title = task.title,
            hasOtherDownloads = activeItems.size > 1,
            percent = editionId?.let { id ->
                val unfinished = all.values.count {
                    tafseerEditionIdOf(it) == id && pendingStateOf(it) != null
                }
                (TOTAL_SURAHS - unfinished).coerceAtLeast(0) * 100 / TOTAL_SURAHS
            },
        )
    }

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
        // The worker may wait for its turn, and until then the task has to be listed.
        if (!_tasks.value.containsKey(spec.taskId)) refreshFromRust()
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
        // Rust would move the paused task back to `Downloading`, and a resume would then do nothing.
        if (pausedTaskIds.contains(taskId)) return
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
        val spec = specsByTaskId[taskId]
        val isText = spec?.kind == DownloadKind.TRANSLATION || spec?.kind == DownloadKind.TAFSEER_CHAPTER
        val action = if (spec != null && isText) {
            synchronized(importLock) { importThenCommit(spec, headerExpectedBytes) }
        } else {
            commitStaged(taskId, spec, headerExpectedBytes)
        }
        if (action is DownloadCommitAction.DeleteCorruptAndFail) announceFailure(taskId)
        return action
    }

    /**
     * Moves the staged file into place through Rust. An error leaves the Rust task in `Verifying`,
     * or `Completed` without a download record; calling again repeats exactly the missing step.
     */
    private fun commitStaged(
        taskId: String,
        spec: DownloadSpec?,
        headerExpectedBytes: Long?,
        notifyCommitted: Boolean = true,
    ): DownloadCommitAction {
        fun commit(): DownloadCommitAction = engineProvider().downloadOnCompleted(
            taskId = taskId,
            headerExpectedBytes = headerExpectedBytes?.takeIf { it > 0L }?.toULong(),
        )
        val action = runCatching { commit() }.recoverCatching { commit() }.getOrElse { err ->
            val reason = err.message ?: err::class.simpleName.orEmpty()
            Log.e(TAG, "Could not commit download '$taskId'", err)
            failTask(taskId, spec, "commit_failed", reason)
            spec?.let {
                File(it.partPath).delete()
                File(it.finalPath).delete()
            }
            return DownloadCommitAction.DeleteCorruptAndFail(
                partPath = spec?.partPath.orEmpty(),
                reason = reason,
            )
        }
        refreshFromRust()
        val finalPath = when (action) {
            is DownloadCommitAction.CommitAtomicRename -> action.finalPath
            is DownloadCommitAction.AlreadyComplete -> action.finalPath
            is DownloadCommitAction.DeleteCorruptAndFail -> null
        }
        if (notifyCommitted && finalPath != null && spec != null) {
            onFileCommitted?.invoke(spec, finalPath)
        }
        return action
    }

    /**
     * Puts a translation or tafseer chapter into SQLite before its Rust task becomes `Completed`,
     * since a completed task can no longer fail. SQLite then holds the only copy that is needed.
     */
    private fun importThenCommit(
        spec: DownloadSpec,
        headerExpectedBytes: Long?,
    ): DownloadCommitAction {
        val imported = runCatching { importStagedText(spec) }.getOrElse { err ->
            val reason = "Failed to import '${spec.taskId}': ${err.message ?: err::class.simpleName}"
            Log.e(TAG, reason, err)
            failTask(spec.taskId, spec, "import_failed", reason)
            File(spec.partPath).delete()
            return DownloadCommitAction.DeleteCorruptAndFail(partPath = spec.partPath, reason = reason)
        }
        val action = commitStaged(
            taskId = spec.taskId,
            spec = spec,
            headerExpectedBytes = headerExpectedBytes,
            notifyCommitted = false,
        )
        if (imported == StagedImport.WAITING_FOR_OTHER_CHAPTERS) return action
        if (action is DownloadCommitAction.DeleteCorruptAndFail) {
            // Cancelled during the import: the user no longer wants what was just stored.
            val editionId = parseMetadataString(spec.metadataJson, "edition_id").orEmpty()
            runCatching {
                when (imported) {
                    StagedImport.TRANSLATION -> engineProvider().deleteDownloadedTranslation(editionId)
                    StagedImport.WHOLE_TAFSEER -> engineProvider().deleteDownloadedTafseer(editionId)
                    else -> Unit
                }
            }
            return action
        }
        val finalFile = File(spec.finalPath)
        if (imported == StagedImport.WHOLE_TAFSEER) {
            finalFile.parentFile?.deleteRecursively()
        } else {
            finalFile.delete()
        }
        onFileCommitted?.invoke(spec, spec.finalPath)
        return action
    }

    private enum class StagedImport {
        TRANSLATION,
        TAFSEER_CHAPTER,
        WHOLE_TAFSEER,
        WAITING_FOR_OTHER_CHAPTERS,
    }

    private fun importStagedText(spec: DownloadSpec): StagedImport {
        val engine = engineProvider()
        val staged = File(spec.partPath)
        val editionId = requireNotNull(
            parseMetadataString(spec.metadataJson, "edition_id")?.takeIf { it.isNotBlank() },
        ) { "missing edition_id" }
        if (spec.kind == DownloadKind.TRANSLATION) {
            engine.importTranslationJson(editionId, staged.readText(Charsets.UTF_8))
            return StagedImport.TRANSLATION
        }

        val surah = requireNotNull(parseMetadataInt(spec.metadataJson, "surah")) { "missing surah" }
        val pages = TafseerChapterPages.read(staged)
        val dir = requireNotNull(File(spec.finalPath).parentFile)
        val waiting = stagedChapterFiles(dir) - surah
        if (isTafseerInstalled(editionId)) {
            engine.importTafseerChapterPagesJson(editionId, surah.toUShort(), pages)
            // Left behind when the process died in the middle of importing the whole edition.
            for ((waitingSurah, file) in waiting) {
                engine.importTafseerChapterPagesJson(
                    editionId,
                    waitingSurah.toUShort(),
                    TafseerChapterPages.read(file),
                )
                file.delete()
            }
            return StagedImport.TAFSEER_CHAPTER
        }
        val chapters = waiting + (surah to staged)
        if (chapters.size < TOTAL_SURAHS) return StagedImport.WAITING_FOR_OTHER_CHAPTERS
        importTafseerEdition(
            editionId = editionId,
            files = chapters,
            isCancelled = { !specsByTaskId.containsKey(spec.taskId) },
        )
        return StagedImport.WHOLE_TAFSEER
    }

    /** Moves a task to `Failed`, also when Rust already counts it as `Completed`. */
    private fun failTask(taskId: String, spec: DownloadSpec?, errorCode: String, message: String) {
        fun fail() = engineProvider().downloadOnFailed(
            taskId = taskId,
            errorCode = errorCode,
            errorMessage = message,
            httpStatus = NON_RETRYABLE_HTTP_STATUS,
        )
        runCatching {
            fail()
            val state = refreshFromRust().firstOrNull { it.taskId == taskId }?.state
            if (state == DownloadState.COMPLETED && spec != null) {
                engineProvider().downloadCancel(taskId)
                engineProvider().downloadEnqueue(spec)
                fail()
            }
        }.onFailure { err -> Log.w(TAG, "Failed to record $errorCode in Rust for '$taskId'", err) }
        refreshFromRust()
    }

    private fun announceFailure(taskId: String) {
        val task = _tasks.value[taskId] ?: return
        if (task.kind == DownloadKind.SURAH_AUDIO && task.state == DownloadState.FAILED) {
            _failures.tryEmit(task)
        }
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
        if (decision is DownloadRetryDecision.GiveUp) announceFailure(taskId)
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
        schedule(
            spec = spec,
            policy = DownloadEnqueuePolicy.APPEND_OR_REPLACE,
            initialDelayMs = delayMs.coerceAtLeast(0L),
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

    companion object {
        private const val TAG = "BayaanDownloadExecutor"
        private const val QCF_FONTS_DIR = "qcf-fonts"
        private const val FILE_TIME_TOLERANCE_MS = 2_000L
        private const val REPAIR_PLANNED_FILE = "repair-planned"

        // Only used to ask Rust for the directories it plans editions into.
        private const val ANY_TRANSLATION_ID = "saheeh"
        private const val ANY_TAFSEER_ID = "169"

        /** Unprocessable content: Rust's retry policy gives up on it at once. */
        private val NON_RETRYABLE_HTTP_STATUS: UShort = 422u
        private val metadataJsonParser = Json { ignoreUnknownKeys = true; isLenient = true }

        fun create(
            context: Context,
            engineProvider: () -> BayaanEngine,
            okHttpClient: OkHttpClient = BayaanOkHttpFactory.createClient(context.cacheDir),
            engineEvents: SharedFlow<FfiEngineEvent>? = null,
            onFileCommitted: ((spec: DownloadSpec, finalPath: String) -> Unit)? = null,
            scope: CoroutineScope? = null,
            onSurahDownloadStarted: ((surahId: Int, reciterId: String) -> Unit)? = null,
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
                onSurahDownloadStarted = onSurahDownloadStarted,
                // No network at all, not an unvalidated one: that flag can be wrong where downloads work.
                hasNoNetwork = {
                    appCtx.getSystemService(ConnectivityManager::class.java)
                        ?.let { it.activeNetwork == null } == true
                },
            )
        }

        /** Edition of a tafseer chapter task, or `null` for every other kind of download. */
        internal fun tafseerEditionIdOf(task: DownloadTaskProjection): String? =
            if (task.kind != DownloadKind.TAFSEER_CHAPTER) {
                null
            } else {
                parseMetadataString(task.metadataJson, "edition_id")
                    ?: task.taskId.removePrefix("tafseer:").substringBefore(':')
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
