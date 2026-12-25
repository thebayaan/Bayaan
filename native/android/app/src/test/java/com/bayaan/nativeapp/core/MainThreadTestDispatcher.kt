// @ai-generated
package com.bayaan.nativeapp.core

import android.os.Handler
import android.os.Looper
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestCoroutineScheduler

/**
 * Runs a page's coroutines on the main thread, as the app does. On that thread they go on at once, like
 * with the default dispatcher of a compose rule. That one also goes on at once in a background thread,
 * where a state change is now and then lost and an observer must not be removed.
 */
@OptIn(ExperimentalCoroutinesApi::class)
internal class MainThreadTestDispatcher : OpenTestDispatcher() {
    override val scheduler = TestCoroutineScheduler()

    // Compose's test clock asks this once, where the work starts, and with "no" never comes to [dispatch].
    override fun isDispatchNeeded(context: CoroutineContext): Boolean = true

    override fun dispatch(context: CoroutineContext, block: Runnable) {
        if (Looper.myLooper() == Looper.getMainLooper()) return block.run()
        val hasRun = AtomicBoolean()
        val once = Runnable { if (hasRun.compareAndSet(false, true)) block.run() }
        // waitForIdle runs the main looper, waitUntil only moves the clock: the first of them runs it.
        invokeOnTimeout(0L, once, context)
        Handler(Looper.getMainLooper()).post(once)
    }
}
