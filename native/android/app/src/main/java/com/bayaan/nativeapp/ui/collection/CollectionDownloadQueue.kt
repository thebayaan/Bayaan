package com.bayaan.nativeapp.ui.collection

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.DownloadStatus
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.ui.settings.DownloadsController
import java.io.File
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/** Hands surah downloads to the download service, or to Rust alone where there is no service. */
internal class CollectionDownloadQueue(
    private val engineProvider: () -> BayaanEngine,
    private val documentsDir: File,
    private val names: CollectionNames,
    private val downloadExecutor: BayaanDownloadExecutor?,
    private val downloadsController: DownloadsController?,
) {
    /** Queues without reloading the download lists. Empty when the surah could not be planned. */
    fun queueSurah(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        title: String?,
        subtitle: String?,
        isBatch: Boolean = false,
    ): List<DownloadStatus> = try {
        val executor = downloadExecutor
        if (executor != null) {
            executor.enqueueSurah(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surah = surahNumber,
                title = title,
                subtitle = subtitle,
                isBatch = isBatch,
            )
        } else {
            val engine = engineProvider()
            val plan = engine.downloadPlanSurah(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surah = surahNumber.toUShort(),
                docsDir = documentsDir.absolutePath,
            )
            engine.downloadEnqueuePlan(plan)
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        Log.w("CollectionController", "Queueing a surah download failed", error)
        emptyList()
    }

    /** Queues every item; the caller reloads the download lists. */
    suspend fun queueAll(items: List<Triple<String, String?, Int>>): BulkDownloadResult {
        val engine = engineProvider()
        val isArabic = names.resolveIsArabic(engine)
        val surahsMap = names.cachedSurahsById.ifEmpty {
            runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
        }
        val taskIds = LinkedHashSet<String>()
        var queued = 0
        var unqueued = 0
        for ((reciterId, rewayatId, surahNumber) in items) {
            currentCoroutineContext().ensureActive()
            val surahTitle = names.surahDisplayName(surahsMap[surahNumber], surahNumber, isArabic)
            val reciterName = names.resolveReciterName(engine, reciterId, null, emptyMap(), isArabic)
            val statuses = queueSurah(reciterId, rewayatId, surahNumber, surahTitle, reciterName, isBatch = items.size > 1)
            if (statuses.isEmpty()) {
                unqueued++
            } else {
                queued++
                statuses.forEach { taskIds += it.taskId }
            }
        }
        return BulkDownloadResult(taskIds.toList(), surahs = queued, unqueued = unqueued)
    }

    fun pause(taskId: String) {
        when {
            downloadsController != null -> downloadsController.pause(taskId)
            downloadExecutor != null -> downloadExecutor.pause(taskId)
            else -> runCatching { engineProvider().downloadPause(taskId) }
        }
    }

    fun resume(taskId: String) {
        when {
            downloadsController != null -> downloadsController.resume(taskId)
            downloadExecutor != null -> downloadExecutor.resume(taskId)
            else -> runCatching { engineProvider().downloadResume(taskId) }
        }
    }

    fun cancel(taskId: String) {
        when {
            downloadsController != null -> downloadsController.cancel(taskId)
            downloadExecutor != null -> downloadExecutor.cancel(taskId)
            else -> runCatching { engineProvider().downloadCancel(taskId) }
        }
    }
}
