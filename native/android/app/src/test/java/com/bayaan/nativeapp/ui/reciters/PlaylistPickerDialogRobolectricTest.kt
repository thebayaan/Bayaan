// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class PlaylistPickerDialogRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val added = CopyOnWriteArrayList<String>()
    private val dismissed = AtomicInteger()

    private fun show(
        shell: ReciterUiTestShell,
        surahId: Int = 2,
        rewayatId: String? = "rewayah",
        userRecitationId: String? = null,
    ) {
        composeRule.setContent {
            shell.Content {
                PlaylistPickerDialog(
                    surahId = surahId,
                    reciterId = "reciter",
                    rewayatId = rewayatId,
                    onDismiss = { dismissed.incrementAndGet() },
                    onAdded = { added += it },
                    engine = shell.engine,
                    userRecitationId = userRecitationId,
                )
            }
        }
        composeRule.waitForIdle()
    }

    private fun addPlaylist(engine: BayaanEngine, name: String, id: String = "playlist-1"): String {
        engine.createPlaylist(
            FfiUserPlaylist(
                id = id,
                name = name,
                description = null,
                color = "#4F46E5",
                createdAtMs = 1L,
                updatedAtMs = 1L,
                itemCount = 0u,
            ),
        )
        return id
    }

    private fun waitForText(text: String) = composeRule.waitUntil(20_000L) {
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
    }

    private fun assertStaysOpenWithError(message: String) {
        composeRule.waitUntil(20_000L) {
            composeRule.onAllNodesWithTag("playlist_picker_error").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText(message).assertExists()
        assertEquals(0, dismissed.get())
        assertTrue(added.isEmpty())
    }

    @Test
    fun limitPlaylistNameKeepsWholeCodePoints() {
        assertEquals("short", limitPlaylistName("short"))
        assertEquals("a".repeat(50), limitPlaylistName("a".repeat(60)))
        val emoji = "\uD83C\uDF19"
        assertEquals("a".repeat(49) + emoji, limitPlaylistName("a".repeat(49) + emoji + "b"))
        assertEquals(emoji.repeat(50), limitPlaylistName(emoji.repeat(51)))
    }

    @Test
    fun aFailedAddKeepsTheSheetOpen() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val playlistId = addPlaylist(shell.engine, "Morning")
        // Rust rejects surah 115, so the insert throws.
        show(shell, surahId = 115)
        waitForText("Morning")
        composeRule.onNodeWithText("Morning").performScrollTo().performClick()

        assertStaysOpenWithError(shell.strings.get("sheets:selectPlaylist.addFailed"))
        assertTrue(shell.engine.listPlaylistTracks(playlistId).isEmpty())
    }

    @Test
    fun aFailedAddFarDownTheListShowsTheError() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        repeat(30) { addPlaylist(shell.engine, "List $it", id = "playlist-$it") }
        show(shell, surahId = 115)
        waitForText("List 0")
        val bottom = shell.engine.listPlaylists().last().name
        composeRule.onNodeWithText(bottom).performScrollTo()
        composeRule.onNodeWithTag("playlist_picker_name").assertIsNotDisplayed()
        composeRule.onNodeWithText(bottom).performClick()

        assertStaysOpenWithError(shell.strings.get("sheets:selectPlaylist.addFailed"))
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("playlist_picker_error").assertIsDisplayed()
    }

    @Test
    fun aFailedCreateLeavesNoEmptyPlaylistAndKeepsTheName() =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            show(shell, surahId = 115)
            composeRule.onNodeWithTag("playlist_picker_name").performTextReplacement("Evening")
            composeRule.onNodeWithTag("playlist_picker_create").performClick()

            assertStaysOpenWithError(shell.strings.get("sheets:selectPlaylist.createFailed"))
            composeRule.onNodeWithText("Evening").assertExists()
            assertTrue(shell.engine.listPlaylists().isEmpty())

            composeRule.onNodeWithTag("playlist_picker_name").performTextReplacement("Evenings")
            composeRule.onNodeWithTag("playlist_picker_error").assertDoesNotExist()
        }

    @Test
    fun aLongNameIsCutToFiftyAndSaved() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        show(shell)
        composeRule.onNodeWithTag("playlist_picker_name").performTextReplacement("n".repeat(60))
        composeRule.onNodeWithTag("playlist_picker_create").performClick()
        composeRule.waitUntil(20_000L) { dismissed.get() > 0 }

        assertEquals(1, dismissed.get())
        assertEquals(listOf("n".repeat(50)), added.toList())
        val playlist = shell.engine.listPlaylists().single()
        assertEquals("n".repeat(50), playlist.name)
        assertEquals(2, shell.engine.listPlaylistTracks(playlist.id).single().surahNumber.toInt())
    }

    @Test
    fun addingClosesOnceAndCarriesTheUploadId() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val playlistId = addPlaylist(shell.engine, "Morning")
        show(shell, rewayatId = null, userRecitationId = "upload-1")
        waitForText("Morning")
        composeRule.onNodeWithText(shell.strings.get("sheets:selectPlaylist.yourPlaylists")).assertExists()
        composeRule.onNodeWithText("Morning").performScrollTo().performClick()
        composeRule.waitUntil(20_000L) { dismissed.get() > 0 }

        assertEquals(1, dismissed.get())
        assertEquals(listOf("Morning"), added.toList())
        assertEquals("upload-1", shell.engine.listPlaylistTracks(playlistId).single().userRecitationId)
    }

    @Test
    fun namesTheSurahAndTogglesLovedWithoutClosing() =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            val surah = shell.engine.surah(2u).toAppSurahMeta()
            show(shell)
            waitForText(surah.name)
            composeRule.onNodeWithText(surah.translatedNameEnglish).assertExists()
            composeRule.onNodeWithText(shell.strings.get("sheets:addToCollection.title")).assertExists()
            composeRule.onNodeWithText(shell.strings.get("sheets:selectPlaylist.yourPlaylists")).assertDoesNotExist()

            fun loved() = shell.engine.isLovedRecitation(2u, "reciter", "rewayah", null)
            assertFalse(loved())
            composeRule.onNodeWithTag("playlist_picker_loved").assertIsOff().performClick()
            composeRule.waitUntil(20_000L) { loved() }
            composeRule.waitForIdle()
            composeRule.waitUntil(20_000L) {
                runCatching { composeRule.onNodeWithTag("playlist_picker_loved").assertIsOn() }.isSuccess
            }
            assertEquals(0, dismissed.get())
        }

    @Test
    fun withoutARewayahAnyLovedRewayahOfTheReciterCounts() =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            shell.engine.toggleLovedRecitation(2u, "reciter", "other-rewayah", null, 1L)
            show(shell, rewayatId = null)
            composeRule.waitUntil(20_000L) {
                runCatching { composeRule.onNodeWithTag("playlist_picker_loved").assertIsOn() }.isSuccess
            }
        }
}
