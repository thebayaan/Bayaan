// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeRecentsTest : HomeScreenTestBase() {

    @Test
    fun oneCardPerReciterWhateverTheSurahOrRewayah() {
        val rows = (1..6).map {
            historyRow("a$it", "a", rewayatId = if (it % 2 == 0) "hafs" else "warsh", surah = it)
        } + historyRow("b1", "b")
        assertEquals(listOf("a1", "b1"), collapseRecents(rows).map { it.id })
    }

    @Test
    fun uploadsKeepTheirOwnCards() {
        val rows = listOf(
            historyRow("u1-new", "a", uploadId = "u1"),
            historyRow("a1", "a"),
            historyRow("u1-old", "a", uploadId = "u1"),
            historyRow("u2", "a", uploadId = "u2"),
        )
        assertEquals(listOf("u1-new", "a1", "u2"), collapseRecents(rows).map { it.id })
        val withoutId = historyRow("x", "a", uploadId = "u").copy(userRecitationId = null)
        assertEquals("upload:x", recentCardKey(withoutId))
    }

    @Test
    fun atMostTenCards() {
        val rows = (1..12).map { historyRow("r$it", "reciter-$it") }
        assertEquals((1..10).map { "r$it" }, collapseRecents(rows).map { it.id })
    }

    @Test
    fun aCardThatMovesToTheFrontIsShown() = withSession { session, engine ->
        val reciters = session.nativeEngine.getReciters().mapNotNull { engine.getReciter(it.id) }.take(5)
        val now = System.currentTimeMillis()
        reciters.forEachIndexed { i, r ->
            engine.recordListeningHistory(
                historyRow("card-$i", r.id, r.rewayat.first().id, updatedAtMs = now - i * 1_000L),
                incrementPlays = true,
            )
        }
        showHome(session, engine, RecordingPlayerBridge())
        val startEdge = composeRule.onNodeWithTag("home_recent_card_card-0").getUnclippedBoundsInRoot().left

        val moved = reciters[1]
        engine.recordListeningHistory(
            historyRow("card-1", moved.id, moved.rewayat.first().id, updatedAtMs = now + 1_000L),
            incrementPlays = true,
        )
        composeRule.waitForIdle()

        val card = composeRule.onNodeWithTag("home_recent_card_card-1")
        card.assertIsDisplayed()
        assertEquals(startEdge, card.getUnclippedBoundsInRoot().left)
    }

    @Test
    fun removingTheCardDeletesEveryRowOfTheReciter() = withSession { session, engine ->
        val (first, second) = twoReciters(session, engine)
        val now = System.currentTimeMillis()
        listOf(18, 36, 67).forEachIndexed { i, surah ->
            engine.recordListeningHistory(
                historyRow("first-$surah", first.id, first.rewayat.first().id, surah, updatedAtMs = now - i * 1_000L),
                incrementPlays = true,
            )
        }
        engine.recordListeningHistory(
            historyRow("second-1", second.id, second.rewayat.first().id, 1, updatedAtMs = now - 60_000L),
            incrementPlays = true,
        )
        showHome(session, engine, RecordingPlayerBridge())

        val recentCard = SemanticsMatcher("is a Continue Listening card") {
            it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("home_recent_card_") == true
        }
        composeRule.onAllNodes(recentCard).assertCountEquals(2)
        composeRule.onAllNodesWithTag("home_recent_card_first-18").assertCountEquals(1)

        composeRule.onNodeWithTag("home_recent_card_first-18").performTouchInput { longClick() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("home_card_action_remove").performClick()
        composeRule.waitForIdle()

        assertTrue(engine.listListeningHistory(300u).none { it.reciterId == first.id })
        assertEquals(listOf("second-1"), engine.listListeningHistory(300u).map { it.id })
        composeRule.onAllNodes(recentCard).assertCountEquals(1)
    }
}
