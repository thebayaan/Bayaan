package com.bayaan.nativeapp.data.download

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.ServiceInfo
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
import java.io.File
import kotlinx.coroutines.CancellationException
import okhttp3.OkHttpClient

/**
 * Callback bridge connecting WorkManager's reflection-instantiated [AssetDownloadWorker]
 * directly to Rust's `DownloadCoordinator` via [BayaanDownloadExecutor].
 */
interface DownloadCoordinatorBridge {
    fun isPaused(taskId: String): Boolean
    fun isRetryScheduled(taskId: String): Boolean = false
    fun isCancelled(taskId: String): Boolean = false
    fun ensureTaskRegistered(
        spec: DownloadSpec,
        title: String = spec.taskId,
        subtitle: String = "",
        requireUnmetered: Boolean = !spec.allowCellular,
    )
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
        val url = spec.url
        val partPath = spec.partPath
        val title = inputData.getString(KEY_TITLE) ?: "Downloading"
        val subtitle = inputData.getString(KEY_SUBTITLE).orEmpty()
        val requireUnmetered = inputData.getBoolean(KEY_REQUIRE_UNMETERED, !spec.allowCellular)

        val coordinator = DownloadWorkerBridge.bridge
            ?: return Result.failure(
                workDataOf(
                    KEY_TASK_ID to taskId,
                    KEY_ERROR to "DownloadCoordinator bridge unavailable",
                ),
            )
        val partFile = File(partPath)

        ensureNotificationChannel(applicationContext)
        val notificationId = notificationIdFor(taskId)
        tryPromoteForeground(notificationId, title, progressPercent = -1)

        // Re-register full DownloadSpec across process death (Rust DownloadCoordinator is in-memory).
        coordinator.ensureTaskRegistered(
            spec = spec,
            title = title,
            subtitle = subtitle,
            requireUnmetered = requireUnmetered,
        )
        coordinator.onWorkerStarted(taskId)

        val downloader = ResumableFileDownloader(
            okHttpClient = DownloadWorkerBridge.okHttpClient(applicationContext),
        )

        var retryScheduled = false
        return try {
            val transfer = downloader.downloadToPart(
                url = url,
                partFile = partFile,
                isPaused = { coordinator.isPaused(taskId) },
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
                    tryPromoteForeground(notificationId, title, percent)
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
                    coordinator.onWorkerPaused(taskId)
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
        } catch (cancelled: CancellationException) {
            val resolvedStopReason = resolveStopReason()
            when {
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
        notificationId: Int,
        title: String,
        progressPercent: Int,
    ) {
        val info = createForegroundInfo(notificationId, title, progressPercent)
        try {
            setForeground(info)
        } catch (_: IllegalStateException) {
            // Gracefully continue as standard background work if OS denies FGS promotion.
        }
    }

    private fun createForegroundInfo(
        notificationId: Int,
        title: String,
        progressPercent: Int,
    ): ForegroundInfo {
        val indeterminate = progressPercent < 0
        val builder = NotificationCompat.Builder(applicationContext, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(
                if (indeterminate) "Downloading…" else "$progressPercent%",
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setProgress(100, progressPercent.coerceIn(0, 100), indeterminate)

        val notification = builder.build()
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(
                notificationId,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            ForegroundInfo(notificationId, notification)
        }
    }

    companion object {
        const val CHANNEL_ID: String = "bayaan_offline_downloads"
        const val CHANNEL_NAME: String = "Offline Downloads"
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

        private fun notificationIdFor(taskId: String): Int =
            42_000 + (taskId.hashCode() and 0x0FFF)

        /** API 24-safe notification channel setup (`minSdk = 24`). */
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
                if (manager.getNotificationChannel(CHANNEL_ID) != null) return
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Background downloads for Quran recitations, QCF fonts, translations, and tafaseer"
                    setShowBadge(false)
                }
                manager.createNotificationChannel(channel)
            }
        }
    }
}
