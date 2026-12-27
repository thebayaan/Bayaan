// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiRendererShapedPageBundle
import com.bayaan.core.ffi.FfiRewayahSilahSpan
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafLine
import com.bayaan.nativeapp.core.model.MushafLineType
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.MushafWord
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.settings.translationLevelToScale
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Reader state over the real engine and databases: place, shared settings, failures and other rewayat. */
@OptIn(ExperimentalCoroutinesApi::class)
class MushafReaderStateTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val testDispatcher = StandardTestDispatcher()

    @Before
    fun setUp() = Dispatchers.setMain(testDispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private class FakePlayer : PlayerBridge {
        override val uiState = MutableStateFlow(PlayerUiState())
        override val miniPlayerState = MutableStateFlow(MiniPlayerState())
        override val activeVerseKey = MutableStateFlow<VerseKey?>(null)
        val commands = mutableListOf<AudioCommand>()
        override fun dispatch(command: AudioCommand) {
            commands += command
        }
    }

    private class Reader(
        val session: StagedRustSession,
        val player: FakePlayer,
        private val store: ViewModelStore,
        private val create: (BayaanRepository, Int, VerseKey?, RewayahId?, Int?, () -> BayaanAnalyticsEvents?) -> MushafViewModel,
    ) {
        fun open(
            page: Int = 1,
            verse: VerseKey? = null,
            repository: BayaanRepository = session.repository,
            linkRewayah: RewayahId? = null,
            surah: Int? = verse?.surah,
            analytics: () -> BayaanAnalyticsEvents? = { null },
        ): MushafViewModel {
            store.clear()
            return create(repository, page, verse, linkRewayah, surah, analytics)
        }
    }

    private fun withReader(name: String, block: suspend TestScope.(Reader) -> Unit) =
        runTest(testDispatcher, timeout = 180.seconds) {
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempFolder.newFolder(name),
                ioDispatcher = testDispatcher,
                scope = backgroundScope,
                seedSampleTranslationsAndTafseer = false,
            ).use { session ->
                val store = ViewModelStore()
                val player = FakePlayer()
                val reader = Reader(session, player, store) { repository, page, verse, linkRewayah, surah, analytics ->
                    ViewModelProvider(
                        store,
                        MushafViewModel.factory(
                            initialPage = page,
                            initialHighlightedVerse = verse,
                            repository = repository,
                            playerBridge = player,
                            readingAidsStore = EngineReadingAidsStore(testDispatcher) { session.nativeEngine.engine },
                            unitMarksSource = EngineUnitMarksSource(testDispatcher) { session.nativeEngine.engine },
                            initialRewayah = linkRewayah,
                            initialSurah = surah,
                            analytics = analytics,
                            lastReadSurah = { page -> lastReadSurahStartingOn(session.nativeEngine.engine!!, page) },
                        ),
                    )[MushafViewModel::class.java]
                }
                try {
                    block(reader)
                } finally {
                    store.clear()
                }
            }
        }

    // ── Marks on divided verses ──────────────────────────────────────────────

    @Test
    fun aMarkOnOnePartOfADividedVerseColoursOnlyItsWords() = withReader("unit_marks") { reader ->
        val repository = reader.session.repository
        repository.updateAppSettings(appSettingsPatch(rewayah = com.bayaan.core.models.RewayahId.WARSH))
        val viewModel = reader.open(page = 1)
        advanceUntilIdle()
        assertEquals(MushafUnitMarks(RewayahId.WARSH), viewModel.uiState.value.unitMarks)

        // Warsh 1:7 is the second part of Hafs 1:7, from its fifth word.
        val part = VerseKey(1, 7)
        repository.toggleBookmark(part, pageNumber = 1, rewayah = RewayahId.WARSH, anchor = "1:7:5")
        repository.setHighlight(part, "#FFF3B0", rewayah = RewayahId.WARSH, anchor = "1:7:5")
        advanceUntilIdle()
        val marks = viewModel.uiState.value.unitMarks!!
        assertEquals(setOf("1:7"), marks.bookmarkedUnitKeys)
        assertEquals(setOf("1:7"), marks.highlightByUnitKey.keys)
        val units = repository.rewayahVerseUnitsForSurah(RewayahId.WARSH, 1).associateBy { it.key }
        val own = units.getValue("1:7").let { it.firstWordId.toLong()..it.lastWordId.toLong() }
        assertEquals(own.toSet(), marks.bookmarkedWordIds)
        assertEquals(own.toSet(), marks.highlightByWordId.keys)

        // Hafs has no verse that is this part, so its page shows no mark.
        viewModel.setRewayah(RewayahId.HAFS)
        advanceUntilIdle()
        assertNull(viewModel.uiState.value.unitMarks)
        assertTrue(viewModel.uiState.value.bookmarkedVerses.isEmpty())
        assertTrue(viewModel.uiState.value.highlightsByVerse.isEmpty())
    }

    @Test
    fun aVerseThatJoinsTwoHighlightedHafsVersesHasTheColourOfTheFirst() = withReader("joined_marks") { reader ->
        val repository = reader.session.repository
        val joined = repository.rewayahVerseUnitsForSurah(RewayahId.WARSH, 2).first { it.hafsKeys.size > 1 }
        val (first, second) = joined.hafsKeys.map { VerseKey.parse(it)!! }
        repository.setHighlight(first, "#B0D4FF")
        repository.setHighlight(second, "#FFF3B0")
        repository.updateAppSettings(appSettingsPatch(rewayah = com.bayaan.core.models.RewayahId.WARSH))
        val viewModel = reader.open(page = repository.getPageForVerse(first, MushafScript.MADANI_1421))
        advanceUntilIdle()
        assertEquals("#B0D4FF", viewModel.uiState.value.unitMarks!!.highlightByUnitKey[joined.key]?.colorHex)
    }

    // ── Place ────────────────────────────────────────────────────────────────

    @Test
    fun openingAPageSavesItAndAJumpKeepsTheOldPlaceInTheRecentReads() = withReader("place") { reader ->
        val viewModel = reader.open(page = 50)
        advanceUntilIdle()
        assertEquals(50, reader.session.repository.getLastReadPage())

        viewModel.onPageSettled(51)
        viewModel.jumpToPage(293)
        advanceUntilIdle()
        assertEquals(listOf(293, 51), viewModel.uiState.value.recentReads.map { it.page })
        assertEquals(18, viewModel.uiState.value.recentReads.first().surahId)

        viewModel.resumeRead(1)
        advanceUntilIdle()
        assertEquals(51, viewModel.uiState.value.currentPage)
        assertEquals(listOf(51, 293), viewModel.uiState.value.recentReads.map { it.page })

        val reopened = reader.open(page = 51)
        advanceUntilIdle()
        assertEquals(listOf(51, 293), reopened.uiState.value.recentReads.map { it.page })
        reopened.clearRecentReads()
        advanceUntilIdle()
        assertTrue(reopened.uiState.value.recentReads.isEmpty())
    }

    @Test
    fun recentReadsFollowTheRulesOfReactNative() {
        fun read(page: Int) = MushafRecentRead(surahId = 2, page = page, timestamp = page.toLong())
        val reads = listOf(read(10), read(20))
        assertEquals(listOf(11, 20), reads.withPlaceMovedTo(read(11)).map { it.page })
        assertEquals("A page has one chip", listOf(20), reads.withPlaceMovedTo(read(20)).map { it.page })
        assertEquals(listOf(30, 10, 20), reads.withNewPlace(read(30)).map { it.page })
        assertEquals("The page being read is no new place", reads, reads.withNewPlace(read(10)))
        assertEquals(listOf(20, 10), reads.withNewPlace(read(20)).map { it.page })
        assertEquals(10, (1..12).fold(emptyList<MushafRecentRead>()) { all, page -> all.withNewPlace(read(page)) }.size)

        assertEquals(reads, parseRecentReads(reads.toRecentReadsJson()))
        assertEquals(
            listOf(MushafRecentRead(1, 2, 3L)),
            parseRecentReads("""[{"surahId":1,"page":2,"timestamp":3},{"page":4},{"surahId":1,"page":9000}]"""),
        )
        assertTrue(parseRecentReads("not json").isEmpty())
    }

    @Test
    fun theHeaderNamesTheSurahAskedForWhileItsPageIsOpen() = withReader("header") { reader ->
        val viewModel = reader.open(page = 440, verse = VerseKey(36, 1))
        advanceUntilIdle()
        assertEquals(36, viewModel.uiState.value.headerSurah)

        // Three surahs open on the last page.
        viewModel.jumpToSurah(113)
        advanceUntilIdle()
        assertEquals(604, viewModel.uiState.value.currentPage)
        assertEquals(113, viewModel.uiState.value.headerSurah)
        assertEquals(30, viewModel.uiState.value.headerJuz)
        assertNull("Going to a surah is no search for its first verse", viewModel.uiState.value.searchHighlightedVerse)

        viewModel.onPageSettled(603)
        viewModel.onPageSettled(604)
        advanceUntilIdle()
        assertEquals("Turning the page forgets the question", 114, viewModel.uiState.value.headerSurah)
    }

    @Test
    fun jumpsAreFollowedByTheViewAndScrollingIsNot() = withReader("jumps") { reader ->
        val viewModel = reader.open(page = 10)
        advanceUntilIdle()
        viewModel.onPageSettled(11)
        assertEquals(0, viewModel.uiState.value.jumpCount)
        assertEquals("The list goes to the verse the reader opened on", 10, viewModel.uiState.value.jumpPage)
        viewModel.jumpToPage(11)
        assertEquals(11, viewModel.uiState.value.jumpPage)
        assertEquals("A jump inside the open page still scrolls to it", 1, viewModel.uiState.value.jumpCount)
        assertFalse(viewModel.uiState.value.isJumpAnimated)
        viewModel.turnToPage(12)
        assertTrue(viewModel.uiState.value.isJumpAnimated)
    }

    @Test
    fun aFoundVerseLightsItsOwnWordsForAMoment() = withReader("search_target") { reader ->
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
        val viewModel = reader.open(page = 50)
        advanceUntilIdle()

        // Warsh 1:7 is the second part of Hafs 1:7.
        val unit = reader.session.repository.rewayahVerseUnitsForSurah(RewayahId.WARSH, 1).first { it.key == "1:7" }
        viewModel.openSearchTarget(MushafVerseTarget(VerseKey(1, 7), RewayahId.WARSH, unit))
        runCurrent()
        val found = viewModel.uiState.value
        assertEquals(1, found.currentPage)
        assertEquals("1:7", found.searchHighlightedUnitKey)
        assertEquals((unit.firstWordId.toLong()..unit.lastWordId.toLong()).toSet(), found.searchHighlightedWordIds)
        assertTrue(found.searchHighlightedWordPositions.isEmpty())

        advanceUntilIdle()
        val later = viewModel.uiState.value
        assertNull(later.searchHighlightedVerse)
        assertNull(later.searchHighlightedUnitKey)
        assertTrue(later.searchHighlightedWordIds.isEmpty())

        viewModel.openSearchTarget(MushafVerseTarget(VerseKey(1, 7), RewayahId.WARSH, unit, setOf(5, 6)))
        runCurrent()
        assertEquals("Only the words found", setOf(5, 6), viewModel.uiState.value.searchHighlightedWordPositions)
        assertTrue(viewModel.uiState.value.searchHighlightedWordIds.isEmpty())
    }

    @Test
    fun aSpreadLoadsItsNeighboursAndKeepsThePageBeingRead() = withReader("spread") { reader ->
        val viewModel = reader.open(page = 50)
        advanceUntilIdle()
        viewModel.setSpreadVisible(true)
        advanceUntilIdle()
        assertEquals((47..52).toSet(), viewModel.uiState.value.pageDataMap.keys)

        viewModel.onSpreadSettled(49)
        assertEquals(50, viewModel.uiState.value.currentPage)
        viewModel.onSpreadSettled(51)
        assertEquals(51, viewModel.uiState.value.currentPage)
    }

    @Test
    fun aVerticalPageCountsOnceItCoversHalfOfTheScreen() {
        // index, offset, size in a viewport of 0..1000
        assertEquals(10, readItemIndex(listOf(Triple(9, -900, 1000), Triple(10, 100, 1000)), 0, 1000))
        assertEquals(9, readItemIndex(listOf(Triple(9, -400, 1000), Triple(10, 600, 1000)), 0, 1000))
        assertEquals("A short page wholly on screen", 1, readItemIndex(listOf(Triple(0, -200, 400), Triple(1, 200, 400)), 0, 1000))
        assertNull(readItemIndex(emptyList(), 0, 1000))
    }

    // ── Settings shared with the Settings page ───────────────────────────────

    @Test
    fun theReaderAndTheSettingsPageShareTheirOptions() = withReader("shared_settings") { reader ->
        val repository = reader.session.repository
        repository.updateAppSettings(
            appSettingsPatch().copy(viewMode = "list", scrollDirection = "vertical", arabicTextWeight = "bold"),
        )
        val viewModel = reader.open()
        advanceUntilIdle()
        assertEquals(MushafReadingMode.VERSE_BY_VERSE, viewModel.uiState.value.readingMode)
        assertEquals(MushafScrollMode.VERTICAL, viewModel.uiState.value.scrollMode)
        assertEquals(MushafTextWeight.BOLD, viewModel.uiState.value.arabicTextWeight)

        viewModel.setReadingMode(MushafReadingMode.CLASSIC_PAGE)
        viewModel.setShowThemes(true)
        viewModel.setWbwInlineEnabled(true)
        advanceUntilIdle()
        val saved = repository.observeAppSettings().value
        assertEquals("mushaf", saved.viewMode)
        assertTrue(saved.showThemes)
        assertTrue(saved.showWbw)

        repository.updateAppSettings(appSettingsPatch().copy(pageDesign = "fullscreen"))
        advanceUntilIdle()
        assertEquals(MushafPageDesign.FULLSCREEN, viewModel.uiState.value.pageDesign)
    }

    @Test
    fun readingAidsAreKeptPerLanguageWhereSettingsReadsThem() = withReader("aids") { reader ->
        val viewModel = reader.open()
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.wbwShowTranslation)
        assertFalse(viewModel.uiState.value.wbwShowTransliteration)

        viewModel.setShowTransliteration(true)
        viewModel.setWbwShowTranslation(false)
        advanceUntilIdle()
        val engine = reader.session.nativeEngine.engine
        val english = engine.getReadingAidsForLanguage(FfiLanguageCode.EN)
        assertTrue(english.showTransliteration)
        assertFalse(english.wbwShowTranslation)
        assertFalse(engine.getReadingAidsForLanguage(FfiLanguageCode.AR).showTransliteration)
    }

    // @ai-start
    @Test
    fun readingAidsChangedOverTheOpenReaderShowAtOnce() = withReader("aids_live") { reader ->
        val viewModel = reader.open()
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.showTranslationsInVerseMode)
        assertFalse(viewModel.uiState.value.showTransliteration)

        // As the player's display options do: the reader is not resumed afterwards.
        reader.session.nativeEngine.engine.updateReadingAidsForLanguage(
            FfiLanguageCode.EN,
            FfiReadingAidsPatch(showTranslation = false, showTransliteration = true),
        )
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.showTranslationsInVerseMode)
        assertTrue(viewModel.uiState.value.showTransliteration)
    }
    // @ai-end

    @Test
    fun turningPagesInTheReaderLeavesThePlayersFollowAlongAlone() = withReader("auto_turn") { reader ->
        val repository = reader.session.repository
        repository.updatePreferences { it.copy(followAlongEnabled = false) }
        val viewModel = reader.open()
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.autoPageTurnEnabled)

        repository.updatePreferences { it.copy(followAlongEnabled = true) }
        viewModel.toggleAutoPageTurn()
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.autoPageTurnEnabled)
        assertTrue(repository.observePreferences().value.followAlongEnabled)
        val reopened = reader.open()
        advanceUntilIdle()
        assertFalse(reopened.uiState.value.autoPageTurnEnabled)
    }

    @Test
    fun theLastSizeOfADragIsTheOneSaved() = withReader("sizes") { reader ->
        val viewModel = reader.open()
        advanceUntilIdle()
        for (step in 1..8) viewModel.setFontScale(1f + step * 0.05f)
        viewModel.setTranslationFontScale(2.2f)
        advanceUntilIdle()
        assertEquals(1.4f, viewModel.uiState.value.fontScale, 0.001f)
        assertEquals(1.4f, reader.session.repository.observeAppSettings().value.arabicFontScale, 0.001f)
        assertEquals(2.2f, reader.session.repository.observeAppSettings().value.translationFontScale, 0.001f)
    }

    @Test
    fun theDivineNameHighlightRemembersItsColour() = withReader("allah_color") { reader ->
        val viewModel = reader.open()
        advanceUntilIdle()
        viewModel.setAllahNameHighlightColor("blue")
        viewModel.setAllahNameHighlightColor(null)
        advanceUntilIdle()
        assertNull(viewModel.uiState.value.allahNameHighlightColorKey)
        assertEquals("blue", viewModel.uiState.value.lastAllahNameColorKey)
        val reopened = reader.open()
        advanceUntilIdle()
        assertEquals("blue", reopened.uiState.value.lastAllahNameColorKey)
    }

    @Test
    fun systemAppearanceReturnsToTheSavedTheme() = withReader("system_theme") { reader ->
        val viewModel = reader.open()
        advanceUntilIdle()
        val catalog = viewModel.uiState.value.themeCatalog
        val light = catalog.lightThemes[2]
        viewModel.setReadingTheme(light)
        advanceUntilIdle()
        viewModel.setAppearanceMode(AppearanceMode.DARK, systemIsDark = false)
        advanceUntilIdle()
        viewModel.setReadingTheme(catalog.darkThemes.last())
        advanceUntilIdle()
        viewModel.setAppearanceMode(AppearanceMode.SYSTEM, systemIsDark = false)
        advanceUntilIdle()
        assertEquals(light.id, viewModel.uiState.value.activeReadingThemeId)
        assertEquals(light.id, reader.session.repository.observeAppSettings().value.readingThemeId)
    }

    // ── Pages that cannot be read ────────────────────────────────────────────

    private open class ShapingRepository(
        private val real: BayaanRepository,
    ) : BayaanRepository by real {
        var shape: (RewayahId) -> Boolean? = { true }
        val typeSizes = mutableListOf<Pair<Float, Float?>>()

        override suspend fun shapeMushafPageForRenderer(
            renderer: MushafRenderer,
            rewayah: RewayahId,
            pageNumber: Int,
            viewportWidth: Float,
            viewportHeight: Float,
            darkMode: Boolean,
            tajweedEnabled: Boolean,
            fontSizePx: Float?,
            cancel: FfiCancellationToken?,
        ): FfiRendererShapedPageBundle? {
            typeSizes += viewportWidth to fontSizePx
            return when (shape(rewayah)) {
                true -> real.shapeMushafPageForRenderer(
                    renderer, rewayah, pageNumber, viewportWidth, viewportHeight, darkMode, tajweedEnabled, fontSizePx, cancel,
                )
                false -> error("damaged database")
                null -> null
            }
        }
    }

    @Test
    fun aPageThatCannotBeReadIsReportedAndCanBeTriedAgain() = withReader("damaged") { reader ->
        val repository = ShapingRepository(reader.session.repository)
        repository.shape = { false }
        val viewModel = reader.open(page = 5, repository = repository)
        advanceUntilIdle()
        assertTrue(5 in viewModel.uiState.value.failedPages)
        assertNull(viewModel.uiState.value.pageDataMap[5])

        repository.shape = { true }
        viewModel.reloadPages()
        advanceUntilIdle()
        assertNotNull(viewModel.uiState.value.pageDataMap[5]?.shapedPage)
        assertTrue(viewModel.uiState.value.failedPages.isEmpty())
    }

    @Test
    fun aPageOpenedBeforeTheFilesAreReadyLoadsWhenTheyAre() = withReader("hydration") { reader ->
        val hydrated = MutableStateFlow(false)
        val repository = object : ShapingRepository(reader.session.repository) {
            override val isHydrated: StateFlow<Boolean> = hydrated
        }
        repository.shape = { if (hydrated.value) true else null }
        val viewModel = reader.open(page = 5, repository = repository)
        advanceUntilIdle()
        assertTrue("Still loading, neither shown nor failed", viewModel.uiState.value.pageDataMap.isEmpty())
        assertTrue(viewModel.uiState.value.failedPages.isEmpty())

        hydrated.value = true
        advanceUntilIdle()
        assertNotNull(viewModel.uiState.value.pageDataMap[5]?.shapedPage)
    }

    @Test
    fun aSavedRewayahThatCannotBeReadShowsHafsAndStaysSaved() = withReader("rewayah_fallback") { reader ->
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
        val repository = ShapingRepository(reader.session.repository)
        repository.shape = { it == RewayahId.HAFS }
        val viewModel = reader.open(repository = repository)
        advanceUntilIdle()
        assertEquals(RewayahId.HAFS, viewModel.uiState.value.rewayah)
        assertNotNull(viewModel.uiState.value.pageDataMap[1]?.shapedPage)
        assertEquals("settings:mushafSettings.fallback.title", viewModel.uiState.value.toast?.i18nKey)
        assertEquals(RewayahId.WARSH, reader.session.repository.observePreferences().value.rewayah)

        viewModel.dismissToast()
        viewModel.setRewayah(RewayahId.HAFS)
        advanceUntilIdle()
        assertEquals(
            "Keeping Hafs replaces the saved rewayah, so it is said",
            "settings:mushafSettings.rewayahNotice.nowReading",
            viewModel.uiState.value.toast?.i18nKey,
        )
        assertEquals(RewayahId.HAFS, reader.session.repository.observePreferences().value.rewayah)
    }

    @Test
    fun aVerseOfferedToPlayAsksForAReciterFirst() = withReader("offered_play") { reader ->
        MushafSearchFlash.offer(VerseKey(2, 255), emptyList(), plays = true)
        val viewModel = reader.open(page = 42, verse = VerseKey(2, 255))
        advanceUntilIdle()
        assertEquals(VerseKey(2, 255), viewModel.uiState.value.pendingPlaybackStart)
        assertTrue(reader.player.commands.isEmpty())

        // An offer counts once.
        val again = reader.open(page = 42, verse = VerseKey(2, 255))
        advanceUntilIdle()
        assertNull(again.uiState.value.pendingPlaybackStart)
    }

    @Test
    fun aSurahOpenedOnAPageWithOthersIsTheOneToContinue() = withReader("opened_surah") { reader ->
        val saved = mutableListOf<Pair<Int, Int?>>()
        val repository = object : BayaanRepository by reader.session.repository {
            override suspend fun setLastReadPage(pageNumber: Int, surahId: Int?) {
                saved += pageNumber to surahId
            }
        }
        val viewModel = reader.open(page = 604, surah = 112, repository = repository)
        advanceUntilIdle()
        assertEquals(112, viewModel.uiState.value.headerSurah)
        assertEquals(listOf<Pair<Int, Int?>>(604 to 112), saved)
        assertNull(viewModel.uiState.value.searchHighlightedVerse)
    }

    @Test
    fun theLastReadPageOpensOnTheSurahThatWasReadThere() = withReader("resumed_surah") { reader ->
        reader.open(page = 604, surah = 112)
        advanceUntilIdle()
        repeat(2) {
            val again = reader.open(page = 604)
            advanceUntilIdle()
            assertEquals(112, again.uiState.value.headerSurah)
        }

        // Another page, or a surah that does not start on the page, has nothing to say.
        reader.open(page = 603)
        advanceUntilIdle()
        assertNull(reader.open(page = 604).uiState.value.askedSurah)
        reader.open(page = 50, surah = 2)
        advanceUntilIdle()
        assertNull(reader.open(page = 50).uiState.value.askedSurah)
    }

    @Test
    fun aVisitReportsThePagesOpenedAndTheOnesRead() = withReader("analytics") { reader ->
        val sent = mutableListOf<String>()
        val events = BayaanAnalyticsEvents { event, properties ->
            sent += "$event ${properties["page_number"] ?: listOf(properties["pages_opened"], properties["pages_read"])}"
        }
        val viewModel = reader.open(page = 50, analytics = { events })
        runCurrent()
        advanceTimeBy(5_000)
        viewModel.onPageSettled(51)
        advanceUntilIdle()
        reader.open()
        assertEquals(
            listOf("mushaf_page_opened 50", "mushaf_page_opened 51", "mushaf_page_read 51", "mushaf_session_ended [2, 1]"),
            sent,
        )
    }

    @Test
    fun theTransliterationSizeOfTheOldAppIsKeptUntilItIsChanged() = withReader("aid_size") { reader ->
        val repository = reader.session.repository
        assertEquals(1f, readTransliterationScale(repository), 0f)
        repository.setPreference(RustSettingsBridge.KEY_LEGACY_TRANSLITERATION_FONT_LEVEL, "8")
        assertEquals(translationLevelToScale(8), reader.open().uiState.value.transliterationFontScale, 0f)
        repository.setPreference(RustSettingsBridge.KEY_TRANSLITERATION_FONT_SCALE, "1.2")
        assertEquals(1.2f, reader.open().uiState.value.transliterationFontScale, 0f)
    }

    @Test
    fun aLinksRewayahIsShownWithoutBeingSaved() = withReader("rewayah_link") { reader ->
        val saved = reader.session.repository.observePreferences()
        val indoPak = MushafRenderer.DK_INDOPAK.toMushafScript()
        reader.session.repository.updatePreferences { it.copy(mushafScript = indoPak) }
        val viewModel = reader.open(page = 5, linkRewayah = RewayahId.WARSH)
        advanceUntilIdle()
        assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
        assertNotNull(viewModel.uiState.value.pageDataMap[5]?.shapedPage)
        fun told() = reader.player.commands.filterIsInstance<AudioCommand.MushafShowRewayah>().map { it.rewayah }
        assertEquals(listOf(RewayahId.WARSH), told())

        // Another setting that changes does not end it.
        reader.session.repository.updatePreferences { it.copy(translationFontScale = 1.2f) }
        advanceUntilIdle()
        assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
        assertEquals(RewayahId.HAFS to indoPak, saved.value.rewayah to saved.value.mushafScript)

        // A choice made in the reader is saved as always.
        viewModel.setRewayah(RewayahId.QALUN)
        advanceUntilIdle()
        assertEquals(RewayahId.QALUN, viewModel.uiState.value.rewayah)
        assertEquals(RewayahId.QALUN, saved.value.rewayah)
        assertNull("the player follows the saved one again", told().last())

        // One made in Settings ends the link's too.
        val again = reader.open(page = 5, linkRewayah = RewayahId.WARSH)
        advanceUntilIdle()
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.HAFS) }
        advanceUntilIdle()
        assertEquals(RewayahId.HAFS, again.uiState.value.rewayah)

        reader.open(page = 5, linkRewayah = RewayahId.WARSH)
        assertEquals(RewayahId.WARSH, told().last())
        reader.open(page = 5)
        assertNull("the reader that showed it closed", told().last())

        // @ai-start
        // Hafs chosen in the reader comes back in its own font, not in the one that stood in for Warsh.
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.HAFS, mushafScript = indoPak) }
        advanceUntilIdle()
        val other = reader.open(page = 5, linkRewayah = RewayahId.WARSH)
        advanceUntilIdle()
        other.setRewayah(RewayahId.HAFS)
        advanceUntilIdle()
        assertEquals(RewayahId.HAFS to indoPak, saved.value.rewayah to saved.value.mushafScript)
        assertEquals(MushafRenderer.DK_INDOPAK, other.uiState.value.renderer)
        // @ai-end
    }

    @Test
    fun aSavedRewayahWhoseFilesAreStillBeingCopiedIsKept() = withReader("rewayah_hydration") { reader ->
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
        val hydrated = MutableStateFlow(false)
        val repository = object : ShapingRepository(reader.session.repository) {
            override val isHydrated: StateFlow<Boolean> = hydrated
        }
        // A half-copied folder: the call throws instead of finding nothing.
        repository.shape = { hydrated.value }
        val viewModel = reader.open(page = 5, repository = repository)
        advanceUntilIdle()
        assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
        assertTrue(viewModel.uiState.value.failedPages.isEmpty())
        assertNull(viewModel.uiState.value.toast)

        hydrated.value = true
        advanceUntilIdle()
        assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
        assertNotNull(viewModel.uiState.value.pageDataMap[5]?.shapedPage)
    }

    @Test
    fun aRewayahShownAsHafsIsTriedAgainWhenNewFilesArrive() = withReader("rewayah_retry") { reader ->
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
        val events = MutableSharedFlow<FfiEngineEvent>()
        val repository = object : ShapingRepository(reader.session.repository) {
            override val engineEvents: SharedFlow<FfiEngineEvent> = events
        }
        repository.shape = { it == RewayahId.HAFS }
        val viewModel = reader.open(page = 5, repository = repository)
        advanceUntilIdle()
        assertEquals(RewayahId.HAFS, viewModel.uiState.value.rewayah)

        repository.shape = { true }
        events.emit(FfiEngineEvent.AssetsHydrated(reader.session.nativeEngine.engine.assetStatus()))
        advanceUntilIdle()
        assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
        assertNotNull(viewModel.uiState.value.pageDataMap[5]?.shapedPage)
    }

    @Test
    fun aRewayahThatCannotBeReadIsNotChosen() = withReader("rewayah_switch") { reader ->
        val repository = object : ShapingRepository(reader.session.repository) {
            override suspend fun getMushafPage(pageNumber: Int, script: MushafScript, rewayah: RewayahId): PageLayout =
                if (rewayah == RewayahId.WARSH) error("missing") else reader.session.repository.getMushafPage(pageNumber, script, rewayah)
        }
        val viewModel = reader.open(repository = repository)
        advanceUntilIdle()
        viewModel.setRewayah(RewayahId.WARSH)
        advanceUntilIdle()
        assertEquals(RewayahId.HAFS, viewModel.uiState.value.rewayah)
        assertEquals(RewayahId.HAFS, reader.session.repository.observePreferences().value.rewayah)
        assertEquals("settings:mushafSettings.fallback.title", viewModel.uiState.value.toast?.i18nKey)

        viewModel.setRewayah(RewayahId.QALUN)
        advanceUntilIdle()
        assertEquals(RewayahId.QALUN, viewModel.uiState.value.rewayah)
        assertEquals("settings:mushafSettings.rewayahNotice.nowReading", viewModel.uiState.value.toast?.i18nKey)
    }

    @Test
    fun digitalKhattTextIsAsLargeAsInReactNative() = withReader("type_size") { reader ->
        val repository = ShapingRepository(reader.session.repository)
        val viewModel = reader.open(repository = repository)
        advanceUntilIdle()
        viewModel.onViewportMeasured(377f, 700f)
        advanceUntilIdle()
        val (width, size) = repository.typeSizes.last()
        assertEquals(377f, width, 0.001f)
        assertEquals(377f / 18f, size!!, 0.01f)
    }

    // ── Rewayat whose verses differ from Hafs ────────────────────────────────

    private fun unit(key: String, words: IntRange, vararg hafsKeys: String) = FfiVerseUnit(
        rewayah = FfiRewayahId.WARSH,
        surah = key.substringBefore(':').toUShort(),
        ayah = key.substringAfter(':').toUShort(),
        key = key,
        index = 0u,
        firstWordId = words.first.toUInt(),
        lastWordId = words.last.toUInt(),
        hafsKeys = hafsKeys.toList(),
        anchorKey = hafsKeys.first(),
    )

    @Test
    fun aRowShowsEveryHafsTranslationItOwnsAndNotesTheDividedOnes() {
        val units = listOf(
            unit("1:5", 20..23, "1:6"),
            unit("1:6", 24..27, "1:7"),
            unit("1:7", 28..33, "1:7"),
        )
        val joined = hafsRowParts("2:1", listOf("2:1", "2:2"), listOf(unit("2:1", 1..9, "2:1", "2:2")), "Warsh")
        assertEquals(listOf(VerseKey(2, 1), VerseKey(2, 2)), joined.map { it.hafsKey })
        assertTrue(joined.all { it.showsTranslation && it.note == null })

        val first = hafsRowParts("1:6", listOf("1:7"), units, "Warsh").single()
        val second = hafsRowParts("1:7", listOf("1:7"), units, "Warsh").single()
        assertTrue(first.showsTranslation)
        assertFalse("The translation is shown once", second.showsTranslation)
        assertTrue(first.note!!.contains("1:6 and 1:7"))
        assertEquals(first.note, second.note)
    }

    @Test
    fun aMarkOnOneHafsVerseCoversTheVerseThatJoinsIt() {
        val joined = joinedHafsVerses(listOf(unit("2:1", 1..9, "2:1", "2:2"), unit("2:2", 10..15, "2:3")))
        assertEquals(setOf(VerseKey(2, 1), VerseKey(2, 2)), setOf(VerseKey(2, 2)).expandedBy(joined))
        assertEquals(setOf(VerseKey(2, 3)), setOf(VerseKey(2, 3)).expandedBy(joined))
        assertEquals(
            mapOf(VerseKey(2, 1) to "own", VerseKey(2, 2) to "second"),
            mapOf(VerseKey(2, 1) to "own", VerseKey(2, 2) to "second").expandedBy(joined),
        )
        assertEquals("second", mapOf(VerseKey(2, 2) to "second").expandedBy(joined)[VerseKey(2, 1)])
    }

    @Test
    fun silahMarksAreFoundInsideTheirOwnWord() {
        fun word(id: Long, text: String) = MushafWord(
            id = id,
            location = "2:3:$id",
            verseKey = VerseKey(2, 3),
            position = id.toInt(),
            text = text,
            isAyahEnd = false,
            pageNumber = 2,
            lineNumber = 3,
        )
        val line = MushafLine(
            pageNumber = 2,
            lineNumber = 3,
            lineType = MushafLineType.AYAH,
            isCentered = false,
            surahNumber = null,
            firstWordId = 1L,
            lastWordId = 2L,
            words = listOf(word(1L, "abc"), word(2L, "defg")),
        )
        // Characters 5 and 6 of "abc defg" are "ef" of the second word.
        val span = FfiRewayahSilahSpan(3u, 2u, FfiVerseKey(2u, 3u), 2u, 5u, 7u, 0u)
        assertEquals(mapOf(2L to listOf(1..2)), silahRangesByWord(listOf(line), listOf(span)))
    }

    @Test
    fun aWordOnTheNextPageOfTheListOpensItsOwnVerse() = withReader("next_page_word") { reader ->
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
        val viewModel = reader.open(page = 41)
        viewModel.setReadingMode(MushafReadingMode.VERSE_BY_VERSE)
        viewModel.setScrollMode(MushafScrollMode.VERTICAL)
        advanceUntilIdle()

        val state = viewModel.uiState.value
        assertEquals(41, state.currentPage)
        val second = state.verseEntriesByPage.getValue(42)
            .filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()
            .last { "2:255" in it.readingVerse.hafsKeys }
        viewModel.openWordStudy(VerseKey(2, 255), second.readingVerse.words.first().qulPosition.toInt())
        assertEquals(listOf(second.readingVerse.unitKey), viewModel.uiState.value.selectedUnitKeys)
    }

    // @ai-start
    @Test
    fun aTranslationThatArrivesAfterTheTextFillsTheOpenList() = withReader("late_translation") { reader ->
        val events = MutableSharedFlow<FfiEngineEvent>()
        var isThere = false
        val repository = object : BayaanRepository by reader.session.repository {
            override val engineEvents: SharedFlow<FfiEngineEvent> = events
            override suspend fun getVerseTranslation(verseKey: VerseKey, editionId: String) =
                VerseTranslation(verseKey, editionId, "Saheeh", if (isThere) "text" else "", TextDirection.LTR)
            override suspend fun getAvailableTranslations() =
                if (isThere) reader.session.repository.getAvailableTranslations() else emptyList()
        }
        val viewModel = reader.open(page = 42, repository = repository)
        viewModel.setReadingMode(MushafReadingMode.VERSE_BY_VERSE)
        advanceUntilIdle()
        fun rows() = viewModel.uiState.value.verseByVerseEntries.filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()
        assertTrue(rows().isNotEmpty() && rows().all { it.translations.isEmpty() })

        isThere = true
        events.emit(FfiEngineEvent.AssetsHydrated(reader.session.nativeEngine.engine.assetStatus()))
        advanceUntilIdle()
        assertTrue(rows().isNotEmpty() && rows().all { it.translations.isNotEmpty() })
        assertTrue("the settings offer it too", viewModel.uiState.value.availableTranslations.isNotEmpty())
    }
    // @ai-end

    @Test
    fun theVersesOfWarshAreSelectedAndPlayedAsWarshDividesThem() = withReader("warsh") { reader ->
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
        val viewModel = reader.open(page = 42)
        viewModel.setReadingMode(MushafReadingMode.VERSE_BY_VERSE)
        advanceUntilIdle()

        val rows = viewModel.uiState.value.verseByVerseEntries.filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()
        // Warsh divides Hafs 2:255 between two verses.
        val parts = rows.filter { "2:255" in it.readingVerse.hafsKeys }
        assertEquals(2, parts.size)
        assertTrue(parts.all { it.translationNotes.size == 1 })
        val second = parts.last()
        viewModel.openVerseActions(second)
        assertEquals(listOf(second.readingVerse.unitKey), viewModel.uiState.value.selectedUnitKeys)
        assertEquals(VerseKey(2, 255), viewModel.uiState.value.selectedVerse)

        val word = second.readingVerse.words.first()
        viewModel.openWordStudy(VerseKey(2, 255), word.qulPosition.toInt())
        assertEquals(listOf(second.readingVerse.unitKey), viewModel.uiState.value.selectedUnitKeys)
        viewModel.dismissVerseSelection()
        assertTrue(viewModel.uiState.value.selectedUnitKeys.isEmpty())

        val warshRecording = reader.session.repository.getReciters().flatMap { it.rewayat }
            .first { it.rewayahId == RewayahId.WARSH }
        val unitKey = requireNotNull(second.readingVerse.unitKey)
        reader.player.uiState.value = PlayerUiState(
            activeChannel = FfiAudioChannel.MUSHAF,
            status = PlaybackStatus.PLAYING,
            mushafState = FfiMushafPlaybackSnapshot(
                active = true,
                paused = false,
                rewayatId = warshRecording.id,
                reciterId = null,
                reciterName = "",
                currentSurah = 2u,
                currentAyah = unitKey.substringAfter(':').toUShort(),
                rate = 1f,
                inBasmalaIntro = false,
                hasTimestamps = true,
                numberingMode = FfiTimingNumberingMode.RIWAYAH,
                currentVerseKeys = listOf("2:255"),
                currentVerseLabel = unitKey,
                rangeStartSurah = null,
                rangeStartAyah = null,
                rangeEndSurah = null,
                rangeEndAyah = null,
                verseRepeatCount = 1u,
                rangeRepeatCount = 1u,
                versePlayCount = 1u,
                rangePlayCount = 1u,
                durationMs = 0uL,
                positionMs = 0uL,
                ignoredStartVerseKey = null,
            ),
        )
        advanceUntilIdle()
        assertEquals("Only the part being recited", setOf(unitKey), viewModel.uiState.value.playingUnitKeys)
        assertTrue(word.wordId.toLong() in viewModel.uiState.value.playingWordIds)
        assertFalse(parts.first().readingVerse.words.first().wordId.toLong() in viewModel.uiState.value.playingWordIds)
    }

    // @ai-start
    // ── What changes while the reader is open ────────────────────────────────

    @Test
    fun aCatalogueDownloadBringsItsRecitersToTheReader() = withReader("catalog") { reader ->
        val events = MutableSharedFlow<FfiEngineEvent>()
        var downloaded = emptyList<Reciter>()
        val repository = object : BayaanRepository by reader.session.repository {
            override val engineEvents: SharedFlow<FfiEngineEvent> = events
            override suspend fun getReciters(): List<Reciter> = reader.session.repository.getReciters() + downloaded
        }
        val viewModel = reader.open(repository = repository)
        advanceUntilIdle()
        val added = Reciter("downloaded", "Downloaded", null, null, emptyList())
        downloaded = listOf(added)

        events.emit(FfiEngineEvent.CatalogUpdated("api"))
        advanceUntilIdle()

        assertTrue(added in viewModel.uiState.value.availableReciters)
    }

    @Test
    fun aTranslationDownloadedElsewhereIsListedWhenTheReaderIsBack() = withReader("new_edition") { reader ->
        val viewModel = reader.open()
        advanceUntilIdle()
        fun isListed() = viewModel.uiState.value.availableTranslations.any { it.identifier == "en.arberry" }
        assertFalse(isListed())

        val download = """{"code": 200, "status": "OK", "data": {
            "edition": {"identifier": "en.arberry", "language": "en", "name": "Arberry", "englishName": "Arberry"},
            "surahs": [{"number": 1, "ayahs": [{"numberInSurah": 1, "text": "In the Name of God"}]}]
        }}"""
        reader.session.nativeEngine.engine.importTranslationJson("en.arberry", download)
        viewModel.refreshDownloadedEditions()
        advanceUntilIdle()

        assertTrue(isListed())
    }

    @Test
    fun aVerseWhoseChosenTranslationIsNotOnThePhoneShowsTheClearQuran() = withReader("no_edition") { reader ->
        StagedRustTestHarness.ensureSampleTranslationsAndTafseerImported(reader.session.nativeEngine.engine)
        reader.session.repository.updateAppSettings(appSettingsPatch(activeTranslationIds = listOf("en.arberry")))
        val viewModel = reader.open()
        viewModel.setReadingMode(MushafReadingMode.VERSE_BY_VERSE)
        advanceUntilIdle()

        val first = viewModel.uiState.value.verseByVerseEntries
            .filterIsInstance<VerseByVerseDisplayEntry.VerseRow>().first()

        assertEquals(listOf("clear-quran"), first.translations.map { it.editionId })
    }

    @Test
    fun wordsFoundByASearchOutsideTheReaderFlashOnTheVerseItOpens() = withReader("search_flash") { reader ->
        val verse = VerseKey(2, 282)
        MushafSearchFlash.offer(verse, listOf(65, 74))

        val viewModel = reader.open(page = 48, verse = verse)
        assertEquals(verse, viewModel.uiState.value.searchHighlightedVerse)
        assertEquals(setOf(65, 74), viewModel.uiState.value.searchHighlightedWordPositions)

        val again = reader.open(page = 48, verse = verse)
        assertTrue("Offered once", again.uiState.value.searchHighlightedWordPositions.isEmpty())

        MushafSearchFlash.offer(VerseKey(2, 1), listOf(1))
        val other = reader.open(page = 48, verse = verse)
        assertTrue("Another verse's words", other.uiState.value.searchHighlightedWordPositions.isEmpty())
    }
    // @ai-end

    // @ai-start
    @Test
    fun aMarkOnOnePartOfADividedVerseLightsOnlyThatPart() = withReader("saved_part") { reader ->
        reader.session.repository.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
        val verse = VerseKey(1, 7)
        // Warsh 1:7 is the second part of Hafs 1:7.
        val unit = reader.session.repository.rewayahVerseUnitsForSurah(RewayahId.WARSH, 1).first { it.key == "1:7" }
        MushafSearchFlash.offer(verse, emptyList(), anchor = unit.anchorKey)

        val viewModel = reader.open(page = 1, verse = verse)
        assertNull("Not the whole Hafs verse", viewModel.uiState.value.searchHighlightedVerse)
        runCurrent()

        val found = viewModel.uiState.value
        assertEquals(verse, found.searchHighlightedVerse)
        assertEquals("1:7", found.searchHighlightedUnitKey)
        assertEquals((unit.firstWordId.toLong()..unit.lastWordId.toLong()).toSet(), found.searchHighlightedWordIds)

        advanceUntilIdle()
        assertNull(viewModel.uiState.value.searchHighlightedVerse)
    }

    @Test
    fun theFontNamedInANoticeIsInTheAppsLanguage() = withReader("font_name") { reader ->
        reader.session.repository.updatePreferences {
            it.copy(language = LanguageCode.AR, rewayah = RewayahId.WARSH)
        }
        val viewModel = reader.open()
        advanceUntilIdle()

        viewModel.setRenderer(MushafRenderer.DK_INDOPAK)
        advanceUntilIdle()

        assertEquals("المدني 1421", viewModel.uiState.value.toast?.params?.get("font"))
    }
    // @ai-end
}
