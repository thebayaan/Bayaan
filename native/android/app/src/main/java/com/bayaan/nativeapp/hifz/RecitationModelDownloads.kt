// @ai-generated
package com.bayaan.nativeapp.hifz

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch

/**
 * The model downloads under way. Each one is followed in [scope] and not by the start that asked for it, so a
 * start that is cancelled leaves it to end and be reported, as with `engineHost.ts`. A start that comes while
 * it runs waits for the same one.
 */
internal class RecitationModelDownloads(
    private val scope: CoroutineScope,
    private val download: (includeSecondLook: Boolean) -> Flow<RecitationDownloadState>,
    private val nowMs: () -> Long,
    /** Called once when a download to be reported ends, before those waiting for it go on. */
    private val report: (end: RecitationDownloadState, durationMs: Long) -> Unit,
) {
    private class Running {
        val state = MutableStateFlow<RecitationDownloadState>(RecitationDownloadState.Downloading(0f))
        var isReported = false
    }

    /** By whether they include the second model. It is the lock for itself and for [Running.isReported]. */
    private val running = HashMap<Boolean, Running>()

    /**
     * The download of these files, begun if none is under way: its progress, then [RecitationDownloadState.Ready]
     * or [RecitationDownloadState.Failed]. [reported] is false for a start that sends no events.
     */
    fun join(includeSecondLook: Boolean, reported: Boolean): StateFlow<RecitationDownloadState> =
        synchronized(running) {
            val joined = running[includeSecondLook] ?: Running().also { begun ->
                running[includeSecondLook] = begun
                val startedMs = nowMs()
                scope.launch { follow(includeSecondLook, begun, startedMs) }
            }
            // A download under way with the second model brings these files too, and is reported itself.
            val isCounted = !includeSecondLook && running.containsKey(true)
            if (reported && !isCounted) joined.isReported = true
            joined.state.asStateFlow()
        }

    private suspend fun follow(includeSecondLook: Boolean, current: Running, startedMs: Long) {
        val end = try {
            download(includeSecondLook)
                .onEach { if (it is RecitationDownloadState.Downloading) current.state.value = it }
                .firstOrNull { it !is RecitationDownloadState.Downloading }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Throwable) {
            RecitationDownloadState.Failed(error.message)
        } ?: RecitationDownloadState.Failed()
        val isReported = synchronized(running) {
            running.remove(includeSecondLook)
            current.isReported
        }
        if (isReported) report(end, nowMs() - startedMs)
        current.state.value = end
    }
}
