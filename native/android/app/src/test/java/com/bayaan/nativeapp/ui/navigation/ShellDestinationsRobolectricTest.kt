// @ai-generated
package com.bayaan.nativeapp.ui.navigation

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.settings.SettingsRoutes
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

/** The shell's own destinations and the callbacks of its default slots. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class ShellDestinationsRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private val calls = mutableListOf<String>()

    private companion object {
        /** `sheets:verseActions.contentSettings` in English. */
        const val SETTINGS_GEAR = "Translation and tafseer settings"
    }

    private val actions = BayaanNavActions(
        back = { calls += "back" },
        openMushafPage = { page, verse -> calls += "mushaf:$page:$verse" },
        openSettingsPage = { calls += "settings:$it" },
        openQuranHit = { verse, words -> calls += "hit:$verse:$words" },
    )

    private fun withSession(block: (StagedRustSession) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use(block)
    }

    private fun scope(session: StagedRustSession) = BayaanDestinationScope(
        repository = session.repository,
        playerBridge = InMemoryPlayerBridge(),
        actions = actions,
        onLanguageChanged = {},
    )

    private fun themed(
        session: StagedRustSession,
        restoration: StateRestorationTester? = null,
        content: @Composable () -> Unit,
    ) {
        val i18n = BayaanLocalizationController(
            UniFfiRustI18nBridge { session.nativeEngine.engine },
            LanguageCode.EN,
        )
        val catalog = session.repository.getReadingThemeCatalog()
        val themed: @Composable () -> Unit = {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) { content() }
            }
        }
        if (restoration != null) restoration.setContent(themed) else composeRule.setContent(themed)
        composeRule.waitForIdle()
    }

    @Test
    fun theTranslationsPageGoesBackToWhatWasUnderIt() = withSession { session ->
        themed(session) { SettingsPageDestination(scope(session), SettingsRoutes.TRANSLATIONS) }

        composeRule.onNodeWithTag("settings_content_manager_page").assertIsDisplayed()
        composeRule.onNodeWithTag("settings_subpage_back_button").performClick()
        composeRule.waitForIdle()
        assertEquals(listOf("back"), calls)
    }

    @Test
    fun openingASurahFromTheShellFlashesNoVerse() = withSession { session ->
        runBlocking { openSurahInReader(session.repository, actions, surahId = 18) }

        val page = runBlocking {
            session.repository.getPageForVerse(
                VerseKey(18, 1),
                session.repository.observePreferences().value.mushafScript,
            )
        }
        assertEquals(listOf("mushaf:$page:null"), calls)
    }

    @Test
    fun theWordStudyGearOpensTranslationsAndTheSheetStaysClosedAfterwards() = withSession { session ->
        val restoration = StateRestorationTester(composeRule)
        themed(session, restoration) {
            DeepLinkWordStudyOverlay(
                args = BayaanRoutes.MushafArgs(page = 42, highlightedVerse = VerseKey(2, 255), wordPosition = 4),
                scope = scope(session),
            )
        }
        composeRule.onNodeWithText("Word Study").assertIsDisplayed()
        val dialog = ShadowDialog.getLatestDialog() as? ComponentDialog
        assertNotNull(dialog)
        composeRule.runOnUiThread { dialog!!.onBackPressedDispatcher.onBackPressed() }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Translation").performClick()
        composeRule.waitForIdle()

        // The header's gear comes first; the tab has its own button to the same page lower down.
        composeRule.onAllNodesWithContentDescription(SETTINGS_GEAR)[0].performClick()
        composeRule.waitForIdle()
        assertEquals(listOf("settings:${SettingsRoutes.TRANSLATIONS}"), calls)

        // Coming back to the reader composes the overlay again.
        restoration.emulateSavedInstanceStateRestore()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Word Study").assertDoesNotExist()
        composeRule.onNodeWithText("Play from Here").assertDoesNotExist()
    }

    @Test
    fun aSearchHitOpensTheReaderWithItsMatchedWords() = withSession { session ->
        themed(session) { BayaanScreenSlots().search(scope(session)) }

        val hit = SemanticsMatcher("is a verse hit") { node ->
            node.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("search_verse_hit_") == true
        }
        composeRule.onNodeWithTag("search_input_field").performTextInput("الرحمن")
        composeRule.waitUntil(30_000) {
            composeRule.onAllNodesWithTag("search_results_list").fetchSemanticsNodes().isNotEmpty() &&
                runCatching { composeRule.onNodeWithTag("search_results_list").performScrollToNode(hit) }.isSuccess
        }
        composeRule.onAllNodes(hit)[0].performClick()
        composeRule.waitForIdle()

        assertTrue(calls.toString(), calls.single().matches(Regex("""hit:.*:\[\d+(, \d+)*]""")))
    }

    // @ai-start
    @Test
    fun aLinksRewayahIsShownByTheWordStudyOverlayAndNotSaved() = withSession { session ->
        themed(session) {
            DeepLinkWordStudyOverlay(
                args = BayaanRoutes.MushafArgs(
                    page = 42,
                    highlightedVerse = VerseKey(2, 255),
                    wordPosition = 4,
                    rewayah = RewayahId.WARSH,
                ),
                scope = scope(session),
            )
        }
        val dialog = ShadowDialog.getLatestDialog() as ComponentDialog
        composeRule.runOnUiThread { dialog.onBackPressedDispatcher.onBackPressed() }
        composeRule.waitForIdle()

        assertTrue(composeRule.onAllNodesWithText("Warsh", substring = true).fetchSemanticsNodes().isNotEmpty())
        assertEquals(RewayahId.HAFS, session.repository.observePreferences().value.rewayah)
    }

    @Test
    fun theCollectionScreenShowsAPushedPlaylistAndBackLeavesThePage() = withSession { session ->
        themed(session) {
            PlaylistPageDestination(scope(session), "p1", BayaanScreenSlots().collection)
        }
        assertEquals(emptyList<String>(), calls)

        composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
        composeRule.waitForIdle()
        assertEquals(listOf("back"), calls)
    }

    @Test
    fun aPushedPlaylistPageLeavesOnceWhenItsScreenReachesTheHub() = withSession { session ->
        var reported by mutableStateOf<CollectionDestination?>(null)
        var asked: CollectionDestination? = null
        var singlePane = false
        themed(session) {
            PlaylistPageDestination(scope(session), "p1") { page ->
                asked = page.collectionDestination
                singlePane = LocalCollectionSinglePane.current
                val observer = LocalCollectionDestinationObserver.current
                val shown = reported ?: page.collectionDestination
                LaunchedEffect(shown) { observer?.invoke(shown) }
            }
        }
        assertEquals(CollectionDestination.PlaylistDetail("p1"), asked)
        assertTrue(singlePane)
        assertEquals(emptyList<String>(), calls)

        composeRule.runOnUiThread { reported = CollectionDestination.Hub }
        composeRule.waitForIdle()
        composeRule.runOnUiThread { reported = CollectionDestination.Playlists }
        composeRule.waitForIdle()
        composeRule.runOnUiThread { reported = CollectionDestination.Hub }
        composeRule.waitForIdle()
        assertEquals(listOf("back"), calls)
    }
    // @ai-end
}

