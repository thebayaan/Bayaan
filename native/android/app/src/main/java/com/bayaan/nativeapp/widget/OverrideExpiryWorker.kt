package com.bayaan.nativeapp.widget

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.bayaan.core.ffi.FfiWidgetKind
import java.util.concurrent.TimeUnit

/**
 * Re-renders playback-driven widgets once a 60s optimistic [PlaybackOverride] expires or
 * once a playing track reaches its computed end without the app open.
 */
class OverrideExpiryWorker(
    context: Context,
    params: WorkerParameters,
) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val app = applicationContext
        runCatching { WidgetEngineGateway.refreshSnapshotFromEngine(app) }
        // Continue Listening goes last: it re-arms the track-end run, which cancels this one when it is that run.
        val (continueListening, others) = BayaanWidgetSyncManager.PLAYBACK_WIDGET_KINDS
            .partition { it == FfiWidgetKind.CONTINUE_LISTENING }
        BayaanWidgetSyncManager.reloadWidgets(app, others + continueListening)
        return Result.success()
    }

    companion object {
        const val WORK_NAME = "bayaan-widgets-override-expiry"
        const val TRACK_END_WORK_NAME = "bayaan-widgets-track-end"

        /** Replaces any pending override-expiry run so only the latest tap's expiry fires. */
        fun schedule(context: Context) {
            val request = OneTimeWorkRequestBuilder<OverrideExpiryWorker>()
                .setInitialDelay(PlaybackOverrideState.OVERRIDE_TTL_MS + 1_000L, TimeUnit.MILLISECONDS)
                .build()
            WorkManager.getInstance(context.applicationContext)
                .enqueueUniqueWork(WORK_NAME, ExistingWorkPolicy.REPLACE, request)
        }

        /**
         * Re-renders just after the computed track end so the remaining-time countdown stops
         * at zero even if the app process is gone and no fresh snapshot arrives.
         */
        fun scheduleTrackEnd(context: Context, delayMs: Long) {
            val clampedDelay = delayMs.coerceAtLeast(1_000L)
            val request = OneTimeWorkRequestBuilder<OverrideExpiryWorker>()
                .setInitialDelay(clampedDelay, TimeUnit.MILLISECONDS)
                .build()
            WorkManager.getInstance(context.applicationContext)
                .enqueueUniqueWork(TRACK_END_WORK_NAME, ExistingWorkPolicy.REPLACE, request)
        }

        fun cancelTrackEnd(context: Context) {
            WorkManager.getInstance(context.applicationContext)
                .cancelUniqueWork(TRACK_END_WORK_NAME)
        }
    }
}
