// @ai-generated
package com.bayaan.nativeapp.ui.browse

import android.app.Application
import android.content.Intent
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.components.assertIsNamed
import com.bayaan.nativeapp.ui.reciters.ReciterUiTestShell
import com.bayaan.nativeapp.ui.reciters.RecordingPlayerBridge
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.reciterHasSurah
import com.bayaan.nativeapp.ui.reciters.resolveDefaultReciterPlayback
import com.bayaan.nativeapp.ui.settings.BayaanSettingsState
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** What tapping a surah in Browse All Surahs does for each "Reciter choice" setting. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BrowseAllSurahsBehaviorTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private class Fixture(
        val shell: ReciterUiTestShell,
        val player: RecordingPlayerBridge,
        val picked: List<Int>,
    )

    private fun withScreen(
        askEveryTime: Boolean,
        selection: String? = null,
        viewMode: String? = "list",
        defaultReciterId: (ReciterUiTestShell) -> String? = { null },
        block: Fixture.() -> Unit,
    ) = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val repository = shell.session.repository
        viewMode?.let { shell.engine.setPreference("browseViewMode", it, 1_000L) }
        defaultReciterId(shell)?.let { id -> runBlocking { repository.updatePreferences { it.copy(reciterId = id) } } }
        RustSettingsBridge(repository, { shell.engine }, Dispatchers.Unconfined).use { bridge ->
            bridge.update { state ->
                val asked = state.copy(askEveryTime = askEveryTime)
                if (selection == null) asked else asked.copy(defaultReciterSelection = selection)
            }
        }
        val player = RecordingPlayerBridge()
        val picked = CopyOnWriteArrayList<Int>()
        composeRule.setContent {
            shell.Content {
                BrowseAllSurahsScreen(
                    repository = repository,
                    playerBridge = player,
                    onBack = {},
                    onPickReciterForSurah = { picked += it.id },
                    engine = shell.engine,
                )
            }
        }
        waitFor { surahNodes(viewMode == "list").isNotEmpty() }
        Fixture(shell, player, picked).block()
    }

    /** Runs the main looper between checks: results arrive there, outside composition. */
    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun surahNodes(list: Boolean) =
        composeRule.onAllNodesWithText(if (list) ROW else NAME, useUnmergedTree = true).fetchSemanticsNodes()

    private fun tapRow() = composeRule.onNodeWithText(ROW).performClick()

    private fun hasNodeWithText(text: String) =
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()

    private fun Fixture.tapOption(key: String) {
        composeRule.onNodeWithText(ROW).performTouchInput { longClick() }
        waitFor { hasNodeWithText(shell.strings.get(key)) }
        composeRule.onNodeWithText(shell.strings.get(key)).performScrollTo().performClick()
    }

    private fun Fixture.loadedReciterId() =
        (player.commands.single() as AudioCommand.LoadQueue).tracks.single().reciterId

    @Test
    fun tapAsksForAReciterWhileAskEveryTimeIsOn() = withScreen(askEveryTime = true) {
        tapRow()
        waitFor { hasNodeWithText(shell.strings.get("sheets:selectReciter.title")) }

        assertTrue(player.commands.isEmpty())
        assertTrue(picked.isEmpty())
    }

    @Test
    fun tapPlaysARandomReciterWithoutOpeningTheBrowser() =
        withScreen(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_RANDOM) {
            tapRow()
            waitFor { player.commands.isNotEmpty() }

            val reciter = shell.engine.getReciter(loadedReciterId()!!)!!
            assertTrue(reciterHasSurah(reciter, 2))
            assertTrue(picked.isEmpty())
        }

    @Test
    fun tapOpensTheReciterBrowserWhenBrowseAllIsChosen() =
        withScreen(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_BROWSE_ALL) {
            tapRow()
            waitFor { picked.isNotEmpty() }

            assertEquals(listOf(2), picked)
            assertTrue(player.commands.isEmpty())
        }

    @Test
    fun cardTapPlaysTheDefaultReciter() = withScreen(
        askEveryTime = false,
        selection = BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT,
        viewMode = "card",
    ) {
        composeRule.onNodeWithText(NAME, useUnmergedTree = true).performClick()
        waitFor { player.commands.isNotEmpty() }

        assertEquals(BUILT_IN_DEFAULT_RECITER_ID, loadedReciterId())
        assertTrue(picked.isEmpty())
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun tabletColumnTapPlaysTheDefaultReciter() =
        withScreen(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT) {
            tapRow()
            waitFor { player.commands.isNotEmpty() }

            assertEquals(BUILT_IN_DEFAULT_RECITER_ID, loadedReciterId())
        }

    @Test
    fun optionsPlayNowFollowsTheSetting() =
        withScreen(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_BROWSE_ALL) {
            tapOption("sheets:options.playNow")
            waitFor { picked.isNotEmpty() }

            assertEquals(listOf(2), picked)
            assertTrue(player.commands.isEmpty())
        }

    @Test
    fun queueingFromADefaultReciterWithoutTheSurahOpensTheBrowser() = withScreen(
        askEveryTime = false,
        defaultReciterId = { shell ->
            shell.engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, 2) }.id
        },
    ) {
        tapOption("sheets:options.addToQueue")
        waitFor { picked.size == 1 }
        tapOption("player:queue.playNext")
        waitFor { picked.size == 2 }

        assertEquals(listOf(2, 2), picked)
        assertTrue(player.commands.isEmpty())
        composeRule.onNodeWithTag("browse_surahs_search_input").assertExists()
    }

    // @ai-start
    @Test
    fun optionsShareSendsTheDefaultRecitation() = withScreen(askEveryTime = false) {
        val play = resolveDefaultReciterPlayback(shell.engine, "", 2) as SurahPlaybackTarget.Play
        tapOption("common:actions.share")
        composeRule.waitForIdle()

        val chooser = shadowOf(ApplicationProvider.getApplicationContext<Application>()).nextStartedActivity
        @Suppress("DEPRECATION")
        val sent = chooser.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)!!.getStringExtra(Intent.EXTRA_TEXT)!!
        val link = "https://app.thebayaan.com/reciter/${play.reciter.slug}/2?rewayah=${play.stream.id}"
        assertTrue("Shared: $sent", sent.endsWith("\n$link"))
    }
    // @ai-end

    // @ai-start
    private fun withRestorableScreen(block: (ReciterUiTestShell, StateRestorationTester) -> Unit) =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            shell.engine.setPreference("browseViewMode", "list", 1_000L)
            val tester = StateRestorationTester(composeRule)
            tester.setContent {
                shell.Content {
                    BrowseAllSurahsScreen(
                        repository = shell.session.repository,
                        playerBridge = RecordingPlayerBridge(),
                        onBack = {},
                        engine = shell.engine,
                    )
                }
            }
            waitFor { hasNodeWithText(ROW) }
            block(shell, tester)
        }

    @Test
    fun theListKeepsItsPlaceWhenTheScreenComesBackAndANewSortStartsAtTheTop() =
        withRestorableScreen { shell, tester ->
            val far = "78. ${shell.engine.surah(78u).name}"
            composeRule.onNode(hasScrollToIndexAction()).performScrollToNode(hasText(far))
            composeRule.onNodeWithText(far).assertIsDisplayed()

            tester.emulateSavedInstanceStateRestore()
            waitFor { hasNodeWithText(far) || hasNodeWithText(ROW) }
            composeRule.onNodeWithText(far).assertIsDisplayed()

            composeRule.onNodeWithTag("surah_sort_desc").performClick()
            waitFor { hasNodeWithText("114. ${shell.engine.surah(114u).name}") }
            composeRule.onNodeWithText("114. ${shell.engine.surah(114u).name}").assertIsDisplayed()
        }

    @Test
    fun aRestoredSearchNeverReadsAsNoResults() = withRestorableScreen { shell, tester ->
        val noResults = shell.strings.get("common:status.noResults")
        val mulk = "67. ${shell.engine.surah(67u).name}"
        composeRule.onNodeWithTag("browse_surahs_search_input").assertIsNamed().performTextInput("mulk")
        waitFor { hasNodeWithText(mulk) && !hasNodeWithText(ROW) }

        tester.emulateSavedInstanceStateRestore()
        waitFor {
            assertTrue("no results flashed", !hasNodeWithText(noResults))
            hasNodeWithText(mulk)
        }

        composeRule.onNodeWithTag("browse_surahs_search_input").performTextClearance()
        composeRule.onNodeWithTag("browse_surahs_search_input").performTextInput("qqqqzzzz")
        waitFor { hasNodeWithText(noResults) }
    }
    // @ai-end

    private companion object {
        const val NAME = "Al-Baqarah"
        const val ROW = "2. Al-Baqarah"
    }

    @Test
    fun aNewUserSeesCards() = withScreen(askEveryTime = false, viewMode = null) {
        waitFor { surahNodes(list = false).isNotEmpty() }
        assertTrue(surahNodes(list = true).isEmpty())
    }
}
