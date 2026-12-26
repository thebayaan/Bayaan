// @ai-generated
package com.bayaan.nativeapp.ui.browse

import android.app.Application
import android.content.Context
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.ui.reciters.ReciterUiTestShell
import com.bayaan.nativeapp.ui.reciters.RecordingPlayerBridge
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The curated playlist screen against the live Rust catalogue. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SystemPlaylistBehaviorTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private class Fixture(
        val shell: ReciterUiTestShell,
        val player: RecordingPlayerBridge,
        val restoration: StateRestorationTester,
        val backs: () -> Int,
        val openedReciters: List<String>,
    ) {
        val playlist = shell.engine.getSystemPlaylist(PLAYLIST)!!
        val firstRow = playlist.surahIds.first().toInt().let { id ->
            "$id. ${shell.engine.surah(id.toUShort()).name}"
        }
    }

    private fun withScreen(
        language: LanguageCode = LanguageCode.EN,
        before: (ReciterUiTestShell) -> Unit = {},
        seed: (ReciterUiTestShell) -> Long = { SEED },
        block: Fixture.() -> Unit,
    ) = ReciterUiTestShell.use(tempFolder.newFolder(), language) { shell ->
        before(shell)
        val openingSeed = seed(shell)
        val player = RecordingPlayerBridge()
        var backs = 0
        val openedReciters = mutableListOf<String>()
        val tester = StateRestorationTester(composeRule)
        tester.setContent {
            shell.Content {
                SystemPlaylistDetailScreen(
                    repository = shell.session.repository,
                    playerBridge = player,
                    playlistId = PLAYLIST,
                    onBack = { backs += 1 },
                    onOpenReciter = { openedReciters += it },
                    engine = shell.engine,
                    newReciterSeed = { openingSeed },
                )
            }
        }
        val fixture = Fixture(shell, player, tester, { backs }, openedReciters)
        val loadedText = if (language == LanguageCode.AR) fixture.playlist.titleAr else fixture.firstRow
        waitFor { hasNodeWithText(loadedText) }
        fixture.block()
    }

    /** Runs the main looper between checks: results arrive there, outside composition. */
    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun hasNodeWithText(text: String) =
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()

    private fun Fixture.openOptions() {
        waitFor { hasNodeWithText(firstRow) }
        composeRule.onNodeWithText(firstRow).performTouchInput { longClick() }
        waitFor { hasNodeWithText(shell.strings.get("sheets:options.playNow")) }
    }

    private fun Fixture.tapOption(key: String) {
        composeRule.onNodeWithText(shell.strings.get(key)).performScrollTo().performClick()
    }

    private fun stickyBars() =
        composeRule.onAllNodesWithTag("system_playlist_sticky_bar").fetchSemanticsNodes().size

    @Test
    fun aTitleBarAppearsOnceTheHeaderHasScrolledAway() = withScreen {
        val back = shell.strings.get("common:actions.back")
        assertEquals(0, stickyBars())

        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(30)
        composeRule.waitForIdle()

        composeRule.onNodeWithTag("system_playlist_sticky_bar").assertIsDisplayed()
        composeRule.onNodeWithText(playlist.titleEn).assertIsDisplayed()
        assertEquals(1, composeRule.onAllNodesWithContentDescription(back).fetchSemanticsNodes().size)
        composeRule.onNodeWithContentDescription(back).performClick()
        composeRule.waitForIdle()
        assertEquals(1, backs())

        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(0)
        composeRule.waitForIdle()
        assertEquals(0, stickyBars())
    }

    @Test
    fun theTitleBarComposesInArabic() = withScreen(language = LanguageCode.AR) {
        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(30)
        composeRule.waitForIdle()

        composeRule.onNodeWithTag("system_playlist_sticky_bar").assertIsDisplayed()
        composeRule.onNodeWithText(playlist.titleAr).assertIsDisplayed()
    }

    // @ai-start
    @Test
    fun theTitleBarDoesNotPassTouchesToTheRowsUnderIt() = withScreen {
        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(30)
        composeRule.waitForIdle()

        composeRule.onNodeWithText(playlist.titleEn).performTouchInput { longClick() }
        composeRule.waitForIdle()

        assertTrue(!hasNodeWithText(shell.strings.get("sheets:options.playNow")))
    }
    // @ai-end

    @Test
    fun theSwitchedReciterSurvivesARecreation() = withScreen {
        val needed = playlist.surahIds.map { it.toInt().toUShort() }
        val standard = shell.engine.resolveReciterForSystemPlaylistSeeded(PLAYLIST, SEED)!!.reciter.id
        val all = shell.engine.browseReciters(
            filter = FfiBrowseRecitersFilter(
                surahId = null,
                query = null,
                teacher = null,
                student = null,
                styles = emptyList(),
                rewayatChipKeys = emptyList(),
                sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
            ),
            arabic = false,
            cancel = null,
        )
        val names = all.groupingBy { reciterLocalizedName(it, false) }.eachCount()
        val other = all.first { reciter ->
            reciter.id != standard &&
                names[reciterLocalizedName(reciter, false)] == 1 &&
                reciter.rewayat.any { it.surahList.containsAll(needed) }
        }
        val name = reciterLocalizedName(other, false)
        val withName = shell.strings.format("collection:systemPlaylist.withReciter", mapOf("reciter" to name))

        openOptions()
        tapOption("home:reciterBrowse.title")
        waitFor { hasNodeWithText(name) }
        composeRule.onNodeWithText(name).performClick()
        waitFor { hasNodeWithText(withName) }

        restoration.emulateSavedInstanceStateRestore()
        waitFor { hasNodeWithText(firstRow) }
        waitFor { hasNodeWithText(withName) }
        composeRule.onNodeWithContentDescription(shell.strings.get("common:actions.play")).performClick()
        waitFor { player.commands.any { it is AudioCommand.LoadQueue } }

        val load = player.commands.filterIsInstance<AudioCommand.LoadQueue>().single()
        assertEquals(playlist.surahIds.size, load.tracks.size)
        assertTrue(load.tracks.all { it.reciterId == other.id })
    }

    // @ai-start
    @Test
    fun theOptionsOpenThePlayingReciter() = withScreen {
        val reciterId = shell.engine.resolveReciterForSystemPlaylistSeeded(PLAYLIST, SEED)!!.reciter.id
        openOptions()
        tapOption("sheets:options.goToReciter")
        composeRule.waitForIdle()

        assertEquals(listOf(reciterId), openedReciters)
        assertTrue(!hasNodeWithText(shell.strings.get("sheets:options.playNow")))
    }
    // @ai-end

    @Test
    fun aDownloadOfAnOldAppVersionIsNotOfferedAgainAndCanBeRemoved() {
        lateinit var reciterId: String
        withScreen(
            before = { shell ->
                val target = shell.engine.resolveReciterForSystemPlaylistSeeded(PLAYLIST, SEED)!!
                reciterId = target.reciter.id
                assertEquals(target.reciter.rewayat.first().id, target.rewayah.id)
                val surah = shell.engine.getSystemPlaylist(PLAYLIST)!!.surahIds.first().toInt().toUShort()
                shell.engine.upsertDownloadedSurah(
                    FfiDownloadedSurah(reciterId, "", surah, "downloads/old.mp3", 5uL, 1_700_000_000_000L),
                )
            },
        ) {
            openOptions()
            waitFor { hasNodeWithText(shell.strings.get("sheets:downloadOptions.removeTitle")) }
            tapOption("sheets:downloadOptions.removeTitle")
            waitFor { hasNodeWithText(shell.strings.get("sheets:downloadOptions.removeMessage")) }
            composeRule.onNodeWithText(shell.strings.get("common:actions.remove")).performClick()
            waitFor { shell.engine.downloadsForReciterSorted(reciterId).isEmpty() }
        }
    }

    @Test
    fun removeDownloadAsksFirst() {
        lateinit var file: File
        lateinit var reciterId: String
        withScreen(
            before = { shell ->
                val engine = shell.engine
                val target = engine.resolveReciterForSystemPlaylistSeeded(PLAYLIST, SEED)!!
                val documents = ApplicationProvider.getApplicationContext<Context>().filesDir
                val spec = engine.downloadPlanSurah(
                    reciterId = target.reciter.id,
                    rewayatId = target.rewayah.id,
                    surah = engine.getSystemPlaylist(PLAYLIST)!!.surahIds.first().toInt().toUShort(),
                    docsDir = documents.absolutePath,
                ).specs.first()
                engine.downloadEnqueue(spec)
                val part = File(spec.partPath).apply {
                    parentFile?.mkdirs()
                    writeText("audio")
                }
                engine.downloadOnCompleted(spec.taskId, part.length().toULong())
                file = File(spec.finalPath).apply { parentFile?.mkdirs() }
                if (part.exists()) part.renameTo(file)
                reciterId = target.reciter.id
            },
        ) {
            val message = shell.strings.get("sheets:downloadOptions.removeMessage")
            openOptions()
            waitFor { hasNodeWithText(shell.strings.get("sheets:downloadOptions.removeTitle")) }
            tapOption("sheets:downloadOptions.removeTitle")
            waitFor { hasNodeWithText(message) }
            composeRule.onNodeWithText(shell.strings.get("common:actions.cancel")).performClick()
            composeRule.waitForIdle()
            assertTrue(file.isFile)
            assertEquals(1, shell.engine.downloadsForReciterSorted(reciterId).size)

            openOptions()
            tapOption("sheets:downloadOptions.removeTitle")
            waitFor { hasNodeWithText(message) }
            composeRule.onNodeWithText(shell.strings.get("common:actions.remove")).performClick()
            waitFor { shell.engine.downloadsForReciterSorted(reciterId).isEmpty() }
            assertTrue(!file.exists())

            // The screen reads its downloads again, so the menu offers Download.
            openOptions()
            waitFor { hasNodeWithText(shell.strings.get("common:actions.download")) }
            assertTrue(!hasNodeWithText(shell.strings.get("sheets:downloadOptions.removeTitle")))
        }
    }

    // @ai-start
    @Test
    fun aSurahLovedElsewhereIsOfferedForRemoval() = withScreen {
        val target = shell.engine.resolveReciterForSystemPlaylistSeeded(PLAYLIST, SEED)!!
        val surah = playlist.surahIds.first().toInt().toUShort()
        // The full player lies over this screen and writes while it stays composed.
        shell.engine.toggleLovedRecitation(surah, target.reciter.id, target.rewayah.id, null, 1_000L)
        composeRule.waitForIdle()

        openOptions()

        waitFor { hasNodeWithText(shell.strings.get("sheets:options.removeFromLoved")) }
    }
    // @ai-end

    // @ai-start
    @Test
    fun anOpeningOffersTheReciterOfItsOwnSeed() {
        fun ReciterUiTestShell.offered(seed: Long) =
            engine.resolveReciterForSystemPlaylistSeeded(PLAYLIST, seed)!!.reciter

        var openingSeed = SEED
        withScreen(
            seed = { shell ->
                val fixed = shell.engine.resolveReciterForSystemPlaylist(PLAYLIST)!!.reciter.id
                (1L..100L).first { shell.offered(it).id != fixed }.also { openingSeed = it }
            },
        ) {
            val name = reciterLocalizedName(shell.offered(openingSeed), false)
            openOptions()
            waitFor {
                hasNodeWithText(shell.strings.format("collection:systemPlaylist.withReciter", mapOf("reciter" to name)))
            }
        }
    }
    // @ai-end

    private companion object {
        const val PLAYLIST = "juz-amma"
        const val SEED = 7L
    }
}
