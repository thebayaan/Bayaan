package com.bayaan.nativeapp.data.download

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.annotation.VisibleForTesting
import androidx.core.app.NotificationCompat
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.ForegroundInfo
import androidx.work.ListenableWorker
import androidx.work.WorkInfo
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import com.bayaan.core.models.DownloadCommitAction
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadRetryDecision
import com.bayaan.core.models.DownloadSpec
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.core.BayaanApplication
import java.io.File
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import okhttp3.OkHttpClient

/**
 * Content of the one notification all downloads share.
 *
 * @property percent progress of an item made of several downloads, or `null` when the worker's
 * own byte progress is the item's progress.
 */
data class DownloadNotificationSummary(
    val title: String,
    val hasOtherDownloads: Boolean,
    val percent: Int? = null,
)

/**
 * Callback bridge connecting WorkManager's reflection-instantiated [AssetDownloadWorker]
 * directly to Rust's `DownloadCoordinator` via [BayaanDownloadExecutor].
 */
interface DownloadCoordinatorBridge {
    fun isPaused(taskId: String): Boolean
    fun isRetryScheduled(taskId: String): Boolean = false
    fun isCancelled(taskId: String): Boolean = false

    /** Whether [taskId] was queued with many others, which a surah chosen by itself does not wait for. */
    fun isInBatch(taskId: String): Boolean = false

    /**
     * Changes each time the task is started again (resumed, or downloaded again after it ended).
     * A worker that sees another value than at its start was replaced and must leave the task and
     * its `.part` file alone.
     */
    fun runToken(taskId: String): Long = 0L

    /** Number of the page after [pageJson] of a tafseer chapter, `null` after the last one. */
    fun nextTafseerPage(pageJson: String): Int? = null

    /** App language for notification texts; the application context may follow the system's. */
    fun languageTag(): String? = null
    fun notificationSummary(taskId: String): DownloadNotificationSummary? = null
    fun ensureTaskRegistered(
        spec: DownloadSpec,
        title: String = spec.taskId,
        subtitle: String = "",
        requireUnmetered: Boolean = !spec.allowCellular,
    )
    /** The worker found no network it may use and ends; [taskId] starts once there is one. */
    fun onWaitingForNetwork(taskId: String) = Unit
    fun onWorkerStarted(taskId: String)
    fun onWorkerProgress(taskId: String, bytesDone: Long, bytesTotal: Long?)
    fun onWorkerStaged(taskId: String, headerExpectedBytes: Long?): DownloadCommitAction
    fun onWorkerPaused(taskId: String)
    fun onWorkerPreempted(taskId: String) = Unit
    fun onWorkerFailed(
        taskId: String,
        errorCode: String,
        errorMessage: String,
        httpStatusCode: Int?,
    ): DownloadRetryDecision

    fun onWorkerCancelled(taskId: String)
    fun scheduleRetry(taskId: String, delayMs: Long)
}

/**
 * Process-wide runtime bridge connecting [AssetDownloadWorker] to the configured [OkHttpClient]
 * and [DownloadCoordinatorBridge] ([BayaanDownloadExecutor]).
 */
object DownloadWorkerBridge {
    @Volatile
    private var configuredClient: OkHttpClient? = null

    @Volatile
    var bridge: DownloadCoordinatorBridge? = null

    fun configureClient(client: OkHttpClient) {
        configuredClient = client
    }

    fun okHttpClient(context: Context): OkHttpClient =
        configuredClient ?: BayaanOkHttpFactory.createClient(cacheDir = context.cacheDir).also {
            configuredClient = it
        }

    // Fonts and text must not wait behind the recitations.
    private val audioQueue = AudioTransferQueue()
    private val otherSlots = Semaphore(4)
    private val taskLocks = ConcurrentHashMap<String, Mutex>()
    private val lastNotificationUpdateMs = AtomicLong(0L)

    /**
     * Runs [transfer] when its turn comes. Two workers of the same task never overlap: a replaced
     * one can still be winding down when its successor starts, and both write the same file.
     */
    internal suspend fun <T> withTransferSlot(spec: DownloadSpec, transfer: suspend () -> T): T {
        val taskLock = taskLocks.getOrPut(spec.taskId) { Mutex() }
        return taskLock.withLock {
            when (spec.kind) {
                DownloadKind.SURAH_AUDIO, DownloadKind.ADHKAR_AUDIO ->
                    audioQueue.run(spec.taskId, { bridge?.isInBatch(spec.taskId) == true }, transfer)
                else -> otherSlots.withPermit { transfer() }
            }
        }
    }

    /** A recitation that waits with its batch was chosen by itself. */
    internal fun moveAhead(taskId: String) = audioQueue.moveAhead(taskId)

    /** At most one progress update a second for the notification all workers share. */
    internal fun tryClaimNotificationUpdate(nowMs: Long = System.currentTimeMillis()): Boolean {
        val last = lastNotificationUpdateMs.get()
        val isDue = nowMs < last || nowMs - last >= NOTIFICATION_UPDATE_INTERVAL_MS
        return isDue && lastNotificationUpdateMs.compareAndSet(last, nowMs)
    }

    private const val NOTIFICATION_UPDATE_INTERVAL_MS = 1_000L
}

/**
 * Thin AndroidX WorkManager [CoroutineWorker] executing a single Rust-planned `DownloadSpec`.
 *
 * Strictly performs platform transport + foreground data-sync notification lifecycle:
 * - Reads `taskId`, `url`, and `partPath` directly from Rust `DownloadSpec` inputs.
 * - Streams bytes into `partPath` via [ResumableFileDownloader] (HTTP `Range` resume).
 * - Delegates verification, SHA-256 checking, atomic `.part -> finalPath` commit, and
 *   exponential retry/backoff decisions 100% to Rust `DownloadCoordinator` via [DownloadWorkerBridge.bridge].
 */
class AssetDownloadWorker(
    appContext: Context,
    params: WorkerParameters,
) : CoroutineWorker(appContext, params) {

    @VisibleForTesting
    internal var stopReasonOverride: Int? = null

    override suspend fun doWork(): Result {
        val spec = readDownloadSpec(inputData)
            ?: return Result.failure(workDataOf(KEY_ERROR to "Missing or invalid Rust DownloadSpec inputs"))
        val taskId = spec.taskId
        val title = inputData.getString(KEY_TITLE) ?: taskId
        val subtitle = inputData.getString(KEY_SUBTITLE).orEmpty()
        val requireUnmetered = inputData.getBoolean(KEY_REQUIRE_UNMETERED, !spec.allowCellular)

        val coordinator = DownloadWorkerBridge.bridge
            ?: return if ((applicationContext as? BayaanApplication)?.startupError != null) {
                Result.retry()
            } else Result.failure(
                workDataOf(
                    KEY_TASK_ID to taskId,
                    KEY_ERROR to "DownloadCoordinator bridge unavailable",
                ),
            )
        val partFile = File(spec.partPath)
        val runToken = coordinator.runToken(taskId)
        fun isReplaced(): Boolean = coordinator.runToken(taskId) != runToken

        // Re-register full DownloadSpec across process death (Rust DownloadCoordinator is in-memory).
        coordinator.ensureTaskRegistered(
            spec = spec,
            title = title,
            subtitle = subtitle,
            requireUnmetered = requireUnmetered,
        )

        if (!DownloadNetwork.mayStart(applicationContext, requireUnmetered)) {
            coordinator.onWaitingForNetwork(taskId)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) return Result.retry()
            // Queued anew it gets the network type that Android waits for.
            if (!coordinator.isPaused(taskId)) coordinator.scheduleRetry(taskId, 0L)
            return Result.success(workDataOf(KEY_TASK_ID to taskId, KEY_RETRY_SCHEDULED to true))
        }

        val downloader = ResumableFileDownloader(
            okHttpClient = DownloadWorkerBridge.okHttpClient(applicationContext),
        )

        var retryScheduled = false
        return try {
            val texts = localizedContext(applicationContext, coordinator.languageTag())
            ensureNotificationChannel(texts)
            // Also while waiting for a slot: the app may be in the background when its turn comes,
            // and a foreground service cannot be started from there.
            tryPromoteForeground(texts, coordinator.notificationSummary(taskId), title, -1)

            DownloadWorkerBridge.withTransferSlot(spec) {
                currentCoroutineContext().ensureActive()
                if (coordinator.isCancelled(taskId)) {
                    coordinator.onWorkerCancelled(taskId)
                    partFile.delete()
                    return@withTransferSlot Result.failure(
                        workDataOf(KEY_TASK_ID to taskId, KEY_ERROR to "cancelled"),
                    )
                }
                coordinator.onWorkerStarted(taskId)

                val transfer = downloader.downloadSpecToPart(
                    spec = spec,
                    isPaused = { coordinator.isPaused(taskId) },
                    nextTafseerPage = coordinator::nextTafseerPage,
                    onProgress = { downloaded, total ->
                        val percent = if (total != null && total > 0L) {
                            ((downloaded * 100L) / total).toInt().coerceIn(0, 100)
                        } else {
                            -1
                        }
                        coordinator.onWorkerProgress(taskId, downloaded, total)
                        setProgress(
                            workDataOf(
                                KEY_TASK_ID to taskId,
                                KEY_BYTES_DOWNLOADED to downloaded,
                                KEY_TOTAL_BYTES to (total ?: -1L),
                                KEY_PROGRESS_PERCENT to percent,
                            ),
                        )
                        if (DownloadWorkerBridge.tryClaimNotificationUpdate()) {
                            tryPromoteForeground(texts, coordinator.notificationSummary(taskId), title, percent)
                        }
                    },
                )

                when (transfer) {
                    is TransferResult.Staged -> {
                        when (val commitAction = coordinator.onWorkerStaged(taskId, transfer.headerExpectedBytes)) {
                            is DownloadCommitAction.CommitAtomicRename -> Result.success(
                                workDataOf(
                                    KEY_TASK_ID to taskId,
                                    KEY_BYTES_DOWNLOADED to commitAction.verifiedBytes.toLong(),
                                    KEY_TOTAL_BYTES to commitAction.verifiedBytes.toLong(),
                                    KEY_PROGRESS_PERCENT to 100,
                                ),
                            )

                            is DownloadCommitAction.AlreadyComplete -> Result.success(
                                workDataOf(
                                    KEY_TASK_ID to taskId,
                                    KEY_BYTES_DOWNLOADED to commitAction.verifiedBytes.toLong(),
                                    KEY_TOTAL_BYTES to commitAction.verifiedBytes.toLong(),
                                    KEY_PROGRESS_PERCENT to 100,
                                ),
                            )

                            is DownloadCommitAction.DeleteCorruptAndFail -> Result.failure(
                                workDataOf(
                                    KEY_TASK_ID to taskId,
                                    KEY_ERROR to commitAction.reason,
                                ),
                            )
                        }
                    }

                    is TransferResult.Paused -> {
                        if (!isReplaced()) coordinator.onWorkerPaused(taskId)
                        // Return success so WorkManager does not auto-retry a user-paused item.
                        Result.success(
                            workDataOf(
                                KEY_TASK_ID to taskId,
                                KEY_PAUSED to true,
                                KEY_BYTES_DOWNLOADED to transfer.bytesDownloaded,
                                KEY_TOTAL_BYTES to (transfer.totalBytes ?: -1L),
                            ),
                        )
                    }

                    is TransferResult.Failed -> {
                        if (isReplaced()) {
                            return@withTransferSlot Result.success(workDataOf(KEY_TASK_ID to taskId))
                        }
                        val decision = coordinator.onWorkerFailed(
                            taskId = taskId,
                            errorCode = transfer.errorCode,
                            errorMessage = transfer.message,
                            httpStatusCode = transfer.httpStatusCode,
                        )
                        when (decision) {
                            is DownloadRetryDecision.Retry -> {
                                retryScheduled = true
                                coordinator.scheduleRetry(taskId, decision.delayMs.toLong())
                                Result.success(
                                    workDataOf(
                                        KEY_TASK_ID to taskId,
                                        KEY_RETRY_SCHEDULED to true,
                                    ),
                                )
                            }

                            is DownloadRetryDecision.GiveUp -> {
                                if (partFile.exists()) {
                                    partFile.delete()
                                }
                                Result.failure(
                                    workDataOf(
                                        KEY_TASK_ID to taskId,
                                        KEY_ERROR to decision.reason,
                                    ),
                                )
                            }
                        }
                    }
                }
            }
        } catch (cancelled: CancellationException) {
            val resolvedStopReason = resolveStopReason()
            when {
                isReplaced() -> Unit
                coordinator.isPaused(taskId) -> {
                    coordinator.onWorkerPaused(taskId)
                }
                retryScheduled || coordinator.isRetryScheduled(taskId) -> {
                    // Delayed retry handoff in progress — NEVER cancel Rust task or delete resumable `.part`.
                }
                coordinator.isCancelled(taskId) ||
                    resolvedStopReason == WorkInfo.STOP_REASON_CANCELLED_BY_APP -> {
                    coordinator.onWorkerCancelled(taskId)
                    if (partFile.exists()) {
                        partFile.delete()
                    }
                }
                else -> {
                    // OS constraint loss (e.g. Wi-Fi disconnect under NetworkType.UNMETERED),
                    // execution timeout, or Doze preemption: preserve `.part` bytes on disk and
                    // keep the Rust task non-terminal so WorkManager resumes seamlessly via HTTP Range.
                    coordinator.onWorkerPreempted(taskId)
                }
            }
            throw cancelled
        }
    }

    private fun resolveStopReason(): Int =
        stopReasonOverride ?: if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            Api31StopReasonHelper.read(this)
        } else {
            WorkInfo.STOP_REASON_UNKNOWN
        }

    private suspend fun tryPromoteForeground(
        texts: Context,
        summary: DownloadNotificationSummary?,
        fallbackTitle: String,
        progressPercent: Int,
    ) {
        val info = createForegroundInfo(texts, summary, fallbackTitle, progressPercent)
        try {
            setForeground(info)
        } catch (_: IllegalStateException) {
            // Gracefully continue as standard background work if OS denies FGS promotion.
        }
    }

    private fun createForegroundInfo(
        texts: Context,
        summary: DownloadNotificationSummary?,
        fallbackTitle: String,
        progressPercent: Int,
    ): ForegroundInfo {
        // A download that was given no title carries its task id in place of one.
        val taskId = inputData.getString(KEY_TASK_ID)
        val itemTitle = (summary?.title ?: fallbackTitle).takeIf { it.isNotBlank() && it != taskId }
        val percent = summary?.percent ?: progressPercent
        val indeterminate = percent < 0
        val inProgress = texts.getString(R.string.download_in_progress)
        val hasOtherDownloads = summary?.hasOtherDownloads == true
        val contentText = when {
            hasOtherDownloads -> itemTitle
            indeterminate -> inProgress.takeIf { itemTitle != null }
            else -> texts.getString(R.string.download_percent, percent)
        }
        val builder = NotificationCompat.Builder(applicationContext, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(if (hasOtherDownloads || itemTitle == null) inProgress else itemTitle)
            .setContentText(contentText)
            .setContentIntent(openAppIntent())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setProgress(100, percent.coerceIn(0, 100), indeterminate)

        val notification = builder.build()
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            ForegroundInfo(NOTIFICATION_ID, notification)
        }
    }

    private fun openAppIntent(): PendingIntent? {
        val launch = applicationContext.packageManager
            .getLaunchIntentForPackage(applicationContext.packageName) ?: return null
        return PendingIntent.getActivity(
            applicationContext,
            NOTIFICATION_ID,
            launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    companion object {
        const val CHANNEL_ID: String = "bayaan_offline_downloads"

        /** One id for every worker, so a batch shows one notification instead of one per file. */
        internal const val NOTIFICATION_ID: Int = 42_000
        const val WORK_TAG_ALL: String = "bayaan_download_all"

        const val KEY_TASK_ID: String = "task_id"
        const val KEY_URL: String = "url"
        const val KEY_PART_PATH: String = "part_path"
        const val KEY_FINAL_PATH: String = "final_path"
        const val KEY_RELATIVE_PATH: String = "relative_path"
        const val KEY_KIND: String = "kind"
        const val KEY_EXPECTED_BYTES: String = "expected_bytes"
        const val KEY_EXPECTED_SHA256: String = "expected_sha256"
        const val KEY_ALLOW_CELLULAR: String = "allow_cellular"
        const val KEY_METADATA_JSON: String = "metadata_json"
        const val KEY_TITLE: String = "title"
        const val KEY_SUBTITLE: String = "subtitle"
        const val KEY_REQUIRE_UNMETERED: String = "require_unmetered"
        const val KEY_BYTES_DOWNLOADED: String = "bytes_downloaded"
        const val KEY_TOTAL_BYTES: String = "total_bytes"
        const val KEY_PROGRESS_PERCENT: String = "progress_percent"
        const val KEY_PAUSED: String = "paused"
        const val KEY_RETRY_SCHEDULED: String = "retry_scheduled"
        const val KEY_ERROR: String = "error"

        fun uniqueWorkName(taskId: String): String = "bayaan_dl_$taskId"

        /**
         * Serializes all 10 Rust [DownloadSpec] fields plus UI labels and network constraint into
         * WorkManager [Data] so process-death restarts reconstruct and re-register the exact spec.
         */
        fun buildInputData(
            spec: DownloadSpec,
            title: String,
            subtitle: String = "",
            requireUnmetered: Boolean = !spec.allowCellular,
        ): Data {
            val builder = Data.Builder()
                .putString(KEY_TASK_ID, spec.taskId)
                .putString(KEY_KIND, spec.kind.name)
                .putString(KEY_URL, spec.url)
                .putString(KEY_PART_PATH, spec.partPath)
                .putString(KEY_FINAL_PATH, spec.finalPath)
                .putString(KEY_RELATIVE_PATH, spec.relativePath)
                .putBoolean(KEY_ALLOW_CELLULAR, spec.allowCellular)
                .putString(KEY_METADATA_JSON, spec.metadataJson)
                .putString(KEY_TITLE, title)
                .putString(KEY_SUBTITLE, subtitle)
                .putBoolean(KEY_REQUIRE_UNMETERED, requireUnmetered)
            spec.expectedBytes?.let { builder.putString(KEY_EXPECTED_BYTES, it.toString()) }
            spec.expectedSha256?.let { builder.putString(KEY_EXPECTED_SHA256, it) }
            return builder.build()
        }

        /** Reconstructs the full Rust [DownloadSpec] from WorkManager [Data]. */
        fun readDownloadSpec(data: Data): DownloadSpec? {
            val taskId = data.getString(KEY_TASK_ID)?.takeIf { it.isNotBlank() } ?: return null
            val url = data.getString(KEY_URL)?.takeIf { it.isNotBlank() } ?: return null
            val partPath = data.getString(KEY_PART_PATH)?.takeIf { it.isNotBlank() } ?: return null
            val finalPath = data.getString(KEY_FINAL_PATH)?.takeIf { it.isNotBlank() }
                ?: partPath.removeSuffix(".part")
            val kindName = data.getString(KEY_KIND)?.takeIf { it.isNotBlank() } ?: return null
            val kind = DownloadKind.entries.firstOrNull { it.name == kindName } ?: return null
            val relativePath = data.getString(KEY_RELATIVE_PATH)?.takeIf { it.isNotBlank() }
                ?: File(finalPath).name
            val expectedBytes = data.getString(KEY_EXPECTED_BYTES)?.toULongOrNull()
                ?: data.getLong(KEY_EXPECTED_BYTES, -1L).takeIf { it > 0L }?.toULong()
            val expectedSha256 = data.getString(KEY_EXPECTED_SHA256)?.takeIf { it.isNotBlank() }
            val allowCellular = data.getBoolean(KEY_ALLOW_CELLULAR, true)
            val metadataJson = data.getString(KEY_METADATA_JSON) ?: "{}"
            return DownloadSpec(
                taskId = taskId,
                kind = kind,
                url = url,
                partPath = partPath,
                finalPath = finalPath,
                relativePath = relativePath,
                expectedBytes = expectedBytes,
                expectedSha256 = expectedSha256,
                allowCellular = allowCellular,
                metadataJson = metadataJson,
            )
        }

        private fun localizedContext(context: Context, languageTag: String?): Context {
            if (languageTag.isNullOrBlank()) return context
            val config = Configuration(context.resources.configuration)
            config.setLocale(Locale.forLanguageTag(languageTag))
            return context.createConfigurationContext(config)
        }

        /**
         * API 24-safe notification channel setup (`minSdk = 24`). Creating a channel that exists
         * updates its name, so it follows the language of [context].
         */
        fun ensureNotificationChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            Api26NotificationHelper.ensureChannel(context)
        }

        @RequiresApi(Build.VERSION_CODES.S)
        private object Api31StopReasonHelper {
            fun read(worker: ListenableWorker): Int = worker.stopReason
        }

        @RequiresApi(Build.VERSION_CODES.O)
        private object Api26NotificationHelper {
            fun ensureChannel(context: Context) {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    context.getString(R.string.downloads_channel_name),
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = context.getString(R.string.downloads_channel_description)
                    setShowBadge(false)
                }
                manager.createNotificationChannel(channel)
            }
        }
    }
}
