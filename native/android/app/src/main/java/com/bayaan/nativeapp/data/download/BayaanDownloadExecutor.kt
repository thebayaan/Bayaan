package com.bayaan.nativeapp.data.download

import android.content.Context
import android.net.ConnectivityManager
import android.util.Log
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
import com.bayaan.nativeapp.core.downloadedSurahFile
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import java.io.Closeable
import java.io.File
import java.util.Collections
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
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
    internal val engineProvider: () -> BayaanEngine,
    val documentsDir: File,
    val cachesDir: File,
    private val scheduler: DownloadWorkScheduler,
    private val okHttpClient: OkHttpClient,
    engineEvents: SharedFlow<FfiEngineEvent>? = null,
    internal val onFileCommitted: ((spec: DownloadSpec, finalPath: String) -> Unit)? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    scope: CoroutineScope? = null,
    private val onSurahDownloadStarted: ((surahId: Int, reciterId: String) -> Unit)? = null,
    private val hasNoNetwork: () -> Boolean = { false },
) : DownloadCoordinatorBridge, Closeable {

    private val executorJob = SupervisorJob(scope?.coroutineContext?.get(Job))
    private val executorScope = CoroutineScope(
        executorJob + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )

    internal val specsByTaskId = ConcurrentHashMap<String, DownloadSpec>()
    internal val titlesByTaskId = ConcurrentHashMap<String, Pair<String, String>>()
    internal val wifiOverrideByTaskId = ConcurrentHashMap<String, Boolean>()
    internal val pausedTaskIds: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())

    /** Whether a download was queued with a batch (`true`) or chosen by itself since (`false`). */
    internal val batchMarks = ConcurrentHashMap<String, Boolean>()
    private val cancelledTaskIds: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())
    private val retryScheduledTaskIds: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())

    private val waitingForNetworkTaskIds: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())
    private var networkWatch: Closeable? = null

    private val runTokens = ConcurrentHashMap<String, Long>()
    private val lastRunToken = AtomicLong(0L)

    private val stateLock = Any()

    /**
     * Held while downloaded text goes into SQLite or its files are removed, so a deleted edition
     * cannot come back from an import that was still running. Taken before [stateLock], never
     * after it, and never on the main thread: importing an edition can take many seconds.
     */
    private val importLock = Any()

    internal val _tasks = MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap())
    val tasks: StateFlow<Map<String, DownloadTaskProjection>> = _tasks.asStateFlow()

    private val _failures = MutableSharedFlow<DownloadTaskProjection>(extraBufferCapacity = 64)

    /** Surah downloads that failed for good; retries, pauses and cancels are not reported. */
    val failures: SharedFlow<DownloadTaskProjection> = _failures.asSharedFlow()

    private val createdAtMs: Long = System.currentTimeMillis()
    internal val pendingStore =
        PendingDownloadStore(File(documentsDir, "downloads/pending-downloads.json"))
    internal val pendingLock = Any()
    private val pendingChanges = Channel<Unit>(Channel.CONFLATED)
    private var pendingStates: Map<String, PendingDownloadState> = emptyMap()
    internal var pendingRestored = false

    init {
        executorScope.launch(start = CoroutineStart.UNDISPATCHED) {
            for (change in pendingChanges) savePendingDownloads()
        }
        executorScope.launch { restorePendingDownloads() }
        scheduler.onEnqueueFailed { taskId, err ->
            executorScope.launch {
                Log.w(TAG, "The download '$taskId' could not be queued", err)
                onWorkerFailed(taskId, DISK_FULL, err.message ?: "The download could not be queued", null)
            }
        }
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
        networkWatch?.close()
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
                isInBatch = batchMarks[st.taskId] == true,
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

    internal fun schedule(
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
        isBatch: Boolean = false,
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
            markBatch(spec.taskId, isBatch, isNew = before[spec.taskId]?.isTerminal != false)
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

    /** A batch does not take back a surah that was chosen by itself and still goes on. */
    private fun markBatch(taskId: String, isBatch: Boolean, isNew: Boolean) {
        if (isBatch && !isNew) return
        val wasInBatch = batchMarks.put(taskId, isBatch) == true
        if (isBatch || !wasInBatch) return
        DownloadWorkerBridge.moveAhead(taskId)
        pendingChanges.trySend(Unit)
    }

    override fun isInBatch(taskId: String): Boolean = batchMarks[taskId] == true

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
        /** One of many that are queued together; a surah chosen by itself does not wait for those. */
        isBatch: Boolean = false,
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
            isBatch = isBatch,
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
            batchMarks.remove(taskId)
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

    /**
     * Removes the records of downloaded surahs whose file is not here. Google's backup brings the records to a new
     * phone but not the audio, and the pages would go on calling those surahs downloaded.
     */
    fun forgetDownloadsWithoutFile(): Int = runCatching {
        val engine = engineProvider()
        engine.listDownloadedSurahs().count { record ->
            !downloadedSurahFile(documentsDir, record.localPath).isFile &&
                engine.removeDownloadedSurah(record.reciterId, record.rewayatId, record.surahNumber)
        }
    }.onFailure { err -> Log.w(TAG, "Could not check the downloaded surahs", err) }.getOrDefault(0)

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
        // Android may start the worker before the unfinished downloads are read back.
        restorePendingDownloads()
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

    override fun onWaitingForNetwork(taskId: String) {
        waitingForNetworkTaskIds.add(taskId)
    }

    /**
     * Another network is in use: starts the downloads whose worker found none that it may use, and with
     * [waitsInVain] all that have not started, because no constraint of theirs is ever met there.
     */
    internal fun onNetworkChanged(waitsInVain: Boolean) {
        executorScope.launch {
            restorePendingDownloads()
            for (task in _tasks.value.values.filter { it.state == DownloadState.PENDING }) {
                val isWaiting = waitingForNetworkTaskIds.remove(task.taskId)
                val spec = specsByTaskId[task.taskId] ?: continue
                if ((!isWaiting && !waitsInVain) || isPaused(task.taskId)) continue
                startNewRun(task.taskId)
                runCatching { schedule(spec, DownloadEnqueuePolicy.REPLACE) }
                    .onFailure { err -> Log.w(TAG, "Could not start '${task.taskId}' on the new network", err) }
            }
        }
    }

    override fun onWorkerStarted(taskId: String) {
        waitingForNetworkTaskIds.remove(taskId)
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

    /** Moves a task to `Failed`, also when Rust already counts it as `Completed`. */
    internal fun failTask(taskId: String, spec: DownloadSpec?, errorCode: String, message: String) {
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
        internal const val TAG = "BayaanDownloadExecutor"
        private const val QCF_FONTS_DIR = "qcf-fonts"
        private const val FILE_TIME_TOLERANCE_MS = 2_000L
        internal const val REPAIR_PLANNED_FILE = "repair-planned"

        // Only used to ask Rust for the directories it plans editions into.
        private const val ANY_TRANSLATION_ID = "saheeh"
        private const val ANY_TAFSEER_ID = "169"

        /** Unprocessable content: Rust's retry policy gives up on it at once. */
        internal val NON_RETRYABLE_HTTP_STATUS: UShort = 422u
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
            ).also { executor -> executor.networkWatch = DownloadNetwork.watch(appCtx, executor::onNetworkChanged) }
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
