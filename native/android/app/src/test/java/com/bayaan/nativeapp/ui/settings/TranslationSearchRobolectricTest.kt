// @ai-generated
package com.bayaan.nativeapp.ui.settings

import android.app.Application
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performTextReplacement
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The Clear Quran out of the box, and the search box over the list of translations. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
class TranslationSearchRobolectricTest : SettingsRobolectricTestBase() {

    private fun withPage(name: String, block: (StagedRustSession) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            ContentManagerPage(
                                repository = session.repository,
                                bridge = bridge,
                                downloads = null,
                                onBack = {},
                                engine = engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            block(session)
            bridge.close()
        }
    }

    private fun search(query: String) {
        composeRule.onNodeWithTag("translations_search_input").performTextReplacement(query)
        composeRule.waitForIdle()
    }

    /** The identifiers of the rows on the page whose tag starts with [prefix]. */
    private fun rows(prefix: String): List<String> = composeRule.onAllNodes(hasTestTagPrefix(prefix))
        .fetchSemanticsNodes()
        .map { it.config[SemanticsProperties.TestTag].removePrefix(prefix) }

    private fun absent(tag: String) = composeRule.onAllNodes(hasTestTag(tag)).fetchSemanticsNodes().isEmpty()

    @Test
    fun aNewInstallationReadsTheClearQuran() = withPage("translation_default") { session ->
        assertEquals("clear-quran", UserPreferences().translationEditionId)
        assertEquals(listOf("clear-quran"), session.nativeEngine.engine.getAppSettings().activeTranslationIds)
        // Its card is the active one, so the other bundled edition is the one listed.
        composeRule.onNodeWithText("The Clear Quran").assertExists()
        assertEquals(listOf("saheeh"), rows("installed_edition_"))
    }

    @Test
    fun theSearchBoxNarrowsTheListByNameAuthorAndLanguage() = withPage("translation_search") {
        val everyRemote = rows("remote_edition_").size

        search("  PICKTHALL ")
        assertEquals(listOf("en.pickthall"), rows("remote_edition_"))
        assertTrue(absent("installed_edition_saheeh"))

        search("urdu")
        val urdu = rows("remote_edition_")
        assertTrue(urdu.isNotEmpty() && urdu.all { it.startsWith("ur.") })

        search("saheeh")
        assertEquals(listOf("saheeh"), rows("installed_edition_"))
        assertTrue(rows("remote_edition_").isEmpty())

        // The Clear Quran's author: the active card stays where it is, and no other row matches.
        search("khattab")
        composeRule.onNodeWithText("The Clear Quran").assertExists()
        composeRule.onNodeWithText("No translations found").assertExists()
        assertTrue(rows("installed_edition_").isEmpty())

        search("")
        assertEquals(everyRemote, rows("remote_edition_").size)
        composeRule.onNodeWithText("No translations found").assertDoesNotExist()
    }

    @Test
    fun aQueryMatchesEveryFieldWithoutRegardToCase() {
        assertTrue(matchesTranslationQuery("", "Pickthall"))
        assertTrue(matchesTranslationQuery(" khatt ", "The Clear Quran", "Dr. Mustafa Khattab"))
        assertFalse(matchesTranslationQuery("urdu", "Pickthall", "English"))
    }
}
