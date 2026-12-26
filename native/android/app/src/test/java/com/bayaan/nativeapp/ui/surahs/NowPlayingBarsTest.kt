// @ai-generated
package com.bayaan.nativeapp.ui.surahs

import android.app.Application
import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Recomposer
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class NowPlayingBarsTest {

    /** Counts infinite animations. Uses its own Recomposer: the Compose test rule replaces the policy. */
    private fun infiniteOperations(isPlaying: Boolean): Int {
        val count = AtomicInteger()
        val policy = object : InfiniteAnimationPolicy {
            override suspend fun <R> onInfiniteOperation(block: suspend () -> R): R {
                count.incrementAndGet()
                throw CancellationException("counted")
            }
        }
        val scope = CoroutineScope(Dispatchers.Unconfined + BroadcastFrameClock() + policy + Job())
        val recomposer = Recomposer(scope.coroutineContext)
        val controller = Robolectric.buildActivity(ComponentActivity::class.java).setup()
        try {
            scope.launch { recomposer.runRecomposeAndApplyChanges() }
            var composed = false
            val view = ComposeView(controller.get()).apply {
                setParentCompositionContext(recomposer)
                setContent {
                    NowPlayingBars(isPlaying = isPlaying, paletteHexColors = emptyList())
                    composed = true
                }
            }
            controller.get().setContentView(view)
            shadowOf(Looper.getMainLooper()).idle()
            assertTrue(composed)
            return count.get()
        } finally {
            controller.pause().stop().destroy()
            recomposer.cancel()
            scope.cancel()
        }
    }

    @Test
    fun pausedBarsRequestNoFrames() = assertEquals(0, infiniteOperations(isPlaying = false))

    @Test
    fun playingBarsAnimate() = assertTrue(infiniteOperations(isPlaying = true) >= 1)
}
