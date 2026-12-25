package com.bayaan.nativeapp.data.download

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import com.bayaan.core.models.DownloadSpec
import java.util.concurrent.TimeUnit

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
