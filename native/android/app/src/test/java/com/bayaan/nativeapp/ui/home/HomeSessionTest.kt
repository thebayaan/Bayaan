// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.onAllNodesWithTag
import com.bayaan.core.ffi.FfiHomeFeedOptions
import com.bayaan.core.ffi.FfiHomeRichFeed
import com.bayaan.core.ffi.FfiLocalTimeContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private const val OPEN_COUNT_KEY = "home.reciters_view_open_count"

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeSessionTest : HomeScreenTestBase() {

    @Test
    fun countsTheLaunchOnce() = withSession { _, engine ->
        engine.setPreference(OPEN_COUNT_KEY, "3", 1L)
        runBlocking {
            assertEquals(4, HomeSession.countOpenOnce(engine, Dispatchers.Unconfined))
            assertEquals("4", engine.getPreference(OPEN_COUNT_KEY))
            assertEquals(4, HomeSession.countOpenOnce(engine, Dispatchers.Unconfined))
        }
        assertEquals("4", engine.getPreference(OPEN_COUNT_KEY))
        assertEquals(HomeSession.seed, HomeSession.seed)
    }

    @Test
    fun aFailedReadDoesNotOverwriteTheStoredCount() = withSession { _, engine ->
        engine.setPreference(OPEN_COUNT_KEY, "7", 1L)
        val failing = object : HomeFeedEngine by engine {
            override fun getPreference(key: String): String? = error("database locked")
        }
        runBlocking {
            assertEquals(1, HomeSession.countOpenOnce(failing, Dispatchers.Unconfined))
            assertEquals("7", engine.getPreference(OPEN_COUNT_KEY))
            assertEquals(8, HomeSession.countOpenOnce(engine, Dispatchers.Unconfined))
        }
    }

    @Test
    fun returningHomeKeepsTheCountAndTheShuffle() = withSession { session, engine ->
        engine.setPreference(OPEN_COUNT_KEY, "3", 1L)
        val seenOptions = mutableListOf<FfiHomeFeedOptions>()
        val shelfOrders = mutableListOf<List<List<String>>>()
        val spying = object : HomeFeedEngine by engine {
            override fun buildRichHomeFeed(
                time: FfiLocalTimeContext,
                options: FfiHomeFeedOptions,
            ): FfiHomeRichFeed = engine.buildRichHomeFeed(time, options).also { feed ->
                seenOptions += options
                shelfOrders += feed.shelves.map { shelf -> shelf.reciters.map { it.id } }
            }
        }
        showHome(session, spying, RecordingPlayerBridge(), seedOverride = null)
        composeRule.onAllNodesWithTag("home_shelf_new-to-quran").assertCountEquals(1)
        val feedsBefore = seenOptions.size

        leaveAndReturnHome()

        assertTrue("Returning must build the feed again", seenOptions.size > feedsBefore)
        assertEquals("4", engine.getPreference(OPEN_COUNT_KEY))
        assertEquals(setOf(4u), seenOptions.map { it.recitersViewOpenCount }.toSet())
        assertEquals(setOf(HomeSession.seed), seenOptions.map { it.sessionSeed }.toSet())
        assertEquals(1, shelfOrders.toSet().size)
        composeRule.onAllNodesWithTag("home_shelf_new-to-quran").assertCountEquals(1)
    }

    @Test
    fun newToQuranIsGoneInTheFifthLaunch() = withSession { session, engine ->
        engine.setPreference(OPEN_COUNT_KEY, "4", 1L)
        showHome(session, engine, RecordingPlayerBridge(), seedOverride = null)
        composeRule.onAllNodesWithTag("home_random_recitation_hero").assertCountEquals(1)
        composeRule.onAllNodesWithTag("home_shelf_new-to-quran").assertCountEquals(0)
    }
}
