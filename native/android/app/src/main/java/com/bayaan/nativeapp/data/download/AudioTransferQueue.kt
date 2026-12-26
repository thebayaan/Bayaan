package com.bayaan.nativeapp.data.download

import kotlinx.coroutines.CompletableDeferred

/**
 * Lets recitations through one at a time, so the first surahs of a batch are playable offline early and
 * streaming keeps its bandwidth. A surah chosen by itself has a place of its own beside the batch: in the
 * React Native app it starts at once too (`surahOptions.tsx`).
 */
internal class AudioTransferQueue {
    private class Waiter(val taskId: String, var isInBatch: Boolean) {
        val turn = CompletableDeferred<Unit>()
    }

    private val waiting = mutableListOf<Waiter>()
    private var isBatchBusy = false
    private var isChosenBusy = false

    suspend fun <T> run(taskId: String, isInBatch: () -> Boolean, transfer: suspend () -> T): T {
        // Asked under the lock, so that [moveAhead] cannot fall between the answer and the waiting.
        val waiter = synchronized(waiting) {
            Waiter(taskId, isInBatch()).also {
                waiting += it
                startNext()
            }
        }
        return try {
            waiter.turn.await()
            transfer()
        } finally {
            synchronized(waiting) {
                if (!waiting.remove(waiter)) setBusy(waiter.isInBatch, false)
                startNext()
            }
        }
    }

    /** [taskId] was queued with a batch and is now chosen by itself. */
    fun moveAhead(taskId: String) = synchronized(waiting) {
        waiting.filter { it.taskId == taskId }.forEach { it.isInBatch = false }
        startNext()
    }

    private fun startNext() {
        for (isInBatch in listOf(false, true)) {
            if (if (isInBatch) isBatchBusy else isChosenBusy) continue
            val next = waiting.firstOrNull { it.isInBatch == isInBatch } ?: continue
            waiting.remove(next)
            setBusy(isInBatch, true)
            next.turn.complete(Unit)
        }
    }

    private fun setBusy(isInBatch: Boolean, isBusy: Boolean) {
        if (isInBatch) isBatchBusy = isBusy else isChosenBusy = isBusy
    }
}
