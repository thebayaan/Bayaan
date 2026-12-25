package com.bayaan.nativeapp.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Saves the small choices of a screen (view, sort order, rewayah) one after the other in the order they
 * were made, also when the screen closes at once. Started each on its own, an earlier choice could be
 * written last.
 */
internal object ChoiceWrites {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO.limitedParallelism(1))

    fun launch(write: () -> Unit) {
        scope.launch { runCatching(write) }
    }
}
