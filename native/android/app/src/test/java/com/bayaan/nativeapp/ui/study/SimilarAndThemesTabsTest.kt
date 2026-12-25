// @ai-generated
package com.bayaan.nativeapp.ui.study

import android.app.Application
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.theme.BayaanColors
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SimilarAndThemesTabsTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val palette = studyPaletteFor(colors = BayaanColors.of(), readingTheme = null)

    private fun match(ayah: Int) = SimilarVerseMatch(
        matchedVerseKey = VerseKey(2, ayah),
        matchedWordsCount = 3,
        coverage = 50,
        score = 54,
        wordRanges = emptyList(),
    )

    private fun withMetadata(name: String, block: () -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            seedSampleTranslationsAndTafseer = false,
        ).use { block() }
    }

    @Test
    fun similarVersesShowTheirTextAndOpenWithOneTap() = withMetadata("similar_tap") {
        var matches by mutableStateOf(emptyList<SimilarVerseMatch>())
        val opened = mutableListOf<VerseKey>()
        composeRule.setContent {
            SimilarVersesStudyTab(
                sourceVerseKey = VerseKey(2, 1),
                matches = matches,
                verseArabicPreviews = mapOf(VerseKey(2, 5) to "نص"),
                rewayah = RewayahId.WARSH,
                palette = palette,
                isLoading = matches.isEmpty(),
                onJumpToVerse = { opened += it },
            )
        }
        // Results arrive after the screen is on.
        matches = listOf(match(5))
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Hafs 2:5", substring = true).assertExists()
        composeRule.onAllNodesWithText("words", substring = true).assertCountEquals(0)
        composeRule.onNodeWithText("نص", substring = true).performClick()
        assertEquals(listOf(VerseKey(2, 5)), opened)
    }

    @Test
    fun longResultListsOpenAndCloseAgain() = withMetadata("similar_more") {
        composeRule.setContent {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                SimilarVersesStudyTab(
                    sourceVerseKey = VerseKey(2, 1),
                    matches = (2..26).map(::match),
                    verseArabicPreviews = emptyMap(),
                    rewayah = RewayahId.HAFS,
                    palette = palette,
                    onJumpToVerse = {},
                )
            }
        }
        composeRule.onAllNodesWithText(" · Al-Baqarah", substring = true).assertCountEquals(20)
        composeRule.onNodeWithText("+5 more").performScrollTo().performClick()
        composeRule.onAllNodesWithText(" · Al-Baqarah", substring = true).assertCountEquals(25)
        composeRule.onNodeWithText("Show less").performScrollTo().performClick()
        composeRule.onAllNodesWithText(" · Al-Baqarah", substring = true).assertCountEquals(20)
    }

    @Test
    fun anUnreadableRewayahOffersARetry() = withMetadata("similar_failed") {
        var retries = 0
        composeRule.setContent {
            SimilarVersesStudyTab(
                sourceVerseKey = VerseKey(2, 1),
                matches = listOf(match(5)),
                verseArabicPreviews = emptyMap(),
                rewayah = RewayahId.WARSH,
                palette = palette,
                rewayahShortLabel = "Warsh",
                textFailed = true,
                onRetry = { retries++ },
                onJumpToVerse = {},
            )
        }
        composeRule.onNodeWithText("Couldn't load the Warsh text.").assertExists()
        composeRule.onNodeWithText("Try again").performClick()
        assertEquals(1, retries)
    }

    @Test
    fun themePassageUsesTheRewayahNumbers() = withMetadata("theme") {
        composeRule.setContent {
            AyahThemesStudyTab(
                themes = listOf(
                    AyahThemePassage(
                        themeTitle = "Title",
                        surahId = 2,
                        ayahFrom = 1,
                        ayahTo = 5,
                        keywords = listOf("keyword"),
                        rewayahVerseKeys = listOf("2:1", "2:2", "2:3", "2:4"),
                    ),
                ),
                palette = palette,
                onJumpToVerse = {},
            )
        }
        composeRule.onNodeWithText("2:1 – 2:4").assertExists()
        composeRule.onNodeWithText("4").assertExists()
        composeRule.onAllNodesWithText("keyword").assertCountEquals(0)
    }

    @Test
    fun themePassageCountsItsOwnVerses() {
        val passage = AyahThemePassage("Title", surahId = 2, ayahFrom = 38, ayahTo = 39, keywords = emptyList())
        assertEquals(2, passage.verseCount)
        assertEquals(1, passage.copy(ayahTo = 38).verseCount)
        assertEquals(4, passage.copy(rewayahVerseKeys = listOf("2:1", "2:2", "2:3", "2:4")).verseCount)
    }

    // @ai-start
    @Test
    fun rootExplorerHeadsTheRootInTheUiLanguage() = withMetadata("root_header") {
        composeRule.setContent {
            RootExplorerStudyTab(
                target = null,
                result = RootSearchResult(
                    root = QuranRootSummary(id = 1, root = "ق و ل", words = 3, ayahs = 2),
                    lemmas = emptyList(),
                    hits = emptyList(),
                ),
                selectedLemmaId = null,
                arabicPreviews = emptyMap(),
                rewayah = RewayahId.HAFS,
                tajweedEnabled = false,
                palette = palette,
                isLoading = false,
                onSelectLemma = {},
                onRequestMorePreviews = {},
                onJumpToVerse = {},
            )
        }
        composeRule.onNodeWithText("Root \u2068ق و ل\u2069").assertExists()
        composeRule.onAllNodesWithText(MORPH_ROOT_LABEL).assertCountEquals(0)
    }
    // @ai-end

    // @ai-start
    @Test
    fun aSelectedTranslationThatIsNotDownloadedCanBeRemoved() {
        val toggled = mutableListOf<String>()
        composeRule.setContent {
            TranslationStudyTab(
                translations = emptyList(),
                availableEditions = listOf(
                    TranslationEdition("saheeh", "en", "Saheeh", "Saheeh International", "text", TextDirection.LTR),
                ),
                selectedEditionIds = listOf("saheeh", "fr.missing"),
                fontScale = 1f,
                palette = palette,
                onFontScaleChange = {},
                onToggleEdition = { toggled += it },
                onReorderEdition = { _, _ -> },
            )
        }
        composeRule.onNodeWithText("Switch (2)").performClick()
        composeRule.onNodeWithContentDescription("Remove").performClick()
        assertEquals(listOf("fr.missing"), toggled)
    }
    // @ai-end
}
