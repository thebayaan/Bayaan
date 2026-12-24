// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.nativeapp.media.AmbientLoopCrossfade.Action
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AmbientLoopCrossfadeTest {

    private val crossfade = AmbientLoopCrossfade()

    @Test
    fun startsTheStandbySixSecondsBeforeTheEndAndSwapsAfterTheCrossfade() {
        assertEquals(Action.NONE, crossfade.tick(remainingMs = null, nowMs = 0L))
        assertEquals(Action.NONE, crossfade.tick(remainingMs = 7_000L, nowMs = 0L))
        assertEquals(1_000L, crossfade.nextTickDelayMs(7_000L))

        assertEquals(Action.START_STANDBY, crossfade.tick(remainingMs = 6_000L, nowMs = 1_000L))
        assertEquals(Action.NONE, crossfade.tick(remainingMs = 5_000L, nowMs = 2_000L))
        assertFalse(crossfade.isCrossfading)
        assertEquals(0f, crossfade.progress, 0f)

        assertEquals(Action.NONE, crossfade.tick(remainingMs = 3_000L, nowMs = 4_000L))
        assertTrue(crossfade.isCrossfading)
        assertEquals(AmbientLoopCrossfade.CROSSFADE_STEP_MS, crossfade.nextTickDelayMs(3_000L))

        assertEquals(Action.NONE, crossfade.tick(remainingMs = 1_750L, nowMs = 5_250L))
        assertEquals(0.5f, crossfade.progress, 0.001f)

        assertEquals(Action.SWAP, crossfade.tick(remainingMs = 500L, nowMs = 6_500L))
    }

    @Test
    fun startsTheStandbyWithTheCrossfadeWhenThePreBufferWasMissed() {
        assertEquals(Action.START_STANDBY, crossfade.tick(remainingMs = 2_000L, nowMs = 0L))
        assertTrue(crossfade.isCrossfading)
    }

    @Test
    fun resetForgetsACrossfadeInProgress() {
        crossfade.tick(remainingMs = 3_000L, nowMs = 0L)
        crossfade.tick(remainingMs = 2_000L, nowMs = 1_000L)

        crossfade.reset()

        assertFalse(crossfade.isCrossfading)
        assertEquals(0f, crossfade.progress, 0f)
        assertEquals(Action.START_STANDBY, crossfade.tick(remainingMs = 5_000L, nowMs = 2_000L))
    }
}
