// @ai-generated
package com.bayaan.nativeapp.ui.study

import android.app.Application
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.WordClip
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.IrabEntry
import com.bayaan.nativeapp.core.model.IrabEntryKind
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MorphFact
import com.bayaan.nativeapp.core.model.RasmBasis
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.ui.theme.BayaanColors
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class WordStudyTabsTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val palette = studyPaletteFor(colors = BayaanColors.of(), readingTheme = null)
    private val verse = VerseKey(2, 2)
    private val texts = listOf("كلمة", "أخرى", "ثالثة")

    private val words = texts.mapIndexed { index, text ->
        WbwWord(
            id = index + 1L, verseKey = verse, position = index + 1, textUthmani = text, textIndoPak = null,
            translation = "meaning${index + 1} ", transliteration = "translit${index + 1}", audioUrl = null,
        )
    }

    private fun irab(position: Int, vararg facts: MorphFact) = IrabWord(
        verseKey = verse,
        position = position,
        entries = listOf(IrabEntry(IrabEntryKind.STEM, "", "irab$position")),
        agreed = true,
        morph = facts.toList(),
    )

    private val bundle = WordStudyBundle(
        verseKey = verse,
        irabWords = listOf(
            irab(1, MorphFact("النوع", "particle")),
            irab(2, MorphFact(MORPH_ROOT_LABEL, "ر ي ب"), MorphFact("النوع", "noun")),
            irab(3, MorphFact(MORPH_ROOT_LABEL, "ه د ي"), MorphFact("النوع", "verb")),
        ),
        irabPassages = emptyList(),
        gharibEntries = emptyList(),
        rasmNotes = listOf(
            RasmNote(
                verseKey = verse, wordFrom = 2, wordTo = 2, imlaei = "standard", kind = RasmKind.HADHF,
                standard = "ا", mushaf = "", markFrom = 0, markTo = 1, basis = RasmBasis.SIGN, reviewed = false,
            ),
        ),
        sources = emptyList(),
    )

    private class FakeClip : WordClipPlayer {
        override var clip: WordClip? by mutableStateOf(null)
        var stops = 0

        override fun stop() {
            stops++
            clip = null
        }
    }

    private val clip = FakeClip()
    private var startedAs = WordClipStatus.PLAYING
    private val played = mutableListOf<Int>()
    private var selected by mutableStateOf(1)
    private var showAll by mutableStateOf(false)
    private var isShown by mutableStateOf(true)
    private val scroll = ScrollState(0)

    @Composable
    private fun Screen(
        tab: WordStudyInternalTab = WordStudyInternalTab.WORDS,
        booksTab: WordStudyBooksTabData? = null,
        rewayah: RewayahId = RewayahId.HAFS,
        ownWordRange: IntRange? = null,
        modifier: Modifier = Modifier,
    ) {
        Column(modifier.verticalScroll(scroll)) {
            if (isShown) {
                WordStudyTab(
                    verseKey = verse,
                    rewayah = rewayah,
                    activeTab = tab,
                    showAllWords = showAll,
                    words = words,
                    wordStudy = bundle,
                    booksTab = booksTab,
                    rewayahReadings = emptyList(),
                    gharibSources = emptyList(),
                    rasmSources = emptyList(),
                    selectedWordPosition = selected,
                    language = LanguageCode.EN,
                    tajweedEnabled = false,
                    fontScale = 1f,
                    palette = palette,
                    resolveWordAudioUrl = { "url" },
                    onSelectTab = {},
                    onToggleShowAll = { showAll = it },
                    onSelectWord = { selected = it },
                    onPlayWordAudio = { word, _ ->
                        played += word.position
                        clip.clip = WordClip(word.verseKey, word.position, startedAs)
                    },
                    onOpenRootSearch = { _, _ -> },
                    ownWordRange = ownWordRange,
                    wordClip = clip,
                )
            }
        }
    }

    @Test
    fun aWordReadAlikeAndAParticleShowAllTheyHave() {
        composeRule.setContent { Screen() }
        composeRule.onNodeWithText("Words").assertIsSelected()
        composeRule.onNodeWithText("Read the same way in all 8 rewayat").assertExists()
        composeRule.onNodeWithText("particle").assertExists()
        composeRule.onAllNodesWithText("Show more").assertCountEquals(0)
        composeRule.onNodeWithText("Quranic Treebank", substring = true).assertExists()
        composeRule.onNodeWithText("“meaning1”").assertExists()
        composeRule.onAllNodesWithText("translit1", substring = true).assertCountEquals(0)
    }

    @Test
    fun showMoreStaysOpenOnTheNextWord() {
        selected = 2
        composeRule.setContent { Screen() }
        composeRule.onAllNodesWithText("noun").assertCountEquals(0)
        composeRule.onNodeWithText("Show more").performScrollTo().performClick()
        composeRule.onNodeWithText("noun").assertExists()
        selected = 3
        composeRule.waitForIdle()
        composeRule.onNodeWithText("verb").assertExists()
    }

    @Test
    fun rasmComparesTheMushafsWordWithTheStandardSpelling() {
        selected = 2
        composeRule.setContent { Screen() }
        composeRule.onNodeWithText("Mushaf").assertExists()
        // In the grid, in the header and in the Rasm section.
        composeRule.onAllNodesWithText(texts[1], useUnmergedTree = true).assertCountEquals(3)
        composeRule.onNodeWithText("standard").assertExists()
    }

    @Test
    fun theWholeVerseShowsMeaningAndAgreementOfEveryWord() {
        showAll = true
        composeRule.setContent { Screen() }
        for (n in 1..3) composeRule.onNodeWithText("meaning$n", useUnmergedTree = true).assertExists()
        composeRule.onAllNodesWithText("Confirmed by two independent analyses", useUnmergedTree = true)
            .assertCountEquals(3)
    }

    @Test
    fun aStepScrollsBackUpToTheWordCard() {
        composeRule.setContent { Screen(modifier = Modifier.height(320.dp)) }
        composeRule.runOnIdle { runBlocking { scroll.scrollTo(scroll.maxValue) } }
        composeRule.onNodeWithText("“meaning1”").assertIsNotDisplayed()
        selected = 2
        composeRule.waitForIdle()
        composeRule.onNodeWithText("“meaning2”").assertIsDisplayed()
    }

    @Test
    fun aStepBelowTheVisibleTopKeepsTheScrollPosition() {
        composeRule.setContent { Screen(modifier = Modifier.height(100.dp)) }
        selected = 2
        composeRule.waitForIdle()
        assertEquals(0, scroll.value)
    }

    @Test
    fun aSecondTapStopsTheWordAndSoDoesLeavingIt() {
        composeRule.setContent { Screen() }
        val button = composeRule.onNodeWithContentDescription("Play the word")
        button.performScrollTo().performClick()
        composeRule.onNodeWithText("Pause", useUnmergedTree = true).assertExists()
        button.performClick()
        assertEquals(listOf(1) to 1, played.toList() to clip.stops)

        button.performClick()
        selected = 2
        composeRule.waitForIdle()
        assertEquals("another word stops it", 2, clip.stops)

        composeRule.onNodeWithContentDescription("Play the word").performClick()
        isShown = false
        composeRule.waitForIdle()
        assertEquals("closing stops it", 3, clip.stops)
    }

    @Test
    fun aWordThatLoadsCanBeStoppedAndOneThatFailedTriedAgain() {
        startedAs = WordClipStatus.LOADING
        composeRule.setContent { Screen() }
        val button = composeRule.onNodeWithContentDescription("Play the word")
        button.performScrollTo().performClick()
        button.assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Loading..."))
        button.performClick()
        assertEquals(listOf(1) to 1, played.toList() to clip.stops)

        startedAs = WordClipStatus.FAILED
        button.performClick()
        button.assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Couldn't play"))
        button.performClick()
        assertEquals(listOf(1, 1, 1) to 1, played.toList() to clip.stops)
    }

    @Test
    fun onlyTheWordsOfADividedVerseAreStudied() {
        showAll = true
        composeRule.setContent { Screen(rewayah = RewayahId.WARSH, ownWordRange = 2..Int.MAX_VALUE) }
        composeRule.onAllNodesWithText("meaning1", useUnmergedTree = true).assertCountEquals(0)
        composeRule.onNodeWithText("meaning2", useUnmergedTree = true).assertExists()
        composeRule.onAllNodesWithContentDescription(texts[0]).assertCountEquals(0)
    }

    private fun books(keys: List<VerseKey>, id: Long) = VerseBooksGroup(
        verseKeys = keys,
        books = listOf(
            IrabBookPassagesGroup(
                bookId = 1, bookNameAr = "book", authorAr = "author",
                passages = listOf(IrabPassage(id, 1, "book", "author", part = "1", page = "23", text = "text$id")),
            ),
        ),
    )

    @Test
    fun booksSayWhichVersesTheyDiscuss() {
        val keys = (3..5).map { VerseKey(2, it) }
        composeRule.setContent {
            Screen(
                tab = WordStudyInternalTab.BOOKS,
                booksTab = WordStudyBooksTabData(keys, listOf(books(keys.take(2), 1), books(keys.drop(2), 2))),
            )
        }
        composeRule.onNodeWithText("2:3-4").assertExists()
        composeRule.onNodeWithText("2:5").assertExists()
        composeRule.onAllNodesWithText("Vol. 1, p. 23").assertCountEquals(2)
    }

    @Test
    fun oneHafsVerseNeedsNoCaptionButAnotherRewayahDoes() {
        var rewayah by mutableStateOf(RewayahId.HAFS)
        val tab = WordStudyBooksTabData(listOf(verse), listOf(books(listOf(verse), 1)))
        composeRule.setContent { Screen(WordStudyInternalTab.BOOKS, tab, rewayah) }
        composeRule.onAllNodesWithText("2:2", substring = true).assertCountEquals(0)
        rewayah = RewayahId.WARSH
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Hafs 2:2").assertExists()
    }

    @Test
    fun wordByWordReportsTheTappedWordAndOpensItOnALongPress() {
        val opened = mutableListOf<Int>()
        val tapped = mutableListOf<Int>()
        composeRule.setContent {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                WordByWordStudyTab(
                    verseKey = verse,
                    words = words,
                    wordStudy = bundle,
                    rewayah = RewayahId.HAFS,
                    language = LanguageCode.EN,
                    tajweedEnabled = false,
                    fontScale = 1f,
                    palette = palette,
                    resolveWordAudioUrl = { "url" },
                    onPlayWordAudio = { word, _ -> played += word.position },
                    onOpenWordDetail = { opened += it },
                    onSelectWord = { tapped += it },
                    wordClip = clip,
                )
            }
        }
        val third = composeRule.onAllNodesWithContentDescription(texts[2], substring = true).onFirst()
        third.performClick()
        assertEquals(listOf(3), tapped)
        assertEquals(listOf(3), played.toList())
        third.performTouchInput { longClick() }
        assertEquals(listOf(3), opened)
    }

    // @ai-start
    @Test
    fun wordByWordShowsNoWordCardUntilAWordIsChosen() {
        composeRule.setContent {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                WordByWordStudyTab(
                    verseKey = verse,
                    words = words,
                    wordStudy = bundle,
                    rewayah = RewayahId.HAFS,
                    language = LanguageCode.EN,
                    tajweedEnabled = false,
                    fontScale = 1f,
                    palette = palette,
                    resolveWordAudioUrl = { "url" },
                    onPlayWordAudio = { _, _ -> },
                    onOpenWordDetail = {},
                    wordClip = clip,
                )
            }
        }
        composeRule.onAllNodesWithText("Play the word").assertCountEquals(0)
        composeRule.onAllNodesWithContentDescription(texts[2], substring = true).onFirst().performClick()
        composeRule.onNodeWithText("Play the word").assertExists()
    }
    // @ai-end
}
