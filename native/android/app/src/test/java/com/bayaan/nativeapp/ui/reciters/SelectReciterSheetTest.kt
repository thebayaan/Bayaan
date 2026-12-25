// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowToast

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SelectReciterSheetTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private class Fixture(
        val shell: ReciterUiTestShell,
        val settings: RustSettingsBridge,
        val player: RecordingPlayerBridge,
        val browsed: List<Int>,
        val surah: SurahMeta,
        val chooser: SurahPlaybackChooser,
    )

    private fun withChooser(
        askEveryTime: Boolean,
        selection: String? = null,
        defaultReciterId: (ReciterUiTestShell) -> String? = { null },
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
        block: Fixture.() -> Unit,
    ) = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val repository = shell.session.repository
        defaultReciterId(shell)?.let { id -> runBlocking { repository.updatePreferences { it.copy(reciterId = id) } } }
        val settings = RustSettingsBridge(repository, { shell.engine }, Dispatchers.Unconfined)
        settings.update { state ->
            val asked = state.copy(askEveryTime = askEveryTime)
            if (selection == null) asked else asked.copy(defaultReciterSelection = selection)
        }
        val player = RecordingPlayerBridge()
        val browsed = CopyOnWriteArrayList<Int>()
        lateinit var chooser: SurahPlaybackChooser
        composeRule.setContent {
            shell.Content {
                chooser = rememberSurahPlaybackChooser(
                    repository = repository,
                    playerBridge = player,
                    onBrowseRecitersForSurah = { browsed += it.id },
                    engine = shell.engine,
                    settingsBridge = settings,
                    ioDispatcher = ioDispatcher,
                )
            }
        }
        composeRule.waitForIdle()
        try {
            Fixture(shell, settings, player, browsed, shell.engine.surah(2u).toAppSurahMeta(), chooser).block()
        } finally {
            settings.close()
        }
    }

    private fun Fixture.openSheet() {
        composeRule.runOnIdle { chooser.play(surah) }
        composeRule.waitUntil(20_000L) {
            composeRule.onAllNodesWithTag("select_reciter_ask").fetchSemanticsNodes().isNotEmpty()
        }
    }

    /** Runs the main looper between checks: the result arrives there, outside composition. */
    private fun waitForResult(condition: () -> Boolean) = composeRule.waitUntil(10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun sheetIsOpen() =
        composeRule.onAllNodesWithTag("select_reciter_ask").fetchSemanticsNodes().isNotEmpty()

    @Test
    fun askOffSavesTheTappedOptionAndPlaysARandomReciterWhoHasTheSurah() =
        withChooser(askEveryTime = true) {
            openSheet()
            composeRule.onNodeWithText(shell.strings.get("sheets:selectReciter.title")).assertExists()
            composeRule.onNodeWithTag("select_reciter_ask").assertIsOn().performClick()
            composeRule.onNodeWithTag("select_reciter_ask").assertIsOff()

            composeRule.onNodeWithTag("select_reciter_random").performClick()
            waitForResult { player.commands.isNotEmpty() }

            assertEquals("randomReciter", settings.state.value.defaultReciterSelection)
            val load = player.commands.single() as AudioCommand.LoadQueue
            assertTrue(load.autoPlay)
            val track = load.tracks.single()
            assertEquals(2, track.surah)
            val stream = shell.engine.getReciter(track.reciterId!!)!!.rewayat.first { it.id == track.rewayahId }
            assertTrue("the random recording must exist", streamHasSurah(stream, 2))
            assertTrue("the sheet closes", !sheetIsOpen())
            assertTrue(browsed.isEmpty())
        }

    @Test
    fun askOnBrowsesOnceAndSavesNothing() = withChooser(askEveryTime = true) {
        val before = settings.state.value.defaultReciterSelection
        openSheet()
        composeRule.onNodeWithTag("select_reciter_browse_all").performClick()
        composeRule.waitForIdle()

        assertEquals(listOf(2), browsed)
        assertEquals(before, settings.state.value.defaultReciterSelection)
        assertTrue(settings.state.value.askEveryTime)
        assertTrue(player.commands.isEmpty())
        assertTrue(!sheetIsOpen())
    }

    @Test
    fun useDefaultPlaysTheBuiltInReciterWithoutASheet() {
        val held = HeldDispatcher()
        withChooser(askEveryTime = false, selection = "useDefault", ioDispatcher = held) {
            composeRule.runOnIdle {
                chooser.play(surah)
                chooser.play(surah)
                // The first choice is still being resolved while the second tap arrives.
                held.release()
            }
            waitForResult { player.commands.isNotEmpty() }
            composeRule.waitForIdle()

            val load = player.commands.single() as AudioCommand.LoadQueue
            assertEquals(BUILT_IN_DEFAULT_RECITER_ID, load.tracks.single().reciterId)
            assertTrue(!sheetIsOpen())
        }
    }

    @Test
    fun useDefaultWithoutTheSurahSaysSoAndOpensTheBrowser() {
        var partialName = ""
        withChooser(
            askEveryTime = false,
            selection = "useDefault",
            defaultReciterId = { shell ->
                val partial = shell.engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, 2) }
                partialName = partial.name
                partial.id
            },
        ) {
            composeRule.runOnIdle { chooser.play(surah) }
            waitForResult { browsed.isNotEmpty() }

            assertEquals(listOf(2), browsed)
            assertTrue(player.commands.isEmpty())
            val toast = ShadowToast.getTextOfLatestToast()
            assertTrue("toast names the reciter: $toast", toast.contains(partialName))
            assertTrue(toast.contains(shell.strings.get("sheets:selectReciter.surahUnavailableHint")))
        }
    }

    /** Keeps background work waiting until [release]. */
    private class HeldDispatcher : CoroutineDispatcher() {
        private val gate = CountDownLatch(1)

        fun release() = gate.countDown()

        override fun dispatch(context: CoroutineContext, block: Runnable) =
            Dispatchers.IO.dispatch(context) {
                gate.await()
                block.run()
            }
    }
}
