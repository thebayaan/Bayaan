// @ai-generated
package com.bayaan.nativeapp.ui.verse

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.study.RustVerseStudyGateway
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.study.VerseStudyGateway
import com.bayaan.nativeapp.ui.study.WordStudyBooksTabData
import com.bayaan.nativeapp.ui.study.WordStudyWordsTabData
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-notnight-xxhdpi")
class VerseActionsSheetTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private fun withSheet(
        name: String,
        isDark: Boolean = false,
        screen: VerseSheetScreen = VerseSheetScreen.WORD_STUDY,
        language: LanguageCode = LanguageCode.EN,
        gateway: (VerseStudyGateway) -> VerseStudyGateway,
        block: () -> Unit,
    ) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session: StagedRustSession ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = if (isDark) catalog.defaultDark else catalog.defaultLight
            val studyGateway = gateway(RustVerseStudyGateway(session.repository))
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = theme, themeCatalog = catalog) {
                        VerseActionsSheet(
                            verseKey = VerseKey(2, 2),
                            pageNumber = 2,
                            isBookmarked = false,
                            activeHighlight = null,
                            repository = session.repository,
                            onPlayVerse = {},
                            onJumpToVerse = {},
                            onDismiss = {},
                            initialScreen = screen,
                            readingTheme = theme,
                            studyGateway = studyGateway,
                        )
                    }
                }
            }
            block()
        }
    }

    private fun waitForText(text: String) = composeRule.waitUntil(timeoutMillis = 10_000L) {
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
    }

    @Test
    fun wordsCanBeReachedWhenTheBooksDoNotLoad() = withSheet(
        name = "books_fail",
        gateway = { real ->
            object : VerseStudyGateway by real {
                override suspend fun getWordStudyBooksTab(
                    verseKeys: List<VerseKey>,
                    cancel: FfiCancellationToken?,
                ): WordStudyBooksTabData = error("database disk image is malformed")
            }
        },
    ) {
        waitForText("Tap a word to study it")
        composeRule.onNodeWithText("I'rab books").performClick()
        waitForText("Couldn't load the i'rab.")
        composeRule.onNodeWithText("I'rab books").assertIsSelected()
        composeRule.onNodeWithText("Words").performClick()
        waitForText("Tap a word to study it")
        composeRule.onNodeWithText("Words").assertIsSelected()
    }

    @Test
    fun booksCanBeReachedWhenTheWordsDoNotLoad() = withSheet(
        name = "words_fail",
        gateway = { real ->
            object : VerseStudyGateway by real {
                override suspend fun getWordStudyWordsTab(
                    verseKey: VerseKey,
                    language: LanguageCode,
                    cancel: FfiCancellationToken?,
                ): WordStudyWordsTabData = error("database disk image is malformed")
            }
        },
    ) {
        waitForText("Couldn't load the words.")
        composeRule.onNodeWithText("I'rab books").performClick()
        composeRule.waitUntil(timeoutMillis = 10_000L) {
            composeRule.onAllNodesWithText("Couldn't load the words.").fetchSemanticsNodes().isEmpty()
        }
        composeRule.onNodeWithText("I'rab books", substring = true).assertIsSelected()
    }

    // @ai-start
    @Test
    fun theHighlightColoursHaveArabicNames() = withSheet(
        name = "colours",
        screen = VerseSheetScreen.HIGHLIGHT,
        language = LanguageCode.AR,
        gateway = { it },
    ) {
        for (name in listOf("أصفر", "أخضر", "أزرق", "برتقالي", "بنفسجي")) {
            composeRule.onNodeWithContentDescription(name).assertExists()
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-land-mdpi")
    fun theTabletNoteCardStaysAboveTheKeyboard() = withSheet(
        name = "keyboard",
        screen = VerseSheetScreen.NOTE,
        gateway = { it },
    ) {
        waitForText("Save Note")
        composeRule.onNodeWithContentDescription("Write your note here...").assertExists()
        val window = requireNotNull((ShadowDialog.getLatestDialog() as? ComponentDialog)?.window)
        val keyboardPx = 400
        composeRule.runOnUiThread {
            val insets = WindowInsetsCompat.Builder()
                .setInsets(WindowInsetsCompat.Type.ime(), Insets.of(0, 0, 0, keyboardPx))
                .setVisible(WindowInsetsCompat.Type.ime(), true)
                .build()
            ViewCompat.dispatchApplyWindowInsets(window.decorView, insets)
        }
        composeRule.waitForIdle()
        val save = composeRule.onNodeWithText("Save Note").performScrollTo().fetchSemanticsNode()
        val visibleHeight = window.decorView.height - keyboardPx
        assertTrue("Save ends at ${save.boundsInRoot.bottom}", save.boundsInRoot.bottom <= visibleHeight)
    }
    // @ai-end

    @Test
    fun systemBarIconsFollowTheSheetNotTheDevice() = withSheet(
        name = "bars",
        isDark = true,
        gateway = { it },
    ) {
        composeRule.waitForIdle()
        val window = (ShadowDialog.getLatestDialog() as? ComponentDialog)?.window
        assertNotNull(window)
        val controller = WindowCompat.getInsetsController(window!!, window.decorView)
        assertFalse(controller.isAppearanceLightNavigationBars)
        assertFalse(controller.isAppearanceLightStatusBars)
    }
}
