package com.bayaan.nativeapp.widget.bayaannow

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import java.util.concurrent.TimeUnit

/** Re-renders `BayaanNowWidget` just after the playing track ends so Pause and the mode of the hour are right. */
class BayaanNowTrackEndWorker(
    context: Context,
    params: WorkerParameters,
) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        // The stored mode still says that the track plays.
        runCatching { WidgetEngineGateway.refreshSnapshotFromEngine(applicationContext) }
        runCatching { GlanceState.push(applicationContext, BayaanNowWidget()) }
        return Result.success()
    }

    companion object {
        const val WORK_NAME = "bayaan-widgets-bayaan-now-track-end"

        fun schedule(context: Context, endMs: Long?, nowMs: Long = System.currentTimeMillis()) {
            val work = WorkManager.getInstance(context)
            if (endMs == null || endMs <= nowMs) {
                work.cancelUniqueWork(WORK_NAME)
                return
            }
            val request = OneTimeWorkRequestBuilder<BayaanNowTrackEndWorker>()
                .setInitialDelay(endMs - nowMs + 1_000L, TimeUnit.MILLISECONDS)
                .build()
            work.enqueueUniqueWork(WORK_NAME, ExistingWorkPolicy.REPLACE, request)
        }
    }
}
