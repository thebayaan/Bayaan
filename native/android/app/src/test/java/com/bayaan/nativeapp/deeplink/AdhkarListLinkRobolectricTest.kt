// @ai-generated
package com.bayaan.nativeapp.deeplink

import android.content.Intent
import android.net.Uri
import android.os.Looper
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadEmptyComposeRule
import java.io.File
import java.time.Duration
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config

/** Which adhkar screen [MainActivity] shows for the two ways a link names a dhikr. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AdhkarListLinkRobolectricTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadEmptyComposeRule()

    @After
    fun tearDown() {
        runCatching { ApplicationProvider.getApplicationContext<BayaanApplication>().shutdown() }
    }

    @Test
    fun dhikrQueryOpensTheListAndNotTheReader() {
        open("bayaan://adhkar/morning-adhkar?dhikr=83") {
            assertTrue(waitUntil { shows(LIST) || shows(READER) })
            assertTrue("Expected the Morning list", shows(LIST))
            assertFalse("The reader must stay closed", shows(READER))
        }
    }

    @Test
    fun dhikrPathStillOpensTheReader() {
        open("bayaan://adhkar/morning-adhkar/83") {
            assertTrue("Expected the dhikr's reader", waitUntil { shows(READER) })
        }
    }

    private fun open(uri: String, check: () -> Unit) {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())
        // The lists need this one file. Where the whole bundle is staged, unpacking it takes minutes
        // here, so the test does not wait for that.
        val staged = StagedRustTestHarness.resolveStagedAssetsDir()
        File(staged, "data/adhkar.json").copyTo(File(app.filesDir, "bayaan_data/data/adhkar.json"), overwrite = true)
        app.nativeEngine.reloadAssetsDir(null)
        assertTrue("The engine must be hydrated", waitUntil(60_000L) { app.nativeEngine.isHydrated.value })
        val controller = Robolectric.buildActivity(
            MainActivity::class.java,
            Intent(Intent.ACTION_VIEW, Uri.parse(uri)),
        ).setup()
        check()
        controller.pause().stop().destroy()
    }

    private fun shows(tag: String): Boolean = runCatching {
        composeRule.onAllNodesWithTag(tag).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty()
    }.getOrDefault(false)

    private fun waitUntil(timeoutMs: Long = 20_000L, predicate: () -> Boolean): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        val mainLooper = Shadows.shadowOf(Looper.getMainLooper())
        while (System.currentTimeMillis() < deadline) {
            mainLooper.idle()
            runCatching { composeRule.mainClock.advanceTimeBy(16L) }
            runCatching { composeRule.waitForIdle() }
            if (predicate()) return true
            mainLooper.idleFor(Duration.ofMillis(16L))
            Thread.sleep(15L)
        }
        return predicate()
    }

    private companion object {
        const val LIST = "adhkar_detail_list"
        const val READER = "dhikr_reader_screen"
    }
}
