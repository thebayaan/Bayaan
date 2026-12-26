// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.content.Context
import android.view.View
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.LocalRealDensity
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The reader's verse list over the staged databases. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class VerseByVerseScreenTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun withSession(block: (StagedRustSession) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            block(session)
        }
    }

    private fun entries(
        session: StagedRustSession,
        page: Int,
        rewayah: RewayahId = RewayahId.HAFS,
    ): List<VerseByVerseDisplayEntry> = runBlocking {
        val projection = session.repository.getVerseByVersePage(
            script = MushafScript.MADANI_1421,
            rewayah = rewayah,
            pageNumber = page,
            darkMode = false,
            tajweedEnabled = false,
            numbering = NumberingSystem.LATN,
        )
        requireNotNull(projection).entries.map { entry ->
            when (entry) {
                is FfiReadingEntry.SurahHeader -> VerseByVerseDisplayEntry.SurahHeader(entry.banner, entry.basmala)
                is FfiReadingEntry.Verse -> VerseByVerseDisplayEntry.VerseRow(
                    readingVerse = entry.verse,
                    verseKey = entry.verse.verseKey.toAppModel(),
                    translations = emptyList(),
                    wbwWords = emptyList(),
                )
            }
        }
    }

    @Composable
    private fun VerseList(
        session: StagedRustSession,
        page: Int,
        entries: List<VerseByVerseDisplayEntry>,
        rewayah: RewayahId = RewayahId.HAFS,
        language: LanguageCode = LanguageCode.EN,
        playing: Set<VerseKey> = emptySet(),
        playingUnits: Set<String> = emptySet(),
        playingBasmala: Int? = null,
        isAudioPlaying: Boolean = true,
        isLoading: Boolean = false,
        selected: Set<VerseKey> = emptySet(),
        selectedUnits: List<String> = emptyList(),
        jumpTarget: VerseKey? = null,
        jumpUnit: String? = null,
        jumpCount: Int = 0,
        isJumpTarget: Boolean = true,
        askedSurah: Int? = null,
        wordByWord: Boolean = false,
        onTap: () -> Unit = {},
        onOpen: (VerseByVerseDisplayEntry.VerseRow) -> Unit = {},
        // @ai-start
        onWordTap: (VerseKey) -> Unit = {},
        pageDesign: MushafPageDesign? = null,
        continuous: ContinuousVerseList? = null,
        jumpPage: Int = page,
        onShownPage: (Int) -> Unit = {},
        followsToNextPage: Boolean = true,
        // @ai-end
    ) {
        val i18n = remember {
            BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
        }
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                    VerseByVerseScreen(
                        pageNumber = page,
                        rewayah = rewayah,
                        entries = entries,
                        isLoading = isLoading,
                        themeSpec = catalog.defaultLight,
                        tajweedEnabled = false,
                        allahNameColor = null,
                        fontScale = 1.8f,
                        translationFontScale = 1f,
                        arabicTextWeight = MushafTextWeight.NORMAL,
                        showTranslations = true,
                        wbwInlineEnabled = wordByWord,
                        wbwShowTranslation = true,
                        wbwShowTransliteration = false,
                        activePlayingVerse = playing.firstOrNull(),
                        bookmarkedVerses = emptySet(),
                        notedVerses = emptySet(),
                        highlightsByVerse = emptyMap(),
                        selectedVerseKeys = selected,
                        searchHighlightedVerse = jumpTarget,
                        contentPadding = PaddingValues(12.dp),
                        onWordTap = { verseKey, _, _ -> onWordTap(verseKey) },
                        onOpenVerseActions = {},
                        onNavigatePage = {},
                        isAudioPlaying = isAudioPlaying,
                        onToggleChrome = onTap,
                        onOpenRow = onOpen,
                        activePlayingVerses = playing,
                        playingUnitKeys = playingUnits,
                        selectedUnitKeys = selectedUnits,
                        playingBasmalaSurah = playingBasmala,
                        searchHighlightedUnitKey = jumpUnit,
                        jumpCount = jumpCount,
                        isJumpTarget = isJumpTarget,
                        askedSurah = askedSurah,
                        pageDesign = pageDesign,
                        continuous = continuous,
                        jumpPage = jumpPage,
                        onShownPage = onShownPage,
                        followsToNextPage = followsToNextPage,
                    )
                }
            }
        }
    }

    private fun row(key: String) = composeRule.onNodeWithTag("reading_list_row_$key")

    // @ai-start
    @Test
    @Config(qualifiers = "w900dp-h1200dp-xhdpi")
    fun onATabletTheTextIsAColumnOf680RealDp() = withSession { session ->
        val rows = entries(session, 3)
        var design by mutableStateOf(MushafPageDesign.BOOK)
        composeRule.setContent {
            val real = LocalDensity.current.density
            // As the activity draws everything on a tablet.
            CompositionLocalProvider(
                LocalRealDensity provides real,
                LocalDensity provides Density(real * 1.114f),
            ) { VerseList(session, 3, rows, pageDesign = design) }
        }
        val density = ApplicationProvider.getApplicationContext<Context>().resources.displayMetrics.density
        for (shown in MushafPageDesign.entries) {
            design = shown
            composeRule.waitForIdle()
            val width = row("2:6").fetchSemanticsNode().size.width / density
            assertEquals("$shown", 680f, width, 1.5f)
        }
    }
    // @ai-end

    @Test
    fun aNewPageOpensAtItsFirstVerse() = withSession { session ->
        val pages = mapOf(3 to entries(session, 3), 4 to entries(session, 4))
        var page by mutableStateOf(3)
        composeRule.setContent { VerseList(session, page, pages.getValue(page)) }
        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(pages.getValue(3).lastIndex)
        composeRule.waitForIdle()
        row("2:6").assertDoesNotExist()

        page = 4
        composeRule.waitForIdle()
        row("2:17").assertIsDisplayed()
    }

    @Test
    fun theListGoesToTheVerseAJumpAskedFor() = withSession { session ->
        val rows = entries(session, 3)
        var target by mutableStateOf<VerseKey?>(VerseKey(2, 16))
        composeRule.setContent { VerseList(session, 3, rows, jumpTarget = target) }
        composeRule.waitForIdle()
        row("2:16").assertIsDisplayed()

        target = VerseKey(2, 6)
        composeRule.waitForIdle()
        row("2:6").assertIsDisplayed()
    }

    @Test
    fun aJumpToThePartOfADividedVerseGoesToItsOwnRow() = withSession { session ->
        val rows = entries(session, 1, RewayahId.WARSH)
        val verse = VerseKey(1, 7)
        fun keyAt(index: Int?) =
            (rows[requireNotNull(index)] as VerseByVerseDisplayEntry.VerseRow).readingVerse.rowKey
        assertEquals("1:6", keyAt(rows.rowIndexOf(verse)))
        assertEquals("1:7", keyAt(rows.rowIndexOf(verse, "1:7")))
        assertEquals("1:6", keyAt(rows.rowIndexOf(verse, "1:6")))
        assertNull(rows.rowIndexOf(verse, "2:1"))

        composeRule.setContent {
            VerseList(session, 1, rows, rewayah = RewayahId.WARSH, jumpTarget = verse, jumpUnit = "1:7", jumpCount = 1)
        }
        composeRule.waitForIdle()
        row("1:7").assertIsDisplayed()
    }

    @Test
    fun aJumpToASurahGoesToItsHeader() = withSession { session ->
        val rows = entries(session, 604)
        var jumps by mutableStateOf(1)
        var surah by mutableStateOf(114)
        composeRule.setContent {
            // Al-Ikhlas is being recited higher up on the page.
            VerseList(session, 604, rows, jumpCount = jumps, askedSurah = surah, playing = setOf(VerseKey(112, 1)))
        }
        composeRule.waitForIdle()
        row("114:1").assertIsDisplayed()
        row("112:1").assertDoesNotExist()

        jumps = 2
        surah = 112
        composeRule.waitForIdle()
        row("112:1").assertIsDisplayed()

        // The same surah again, after scrolling away from it.
        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(rows.lastIndex)
        composeRule.waitForIdle()
        row("112:1").assertDoesNotExist()
        jumps = 3
        composeRule.waitForIdle()
        row("112:1").assertIsDisplayed()
    }

    @Test
    fun thePlaceOnThePageOutlivesTheApp() = withSession { session ->
        val rows = entries(session, 3)
        var loaded by mutableStateOf(rows)
        var jumps by mutableStateOf(2)
        val restoration = StateRestorationTester(composeRule)
        restoration.setContent { VerseList(session, 3, loaded, jumpCount = jumps, isLoading = loaded.isEmpty()) }
        composeRule.waitForIdle()
        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(rows.lastIndex)
        composeRule.waitForIdle()

        // A new process counts jumps from zero and has yet to load the page.
        jumps = 0
        loaded = emptyList()
        restoration.emulateSavedInstanceStateRestore()
        loaded = rows
        composeRule.waitForIdle()
        row("2:16").assertIsDisplayed()
        row("2:6").assertDoesNotExist()
    }

    @Test
    fun aPageLeftMidwayKeepsItsPlaceUntilAJumpGoesToIt() = withSession { session ->
        val pages = mapOf(3 to entries(session, 3), 4 to entries(session, 4))
        var page by mutableStateOf(3)
        var target by mutableStateOf(3)
        var jumps by mutableStateOf(0)
        composeRule.setContent {
            // As the reader's pager keeps the pages it takes off the screen.
            rememberSaveableStateHolder().SaveableStateProvider(page) {
                VerseList(session, page, pages.getValue(page), jumpCount = jumps, isJumpTarget = page == target)
            }
        }
        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(pages.getValue(3).lastIndex)
        composeRule.waitForIdle()

        page = 4
        target = 4
        jumps = 1
        composeRule.waitForIdle()
        row("2:17").assertIsDisplayed()

        // Swiped back.
        page = 3
        composeRule.waitForIdle()
        row("2:16").assertIsDisplayed()
        row("2:6").assertDoesNotExist()

        page = 4
        composeRule.waitForIdle()
        page = 3
        target = 3
        jumps = 2
        composeRule.waitForIdle()
        row("2:6").assertIsDisplayed()
    }

    @Test
    fun theTextStaysWhereItIsWhenTheBarsAreHidden() = withSession { session ->
        val rows = entries(session, 3)
        lateinit var view: View
        composeRule.setContent {
            view = LocalView.current
            VerseList(session, 3, rows)
        }
        fun rowTopWithBars(visible: Boolean): Float {
            val status = WindowInsetsCompat.Type.statusBars()
            val bar = Insets.of(0, 96, 0, 0)
            composeRule.runOnUiThread {
                val insets = WindowInsetsCompat.Builder()
                    .setInsets(status, if (visible) bar else Insets.NONE)
                    .setInsetsIgnoringVisibility(status, bar)
                    .setVisible(status, visible)
                    .build()
                ViewCompat.dispatchApplyWindowInsets(view.parent as View, insets)
            }
            composeRule.waitForIdle()
            return row("2:6").fetchSemanticsNode().boundsInRoot.top
        }
        // 12dp of the caller, 8dp of the list and the 24dp a 48dp bar needs beyond the usual one, at 2px per dp.
        assertEquals(88f, rowTopWithBars(visible = true), 1f)
        assertEquals(88f, rowTopWithBars(visible = false), 1f)
    }

    @Test
    fun theListFollowsTheRecitationAndLightsEveryVerseOfIt() = withSession { session ->
        val rows = entries(session, 3)
        var playing by mutableStateOf(setOf(VerseKey(2, 6)))
        var isPlaying by mutableStateOf(true)
        composeRule.setContent { VerseList(session, 3, rows, playing = playing, isAudioPlaying = isPlaying) }
        composeRule.waitForIdle()
        row("2:6").assertIsSelected()

        // One verse of a reciter who joins two Hafs verses.
        playing = setOf(VerseKey(2, 15), VerseKey(2, 16))
        composeRule.waitForIdle()
        row("2:15").assertIsDisplayed().assertIsSelected()
        row("2:16").assertIsSelected()

        isPlaying = false
        composeRule.waitForIdle()
        row("2:15").assertIsNotSelected()
    }

    @Test
    fun ofADividedHafsVerseOnlyTheRecitedPartIsLit() = withSession { session ->
        val rows = entries(session, 1, RewayahId.WARSH)
        composeRule.setContent {
            VerseList(
                session = session,
                page = 1,
                entries = rows,
                rewayah = RewayahId.WARSH,
                playing = setOf(VerseKey(1, 7)),
                playingUnits = setOf("1:7"),
            )
        }
        composeRule.waitForIdle()
        row("1:7").assertIsDisplayed().assertIsSelected()
        row("1:6").assertIsNotSelected()
    }

    @Test
    fun rowsAnswerByTheirOwnNumberWhenItIsKnown() = withSession { session ->
        val rows = entries(session, 1, RewayahId.WARSH).filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()
        val verse = setOf(VerseKey(1, 7))
        fun held(unitKeys: Set<String>) = rows.filter { it.holdsAny(verse, unitKeys) }.map { it.readingVerse.rowKey }
        assertEquals(listOf("1:6", "1:7"), held(emptySet()))
        assertEquals(listOf("1:6"), held(setOf("1:6")))
        assertTrue(rows.first().readingVerse.isUnnumberedBasmala)
        assertTrue(rows.none { it.holdsAny(setOf(VerseKey(1, 1)), emptySet()) })
    }

    @Test
    fun aTapTogglesTheBarsAndALongPressOpensTheRow() = withSession { session ->
        val rows = entries(session, 1, RewayahId.WARSH)
        var taps = 0
        val opened = mutableListOf<String?>()
        composeRule.setContent {
            VerseList(
                session = session,
                page = 1,
                entries = rows,
                rewayah = RewayahId.WARSH,
                onTap = { taps += 1 },
                onOpen = { opened += it.readingVerse.unitKey },
            )
        }
        composeRule.waitForIdle()
        // The top edge of a row, above its number and its words.
        row("1:1").performTouchInput { click(Offset(centerX, 4f)) }
        composeRule.waitForIdle()
        assertEquals(1, taps)
        row("1:1").performTouchInput { longClick(Offset(centerX, 4f)) }
        composeRule.waitForIdle()
        assertEquals(listOf<String?>("1:1"), opened)

        // The basmala is no verse in Warsh: it has no actions.
        row("basmala").performTouchInput { longClick(Offset(centerX, 4f)) }
        composeRule.waitForIdle()
        assertEquals(1, opened.size)
    }

    // @ai-start
    @Test
    fun aTapOnTheVerseTextTogglesTheBarsToo() = withSession { session ->
        val rows = entries(session, 3)
        var taps = 0
        var studied = 0
        composeRule.setContent {
            VerseList(session, 3, rows, onTap = { taps += 1 }, onWordTap = { studied += 1 })
        }
        composeRule.waitForIdle()
        // Right-to-left text: a line's first word is at its right edge.
        composeRule.onNodeWithTag("reading_list_arabic_verse_2:6", useUnmergedTree = true)
            .performTouchInput { click(Offset(right - 30f, centerY)) }
        composeRule.waitForIdle()
        assertEquals(1, taps)
        assertEquals(0, studied)
    }

    @Test
    fun aPageOfASidewaysListNamesItsJuz() = withSession { session ->
        val rows = entries(session, 50)
        var design by mutableStateOf<MushafPageDesign?>(null)
        composeRule.setContent { VerseList(session, 50, rows, pageDesign = design) }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Juz 3").assertDoesNotExist()

        design = MushafPageDesign.BOOK
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Juz 3").assertIsDisplayed()

        design = MushafPageDesign.FULLSCREEN
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Juz 3").assertIsDisplayed()
    }

    @Test
    fun aPageIsNamedAfterTheSurahsThatOpenOnIt() = withSession { session ->
        assertEquals(listOf(2), entries(session, 3).pageLabelSurahs())
        assertEquals(listOf(112, 113, 114), entries(session, 604).pageLabelSurahs())
    }

    // @ai-end

    // @ai-start
    /** The reader's side of the continuous list: the pages around the one being read are loaded. */
    private inner class ContinuousReader(val session: StagedRustSession, page: Int, private val rewayah: RewayahId) {
        var loaded by mutableStateOf(emptyMap<Int, List<VerseByVerseDisplayEntry>>())
        var page by mutableStateOf(page)
        var jumpPage by mutableStateOf(page)
        var jumps by mutableStateOf(0)
        var playing by mutableStateOf(emptySet<VerseKey>())
        var failed by mutableStateOf(emptySet<Int>())
        var followsToNextPage by mutableStateOf(true)

        fun load(vararg pages: Int) {
            loaded = pages.associateWith { entries(session, it, rewayah) }
            composeRule.waitForIdle()
        }

        fun jumpTo(target: Int) {
            page = target
            jumpPage = target
            jumps++
            composeRule.waitForIdle()
        }

        @Composable
        fun Content() {
            val list = remember(loaded, failed) { ContinuousVerseList(loaded, failed) }
            VerseList(
                session = session,
                page = page,
                entries = emptyList(),
                rewayah = rewayah,
                playing = playing,
                isAudioPlaying = playing.isNotEmpty(),
                jumpCount = jumps,
                continuous = list,
                jumpPage = jumpPage,
                onShownPage = { page = it },
                followsToNextPage = followsToNextPage,
            )
        }

        fun top(key: String) = row(key).fetchSemanticsNode().positionInRoot.y
    }

    private fun withContinuous(page: Int, rewayah: RewayahId = RewayahId.HAFS, block: (ContinuousReader) -> Unit) =
        withSession { session ->
            val reader = ContinuousReader(session, page, rewayah)
            composeRule.setContent { reader.Content() }
            block(reader)
        }

    private fun list() = composeRule.onNode(hasScrollToIndexAction())

    @Test
    fun theContinuousListRunsFromOnePageIntoTheNext() = withContinuous(3) { reader ->
        reader.load(2, 3, 4, 5)
        row("2:6").assertIsDisplayed()
        list().performScrollToNode(hasTestTag("reading_list_row_2:17"))
        composeRule.waitForIdle()
        row("2:16").assertExists()
        row("2:17").assertExists()
        list().performScrollToNode(hasTestTag("reading_list_row_2:24"))
        composeRule.waitForIdle()
        assertEquals("the page being read is reported", 4, reader.page)
    }

    @Test
    fun pagesThatLoadAroundTheScreenDoNotMoveIt() = withContinuous(300) { reader ->
        reader.load(300, 301)
        val first = (reader.loaded.getValue(300).first { it is VerseByVerseDisplayEntry.VerseRow } as VerseByVerseDisplayEntry.VerseRow)
            .readingVerse.rowKey
        val top = reader.top(first)
        reader.load(299, 300, 301, 302)
        assertEquals(top, reader.top(first), 1f)
        // Loading everything again, as for another rewayah or text size, comes back to the page.
        reader.loaded = emptyMap()
        composeRule.waitForIdle()
        assertEquals(300, reader.page)
        reader.load(299, 300, 301, 302)
        row(first).assertIsDisplayed()
        assertEquals(300, reader.page)
    }

    @Test
    fun aJumpOfTheContinuousListWaitsForItsPage() = withContinuous(3) { reader ->
        reader.load(2, 3, 4, 5)
        reader.jumpTo(500)
        assertEquals("the page that was left is not reported", 500, reader.page)
        reader.load(499, 500, 501, 502)
        val first = (reader.loaded.getValue(500).first { it is VerseByVerseDisplayEntry.VerseRow } as VerseByVerseDisplayEntry.VerseRow)
            .readingVerse.rowKey
        row(first).assertIsDisplayed()
        assertEquals(500, reader.page)
    }

    @Test
    fun theContinuousListFollowsTheRecitationAcrossPages() = withContinuous(3) { reader ->
        reader.load(2, 3, 4, 5)
        reader.playing = setOf(VerseKey(2, 17))
        composeRule.waitForIdle()
        row("2:17").assertIsDisplayed()
        assertEquals(4, reader.page)
    }

    @Test
    fun theRecitedVerseIsReachedAlsoWhenPagesChangeOnTheWay() = withContinuous(4) { reader ->
        reader.load(2, 3, 4, 5)
        composeRule.mainClock.autoAdvance = false
        reader.playing = setOf(VerseKey(2, 25))
        composeRule.mainClock.advanceTimeBy(100)
        // The reader's page turns with the recitation: page 2 leaves, and every row gets a lower index.
        reader.loaded = (4..7).associateWith { entries(reader.session, it) }
        composeRule.mainClock.advanceTimeBy(3_000)
        composeRule.mainClock.autoAdvance = true
        composeRule.waitForIdle()
        row("2:25").assertIsDisplayed()
        assertEquals(5, reader.page)
    }

    @Test
    fun withoutPageTurnsTheListFollowsTheRecitationOnItsPageOnly() = withContinuous(3) { reader ->
        reader.followsToNextPage = false
        reader.load(2, 3, 4, 5)
        reader.playing = setOf(VerseKey(2, 16))
        composeRule.waitForIdle()
        row("2:16").assertIsDisplayed()
        reader.playing = setOf(VerseKey(2, 24))
        composeRule.waitForIdle()
        row("2:24").assertDoesNotExist()
    }

    @Test
    fun aJumpDuringATouchStillLetsTheListReportItsPage() = withContinuous(3) { reader ->
        reader.load(2, 3, 4, 5)
        list().performTouchInput {
            down(center)
            moveBy(Offset(0f, -200f))
        }
        reader.jumpTo(5)
        list().performTouchInput { up() }
        composeRule.waitForIdle()
        list().performScrollToNode(hasTestTag("reading_list_row_2:24"))
        composeRule.waitForIdle()
        assertEquals(4, reader.page)
    }

    @Test
    fun aPageThatStartsInsideAVerseIsReportedAsItself() = withContinuous(355, RewayahId.WARSH) { reader ->
        reader.load(354, 355, 356, 357)
        assertEquals("the row began on page 354", 355, reader.page)
        reader.jumpTo(356)
        assertEquals(356, reader.page)
    }

    @Test
    fun loadingEverythingAgainAfterScrollingUpKeepsThePagesTop() = withContinuous(300) { reader ->
        reader.load(299, 300, 301, 302)
        list().performTouchInput { swipeUp(startY = centerY, endY = centerY - 300f) }
        composeRule.waitForIdle()
        list().performTouchInput { swipeDown(startY = centerY, endY = centerY + 40f) }
        composeRule.waitForIdle()
        val page = reader.page
        reader.loaded = emptyMap()
        composeRule.waitForIdle()
        reader.load(299, 300, 301, 302)
        assertEquals(page, reader.page)
        val first = (reader.loaded.getValue(page).first { it is VerseByVerseDisplayEntry.VerseRow } as VerseByVerseDisplayEntry.VerseRow)
        row(first.readingVerse.rowKey).assertIsDisplayed()
    }

    @Test
    fun aPageThatCannotBeReadDoesNotHoldTheList() = withContinuous(3) { reader ->
        reader.failed = setOf(3)
        reader.load(2, 4, 5)
        composeRule.onNodeWithText("Couldn't load", substring = true).assertExists()
        reader.jumpTo(5)
        assertEquals(5, reader.page)
        row("2:25").assertIsDisplayed()
    }

    @Test
    fun aVerseThatCrossesAPageIsOneRowOfTheContinuousList() = withSession { session ->
        // Warsh joins Hafs 24:36 and 24:37, on pages 354 and 355.
        val pages = (353..356).associateWith { entries(session, it, RewayahId.WARSH) }
        val list = ContinuousVerseList(pages)
        fun words(entries: List<VerseByVerseDisplayEntry>) =
            entries.filterIsInstance<VerseByVerseDisplayEntry.VerseRow>().flatMap { it.readingVerse.words }.map { it.wordId to it.isAyahEnd }
        val shown = words(list.entries)
        assertEquals("no word twice", shown.distinct(), shown)
        assertEquals("and none missing", words(pages.values.flatten()).toSet(), shown.toSet())
        val crossing = list.entries[list.startOf(355)] as VerseByVerseDisplayEntry.VerseRow
        assertEquals("page 355 starts in the row of page 354", 354, crossing.readingVerse.pageNumber.toInt())
        assertEquals(list.entries.indices.map(list::keyAt).distinct().size, list.entries.size)
        assertEquals(604, ContinuousVerseList(emptyMap()).entries.size)
    }
    // @ai-end

    @Test
    fun theRecitedBasmalaIsLit() = withSession { session ->
        val rows = entries(session, 50)
        composeRule.setContent { VerseList(session, 50, rows, playingBasmala = 3) }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("reading_list_basmala_3").assertIsSelected()
    }

    @Test
    fun verseNumbersFollowTheLanguage() = withSession { session ->
        val rows = entries(session, 3)
        composeRule.setContent { VerseList(session, 3, rows, language = LanguageCode.AR) }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("\u0662:\u0666").assertIsDisplayed()
        assertEquals(0, composeRule.onAllNodesWithText("2:6").fetchSemanticsNodes().size)
    }

    @Test
    fun aRowOfAnotherRewayahShowsOnlyItsOwnHafsWords() = withSession { session ->
        val verses = entries(session, 1, RewayahId.WARSH)
            .filterIsInstance<VerseByVerseDisplayEntry.VerseRow>().map { it.readingVerse }
        val grids = runBlocking {
            session.repository.loadInlineWordGrids(verses, LanguageCode.EN, isDark = false, tajweedEnabled = false) {
                "Hafs" to "Hafs ${it.asKeyString()}"
            }
        }
        assertEquals(verses.map { it.rowKey }.toSet(), grids.keys)
        val second = grids.getValue("1:7").single()
        assertEquals((5..9).toList(), second.words.map { it.word.qulPosition.toInt() })
        assertEquals("not (of)", second.words.first().gloss?.translation)
        assertEquals("Hafs 1:7", second.hafsNotice)
    }

    // @ai-start
    @Test
    fun talkBackOpensTheFootnotesOfEveryTranslation() = withSession { session ->
        fun translation(edition: String, vararg notes: Pair<String, String>) = VerseTranslation(
            verseKey = VerseKey(2, 6),
            editionId = edition,
            editionName = "Edition $edition",
            text = "Text $edition",
            direction = TextDirection.LTR,
            footnotes = notes.toMap(),
            rawText = notes.mapIndexed { i, (id, _) -> "Part $edition<sup foot_note=$id>${i + 1}</sup>" }.joinToString(" "),
        )
        val rows = entries(session, 3).map { entry ->
            if (entry is VerseByVerseDisplayEntry.VerseRow && entry.verseKey == VerseKey(2, 6)) {
                entry.copy(translations = listOf(translation("a", "11" to "note one", "12" to "note two"), translation("b", "21" to "note three")))
            } else {
                entry
            }
        }
        composeRule.setContent { VerseList(session, 3, rows) }

        val texts = composeRule.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNodes()
            .map { it.config[SemanticsActions.CustomActions] }
            .filter { actions -> actions.any { it.label.startsWith("Footnote") } }
        assertEquals(listOf(listOf("Footnote 1", "Footnote 2"), listOf("Footnote 1")), texts.map { list -> list.map { it.label } })
        composeRule.onNodeWithText("note two").assertDoesNotExist()
        composeRule.runOnIdle { texts[0][1].action() }
        composeRule.onNodeWithText("note two").assertExists()
        composeRule.runOnIdle { texts[1][0].action() }
        composeRule.onNodeWithText("note three").assertExists()
        composeRule.runOnIdle { texts[0][1].action() }
        composeRule.onNodeWithText("note two").assertDoesNotExist()
    }
    // @ai-end

    @Test
    fun aFootnoteOpensOnlyAtItsMarker() {
        val text: AnnotatedString = buildAnnotatedString {
            append("mercy")
            append("1")
            addStringAnnotation(tag = "footnote", annotation = "1", start = 5, end = 6)
        }
        var layout: TextLayoutResult? = null
        composeRule.setContent { Text(text = text, onTextLayout = { layout = it }) }
        composeRule.waitForIdle()
        val result = requireNotNull(layout)
        val marker = result.getBoundingBox(5)
        assertEquals("1", footnoteKeyAt(result, text, marker.center))
        assertNull(footnoteKeyAt(result, text, Offset(marker.right + 200f, marker.center.y)))
        assertNull(footnoteKeyAt(result, text, result.getBoundingBox(0).center))
    }
}
