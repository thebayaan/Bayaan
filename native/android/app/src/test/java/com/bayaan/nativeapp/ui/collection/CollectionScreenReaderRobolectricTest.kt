// @ai-generated
package com.bayaan.nativeapp.ui.collection

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.LanguageCode
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What TalkBack says for everything that can be pressed in the collection. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class CollectionScreenReaderRobolectricTest : CollectionRobolectricTestBase() {

    private fun SemanticsNode.isNamed(): Boolean =
        config.getOrNull(SemanticsProperties.ContentDescription).orEmpty().any { it.isNotBlank() } ||
            config.getOrNull(SemanticsProperties.Text).orEmpty().any { it.text.isNotBlank() } ||
            config.contains(SemanticsProperties.EditableText)

    private fun assertEveryPressableIsNamed(screen: String) {
        val pressable = composeRule.onAllNodes(hasClickAction()).fetchSemanticsNodes()
        assertTrue("$screen has nothing to press", pressable.isNotEmpty())
        assertEquals(
            "unnamed on $screen",
            emptyList<String>(),
            pressable.filterNot { it.isNamed() }.map { "${it.boundsInRoot} ${it.config}" },
        )
    }

    private fun optionsButtons(): Int = composeRule
        .onAllNodes(hasClickAction() and hasContentDescription("More options for", substring = true))
        .fetchSemanticsNodes().size

    @Test
    fun everythingThatCanBePressedHasAName() {
        withHarness("ui_names") { session, controller, i18n, fontProvider ->
            val playlist = runBlocking {
                controller.addFlatBookmark(1, 1, pageNumber = 1, rewayahId = FfiRewayahId.HAFS)
                controller.upsertHighlight(1, 2, FfiHighlightColor.GREEN, pageNumber = 1)
                controller.addMultiVerseNote(1, 1, 1, "A note")
                val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
                val rewayat = reciter.rewayat.first().id
                controller.toggleFavoriteReciter(reciter.id, rewayat)
                controller.toggleLovedRecitation(1, reciter.id, rewayat)
                controller.createPlaylist("Evening", "#10B981")!!.also {
                    assertTrue(controller.addTrackToPlaylist(it.id, 1, reciter.id, rewayat))
                }
            }
            var destination by mutableStateOf<CollectionDestination>(CollectionDestination.Hub)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    key(destination) { Screen(session, controller, destination) }
                }
            }
            composeRule.waitForIdle()
            assertEveryPressableIsNamed("Hub")

            listOf(
                CollectionDestination.Bookmarks,
                CollectionDestination.Highlights,
                CollectionDestination.Notes,
                CollectionDestination.Playlists,
                CollectionDestination.PlaylistDetail(playlist.id),
                CollectionDestination.Loved,
                CollectionDestination.FavoriteReciters,
            ).forEach { next ->
                destination = next
                composeRule.waitForIdle()
                assertEveryPressableIsNamed("$next")
                assertTrue("no named options button on $next", optionsButtons() > 0)
            }
        }
    }

    @Test
    fun highlightColoursAreNamedInTheAppLanguageAndSayWhichIsChosen() {
        withHarness("ui_highlight_names", LanguageCode.AR) { session, controller, i18n, fontProvider ->
            runBlocking { controller.upsertHighlight(1, 2, FfiHighlightColor.GREEN, pageNumber = 1) }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    Screen(session, controller, CollectionDestination.Highlights)
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithContentDescription("أخضر").assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("أخضر").assertIsSelected()
            composeRule.onNodeWithContentDescription("أصفر").assertIsNotSelected()
        }
    }

    @Test
    fun theColourPickerOfAHighlightNamesItsColours() {
        withHarness("ui_highlight_picker") { session, controller, i18n, fontProvider ->
            runBlocking { controller.upsertHighlight(1, 2, FfiHighlightColor.GREEN, pageNumber = 1) }
            val highlight = controller.uiState.value.highlights.single()
            val palette = controller.uiState.value.highlightPalette
            var chosen: FfiHighlightColor? = null
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    HighlightColorPickerSheet(
                        highlight = highlight,
                        palette = palette,
                        onDismiss = {},
                        onSelectColor = { chosen = it },
                        onRemove = {},
                    )
                }
            }
            composeRule.waitForIdle()

            assertEveryPressableIsNamed("the colour picker")
            composeRule.onNodeWithContentDescription("Green").assertIsSelected()
            composeRule.onNodeWithContentDescription("Blue").assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            assertEquals(FfiHighlightColor.BLUE, chosen)
        }
    }

    /** The name Android itself is given for the text field on show, not the one Compose keeps. */
    private fun fieldName(): String? {
        composeRule.waitForIdle()
        val node = composeRule.onNode(hasSetTextAction()).fetchSemanticsNode()
        val view = (node.root as ViewRootForTest).view
        return view.accessibilityNodeProvider.createAccessibilityNodeInfo(node.id)?.contentDescription?.toString()
    }

    @Test
    fun aTextFieldIsNamedByItsPlaceholder() {
        var text by mutableStateOf("")
        composeRule.setContent {
            CollectionTextField(value = text, onValueChange = { text = it }, placeholder = "Search")
        }
        assertEquals("Search", fieldName())
        // Without the cursor: Compose itself drops the name of a field while it is in it.
        text = "mulk"
        assertEquals("mulk, Search", fieldName())
    }
}
