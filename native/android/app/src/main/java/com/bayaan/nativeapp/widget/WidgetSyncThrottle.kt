package com.bayaan.nativeapp.widget

import com.bayaan.core.ffi.FfiWidgetKind
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Collects the widgets that need a redraw and flushes them [delayMs] after the first request, like
 * `schedule` in `services/widgets/syncWidgets.ts`. Later requests neither postpone a flush nor cut a
 * running one off; they go into the next one.
 */
internal class WidgetSyncThrottle(
    private val scope: CoroutineScope,
    private val delayMs: Long,
    private val flush: suspend (List<FfiWidgetKind>) -> Unit,
) {
    private val lock = Any()
    private val pending = LinkedHashSet<FfiWidgetKind>()
    private var isScheduled = false
    private val flushMutex = Mutex()

    fun request(kinds: List<FfiWidgetKind>) {
        synchronized(lock) {
            pending.addAll(kinds)
            if (isScheduled) return
            isScheduled = true
        }
        scope.launch {
            delay(delayMs)
            flushMutex.withLock {
                val taken = synchronized(lock) {
                    isScheduled = false
                    pending.toList().also { pending.clear() }
                }
                flush(taken)
            }
        }
    }
}
