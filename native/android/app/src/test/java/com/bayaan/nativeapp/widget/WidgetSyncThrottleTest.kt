// @ai-generated
package com.bayaan.nativeapp.widget

import com.bayaan.core.ffi.FfiWidgetKind
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

/** Every requested redraw happens, however the playback events that ask for them are spaced. */
@OptIn(ExperimentalCoroutinesApi::class)
class WidgetSyncThrottleTest {

    @Test
    fun laterRequestsDoNotPostponeTheFlush() = runTest {
        val flushes = mutableListOf<List<FfiWidgetKind>>()
        val throttle = WidgetSyncThrottle(this, delayMs = 1_500L) { flushes += it }

        throttle.request(listOf(FfiWidgetKind.ADHKAR))
        advanceTimeBy(1_000L)
        throttle.request(listOf(FfiWidgetKind.BEDTIME, FfiWidgetKind.ADHKAR))
        advanceTimeBy(500L)
        runCurrent()

        assertEquals(listOf(listOf(FfiWidgetKind.ADHKAR, FfiWidgetKind.BEDTIME)), flushes)
    }

    @Test
    fun requestDuringAFlushNeitherCutsItOffNorGetsLost() = runTest {
        val finished = mutableListOf<List<FfiWidgetKind>>()
        val throttle = WidgetSyncThrottle(this, delayMs = 1_500L) {
            delay(5_000L)
            finished += it
        }

        throttle.request(listOf(FfiWidgetKind.RECENTLY_PLAYED))
        advanceTimeBy(2_000L)
        throttle.request(listOf(FfiWidgetKind.TASBEEH))
        testScheduler.advanceUntilIdle()

        assertEquals(listOf(listOf(FfiWidgetKind.RECENTLY_PLAYED), listOf(FfiWidgetKind.TASBEEH)), finished)
    }
}
