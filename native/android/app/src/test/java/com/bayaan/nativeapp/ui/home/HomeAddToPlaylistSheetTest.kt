// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff // @ai
import androidx.compose.ui.test.assertIsOn // @ai
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo // @ai
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import com.bayaan.core.ffi.FfiHomeFeedOptions
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.core.StagedRustSession
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.asCoroutineDispatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse // @ai
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeAddToPlaylistSheetTest : HomeScreenTestBase() {

    private val playlist = FfiUserPlaylist(
        id = "p1",
        name = "Morning",
        description = null,
        color = "#4F46E5",
        createdAtMs = 0L,
        updatedAtMs = 0L,
        itemCount = 2u,
    )
    private var dismissals = 0

    private fun showSheet(
        session: StagedRustSession,
        onSelect: suspend (FfiUserPlaylist) -> String? = { null },
        onCreate: suspend (String) -> String? = { null },
    ) {
        showThemed(session) {
            HomeAddToPlaylistSheet(
                request = HomeAddToPlaylistRequest(
                    surahNumber = 18,
                    reciterId = "r",
                    rewayatId = null,
                    userRecitationId = null,
                    displayTitle = "Al-Kahf",
                ),
                playlists = listOf(playlist),
                isTablet = false,
                onSelectPlaylist = onSelect,
                onCreatePlaylist = onCreate,
                onDismiss = { dismissals++ },
            )
        }
    }

    private fun node(tag: String): SemanticsNodeInteraction = composeRule.onNodeWithTag(tag)

    private fun click(tag: String) {
        node(tag).performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun aFailedAddKeepsTheSheetOpenWithTheError() = withSession { session, _ ->
        var result: String? = "It failed"
        showSheet(session, onSelect = { result })
        click("home_playlist_option_p1")
        composeRule.onNodeWithText("It failed").assertIsDisplayed()
        assertEquals(0, dismissals)

        result = null
        click("home_playlist_option_p1")
        composeRule.onNodeWithText("It failed").assertDoesNotExist()
        assertEquals(1, dismissals)
    }

    @Test
    fun createClosesTheSheetOnlyOnSuccess() = withSession { session, _ ->
        var result: String? = "It failed"
        showSheet(session, onCreate = { result })
        node("home_create_playlist_input").performTextInput("Evening")
        click("home_create_playlist_button")
        composeRule.onNodeWithText("It failed").assertIsDisplayed()
        node("home_create_playlist_input").assertTextEquals("Evening")
        assertEquals(0, dismissals)

        result = null
        click("home_create_playlist_button")
        assertEquals(1, dismissals)
    }

    @Test
    fun oneWriteAtATime() = withSession { session, _ ->
        val gate = CompletableDeferred<String?>()
        var selected = 0
        showSheet(session, onSelect = { selected++; gate.await() })
        node("home_create_playlist_input").performTextInput("Evening")
        click("home_playlist_option_p1")
        node("home_playlist_option_p1").assertIsNotEnabled()
        node("home_create_playlist_button").assertIsNotEnabled()
        click("home_playlist_option_p1")
        gate.complete(null)
        composeRule.waitForIdle()
        assertEquals(1, selected)
        assertEquals(1, dismissals)
    }

    @Test
    fun namesStopAtFiftyCharacters() = withSession { session, _ ->
        showSheet(session)
        node("home_create_playlist_input").performTextInput("a".repeat(60))
        node("home_create_playlist_input").assertTextEquals("a".repeat(50))

        val moon = "\uD83C\uDF19"
        assertEquals(moon.repeat(50), capPlaylistName(moon.repeat(60)))
        assertEquals("a".repeat(49) + moon, capPlaylistName("a".repeat(49) + moon.repeat(2)))
        assertEquals("a".repeat(50), capPlaylistName("a".repeat(50)))
    }

    @Test
    fun aRetryAfterAFailedAddUsesTheSamePlaylist() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        engine.recordListeningHistory(
            historyRow("recent", reciter.id, reciter.rewayat.first().id, updatedAtMs = System.currentTimeMillis()),
            incrementPlays = true,
        )
        var failAdd = true
        val flaky = object : HomeFeedEngine by engine {
            override fun addPlaylistTrackDedup(track: FfiPlaylistTrack, nowMs: Long): Boolean {
                check(!failAdd) { "disk full" }
                return engine.addPlaylistTrackDedup(track, nowMs)
            }
        }
        showHome(session, flaky, RecordingPlayerBridge())
        node("home_recent_card_recent").performTouchInput { longClick() }
        composeRule.waitForIdle()
        click("home_card_action_collection")
        node("home_create_playlist_input").performTextInput("Evening")
        click("home_create_playlist_button")

        composeRule.onNodeWithText("Failed to add surah to playlist").assertIsDisplayed()
        val created = engine.listPlaylists().single()
        node("home_playlist_option_${created.id}").assertExists()

        failAdd = false
        click("home_create_playlist_button")
        node("home_create_playlist_input").assertDoesNotExist()
        assertEquals(listOf(created.id), engine.listPlaylists().map { it.id })
        assertEquals(listOf(18), engine.listPlaylistTracks(created.id).map { it.surahNumber.toInt() })
    }

    private fun awaitTag(tag: String) = composeRule.waitUntil(10_000) {
        composeRule.waitForIdle()
        composeRule.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty()
    }

    @Test
    fun aSheetClosedDuringAnAddStillReloadsHome() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        engine.recordListeningHistory(
            historyRow("recent", reciter.id, reciter.rewayat.first().id, updatedAtMs = System.currentTimeMillis()),
            incrementPlays = true,
        )
        engine.createPlaylist(playlist.copy(itemCount = 0u))
        val feedBuilds = AtomicInteger()
        val writing = CountDownLatch(1)
        val finishWrite = CountDownLatch(1)
        val slow = object : HomeFeedEngine by engine {
            override fun buildRichHomeFeed(time: FfiLocalTimeContext, options: FfiHomeFeedOptions) =
                engine.buildRichHomeFeed(time, options).also { feedBuilds.incrementAndGet() }

            override fun addPlaylistTrackDedup(track: FfiPlaylistTrack, nowMs: Long): Boolean {
                writing.countDown()
                check(finishWrite.await(10, TimeUnit.SECONDS))
                return engine.addPlaylistTrackDedup(track, nowMs)
            }
        }
        val io = Executors.newSingleThreadExecutor()
        try {
            showHome(session, slow, RecordingPlayerBridge(), ioDispatcher = io.asCoroutineDispatcher())
            awaitTag("home_recent_card_recent")
            node("home_recent_card_recent").performTouchInput { longClick() }
            awaitTag("home_card_action_collection")
            click("home_card_action_collection")
            awaitTag("home_playlist_option_p1")
            click("home_playlist_option_p1")
            assertTrue(writing.await(10, TimeUnit.SECONDS))
            composeRule.onNodeWithContentDescription("Close sheet")
                .performSemanticsAction(SemanticsActions.OnClick)
            composeRule.waitForIdle()
            node("home_create_playlist_input").assertDoesNotExist()

            val buildsBefore = feedBuilds.get()
            finishWrite.countDown()
            composeRule.waitUntil(10_000) {
                composeRule.waitForIdle()
                feedBuilds.get() > buildsBefore
            }
            assertEquals(1, engine.listPlaylistTracks("p1").size)
        } finally {
            // The reload must be over before the session closes.
            finishWrite.countDown()
            io.shutdown()
            io.awaitTermination(10, TimeUnit.SECONDS)
        }
    }

    // @ai-start
    private fun openSheetForRecent(session: StagedRustSession, engine: HomeFeedEngine) {
        showHome(session, engine, RecordingPlayerBridge())
        node("home_recent_card_recent").performTouchInput { longClick() }
        composeRule.waitForIdle()
        click("home_card_action_collection")
    }

    @Test
    fun theLovedRowTogglesAndLeavesTheSheetOpen() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        val rewayah = reciter.rewayat.first().id
        engine.recordListeningHistory(
            historyRow("recent", reciter.id, rewayah, updatedAtMs = System.currentTimeMillis()),
            incrementPlays = true,
        )
        openSheetForRecent(session, engine)
        node("home_playlist_loved").assertIsOff().assertTextEquals("Loved")

        click("home_playlist_loved")
        node("home_playlist_loved").assertIsOn()
        assertTrue(engine.isLovedRecitation(18u.toUShort(), reciter.id, rewayah, null))
        node("home_create_playlist_input").assertExists()

        click("home_playlist_loved")
        node("home_playlist_loved").assertIsOff()
        assertTrue(engine.listFavoriteSurahs().isEmpty())
    }

    @Test
    fun aFailedLovedWriteKeepsTheSavedState() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        engine.recordListeningHistory(
            historyRow("recent", reciter.id, reciter.rewayat.first().id, updatedAtMs = System.currentTimeMillis()),
            incrementPlays = true,
        )
        val failing = object : HomeFeedEngine by engine {
            override fun toggleLovedRecitation(
                surahNumber: UShort,
                reciterId: String?,
                rewayatId: String?,
                userRecitationId: String?,
                nowMs: Long,
            ): Boolean = error("disk full")
        }
        openSheetForRecent(session, failing)
        click("home_playlist_loved")
        node("home_playlist_loved").assertIsOff()
        // The row still takes the next tap.
        click("home_playlist_loved")
        node("home_playlist_loved").assertIsOff()
    }

    @Test
    fun withoutARewayahAnyLovedRewayahOfTheReciterCounts() = withSession { _, engine ->
        fun request(rewayatId: String?, uploadId: String? = null) =
            HomeAddToPlaylistRequest(18, "r", rewayatId, uploadId, "Al-Kahf")
        engine.toggleLovedRecitation(18u.toUShort(), "r", "warsh", null, 1L)

        assertTrue(isHomeRecitationLoved(engine, request(null)))
        assertTrue(isHomeRecitationLoved(engine, request("warsh")))
        assertFalse(isHomeRecitationLoved(engine, request("hafs")))
        assertFalse(isHomeRecitationLoved(engine, request(null, uploadId = "u1")))
    }

    @Test
    fun withoutAReciterThereIsNoLovedRow() = withSession { session, _ ->
        showThemed(session) {
            HomeAddToPlaylistSheet(
                request = HomeAddToPlaylistRequest(18, "", null, "u1", "Recording"),
                playlists = emptyList(),
                isTablet = false,
                onSelectPlaylist = { null },
                onCreatePlaylist = { null },
                onDismiss = {},
            )
        }
        node("home_create_playlist_input").assertExists()
        node("home_playlist_loved").assertDoesNotExist()
    }

    @Test
    @Config(qualifiers = "w560dp-h280dp-land-xxhdpi")
    fun aShortScreenScrollsToAWholePlaylistRow() = withSession { session, _ ->
        var picked: String? = null
        showSheet(session, onSelect = { picked = it.id; null })

        node("home_playlist_list").performScrollTo()
        val row = node("home_playlist_option_p1").fetchSemanticsNode()
        // boundsInRoot is clipped by the parents, so a squeezed list would cut the row.
        assertEquals(row.size.height.toFloat(), row.boundsInRoot.height, 1f)
        click("home_playlist_option_p1")
        assertEquals("p1", picked)
    }
    // @ai-end
}
