// @ai-generated
package com.bayaan.nativeapp.ui.collection

import android.app.Application
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.semantics.SemanticsActions
import android.content.res.Configuration
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.click
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.ui.mushaf.QuranInk
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowToast

/** Notes and their editor. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class CollectionNotesRobolectricTest : CollectionRobolectricTestBase() {

    @Test
    fun notesScreenCreatesMultiVerseNotePersistedInRustUserDb() {
        withHarness("ui_notes_create") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Notes,
                    )
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Write your note here...").performTextInput("Deep reflection on Al-Fatihah")
            composeRule.onNodeWithText("Save Note").performClick()
            composeRule.waitForIdle()

            assertEquals(1, controller.uiState.value.notes.size)
            assertEquals("Deep reflection on Al-Fatihah", controller.uiState.value.notes.single().content)
            composeRule.onNodeWithText("Deep reflection on Al-Fatihah").assertIsDisplayed()
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h1280dp-xhdpi")
    fun noteDraftSurvivesRotationIntoTwoPanes() {
        withHarness("ui_rotation_draft") { session, controller, i18n, fontProvider ->
            var landscape by mutableStateOf(false)
            composeRule.setContent {
                val configuration = Configuration(LocalConfiguration.current).apply {
                    screenWidthDp = if (landscape) 1280 else 800
                    screenHeightDp = if (landscape) 800 else 1280
                }
                CompositionLocalProvider(LocalConfiguration provides configuration) {
                    TestShell(session, i18n, fontProvider) {
                        Screen(session, controller, CollectionDestination.Notes)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Write your note here...").performTextInput("draft")
            assertEquals(0, countOf("Playlists"))

            landscape = true
            composeRule.waitForIdle()

            composeRule.onNodeWithText("draft").assertIsDisplayed()
            composeRule.onNodeWithText("Save Note").assertIsDisplayed()
            composeRule.onNodeWithText("Playlists").assertIsDisplayed()
        }
    }

    @Composable
    private fun NotesOnly(state: CollectionUiState, onUpdateNote: suspend (String, String) -> Boolean = { _, _ -> true }) {
        NotesScreen(
            state = state,
            showBack = true,
            onBack = {},
            onOpenVerse = {},
            onCreateNote = { _, _, _, _ -> true },
            onUpdateNote = onUpdateNote,
            onDeleteNote = {},
        )
    }

    @Test
    fun openedNoteShowsItsVerseAndFocusesTheField() {
        withHarness("ui_note_verse") { session, controller, i18n, fontProvider ->
            runBlocking { controller.addMultiVerseNote(1, 1, 1, "mercy") }
            val note = controller.uiState.value.notes.single()
            val state = controller.uiState.value
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { NotesOnly(state) }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("mercy").performClick()
            composeRule.waitForIdle()

            assertEquals("On the card and in the editor", 2, countOf(note.arabicPreview))
            composeRule.onNode(hasSetTextAction()).assertIsFocused()
        }
    }

    @Test
    @Config(qualifiers = "w360dp-h380dp-xhdpi")
    fun saveButtonStaysVisibleInASmallWindow() {
        withHarness("ui_note_small") { session, controller, i18n, fontProvider ->
            val state = controller.uiState.value
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { NotesOnly(state) }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Write your note here...")
                .performTextInput((1..8).joinToString("\n") { "line $it" })
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Save Note").assertIsDisplayed().assertHeightIsAtLeast(40.dp)
        }
    }

    private fun assertEditorAfterUpdate(testName: String, saved: Boolean) {
        withHarness(testName) { session, controller, i18n, fontProvider ->
            runBlocking { controller.addMultiVerseNote(1, 1, 1, "old") }
            ShadowToast.reset()
            val state = controller.uiState.value
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    NotesOnly(state, onUpdateNote = { _, _ -> saved })
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("old").performClick()
            composeRule.waitForIdle()
            composeRule.onNode(hasSetTextAction()).performTextReplacement("new text")
            composeRule.onNodeWithText("Update Note").performClick()
            composeRule.waitForIdle()
            assertEquals(if (saved) 0 else 1, countOf("new text"))
            assertEquals(if (saved) null else "Something went wrong", ShadowToast.getTextOfLatestToast())
        }
    }

    @Test
    fun editorStaysOpenWhenTheNoteIsNotSaved() = assertEditorAfterUpdate("ui_note_unsaved", saved = false)

    @Test
    fun editorClosesWhenTheNoteIsSaved() = assertEditorAfterUpdate("ui_note_saved", saved = true)

    @Test
    fun warshNoteEditorOffersWarshVerses() {
        withHarness("ui_note_warsh") { session, controller, i18n, fontProvider ->
            session.nativeEngine.engine.updateAppSettings(appSettingsPatch(rewayah = FfiRewayahId.WARSH))
            runBlocking { controller.refreshAll() }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithText("· Warsh", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithContentDescription("Write your note here...").performTextInput("x")
            composeRule.onNodeWithText("Save Note").performClick()
            composeRule.waitForIdle()

            val note = controller.uiState.value.notes.single()
            assertEquals(FfiRewayahId.WARSH, note.rewayahId)
            assertEquals("1:2", note.verseKey)
            assertEquals(1, countOf("1:1"))
        }
    }

    @Test
    fun emptyNotesShowTheTitleOnceAndKeepAddNote() {
        withHarness("ui_empty_notes") { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { NotesOnly(CollectionUiState(isLoading = false)) }
            }
            composeRule.waitForIdle()
            assertEquals(1, countOf("Notes"))
            assertEquals(0, countOf("0 notes"))
            composeRule.onNodeWithText("No notes yet").assertIsDisplayed()
            composeRule.onNodeWithText("Add Note").assertIsDisplayed()
            val barBottom = composeRule.onNodeWithText("Notes").getUnclippedBoundsInRoot().bottom
            assertTrue(composeRule.onNodeWithText("Add Note").getUnclippedBoundsInRoot().top > barBottom)
        }
    }

    @Test
    @Config(qualifiers = "w800dp-h1280dp-xhdpi")
    fun tabletSheetClosesOnATapOutsideTheCardOnly() {
        withHarness("ui_tablet_sheet_outside") { session, _, i18n, fontProvider ->
            var dismissed = 0
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionAdaptiveSheet(onDismiss = { dismissed++ }, title = "Card") {}
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Card").performTouchInput { click() }
            composeRule.waitForIdle()
            assertEquals(0, dismissed)
            composeRule.onAllNodes(isRoot()).onLast().performTouchInput { click(Offset(5f, height - 5f)) }
            composeRule.waitForIdle()
            assertEquals(1, dismissed)
        }
    }

    @Test
    fun aNoteOnADistantVerseIsTypedNotStepped() {
        withHarness("ui_note_range") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("note_surah_picker").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Search surahs...").performTextInput("Baqar")
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Al-Baqarah").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("From 1").performTextInput("255")
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("To 255").assertExists()
            composeRule.onNodeWithContentDescription("Write your note here...").performTextInput("Kursi")
            composeRule.onNodeWithText("Save Note").performClick()
            composeRule.waitForIdle()

            assertEquals(listOf("2:255"), controller.uiState.value.notes.single().verseKeys)
        }
    }

    @Test
    fun holdingPlusKeepsStepping() {
        withHarness("ui_note_hold") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            val plus = composeRule.onAllNodesWithText("+").onFirst()

            composeRule.mainClock.autoAdvance = false
            plus.performTouchInput { down(center) }
            composeRule.mainClock.advanceTimeBy(1_200)
            plus.performTouchInput { up() }
            composeRule.mainClock.autoAdvance = true
            composeRule.waitForIdle()
            // Al-Fatihah has 7 verses; the hold runs From to its end.
            composeRule.onNodeWithContentDescription("From 7").assertExists()

            // The hold ended on a disabled button. The next click, here one without a press as
            // TalkBack sends it, is a step of its own.
            composeRule.onAllNodesWithText("−").onFirst().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("From 6").assertExists()
            plus.performSemanticsAction(SemanticsActions.OnClick)
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("From 7").assertExists()
        }
    }

    @Test
    fun aNewNoteShowsTheVerseItIsAbout() {
        withHarness("ui_new_note_verse") { session, controller, i18n, fontProvider ->
            val first = runBlocking { controller.newNotePreview(1, 1, 1) }
            val second = runBlocking { controller.newNotePreview(1, 2, 2) }
            assertTrue(first.isNotBlank() && second.isNotBlank() && first != second)
            assertEquals("$first $second", runBlocking { controller.newNotePreview(1, 1, 2) })
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()

            composeRule.onNodeWithText(first).assertExists()
        }
    }

    @Test
    fun aColouredNameLeavesTheVerseShapedAsOneText() {
        withHarness("ui_preview_ink") { session, controller, i18n, fontProvider ->
            runBlocking {
                session.repository.updateAppSettings(
                    appSettingsPatch(setAllahNameHighlight = true, allahNameHighlightColor = AllahNameHighlightColor.GOLD),
                )
                controller.addFlatBookmark(1, 1, pageNumber = 1, rewayahId = FfiRewayahId.HAFS)
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { Screen(session, controller, CollectionDestination.Bookmarks) }
            }
            composeRule.waitForIdle()

            val verse = composeRule.onNode(SemanticsMatcher.keyIsDefined(QuranInk), useUnmergedTree = true)
                .fetchSemanticsNode().config
            assertTrue("the name has its colour", verse[QuranInk].spanStyles.isNotEmpty())
            // A colour inside a word would move the marks beside it.
            assertTrue(verse[SemanticsProperties.Text].single().spanStyles.isEmpty())
        }
    }
}
