// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import java.io.File
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeCardsTest : HomeScreenTestBase() {

    @After
    fun clearImages() = HomeImageAssets.clearCache()

    private fun assertTagCount(tag: String, expected: Int) {
        composeRule.onAllNodesWithTag(tag, useUnmergedTree = true).assertCountEquals(expected)
    }

    // ── Upload artwork ──

    private fun showUploadOf(reciterId: String, session: StagedRustSession, engine: HomeFeedEngine) {
        engine.recordListeningHistory(
            historyRow("up", reciterId, null, uploadId = "u1", updatedAtMs = System.currentTimeMillis()),
            incrementPlays = true,
        )
        showHome(session, engine, RecordingPlayerBridge())
    }

    @Test
    fun anUploadTaggedWithAReciterShowsTheReciter() = withSession { session, engine ->
        showUploadOf(twoReciters(session, engine).first().id, session, engine)
        assertTagCount("home_recent_art_portrait", 1)
        assertTagCount("home_recent_art_mesh", 0)
    }

    @Test
    fun anUntaggedUploadShowsTheMesh() = withSession { session, engine ->
        showUploadOf("upload", session, engine)
        assertTagCount("home_recent_art_mesh", 1)
        assertTagCount("home_recent_art_portrait", 0)
    }

    // ── Follow Along badge ──

    private fun showReciterCards(session: StagedRustSession, reciter: FfiCatalogReciter, language: LanguageCode) {
        StagedRustTestHarness.stageFontsIntoContext(
            ApplicationProvider.getApplicationContext(),
            session.assetsDir,
        )
        showThemed(session, language = language) {
            Column {
                HomeBrowseReciterCard(reciter, isFeatured = false, tabletLayout = null, onPress = {}, onLongPress = {})
                HomeCircularReciterCard(reciter, tabletLayout = null, onPress = {}, onLongPress = {})
            }
        }
        composeRule.waitForIdle()
    }

    private fun cardText(cardTag: String, text: String) =
        composeRule.onNode(hasText(text) and hasAnyAncestor(hasTestTag(cardTag)), useUnmergedTree = true)

    /** One reciter named "Test" with one Hafs stream. */
    private fun reciter(session: StagedRustSession, engine: HomeFeedEngine, timestamps: Boolean): FfiCatalogReciter {
        val base = twoReciters(session, engine).first()
        return base.copy(
            id = "test",
            name = "Test",
            nameArabic = null,
            imageUrl = null,
            rewayat = listOf(base.rewayat.first().copy(slug = "hafs", hasTimestamps = timestamps)),
        )
    }

    private fun assertBadgeFits(language: LanguageCode, label: String, rewayah: String) =
        withSession { session, engine ->
            showReciterCards(session, reciter(session, engine, timestamps = true), language)
            cardText("home_reciter_card_test", label).assertExists()
            composeRule.onNodeWithTag("home_reciter_card_test")
                .assertContentDescriptionEquals("Test, $rewayah, $label")

            composeRule.onNodeWithTag("home_circular_reciter_test").assertContentDescriptionEquals("Test, $label")
            val badge = cardText("home_circular_reciter_test", label)
            val layouts = mutableListOf<TextLayoutResult>()
            badge.performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
            assertFalse("the label is cut", layouts.single().isLineEllipsized(0))
            val card = composeRule.onNodeWithTag("home_circular_reciter_test").getUnclippedBoundsInRoot()
            val text = badge.getUnclippedBoundsInRoot()
            assertTrue("$text is outside $card", text.left >= card.left && text.right <= card.right)
        }

    @Test
    fun followAlongBadgeFitsBothCards() = assertBadgeFits(LanguageCode.EN, "Follow Along", "Hafs")

    @Test
    fun followAlongBadgeFitsBothCardsInArabic() =
        assertBadgeFits(LanguageCode.AR, "المتابعة مع التلاوة", "حفص")

    @Test
    fun withoutTimestampsThereIsNoBadge() = withSession { session, engine ->
        showReciterCards(session, reciter(session, engine, timestamps = false), LanguageCode.EN)
        cardText("home_reciter_card_test", "Follow Along").assertDoesNotExist()
        cardText("home_circular_reciter_test", "Follow Along").assertDoesNotExist()
        cardText("home_circular_reciter_test", "Reciter").assertExists()
        composeRule.onNodeWithTag("home_circular_reciter_test").assertContentDescriptionEquals("Test")
    }

    // ── Portrait layers ──

    private fun showPortrait(session: StagedRustSession, name: String, imageUrl: String?) {
        val file = File(
            ApplicationProvider.getApplicationContext<Context>().filesDir,
            "bayaan_data/reciter-images/Local-Photo.png",
        )
        file.parentFile!!.mkdirs()
        file.outputStream().use {
            Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        HomeImageAssets.clearCache()
        showThemed(session) {
            HomeReciterPortrait(reciterName = name, imageUrl = imageUrl, modifier = Modifier.size(64.dp))
        }
    }

    private fun assertLayers(local: Int, placeholder: Int, remote: Int) {
        assertTagCount("home_portrait_local", local)
        assertTagCount("home_portrait_placeholder", placeholder)
        assertTagCount("home_portrait_remote", remote)
    }

    @Test
    fun theCataloguePhotoCoversTheBundledOne() = withSession { session, _ ->
        showPortrait(session, "Local Photo", "https://example.invalid/a.jpg")
        assertLayers(local = 1, placeholder = 0, remote = 1)
    }

    @Test
    fun theProfileIconShowsWithoutAnyPhoto() = withSession { session, _ ->
        showPortrait(session, "Nobody", null)
        assertLayers(local = 0, placeholder = 1, remote = 0)
    }

    @Test
    fun aBlankUrlIsNotLoaded() = withSession { session, _ ->
        showPortrait(session, "Local Photo", " ")
        assertLayers(local = 1, placeholder = 0, remote = 0)
    }
}
