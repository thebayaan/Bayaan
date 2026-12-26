package com.bayaan.nativeapp.ui.collection

import android.content.Context
import android.util.Log
import android.widget.Toast
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.BayaanStrings
import java.util.WeakHashMap
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

internal enum class CollectionDownloadKind { PLAYLIST, LOVED, SINGLE }

/** Where a batch of downloads stands. */
sealed interface DownloadBatchOutcome {
    data class Pending(val done: Int, val total: Int) : DownloadBatchOutcome
    data class Finished(val downloaded: Int, val failed: Int, val cancelled: Int) : DownloadBatchOutcome
}

/**
 * The state of the batch [taskIds]. A task waiting for a retry is PENDING and a paused one is not over;
 * a task that is no longer listed was cancelled. [unqueued] surahs could not be queued, so they failed.
 */
internal fun summarise(
    taskIds: List<String>,
    tasks: Map<String, DownloadTaskProjection>,
    unqueued: Int = 0,
): DownloadBatchOutcome {
    var downloaded = 0
    var failed = unqueued
    var cancelled = 0
    taskIds.forEach { id ->
        when (tasks[id]?.state) {
            DownloadState.COMPLETED -> downloaded++
            DownloadState.FAILED -> failed++
            DownloadState.CANCELLED, null -> cancelled++
            DownloadState.PENDING, DownloadState.DOWNLOADING, DownloadState.VERIFYING, DownloadState.PAUSED -> Unit
        }
    }
    val done = downloaded + failed + cancelled
    val total = taskIds.size + unqueued
    return if (done < total) {
        DownloadBatchOutcome.Pending(done, total)
    } else {
        DownloadBatchOutcome.Finished(downloaded, failed, cancelled)
    }
}

internal data class DownloadMessage(val title: String, val body: String) {
    val text: String get() = "$title\n$body"
}

/**
 * What to say once a batch is over (`PlaylistContextSheet.tsx`, `loved.tsx`, `downloadFailedToast.ts`);
 * null when there is nothing to tell, such as after the user cancelled. [name] is the playlist, or the
 * surah of a single download, which only speaks up when it failed.
 */
internal fun messageFor(
    outcome: DownloadBatchOutcome.Finished,
    kind: CollectionDownloadKind,
    name: String,
    offline: Boolean,
    strings: BayaanStrings,
): DownloadMessage? {
    val downloaded = outcome.downloaded
    val failed = outcome.failed
    if (failed == 0 && (downloaded == 0 || outcome.cancelled > 0)) return null
    fun number(value: Int) = strings.formatNumber(value)
    return when (kind) {
        CollectionDownloadKind.SINGLE -> if (failed == 0) {
            null
        } else {
            DownloadMessage(
                strings.format("sheets:options.downloadFailedTitle", mapOf("surah" to name)),
                strings.get(
                    if (offline) "sheets:options.downloadOfflineHint" else "sheets:options.downloadFailedHint",
                ),
            )
        }

        CollectionDownloadKind.PLAYLIST -> when {
            failed == 0 -> DownloadMessage(
                strings.get("sheets:playlistContext.completeTitle"),
                strings.plural(
                    "sheets:playlistContext.completeMessage",
                    downloaded.toLong(),
                    mapOf("count" to number(downloaded), "name" to name),
                ),
            )
            downloaded > 0 -> DownloadMessage(
                strings.get("sheets:playlistContext.partialTitle"),
                strings.format(
                    "sheets:playlistContext.partialMessage",
                    mapOf("downloaded" to number(downloaded), "total" to number(downloaded + failed), "name" to name),
                ),
            )
            else -> DownloadMessage(
                strings.get("sheets:playlistContext.failedTitle"),
                strings.get(
                    if (offline) "sheets:options.downloadOfflineHint" else "sheets:playlistContext.failedMessage",
                ),
            )
        }

        CollectionDownloadKind.LOVED -> when {
            failed == 0 -> DownloadMessage(
                strings.get("collection:lovedScreen.downloadCompleteTitle"),
                strings.get("collection:lovedScreen.downloadCompleteMessage"),
            )
            downloaded > 0 -> DownloadMessage(
                strings.get("collection:lovedScreen.downloadPartialTitle"),
                strings.format(
                    "collection:lovedScreen.downloadPartialMessage",
                    mapOf("downloaded" to number(downloaded), "failed" to number(failed)),
                ),
            )
            else -> DownloadMessage(
                strings.get("collection:lovedScreen.downloadErrorTitle"),
                strings.get(
                    if (offline) {
                        "sheets:options.downloadOfflineHint"
                    } else {
                        "collection:lovedScreen.downloadFailedMessage"
                    },
                ),
            )
        }
    }
}

/** The disabled menu row shown while a batch runs. */
internal fun batchMenuLabel(strings: BayaanStrings, progress: DownloadBatchOutcome.Pending): String =
    if (progress.total == 0) {
        strings.get("common:status.downloading")
    } else {
        strings.plural(
            "sheets:playlistContext.itemsProgress",
            progress.total.toLong(),
            mapOf("current" to strings.formatNumber(progress.done), "count" to strings.formatNumber(progress.total)),
        )
    }

/** The surahs a download request still has to fetch. */
internal data class CollectionDownloadSelection(
    val items: List<Triple<String, String?, Int>>,
    /** The list itself holds nothing, so "already downloaded" would be wrong. */
    val listIsEmpty: Boolean = false,
)

internal class CollectionDownloadRequest(
    val kind: CollectionDownloadKind,
    val name: String,
    val appContext: Context,
    val strings: BayaanStrings,
    val isOffline: () -> Boolean,
    val select: suspend () -> CollectionDownloadSelection,
    val enqueue: suspend (List<Triple<String, String?, Int>>) -> BulkDownloadResult,
)

/**
 * Queues bulk downloads and reports how they went. It lives as long as the process, so leaving the
 * screen neither drops the surahs that are not queued yet nor the message at the end.
 */
internal class CollectionDownloadBatches(private val tasks: StateFlow<Map<String, DownloadTaskProjection>>) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private val _running = MutableStateFlow<Map<String, DownloadBatchOutcome.Pending>>(emptyMap())

    /** Batches under way by key. Their total is 0 while they are still being queued. */
    val running: StateFlow<Map<String, DownloadBatchOutcome.Pending>> = _running.asStateFlow()

    /** Does nothing while the batch [key] is under way. */
    fun start(key: String, request: CollectionDownloadRequest) {
        if (key in _running.value) return
        _running.update { it + (key to DownloadBatchOutcome.Pending(0, 0)) }
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            try {
                run(key, request)
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                Log.w("CollectionDownloads", "A bulk download failed", error)
                toast(request, request.strings.get("common:status.error", "Something went wrong"))
            } finally {
                _running.update { it - key }
            }
        }
    }

    private suspend fun run(key: String, request: CollectionDownloadRequest) {
        val strings = request.strings
        val selection = request.select()
        if (selection.items.isEmpty()) {
            nothingToDo(request, selection.listIsEmpty)
            return
        }
        // Offline, WorkManager keeps the downloads until the network returns.
        val offline = request.isOffline()
        if (offline) {
            toast(request, strings.get("sheets:options.downloadOfflineHint"))
        } else {
            when (request.kind) {
                CollectionDownloadKind.PLAYLIST ->
                    toast(request, strings.get("sheets:playlistContext.downloadingPlaylist"))
                CollectionDownloadKind.LOVED -> toast(request, strings.get("common:status.downloading"))
                CollectionDownloadKind.SINGLE -> Unit
            }
        }
        val queued = request.enqueue(selection.items.distinct())
        // Offline, queued downloads wait for the network. A single queued surah needs no watching:
        // MainActivity tells every failed task. Surahs that could not be queued at all have failed.
        if (queued.taskIds.isNotEmpty() && (offline || request.kind == CollectionDownloadKind.SINGLE)) return
        val finished = tasks.first { current ->
            val outcome = summarise(queued.taskIds, current, queued.unqueued)
            if (outcome is DownloadBatchOutcome.Pending) _running.update { it + (key to outcome) }
            outcome is DownloadBatchOutcome.Finished
        }.let { summarise(queued.taskIds, it, queued.unqueued) as DownloadBatchOutcome.Finished }
        messageFor(finished, request.kind, request.name, request.isOffline(), strings)
            ?.let { toast(request, it.text) }
    }

    private fun nothingToDo(request: CollectionDownloadRequest, listIsEmpty: Boolean) {
        val (title, body) = when (request.kind) {
            CollectionDownloadKind.PLAYLIST -> if (listIsEmpty) {
                "sheets:playlistContext.emptyTitle" to "sheets:playlistContext.emptyMessage"
            } else {
                "sheets:playlistContext.alreadyDownloadedTitle" to "sheets:playlistContext.alreadyDownloadedMessage"
            }
            CollectionDownloadKind.LOVED ->
                "collection:lovedScreen.alreadyDownloadedTitle" to "collection:lovedScreen.alreadyDownloadedMessage"
            CollectionDownloadKind.SINGLE -> return
        }
        toast(request, DownloadMessage(request.strings.get(title), request.strings.get(body)).text)
    }

    private fun toast(request: CollectionDownloadRequest, text: String) {
        Toast.makeText(request.appContext, text, Toast.LENGTH_LONG).show()
    }

    companion object {
        private val byExecutor = WeakHashMap<BayaanDownloadExecutor, CollectionDownloadBatches>()

        /** One per executor, so a batch is still known when the screen is opened again. */
        @Synchronized
        fun of(executor: BayaanDownloadExecutor): CollectionDownloadBatches =
            byExecutor.getOrPut(executor) { CollectionDownloadBatches(executor.tasks) }
    }
}
