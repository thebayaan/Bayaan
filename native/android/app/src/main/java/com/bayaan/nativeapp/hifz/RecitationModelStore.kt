package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.DownloadPlan
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import java.io.File
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.transformWhile

/** Progress of the one-time model download. It ends with [Ready] or [Failed]. */
sealed interface RecitationDownloadState {
    /** [progress] of all files together, `0f..1f`. */
    data class Downloading(val progress: Float) : RecitationDownloadState
    data object Ready : RecitationDownloadState
    data class Failed(val message: String? = null) : RecitationDownloadState // @ai
}

/** The recitation models on this phone, downloaded by [BayaanDownloadExecutor]. */
internal class RecitationModelStore(
    private val executor: BayaanDownloadExecutor,
    private val engineProvider: () -> BayaanEngine,
    private val isOnline: () -> Boolean = { true },
) {
    /**
     * Downloads the files that are missing. The reader has agreed to the size, so mobile data is used
     * too. Without a connection it fails at once: a queued download would wait for one unseen.
     */
    fun download(includeSecondLook: Boolean): Flow<RecitationDownloadState> = flow {
        var failure: String? = null // @ai
        val taskIds: List<String>? = try {
            val missing = specs(includeSecondLook).filterNot { it.isOnDisk() }
            when {
                missing.isEmpty() -> emptyList()
                !isOnline() -> {
                    failure = "No internet connection" // @ai
                    null
                }
                else -> {
                    val plan = plan(includeSecondLook)
                    executor.enqueuePlan(plan.copy(specs = missing), wifiOnlyOverride = false).map { it.taskId }
                }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            failure = error.message // @ai
            null
        }
        if (taskIds == null) {
            emit(RecitationDownloadState.Failed(failure)) // @ai
            return@flow
        }
        emitAll(
            executor.tasks
                .map { tasks -> downloadStateOf(taskIds.map { tasks[it] }) }
                .transformWhile { state ->
                    emit(state)
                    state is RecitationDownloadState.Downloading
                },
        )
    }

    fun isDownloaded(includeSecondLook: Boolean): Boolean = specs(includeSecondLook).all { it.isOnDisk() }

    /** Size of all the files in megabytes, as the reader is told before the download. */
    fun sizeMb(includeSecondLook: Boolean): Int =
        (specs(includeSecondLook).sumOf { it.expectedBytes?.toLong() ?: 0L } / 1_000_000.0).roundToInt()

    fun remove() = specs(includeSecondLook = true).forEach { File(it.finalPath).delete() }

    private fun plan(includeSecondLook: Boolean): DownloadPlan = engineProvider().downloadPlanTilawaV1Bundle(
        docsDir = executor.documentsDir.absolutePath,
        includeSecondLook = includeSecondLook,
    )

    private fun specs(includeSecondLook: Boolean): List<DownloadSpec> = plan(includeSecondLook).specs

    private fun DownloadSpec.isOnDisk(): Boolean {
        val length = File(finalPath).length()
        return length > 0L && expectedBytes?.toLong().let { it == null || it == length }
    }
}

internal fun downloadStateOf(tasks: List<DownloadTaskProjection?>): RecitationDownloadState = when {
    tasks.all { it?.state == DownloadState.COMPLETED } -> RecitationDownloadState.Ready
    tasks.any { it?.state == DownloadState.FAILED || it?.state == DownloadState.CANCELLED } ->
        // @ai-start
        RecitationDownloadState.Failed(
            tasks.firstNotNullOfOrNull { task -> task?.takeIf { it.state == DownloadState.FAILED }?.errorMessage },
        )
        // @ai-end
    else -> {
        // A file whose size is not known yet counts as a whole one still to come.
        val done = tasks.sumOf { (it?.progress ?: 0f).toDouble() * (it?.bytesTotal ?: 1L) }
        val total = tasks.sumOf { it?.bytesTotal ?: 1L }
        RecitationDownloadState.Downloading((done / total.coerceAtLeast(1L)).toFloat().coerceIn(0f, 1f))
    }
}
