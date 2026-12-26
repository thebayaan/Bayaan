package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.media.MushafPlayerPreferences
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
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

/**
 * Live host-JNI ViewModel tests for the 3-mode Android Mushaf Reader backed directly by
 * real `libbayaan_ffi.so` + `/cache/staged-assets/bayaan_data` via [StagedRustTestHarness].
 */
@OptIn(ExperimentalCoroutinesApi::class)
class MushafViewModelTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val testDispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(testDispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun createManagedViewModel(
        initialPage: Int,
        initialHighlightedVerse: VerseKey?,
        session: com.bayaan.nativeapp.core.StagedRustSession,
        playerBridge: PlayerBridge = InMemoryPlayerBridge(),
        initialSystemDark: Boolean = false,
        initialAppearanceMode: AppearanceMode? = null,
    ): Pair<ViewModelStore, MushafViewModel> {
        val store = ViewModelStore()
        val vm = ViewModelProvider(
            store,
            MushafViewModel.factory(
                initialPage = initialPage,
                initialHighlightedVerse = initialHighlightedVerse,
                repository = session.repository,
                playerBridge = playerBridge,
                initialSystemDark = initialSystemDark,
                initialAppearanceMode = initialAppearanceMode,
                readingAidsStore = EngineReadingAidsStore(testDispatcher) { session.nativeEngine.engine }, // @ai
            ),
        )[MushafViewModel::class.java]
        return store to vm
    }

    @Test
    fun slidingWindowStrictlyBoundsLoadedPagesToThreeAndClampsTo604() = runTest(testDispatcher, timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("sliding"),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val playerBridge = InMemoryPlayerBridge()
            val (store, viewModel) = createManagedViewModel(1, null, session, playerBridge)
            try {
                advanceUntilIdle()

                assertEquals(TOTAL_MUSHAF_PAGES, viewModel.uiState.value.totalPages)
                assertTrue(viewModel.uiState.value.pageDataMap.size <= 3)
                assertNotNull(viewModel.uiState.value.pageDataMap[1]?.shapedPage)

                // Sweep consecutive and distant pages across the 604-page Mushaf verifying <= 3 eviction
                val sweepPages = listOf(2, 3, 4, 5, 6, 42, 293, 603, 604)
                for (page in sweepPages) {
                    viewModel.onPageSettled(page)
                    advanceUntilIdle()
                    val loadedKeys = viewModel.uiState.value.pageDataMap.keys
                    assertTrue(
                        "Expected <= 3 pages in single-page window on page $page, got $loadedKeys",
                        loadedKeys.size <= 3,
                    )
                    assertTrue("Current page $page must be loaded", page in loadedKeys)
                }
                assertEquals(604, session.repository.getLastReadPage())

                // Out-of-bounds page jumps clamp strictly to 1..604
                viewModel.jumpToPage(999)
                advanceUntilIdle()
                assertEquals(TOTAL_MUSHAF_PAGES, viewModel.uiState.value.currentPage)
                viewModel.jumpToPage(-5)
                advanceUntilIdle()
                assertEquals(1, viewModel.uiState.value.currentPage)
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun dualSpreadModeLoadsFacingPagesAndBoundsWindowToSixAcross302Spreads() = runTest(testDispatcher, timeout = 180.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("spread"),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val (store, viewModel) = createManagedViewModel(1, null, session)
            try {
                advanceUntilIdle()

                val allSpreads = buildMushafSpreads(TOTAL_MUSHAF_PAGES)
                assertEquals(302, allSpreads.size)
                assertEquals(1, allSpreads.first().rightPage)
                assertEquals(2, allSpreads.first().leftPage)
                assertEquals(603, allSpreads.last().rightPage)
                assertEquals(604, allSpreads.last().leftPage)

                viewModel.setReadingMode(MushafReadingMode.DUAL_SPREAD)
                advanceUntilIdle()

                val state = viewModel.uiState.value
                assertEquals(MushafReadingMode.DUAL_SPREAD, state.readingMode)
                assertTrue(1 in state.pageDataMap)
                assertTrue(2 in state.pageDataMap)
                assertTrue("Dual spread window must stay <= 6 pages", state.pageDataMap.size <= 6)

                viewModel.onPageSettled(603)
                advanceUntilIdle()
                assertTrue(603 in viewModel.uiState.value.pageDataMap)
                assertTrue(604 in viewModel.uiState.value.pageDataMap)
                assertTrue(viewModel.uiState.value.pageDataMap.size <= 6)
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun rendererAndRewayahSwitchingEnforcesHafsOnlyIndoPakGating() = runTest(testDispatcher, timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("rewayah_gate"),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val (store, viewModel) = createManagedViewModel(1, null, session)
            try {
                advanceUntilIdle()

                // Switch to IndoPak under Hafs -> allowed (strictly 604 pages)
                viewModel.setRenderer(MushafRenderer.DK_INDOPAK)
                advanceUntilIdle()
                assertEquals(MushafRenderer.DK_INDOPAK, viewModel.uiState.value.renderer)
                assertEquals(TOTAL_MUSHAF_PAGES, viewModel.uiState.value.totalPages)

                // Switch to Warsh while on IndoPak -> automatically falls back to DK_V2 with notice toast
                viewModel.setRewayah(RewayahId.WARSH)
                advanceUntilIdle()
                assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
                assertEquals(MushafRenderer.DK_V2, viewModel.uiState.value.renderer)
                assertEquals("reader:savedRewayah.fontChanged", viewModel.uiState.value.toast?.i18nKey)

                // Explicitly trying to select IndoPak while on Warsh -> gated with Hafs-only notice
                viewModel.dismissToast()
                viewModel.setRenderer(MushafRenderer.DK_INDOPAK)
                advanceUntilIdle()
                assertEquals(MushafRenderer.DK_V2, viewModel.uiState.value.renderer)
                assertEquals("settings:mushafSettings.indopakHafsOnly", viewModel.uiState.value.toast?.i18nKey)

                // QCF_V2 on non-Hafs falls back to DK glyph pipeline (`usesQcfGlyphs == false`)
                viewModel.setRenderer(MushafRenderer.QCF_V2)
                advanceUntilIdle()
                assertFalse(viewModel.uiState.value.renderer.usesQcfGlyphs(RewayahId.WARSH))
                assertTrue(viewModel.uiState.value.renderer.usesQcfGlyphs(RewayahId.HAFS))
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun longPressResolvesRustVerseUnitsAndEnforcesFatihaBasmalaNoOpAndPreparingToast() = runTest(testDispatcher, timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("gestures"),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val (store, viewModel) = createManagedViewModel(1, null, session)
            try {
                advanceUntilIdle()

                // Single tap toggles immersive chrome
                assertTrue(viewModel.uiState.value.isChromeVisible)
                viewModel.toggleChrome()
                assertFalse(viewModel.uiState.value.isChromeVisible)
                viewModel.toggleChrome()
                assertTrue(viewModel.uiState.value.isChromeVisible)

                // Unready long-press emits reader:verseUnits.preparing toast
                viewModel.onLongPressNotReady()
                assertEquals("reader:verseUnits.preparing", viewModel.uiState.value.toast?.i18nKey)
                viewModel.dismissToast()

                // Valid Hafs long-press resolves Rust verse unit and opens Actions Hub (selectedWordPosition == null)
                val hafsPage1 = session.repository.getMushafPage(1, MushafScript.MADANI_1421, RewayahId.HAFS)
                val firstWord = hafsPage1.lines.flatMap { it.words }.first()
                viewModel.onLongPressDk(
                    pageNumber = 1,
                    hit = DkLongPressHit(
                        wordId = firstWord.id,
                        verseKey = firstWord.verseKey,
                        wordPosition = firstWord.position,
                        lineNumber = firstWord.lineNumber,
                        isBasmalaLine = false,
                        surahNumber = 1,
                    ),
                )
                advanceUntilIdle()
                assertEquals(VerseKey(1, 1), viewModel.uiState.value.selectedVerse)
                assertNull("Long-press opens Actions Hub, not Word Study directly", viewModel.uiState.value.selectedWordPosition)
                viewModel.dismissVerseSelection()
                assertNull(viewModel.uiState.value.selectedVerse)

                // Warsh unnumbered Fatiha Basmala (1:0) is a silent no-op (no sheet, no toast)
                viewModel.setRewayah(RewayahId.WARSH)
                advanceUntilIdle()
                viewModel.dismissToast()
                viewModel.onLongPressDk(
                    pageNumber = 1,
                    hit = DkLongPressHit(
                        wordId = 1L,
                        verseKey = VerseKey(1, 1),
                        wordPosition = 1,
                        lineNumber = 2,
                        isBasmalaLine = true,
                        surahNumber = 1,
                    ),
                )
                advanceUntilIdle()
                assertNull("Unnumbered Fatiha Basmala must NOT open VerseActionsSheet", viewModel.uiState.value.selectedVerse)
                assertNull("Unnumbered Fatiha Basmala must NOT emit toast", viewModel.uiState.value.toast)

                // Word tap in Reading List opens Word Study directly (selectedWordPosition != null)
                viewModel.openWordStudy(VerseKey(1, 2), wordPosition = 2)
                assertEquals(VerseKey(1, 2), viewModel.uiState.value.selectedVerse)
                assertEquals(2, viewModel.uiState.value.selectedWordPosition)
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun verseByVerseModeProjectsRustPageEntriesParallelTranslationsAndInlineWbw() = runTest(testDispatcher, timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("vbv"),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val (store, viewModel) = createManagedViewModel(1, null, session)
            try {
                advanceUntilIdle()

                viewModel.setReadingMode(MushafReadingMode.VERSE_BY_VERSE)
                advanceUntilIdle()

                val initialEntries = viewModel.uiState.value.verseByVerseEntries
                assertTrue("Expected Surah header + verse rows on page 1", initialEntries.isNotEmpty())
                val verseRows = initialEntries.filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()
                assertEquals(7, verseRows.size)
                assertEquals(VerseKey(1, 1), verseRows.first().verseKey)
                assertEquals(1, verseRows.first().translations.size)
                assertTrue(verseRows.first().wbwWords.isEmpty())

                // Toggle second translation edition ("clear-quran") + inline WBW
                viewModel.toggleTranslationEdition("clear-quran")
                viewModel.setWbwInlineEnabled(true)
                advanceUntilIdle()

                val updatedRows = viewModel.uiState.value.verseByVerseEntries
                    .filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()
                assertEquals(2, updatedRows.first().translations.size)
                assertTrue("Inline WBW words must hydrate from wbw-en.db", updatedRows.first().wbwWords.isNotEmpty())

                // Reorder parallel translations and verify Rust UserDb persistence
                val firstBefore = viewModel.uiState.value.selectedTranslationIds[0]
                val secondBefore = viewModel.uiState.value.selectedTranslationIds[1]
                viewModel.reorderTranslationEdition(fromIndex = 0, toIndex = 1)
                advanceUntilIdle()
                assertEquals(secondBefore, viewModel.uiState.value.selectedTranslationIds[0])
                assertEquals(firstBefore, viewModel.uiState.value.selectedTranslationIds[1])
                assertEquals(
                    listOf(secondBefore, firstBefore),
                    session.repository.observeAppSettings().value.activeTranslationIds,
                )
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun rustThemesOverlaysSettingsInlineAudioAbRepeatWbwAudioAndQuickJumpWork() = runTest(testDispatcher, timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("settings_audio"),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val playerBridge = RecordingPlayerBridge() // @ai
            chooseMushafRecording(session) // @ai
            val (store, viewModel) = createManagedViewModel(1, null, session, playerBridge)
            try {
                advanceUntilIdle()

                // All 14 Rust reading themes hydrated (7 light + 7 dark)
                val catalog = viewModel.uiState.value.themeCatalog
                assertEquals(14, catalog.all.size)
                assertEquals(7, catalog.lightThemes.size)
                assertEquals(7, catalog.darkThemes.size)

                val oledTheme = requireNotNull(catalog.byId("oled"))
                viewModel.setReadingTheme(oledTheme)
                viewModel.setTajweedEnabled(false)
                viewModel.setShowThemes(true)
                viewModel.setAllahNameHighlightColor("gold")
                viewModel.setFontScale(3.0f)
                assertEquals(1.80f, viewModel.uiState.value.fontScale, 0.001f)
                viewModel.setFontScale(0.2f)
                assertEquals(0.75f, viewModel.uiState.value.fontScale, 0.001f)
                viewModel.setKeepScreenOn(false)
                viewModel.setOrientationLock(MushafOrientationLock.LANDSCAPE)
                advanceUntilIdle()

                assertEquals("oled", viewModel.uiState.value.activeReadingThemeId)
                assertEquals("oled", session.repository.observeAppSettings().value.darkReadingThemeId)
                assertFalse(viewModel.uiState.value.tajweedEnabled)
                assertTrue(viewModel.uiState.value.showThemes)
                assertEquals("gold", viewModel.uiState.value.allahNameHighlightColorKey)
                assertNotNull(viewModel.uiState.value.allahNameColor)
                assertFalse(viewModel.uiState.value.keepScreenOn)
                assertEquals(MushafOrientationLock.LANDSCAPE, viewModel.uiState.value.orientationLock)

                // @ai-start
                // A-B repeat orders reversed bounds and sends the range and counts to Rust
                viewModel.configureAbRepeat(
                    startVerse = VerseKey(2, 257),
                    endVerse = VerseKey(2, 255),
                    verseRepeatCount = 3,
                )
                advanceUntilIdle()
                val request = playerBridge.singleStart()
                assertEquals(VerseKey(2, 255), request.start)
                assertEquals(VerseKey(2, 255) to VerseKey(2, 257), request.range())
                assertEquals(3, request.verseRepeat)
                assertTrue(playerBridge.commands.none { it is AudioCommand.SetRepeatMode || it is AudioCommand.LoadQueue })

                // Range, highlight and page follow Rust's session
                playerBridge.playMushaf(
                    VerseKey(2, 255),
                    range = VerseKey(2, 255) to VerseKey(2, 257),
                    verseRepeat = 3,
                )
                advanceUntilIdle()
                assertEquals(VerseKey(2, 255), viewModel.uiState.value.repeatRangeStart)
                assertEquals(VerseKey(2, 257), viewModel.uiState.value.repeatRangeEnd)
                assertTrue(viewModel.uiState.value.hasActiveAbRepeat)
                assertEquals(42, viewModel.uiState.value.currentPage)

                playerBridge.commands.clear()
                viewModel.setPlaybackRate(1.5f)
                viewModel.clearAbRepeat()
                viewModel.playWordAudio(VerseKey(2, 2), wordPosition = 5, audioUrl = null)
                viewModel.stopPlayback()
                assertEquals(
                    listOf(
                        AudioCommand.MushafSetRate(1.5f),
                        AudioCommand.MushafSetRange(null, null),
                        AudioCommand.MushafSetRepeatCounts(1, 1),
                        AudioCommand.PlayWord(VerseKey(2, 2), 5, null),
                        AudioCommand.MushafStop,
                    ),
                    playerBridge.commands.toList(),
                )
                playerBridge.uiState.value = PlayerUiState()
                advanceUntilIdle()
                assertFalse(viewModel.uiState.value.isAudioActive)
                assertFalse(viewModel.uiState.value.hasActiveAbRepeat)
                // @ai-end

                // Quick jump helpers (Juz 30 -> p582, Surah 18 -> p293, Verse 2:255 -> p42)
                viewModel.jumpToJuz(30)
                advanceUntilIdle()
                assertEquals(582, viewModel.uiState.value.currentPage)

                viewModel.jumpToSurah(18)
                advanceUntilIdle()
                assertEquals(293, viewModel.uiState.value.currentPage)

                viewModel.jumpToVerse(VerseKey(2, 255))
                advanceUntilIdle()
                assertEquals(42, viewModel.uiState.value.currentPage)
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun warshSingleUnitSelectionNeverUnionsIntoRangeAndNullQcfMissEmitsNoToastAndAllahOffStaysOff() =
        runTest(testDispatcher, timeout = 120.seconds) {
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempFolder.newFolder("repair_regressions"),
                ioDispatcher = testDispatcher,
                scope = backgroundScope,
                seedSampleTranslationsAndTafseer = false,
            ).use { session ->
                val (store, viewModel) = createManagedViewModel(1, null, session)
                try {
                    advanceUntilIdle()

                    // MAJOR-1: Warsh single-unit long-press on Fatiha Ayah 1 (Hafs 1:2) must yield ONLY
                    // VerseKey(1, 2) (size == 1, never a 2-verse range) and exact selectedWordIds.
                    viewModel.setRewayah(RewayahId.WARSH)
                    advanceUntilIdle()
                    val warshPage1 = session.repository.getMushafPage(1, MushafScript.MADANI_1421, RewayahId.WARSH)
                    val warshAyah1Word = requireNotNull(
                        warshPage1.lines.flatMap { it.words }.firstOrNull { it.verseKey == VerseKey(1, 2) },
                    )
                    viewModel.onLongPressDk(
                        pageNumber = 1,
                        hit = DkLongPressHit(
                            wordId = warshAyah1Word.id,
                            verseKey = warshAyah1Word.verseKey,
                            wordPosition = warshAyah1Word.position,
                            lineNumber = warshAyah1Word.lineNumber,
                            isBasmalaLine = false,
                            surahNumber = 1,
                        ),
                    )
                    advanceUntilIdle()
                    assertEquals(VerseKey(1, 2), viewModel.uiState.value.selectedVerse)
                    assertEquals(setOf(VerseKey(1, 2)), viewModel.uiState.value.selectedVerseKeys)
                    assertTrue(
                        "Expected exact Warsh unit wordIds populated for canvas highlighting",
                        viewModel.uiState.value.selectedWordIds.contains(warshAyah1Word.id),
                    )
                    viewModel.dismissVerseSelection()

                    // MAJOR-4: Null QCF hit (Surah header / margin) on loaded page must be a silent no-op
                    viewModel.dismissToast()
                    viewModel.onLongPressQcf(pageNumber = 1, dpX = -10f, dpY = -10f, fallbackHit = null)
                    advanceUntilIdle()
                    assertNull("Loaded QCF miss must NOT emit preparing toast", viewModel.uiState.value.toast)

                    // MAJOR-5: Turning Allah/Rabb highlight OFF must NOT revert to stale prefs value
                    viewModel.setAllahNameHighlightColor("gold")
                    advanceUntilIdle()
                    assertEquals("gold", viewModel.uiState.value.allahNameHighlightColorKey)
                    viewModel.setAllahNameHighlightColor(null)
                    advanceUntilIdle()
                    assertNull(
                        "Turning Allah highlight OFF must remain null after settings emission",
                        viewModel.uiState.value.allahNameHighlightColorKey,
                    )

                    // MINOR-4: Exact Hizb navigation (Hizb 2 -> page 12, NOT Juz 1 page 1)
                    val hizb2Target = session.repository.parseSearchJump("hizb 2", MushafScript.MADANI_1421)
                    assertTrue(
                        "Expected SearchJumpTarget.Page for hizb 2, got $hizb2Target",
                        hizb2Target is com.bayaan.nativeapp.core.model.SearchJumpTarget.Page,
                    )
                    val hizb2Page = (hizb2Target as com.bayaan.nativeapp.core.model.SearchJumpTarget.Page).pageNumber
                    assertTrue(
                        "Hizb 2 must jump near page 11..12 (not Juz 1 page 1), got $hizb2Page",
                        hizb2Page in 10..13,
                    )
                } finally {
                    store.clear()
                }
            }
        }

    @Test
    fun darkModeHydrationDarkThemeAndLayoutPrefsPersistAcrossViewModelRecreation() =
        runTest(testDispatcher, timeout = 120.seconds) {
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempFolder.newFolder("dark_and_layout_persistence"),
                ioDispatcher = testDispatcher,
                scope = backgroundScope,
                seedSampleTranslationsAndTafseer = false,
            ).use { session ->
                // 1. System Dark Mode opens Mushaf directly in dark theme (never light "default")
                val (storeDark, vmDark) = createManagedViewModel(
                    initialPage = 1,
                    initialHighlightedVerse = null,
                    session = session,
                    initialSystemDark = true,
                )
                try {
                    advanceUntilIdle()
                    assertTrue(
                        "System Dark Mode must open Mushaf in dark theme, got ${vmDark.uiState.value.activeReadingThemeId}",
                        vmDark.uiState.value.themeSpec.isDark,
                    )
                    assertEquals("dark-default", vmDark.uiState.value.activeReadingThemeId)
                } finally {
                    storeDark.clear()
                }

                // 2. Selecting AppearanceMode.DARK + OLED + layout prefs persists across recreation
                val (store1, vm1) = createManagedViewModel(1, null, session, initialSystemDark = false)
                try {
                    advanceUntilIdle()
                    assertFalse("Light start must be non-dark", vm1.uiState.value.themeSpec.isDark)

                    // Select non-default light theme (parchment) then flip to DARK and immediately
                    // invoke syncAppearancePolarity BEFORE IO completes (R3-MINOR-1: zero flicker revert)
                    val parchment = requireNotNull(vm1.uiState.value.themeCatalog.byId("parchment"))
                    vm1.setReadingTheme(parchment)
                    advanceUntilIdle()
                    vm1.setAppearanceMode(AppearanceMode.DARK, systemIsDark = false)
                    val pairedDarkId = vm1.uiState.value.activeReadingThemeId
                    assertTrue("Expected paired dark theme after flipping from parchment, got $pairedDarkId", pairedDarkId != "dark-default")
                    vm1.syncAppearancePolarity(AppearanceMode.DARK, systemIsDark = false)
                    assertEquals(
                        "syncAppearancePolarity must not transiently revert optimistic paired dark theme before IO completes",
                        pairedDarkId,
                        vm1.uiState.value.activeReadingThemeId,
                    )
                    advanceUntilIdle()
                    assertEquals(AppearanceMode.DARK, vm1.uiState.value.appearanceMode)
                    assertTrue("Switching to DARK must auto-pair a dark theme", vm1.uiState.value.themeSpec.isDark)

                    // R3-MINOR-2: updatePreferences in DARK mode must preserve MushafThemeMode.DARK
                    session.repository.updatePreferences { it.copy(followAlongEnabled = false) }
                    advanceUntilIdle()
                    assertEquals(
                        "updatePreferences must preserve appearanceModePref DARK",
                        com.bayaan.nativeapp.core.model.MushafThemeMode.DARK,
                        session.repository.observePreferences().value.mushafTheme,
                    )

                    // Select specific OLED dark theme + layout prefs (R2-MAJOR-4 & R2-MINOR-6)
                    val oled = requireNotNull(vm1.uiState.value.themeCatalog.byId("oled"))
                    vm1.setReadingTheme(oled)
                    vm1.setScrollMode(MushafScrollMode.VERTICAL)
                    vm1.setPageDesign(MushafPageDesign.FULLSCREEN)
                    vm1.setArabicTextWeight(MushafTextWeight.BOLD)
                    vm1.setShowThemes(true)
                    vm1.setWbwInlineEnabled(true)
                    vm1.setWbwShowTranslation(false)
                    vm1.setWbwShowTransliteration(false)
                    vm1.setShowTranslationsInVerseMode(false)
                    advanceUntilIdle()
                    assertEquals("oled", vm1.uiState.value.activeReadingThemeId)
                } finally {
                    store1.clear()
                }

                // Recreate a brand-new ViewModel against the same Rust UserDb (even with initialSystemDark=false)
                val (store2, vm2) = createManagedViewModel(1, null, session, initialSystemDark = false)
                try {
                    advanceUntilIdle()
                    assertEquals(AppearanceMode.DARK, vm2.uiState.value.appearanceMode)
                    assertEquals("oled", vm2.uiState.value.activeReadingThemeId)
                    assertTrue(vm2.uiState.value.themeSpec.isDark)
                    assertEquals(MushafScrollMode.VERTICAL, vm2.uiState.value.scrollMode)
                    assertEquals(MushafPageDesign.FULLSCREEN, vm2.uiState.value.pageDesign)
                    assertEquals(MushafTextWeight.BOLD, vm2.uiState.value.arabicTextWeight)
                    assertTrue(vm2.uiState.value.showThemes)
                    assertTrue(vm2.uiState.value.wbwInlineEnabled)
                    assertFalse(vm2.uiState.value.wbwShowTranslation)
                    assertFalse(vm2.uiState.value.wbwShowTransliteration)
                    assertFalse(vm2.uiState.value.showTranslationsInVerseMode)
                } finally {
                    store2.clear()
                }
            }
        }

    @Test
    fun arabicLocalizationAndFallbackToastsNeverEmitRawRustTokensAndPlayingRewayahObserverFires() =
        runTest(testDispatcher, timeout = 120.seconds) {
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempFolder.newFolder("ar_i18n_and_rewayah_toasts"),
                ioDispatcher = testDispatcher,
                scope = backgroundScope,
                seedSampleTranslationsAndTafseer = false,
            ).use { session ->
                // 1. R2-MAJOR-3: Verify canonical Mushaf Settings/Search/Chrome keys resolve to real Arabic
                val arController = BayaanLocalizationController(
                    rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                    initialLanguage = LanguageCode.AR,
                )
                val arStrings = arController.strings.value
                val criticalKeys = listOf(
                    "settings:mushafSettings.title",
                    "settings:mushafSettings.viewTypeHeader",
                    "settings:mushafSettings.viewMushaf",
                    "settings:mushafSettings.viewList",
                    "settings:mushafSettings.scrollDirectionHeader",
                    "settings:mushafSettings.pageDesignHeader",
                    "settings:mushafSettings.readingThemeHeader",
                    "settings:mushafSettings.wordByWordHeader",
                    "settings:mushafSettings.textThicknessHeader",
                    "settings:mushafSettings.divineNamesHeader",
                    "settings:mushafSettings.fontHeader",
                    "settings:mushafSettings.tajweedColoring",
                    "settings:mushafSettings.tajweedDescription",
                    "settings:mushafSettings.fonts.dkV1.description",
                    "settings:mushafSettings.fonts.dkV2.description",
                    "settings:mushafSettings.fonts.indopak.description",
                    "settings:mushafSettings.fonts.qcfV2.description",
                    "settings:mushafSettings.rewayahHeader",
                    "settings:mushafSettings.currentlyReading",
                    "settings:readingTheme.system",
                    "settings:readingTheme.light",
                    "settings:readingTheme.dark",
                    "reader:mushaf.settings",
                    "reader:playerBar.playbackOptions",
                    "reader:toolbar.stop",
                    "reader:search.recentSearches",
                    "reader:search.sortRevelation",
                    "home:surahItem.makkah",
                    "home:surahItem.madinah",
                    "content:toasts.nowReading",
                    "content:toasts.showingInHafs",
                    "reader:savedRewayah.fontChanged",
                    "settings:mushafSettings.qcfOtherRewayat",
                )
                for (key in criticalKeys) {
                    val resolved = arStrings.get(key, fallback = "__MISSING__")
                    assertTrue(
                        "Key '$key' must resolve to Arabic script, got '$resolved'",
                        resolved != "__MISSING__" && resolved != key && resolved.any { it in '\u0600'..'\u06FF' },
                    )
                }

                // Raw Rust fallback tokens must map to localized human messages (never raw tokens)
                val indopakToast = mapRendererFallbackToast("dk_indopak_hafs_only", true, RewayahId.WARSH)
                val qcfToast = mapRendererFallbackToast("qcf_non_hafs_dk_fallback", false, RewayahId.WARSH)
                val indopakAr = arStrings.format(indopakToast.i18nKey, indopakToast.params, fallback = indopakToast.fallback)
                val qcfAr = arStrings.format(qcfToast.i18nKey, qcfToast.params, fallback = qcfToast.fallback)
                assertFalse(indopakAr.contains("dk_indopak_hafs_only"))
                assertFalse(qcfAr.contains("qcf_non_hafs_dk_fallback"))
                assertTrue("Expected Arabic indopak fallback toast, got $indopakAr", indopakAr.any { it in '\u0600'..'\u06FF' })
                assertTrue("Expected Arabic qcf fallback toast, got $qcfAr", qcfAr.any { it in '\u0600'..'\u06FF' })

                // 2. R3-MAJOR-2: bundledRewayahNamed resolves all 8 canonical slugs + Rust aliases
                val expectedSlugMappings = mapOf(
                    "hafs" to RewayahId.HAFS,
                    "warsh" to RewayahId.WARSH,
                    "qalun" to RewayahId.QALUN,
                    "qalon" to RewayahId.QALUN,
                    "qaloon" to RewayahId.QALUN,
                    "al-duri-abi-amr" to RewayahId.DURI,
                    "al_duri_abi_amr" to RewayahId.DURI,
                    "al-duri-amr" to RewayahId.DURI,
                    "al_duri_amr" to RewayahId.DURI,
                    "al-susi" to RewayahId.SUSI,
                    "al_susi" to RewayahId.SUSI,
                    "shubah" to RewayahId.SHUBAH,
                    "shouba" to RewayahId.SHUBAH,
                    "qunbul" to RewayahId.QUNBUL,
                    "qunbol" to RewayahId.QUNBUL,
                    "al-bazzi" to RewayahId.BAZZI,
                    "al_bazzi" to RewayahId.BAZZI,
                    // @ai-start
                    // The names an upload is organized under (data/rewayat.ts).
                    "Hafs A'n Assem" to RewayahId.HAFS,
                    "Shu'bah A'n Assem" to RewayahId.SHUBAH,
                    "Warsh A'n Nafi'" to RewayahId.WARSH,
                    "Warsh A'n Nafi' Men Tariq Alazraq" to RewayahId.WARSH,
                    "Warsh A'n Nafi' Men Tariq Abi Baker Alasbahani" to RewayahId.WARSH,
                    "Qalon A'n Nafi'" to RewayahId.QALUN,
                    "Qalon A'n Nafi' Men Tariq Abi Nasheet" to RewayahId.QALUN,
                    "Aldori A'n Abi Amr" to RewayahId.DURI,
                    "Assosi A'n Abi Amr" to RewayahId.SUSI,
                    "Albizi A'n Ibn Katheer" to RewayahId.BAZZI,
                    "Qunbol A'n Ibn Katheer" to RewayahId.QUNBUL,
                    // @ai-end
                )
                for ((rawSlug, expectedRewayah) in expectedSlugMappings) {
                    assertEquals(
                        "Expected '$rawSlug' to resolve to $expectedRewayah",
                        expectedRewayah,
                        session.repository.bundledRewayahNamed(rawSlug),
                    )
                }
                for (unbundledSlug in listOf("khalaf", "hisham", "ibn-dhakwan")) {
                    assertNull(
                        "Expected unbundled '$unbundledSlug' to return null",
                        session.repository.bundledRewayahNamed(unbundledSlug),
                    )
                }

                // 3. R3-MAJOR-2: usePlayingRewayahObserver resolves REAL catalog stream UUIDs via
                // repository.buildSurahTrack (Hafs -> Warsh -> unbundled Qira'ah) AND all hyphenated slugs
                val reciters = session.repository.getReciters()
                val hafsPair = reciters.firstNotNullOf { r ->
                    r.rewayat.firstOrNull { it.rewayahId == RewayahId.HAFS }?.let { r to it }
                }
                val warshPair = reciters.firstNotNullOf { r ->
                    r.rewayat.firstOrNull { it.rewayahId == RewayahId.WARSH }?.let { r to it }
                }
                val unbundledPair = reciters.firstNotNullOf { r ->
                    r.rewayat.firstOrNull { it.rewayahId == null }?.let { r to it }
                }

                val realHafsTrack = session.repository.buildSurahTrack(
                    surahId = 1,
                    reciterId = hafsPair.first.id,
                    rewayahId = hafsPair.second.id,
                )
                val realWarshTrack = session.repository.buildSurahTrack(
                    surahId = 1,
                    reciterId = warshPair.first.id,
                    rewayahId = warshPair.second.id,
                )
                val realUnbundledTrack = session.repository.buildSurahTrack(
                    surahId = 1,
                    reciterId = unbundledPair.first.id,
                    rewayahId = unbundledPair.second.id,
                )
                assertTrue(
                    "Expected real catalog UUID in Hafs track.rewayahId, got ${realHafsTrack.rewayahId}",
                    realHafsTrack.rewayahId != null && realHafsTrack.rewayahId != "hafs",
                )
                assertTrue(
                    "Expected real catalog UUID in Warsh track.rewayahId, got ${realWarshTrack.rewayahId}",
                    realWarshTrack.rewayahId != null && realWarshTrack.rewayahId != "warsh",
                )

                val playerBridge = InMemoryPlayerBridge()
                // Start with word-audio track (rewayahId == null -> "hafs|ok") BEFORE ViewModel starts
                val wordAudioTrack = AudioTrack(
                    id = "wbw:1:1:1",
                    source = AudioSourceKind.MUSHAF,
                    title = "Word 1",
                    subtitle = "1:1",
                    artist = "",
                    url = "https://audio.qurancdn.com/wbw/001_001_001.mp3",
                    surah = 1,
                    ayah = 1,
                    reciterId = null,
                    rewayahId = null,
                )
                playerBridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(wordAudioTrack), 0, true))

                val (store, viewModel) = createManagedViewModel(1, null, session, playerBridge)
                try {
                    advanceUntilIdle()
                    assertNull(
                        "First restored track observation must suppress rewayah toast",
                        viewModel.uiState.value.toast,
                    )

                    // Transition from word audio (null rewayahId) to real-UUID Hafs track must NOT falsely emit "Showing in Hafs"!
                    playerBridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(realHafsTrack), 0, true))
                    advanceUntilIdle()
                    assertNull(
                        "Real-UUID Hafs catalog track must resolve to Hafs (ok), never false 'Showing in Hafs' toast",
                        viewModel.uiState.value.toast,
                    )

                    // Transition to real-UUID Warsh catalog track -> emits `content:toasts.nowReading` with Warsh subtitle
                    playerBridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(realWarshTrack), 0, true))
                    advanceUntilIdle()
                    assertEquals("content:toasts.nowReading", viewModel.uiState.value.toast?.i18nKey)
                    assertEquals("ورش", viewModel.uiState.value.toast?.subtitle)

                    // Transition to real-UUID unbundled Qira'ah catalog track -> emits `content:toasts.showingInHafs`
                    playerBridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(realUnbundledTrack), 0, true))
                    advanceUntilIdle()
                    assertEquals("content:toasts.showingInHafs", viewModel.uiState.value.toast?.i18nKey)

                    // Direct hyphenated canonical slugs & Rust aliases (al-susi, al-bazzi, al-duri-abi-amr, qalon)
                    for ((slug, expected) in listOf(
                        "al-susi" to RewayahId.SUSI,
                        "al-bazzi" to RewayahId.BAZZI,
                        "al-duri-abi-amr" to RewayahId.DURI,
                        "qalon" to RewayahId.QALUN,
                    )) {
                        val slugTrack = realHafsTrack.copy(id = "slug:$slug:001", reciterId = "synthetic", rewayahId = slug)
                        playerBridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(slugTrack), 0, true))
                        advanceUntilIdle()
                        assertEquals(
                            "Slug '$slug' must emit nowReading, not showingInHafs",
                            "content:toasts.nowReading",
                            viewModel.uiState.value.toast?.i18nKey,
                        )
                        // @ai-start
                        assertEquals(
                            session.repository.localizedString("content", "rewayah.short.${expected.canonicalSlug}", ""),
                            viewModel.uiState.value.toast?.subtitle,
                        )
                        // @ai-end
                    }
                } finally {
                    store.clear()
                }
            }
        }

    // @ai-start
    /** Saves a recording of all 114 surahs as the Mushaf's, as choosing it in the options does. */
    private suspend fun chooseMushafRecording(session: com.bayaan.nativeapp.core.StagedRustSession) {
        val recording = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.rewayahId == RewayahId.HAFS && it.serverUrl.isNotBlank() && it.surahList.size == 114
        }
        MushafPlayerPreferences.update(session.repository) { it.copy(rewayatId = recording.id) }
    }

    @Test
    fun playWithoutAChosenRecordingAsksForOneFirst() = withPlayback("no_recording", chooseRecording = false) { session, viewModel, bridge ->
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        assertTrue("Nothing may play before a recording is chosen", bridge.commands.isEmpty())
        assertEquals(VerseKey(2, 255), viewModel.uiState.value.pendingPlaybackStart)
        assertNull(viewModel.uiState.value.toast)

        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.serverUrl.isNotBlank() && it.surahList.size == 114
        }
        viewModel.selectReciter(choice.id)
        viewModel.playSelectedRange(VerseKey(2, 255), VerseKey(2, 286), 1, 1)
        viewModel.clearPendingPlaybackStart()
        advanceUntilIdle()
        val start = bridge.singleStart()
        assertEquals(VerseKey(2, 255), start.start)
        assertEquals(choice.id, start.rewayatId)
        assertNull(viewModel.uiState.value.pendingPlaybackStart)
    }

    // @ai-start
    @Test
    fun optionsOpenedToPlayAVerseOfferToEndWithItsPage() =
        withPlayback("pending_page_end", chooseRecording = false) { _, viewModel, _ ->
            assertEquals(VerseKey(2, 16), viewModel.offeredRangeEnd(VerseKey(2, 10)))
        }
    // @ai-end

    @Test
    fun theVerseChosenInARewayahIsKeptWhileAReciterIsPicked() = withPlayback("no_recording_unit", chooseRecording = false) { _, viewModel, _ ->
        viewModel.setRewayah(RewayahId.WARSH)
        advanceUntilIdle()
        viewModel.playMushafFromVerse(VerseKey(1, 7), "1:7")
        advanceUntilIdle()
        assertEquals(VerseKey(1, 7), viewModel.uiState.value.pendingPlaybackStart)
        assertEquals("1:7", viewModel.uiState.value.pendingPlaybackUnitKey)
        viewModel.clearPendingPlaybackStart()
        assertNull(viewModel.uiState.value.pendingPlaybackUnitKey)
    }

    private fun withPlayback(
        name: String,
        bridge: RecordingPlayerBridge = RecordingPlayerBridge(),
        initialPage: Int = 1,
        chooseRecording: Boolean = true,
        block: suspend kotlinx.coroutines.test.TestScope.(
            com.bayaan.nativeapp.core.StagedRustSession,
            MushafViewModel,
            RecordingPlayerBridge,
        ) -> Unit,
    ) = runTest(testDispatcher, timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            if (chooseRecording) chooseMushafRecording(session)
            val (store, viewModel) = createManagedViewModel(initialPage, null, session, bridge)
            try {
                advanceUntilIdle()
                block(session, viewModel, bridge)
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun playingFromAVerseStartsRustsMushafPlayerAtThatVerse() = withPlayback("play_verse") { _, viewModel, bridge ->
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()

        val request = bridge.singleStart()
        assertEquals(VerseKey(2, 255), request.start)
        assertNull("Previous may go back past the start verse", request.rangeStart)
        assertEquals(VerseKey(2, 286), request.rangeEnd)
        assertEquals(1, request.verseRepeat)
        assertEquals(1, request.rangeRepeat)
        assertEquals(viewModel.uiState.value.mushafRewayatId, request.rewayatId)
        assertFalse(request.reciterId.isNullOrBlank())
        assertEquals(1, bridge.commands.size)
    }

    @Test
    fun oneVerseLoopsAsAVerseAndSeveralLoopAsARange() = withPlayback("repeat_counts") { _, viewModel, bridge ->
        viewModel.configureAbRepeat(VerseKey(2, 255))
        advanceUntilIdle()
        val single = bridge.singleStart()
        assertEquals(VerseKey(2, 255) to VerseKey(2, 255), single.range())
        assertEquals(0, single.verseRepeat)
        assertEquals(0, single.rangeRepeat)

        bridge.commands.clear()
        viewModel.configureAbRepeat(VerseKey(2, 255), VerseKey(2, 257))
        advanceUntilIdle()
        val range = bridge.singleStart()
        assertEquals(1, range.verseRepeat)
        assertEquals(0, range.rangeRepeat)
    }

    @Test
    fun aVerseInsideAHafsVersePlaysAndRepeatsAlone() = withPlayback("verse_units") { _, viewModel, bridge ->
        fun unit(ayah: Int) = FfiAudioUnitTarget(
            rewayah = com.bayaan.core.models.RewayahId.WARSH,
            surah = 1u,
            ayah = ayah.toUShort(),
            hafsFirstAyah = 7u,
            hafsLastAyah = 7u,
        )
        // Hafs 1:7 is Warsh 1:6 and 1:7.
        viewModel.setRewayah(RewayahId.WARSH)
        advanceUntilIdle()
        assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
        viewModel.playMushafFromVerse(VerseKey(1, 7), "1:7")
        advanceUntilIdle()
        val play = bridge.singleStart()
        assertEquals(VerseKey(1, 7), play.start)
        assertEquals(unit(7), play.startUnit)
        assertNull(play.rangeStartUnit)

        bridge.commands.clear()
        viewModel.configureAbRepeat(VerseKey(1, 7), unitKeys = listOf("1:6"))
        advanceUntilIdle()
        val repeat = bridge.singleStart()
        assertEquals(listOf(unit(6), unit(6), unit(6)), listOf(repeat.startUnit, repeat.rangeStartUnit, repeat.rangeEndUnit))
        assertEquals(0, repeat.verseRepeat)

        // Two verses in one Hafs verse are a range, not one verse to loop.
        bridge.commands.clear()
        viewModel.configureAbRepeat(VerseKey(1, 7), unitKeys = listOf("1:6", "1:7"))
        advanceUntilIdle()
        val both = bridge.singleStart()
        assertEquals(unit(6) to unit(7), both.rangeStartUnit to both.rangeEndUnit)
        assertEquals(1, both.verseRepeat)
        assertEquals(0, both.rangeRepeat)
    }

    // @ai-start
    @Test
    fun aRangeOfAnotherRewayahIsStillKnownWhenTheReaderOpensAgain() = withPlayback("kept_units") { session, viewModel, bridge ->
        viewModel.setRewayah(RewayahId.WARSH)
        advanceUntilIdle()
        // Warsh 1:7 is the second part of Hafs 1:7.
        viewModel.configureAbRepeat(VerseKey(1, 7), unitKeys = listOf("1:7"))
        advanceUntilIdle()
        bridge.playMushaf(VerseKey(1, 7), range = VerseKey(1, 7) to VerseKey(1, 7))
        advanceUntilIdle()
        val chosen = RewayahId.WARSH to ("1:7" to "1:7")
        assertEquals(chosen, viewModel.repeatedUnitKeys)

        val (store, again) = createManagedViewModel(1, null, session, bridge)
        try {
            advanceUntilIdle()
            assertEquals(chosen, again.repeatedUnitKeys)
            bridge.playMushaf(VerseKey(1, 5), range = VerseKey(1, 5) to VerseKey(1, 6))
            advanceUntilIdle()
            assertNull("another range plays", again.repeatedUnitKeys)
        } finally {
            store.clear()
        }
    }
    // @ai-end

    @Test
    fun transportButtonsDriveTheMushafSession() = withPlayback("transport") { _, viewModel, bridge ->
        bridge.playMushaf(VerseKey(2, 5))
        advanceUntilIdle()
        viewModel.skipNextAyah()
        viewModel.skipPreviousAyah()
        viewModel.togglePlayPause()
        assertEquals(
            listOf(AudioCommand.MushafNextVerse, AudioCommand.MushafPreviousVerse, AudioCommand.MushafPause),
            bridge.commands.toList(),
        )

        bridge.commands.clear()
        val chosen = requireNotNull(viewModel.uiState.value.mushafRewayatId)
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED, rewayatId = chosen)
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.isAudioPlaying)
        viewModel.togglePlayPause()
        assertEquals(listOf<AudioCommand>(AudioCommand.MushafResume), bridge.commands.toList())

        bridge.commands.clear()
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.LOADING)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.isAudioLoading)
        viewModel.togglePlayPause()
        assertTrue("A second tap must not cancel the pending start", bridge.commands.isEmpty())

        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.BUFFERING)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.isAudioPlaying)
        assertFalse(viewModel.uiState.value.isAudioLoading)
    }

    @Test
    fun stepAfterAWordClipTakesThePlayerBackAndStaysPaused() = withPlayback("step_idle") { _, viewModel, bridge ->
        bridge.playMushaf(
            VerseKey(2, 5),
            status = PlaybackStatus.IDLE,
            channel = FfiAudioChannel.IDLE,
            paused = true,
        )
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.canStepVerses)
        viewModel.skipNextAyah()
        assertEquals(
            listOf(AudioCommand.MushafResume, AudioCommand.MushafPause, AudioCommand.MushafNextVerse),
            bridge.commands.toList(),
        )

        bridge.commands.clear()
        bridge.playMushaf(
            VerseKey(2, 5),
            status = PlaybackStatus.PLAYING,
            channel = FfiAudioChannel.MAIN,
            paused = true,
        )
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.canStepVerses)
        viewModel.skipPreviousAyah()
        assertTrue("A step must not silence the main player", bridge.commands.isEmpty())
    }

    @Test
    fun playAfterAnInterruptedLoadStartsTheVerseAgain() = withPlayback("interrupted") { _, viewModel, bridge ->
        bridge.playMushaf(
            VerseKey(2, 255),
            status = PlaybackStatus.IDLE,
            channel = FfiAudioChannel.IDLE,
            hasTimings = false,
            paused = true,
        )
        advanceUntilIdle()
        viewModel.togglePlayPause()
        advanceUntilIdle()
        assertEquals(VerseKey(2, 255), bridge.singleStart().start)
        assertFalse(AudioCommand.MushafResume in bridge.commands)
    }

    @Test
    fun aNewStartPausesTheRunningSessionFirst() = withPlayback("pause_first") { _, viewModel, bridge ->
        bridge.playMushaf(VerseKey(112, 2))
        advanceUntilIdle()
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        assertEquals(AudioCommand.MushafPause, bridge.commands.first())
        assertEquals(VerseKey(2, 255), bridge.singleStart().start)
        assertEquals(2, bridge.commands.size)
    }

    private fun failureNotice(atMs: Long) = AudioNotice(
        kind = FfiAudioNoticeKind.PLAYBACK_FAILURE,
        preset = FfiAudioNoticePreset.ERROR,
        title = "Couldn't play this recitation",
        dedupeKey = "playback-failure",
        emittedAtMs = atMs,
    )

    @Test
    fun playbackFailuresAreShownInTheReader() = withPlayback("failures") { session, viewModel, bridge ->
        fun message(error: MushafPlaybackError) = session.repository
            .localizedString("reader", error.messageKey.substringAfter(':'), error.name)

        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        bridge.playMushaf(VerseKey(2, 255), status = PlaybackStatus.LOADING)
        advanceUntilIdle()
        assertNull(viewModel.uiState.value.toast)

        // A load failure may clear on another try: a notice naming it, and no bar in place of Play.
        for (error in listOf(MushafPlaybackError.TIMESTAMPS_LOAD_FAILED, MushafPlaybackError.AUDIO_LOAD_FAILED)) {
            viewModel.dismissToast()
            bridge.uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(1L), mushafPlaybackError = error)
            advanceUntilIdle()
            val toast = viewModel.uiState.value.toast
            assertEquals("reader:playback.unavailable", toast?.i18nKey)
            assertEquals(message(error), toast?.subtitle)
            assertNull(viewModel.uiState.value.playbackError)
            bridge.uiState.value = PlayerUiState()
            advanceUntilIdle()
        }

        // Only another reciter helps with these, even with the player's failure notice alongside.
        for (error in listOf(MushafPlaybackError.TIMESTAMPS_UNAVAILABLE, MushafPlaybackError.VERSE_TIMING_UNAVAILABLE)) {
            viewModel.dismissToast()
            bridge.uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(2L), errorMessage = "refused")
            advanceUntilIdle()
            bridge.uiState.value = bridge.uiState.value.copy(mushafPlaybackError = error)
            advanceUntilIdle()
            assertEquals(error.messageKey, viewModel.uiState.value.playbackError?.i18nKey)
            assertNull("The player bar says it, with another reciter to try", viewModel.uiState.value.toast)

            bridge.commands.clear()
            viewModel.onAudioOptionsOpened()
            assertNull(viewModel.uiState.value.playbackError)
            assertEquals(listOf<AudioCommand>(AudioCommand.DismissPlaybackFailure), bridge.commands)
            bridge.uiState.value = PlayerUiState()
            advanceUntilIdle()
        }

        // Another source's failure.
        viewModel.dismissToast()
        bridge.uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(3L))
        advanceUntilIdle()
        assertEquals("player:playback.failedTitle", viewModel.uiState.value.toast?.i18nKey)
    }

    @Test
    fun aRefusalFromBeforeTheReaderOpenedStaysOnTheBar() = withPlayback(
        name = "old_refusal",
        bridge = RecordingPlayerBridge().apply {
            uiState.value = PlayerUiState(mushafPlaybackError = MushafPlaybackError.TIMESTAMPS_UNAVAILABLE)
        },
    ) { _, viewModel, _ ->
        assertEquals("reader:playback.timestampsUnavailable", viewModel.uiState.value.playbackError?.i18nKey)
    }

    @Test
    fun choicesMadeInTheReaderAreTheOnesTheMushafPlayerStartsWith() =
        withPlayback("shared_choices") { session, viewModel, bridge ->
            val other = session.repository.getReciters().flatMap { it.rewayat }.first {
                it.id != viewModel.uiState.value.mushafRewayatId && it.serverUrl.isNotBlank() && 2 in it.surahList
            }
            viewModel.selectReciter(other.id)
            viewModel.setPlaybackRate(1.5f)
            advanceUntilIdle()
            assertTrue(bridge.commands.isEmpty())

            val chosen = MushafPlayerPreferences.load(session.repository)
            assertEquals(other.id, chosen.rewayatId)
            assertEquals(1.5f, chosen.rate)

            viewModel.playSelectedRange(VerseKey(2, 1), VerseKey(2, 5), 3, 2)
            advanceUntilIdle()
            val counted = MushafPlayerPreferences.load(session.repository)
            assertEquals(3, counted.verseRepeatCount)
            assertEquals(2, counted.rangeRepeatCount)
        }

    @Test
    fun aSkippedStartVerseIsAnnounced() = withPlayback("untracked") { _, viewModel, bridge ->
        bridge.playMushaf(VerseKey(2, 0), hafsKeys = emptyList(), ignoredStart = "2:255")
        bridge.uiState.value = bridge.uiState.value.copy(
            activeNotice = AudioNotice(
                kind = FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH,
                preset = FfiAudioNoticePreset.NONE,
                title = "Verse tracking unavailable",
                dedupeKey = "untracked",
            ),
        )
        advanceUntilIdle()
        val toast = viewModel.uiState.value.toast
        assertEquals("reader:playback.fromBeginning", toast?.i18nKey)
        assertEquals("Al-Baqarah", toast?.params?.get("surah"))
    }

    @Test
    fun failuresFromBeforeTheReaderOpenedAreNotRepeated() = withPlayback(
        name = "old_failure",
        bridge = RecordingPlayerBridge().apply {
            uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(1L), errorMessage = "old")
        },
    ) { _, viewModel, _ ->
        assertNull(viewModel.uiState.value.toast)
    }

    @Test
    fun audioOfTheMainPlayerIsNotMushafPlayback() = withPlayback("main_owner", initialPage = 42) { _, viewModel, bridge ->
        bridge.uiState.value = PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            activeChannel = FfiAudioChannel.MAIN,
            status = PlaybackStatus.PLAYING,
            currentTrack = AudioTrack(
                id = "main:036",
                source = AudioSourceKind.MAIN,
                title = "Ya-Sin",
                subtitle = "",
                artist = "",
                url = "https://example.com/036.mp3",
                surah = 36,
                ayah = 1,
            ),
            activeVerseKey = VerseKey(36, 1),
        )
        advanceUntilIdle()
        val state = viewModel.uiState.value
        assertFalse(state.isAudioActive)
        assertNull(state.activePlayingVerse)
        assertEquals(42, state.currentPage)

        viewModel.togglePlayPause()
        advanceUntilIdle()
        val request = bridge.singleStart()
        assertEquals("Play means the page on screen", VerseKey(2, 253), request.start)
        assertNull(request.rangeStart)
        assertNull(request.rangeEnd)
        assertEquals(1, bridge.commands.size)
    }

    @Test
    fun highlightUsesHafsKeysOfTheRecitersVerse() = withPlayback("hafs_keys") { _, viewModel, bridge ->
        // Warsh entry 1:1 recites Hafs 1:2.
        bridge.playMushaf(VerseKey(1, 1), hafsKeys = listOf("1:2"))
        advanceUntilIdle()
        assertEquals(VerseKey(1, 2), viewModel.uiState.value.activePlayingVerse)
        assertEquals(1, viewModel.uiState.value.playingSurah)

        // Warsh entry 2:1 recites Hafs 2:1 and 2:2.
        bridge.playMushaf(VerseKey(2, 1), hafsKeys = listOf("2:1", "2:2"))
        advanceUntilIdle()
        assertEquals(setOf(VerseKey(2, 1), VerseKey(2, 2)), viewModel.uiState.value.activePlayingVerses)
    }

    @Test
    fun idleSpeedIsKeptSavedAndUsedByTheNextPlayback() = withPlayback("idle_rate") { session, viewModel, bridge ->
        viewModel.setPlaybackRate(1.5f)
        advanceUntilIdle()
        assertEquals(1.5f, viewModel.uiState.value.playbackRate, 0.001f)
        assertTrue(bridge.commands.isEmpty())

        viewModel.playMushafFromVerse(VerseKey(1, 1))
        advanceUntilIdle()
        assertEquals(1.5f, bridge.singleStart().rate!!, 0.001f)

        val (otherStore, reopened) = createManagedViewModel(1, null, session, RecordingPlayerBridge())
        try {
            advanceUntilIdle()
            assertEquals(1.5f, reopened.uiState.value.playbackRate, 0.001f)
        } finally {
            otherStore.clear()
        }
    }

    @Test
    fun choosingAMushafRecordingKeepsTheDefaultReciter() = withPlayback("mushaf_reciter") { session, viewModel, bridge ->
        val before = session.repository.observePreferences().value
        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != viewModel.uiState.value.mushafRewayatId &&
                it.reciterId != before.reciterId &&
                it.serverUrl.isNotBlank() &&
                2 in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5))
        advanceUntilIdle()
        viewModel.selectReciter(choice.id)
        advanceUntilIdle()

        val request = bridge.singleStart()
        assertEquals(choice.id, request.rewayatId)
        assertEquals(choice.reciterId, request.reciterId)
        assertEquals(VerseKey(2, 5), request.start)
        assertEquals(choice.id, viewModel.uiState.value.mushafRewayatId)
        val after = session.repository.observePreferences().value
        assertEquals(before.reciterId, after.reciterId)
        assertEquals(before.defaultRewayatId, after.defaultRewayatId)
    }

    @Test
    fun recordingChosenWhilePausedStartsOnTheNextPlay() = withPlayback("paused_reciter") { session, viewModel, bridge ->
        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != viewModel.uiState.value.mushafRewayatId && it.serverUrl.isNotBlank() && 2 in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED)
        advanceUntilIdle()
        viewModel.selectReciter(choice.id)
        advanceUntilIdle()
        assertTrue("Choosing a reciter must not start paused audio", bridge.commands.isEmpty())

        viewModel.togglePlayPause()
        advanceUntilIdle()
        assertEquals(choice.id, bridge.singleStart().rewayatId)
    }

    @Test
    fun aRecordingChosenWhilePausedStartsAlsoAfterTheReaderWasReopened() = withPlayback("paused_reopened") { session, viewModel, bridge ->
        val before = requireNotNull(viewModel.uiState.value.mushafRewayatId)
        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != before && it.serverUrl.isNotBlank() && 2 in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED, rewayatId = before)
        advanceUntilIdle()
        viewModel.selectReciter(choice.id)
        advanceUntilIdle()

        val (otherStore, reopened) = createManagedViewModel(1, null, session, bridge)
        try {
            advanceUntilIdle()
            assertEquals(choice.id, reopened.uiState.value.mushafRewayatId)
            reopened.togglePlayPause()
            advanceUntilIdle()
            assertEquals(choice.id, bridge.singleStart().rewayatId)
            assertEquals(VerseKey(2, 5), bridge.singleStart().start)

            // Back to the recording the player holds: nothing to start again.
            bridge.commands.clear()
            reopened.selectReciter(before)
            advanceUntilIdle()
            reopened.togglePlayPause()
            assertEquals(listOf<AudioCommand>(AudioCommand.MushafResume), bridge.commands.toList())
        } finally {
            otherStore.clear()
        }
    }

    @Test
    fun aRecordingThatLacksThePausedSurahLeavesThePausedOneToGoOn() = withPlayback("paused_uncovered") { session, viewModel, bridge ->
        val before = requireNotNull(viewModel.uiState.value.mushafRewayatId)
        val partial = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != before && it.serverUrl.isNotBlank() && it.surahList.isNotEmpty() && 2 !in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED, rewayatId = before)
        advanceUntilIdle()
        viewModel.selectReciter(partial.id)
        advanceUntilIdle()
        viewModel.togglePlayPause()
        advanceUntilIdle()
        assertEquals(listOf<AudioCommand>(AudioCommand.MushafResume), bridge.commands.toList())
    }

    @Test
    fun aSpeedChangedOutsideTheReaderIsTheNextStarts() = withPlayback("one_speed") { session, viewModel, bridge ->
        viewModel.setPlaybackRate(1.5f)
        advanceUntilIdle()
        assertEquals(1.5f, readSavedMushafPlayback(session.repository).rate, 0f)
        // The full player sets and saves it at 1x while the Mushaf plays.
        bridge.playMushaf(VerseKey(2, 5))
        MushafPlayerPreferences.update(session.repository) { it.copy(rate = 1f) }
        advanceUntilIdle()
        assertEquals(1f, readSavedMushafPlayback(session.repository).rate, 0f)
        bridge.commands.clear()
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        assertEquals(1f, bridge.singleStart().rate)
    }

    @Test
    fun rangeChosenInTheOptionsIsPlayedAndItsCountsAreSaved() = withPlayback("saved_counts") { session, viewModel, bridge ->
        viewModel.playSelectedRange(VerseKey(2, 1), VerseKey(2, 5), 3, 1)
        advanceUntilIdle()
        val request = bridge.singleStart()
        assertEquals(VerseKey(2, 1) to VerseKey(2, 5), request.range())
        assertEquals(3, request.verseRepeat)
        assertEquals(1, request.rangeRepeat)
        assertEquals(3, readSavedMushafPlayback(session.repository).verseRepeatCount)

        viewModel.configureAbRepeat(VerseKey(2, 255))
        advanceUntilIdle()
        assertEquals(3, viewModel.uiState.value.savedVerseRepeatCount)
    }

    @Test
    fun migratedMushafPlayerChoicesAreRead() = withPlayback("migrated", chooseRecording = false) { session, _, _ ->
        session.repository.setPreference(
            "mushaf-player-store",
            """{"state":{"rewayatId":"rw-1","rate":1.25,"savedVerseRepeatCount":2,"savedRangeRepeatCount":0},"version":1}""",
        )
        advanceUntilIdle()
        assertEquals(
            SavedMushafPlayback(rewayatId = "rw-1", rate = 1.25f, verseRepeatCount = 2, rangeRepeatCount = 0),
            readSavedMushafPlayback(session.repository),
        )
    }

    private fun recording(id: String, reciterId: String, rewayah: RewayahId, surahs: List<Int>, hasTimings: Boolean = true) = ReciterRewayah(
        id = id,
        reciterId = reciterId,
        name = rewayah.shortLabel,
        rewayahId = rewayah,
        style = RecitationStyle.MURATTAL,
        serverUrl = "https://example.com/$id",
        surahTotal = surahs.size,
        surahList = surahs,
        hasTimestamps = hasTimings,
    )

    @Test
    fun onlyTheChosenRecordingPlaysInTheMushaf() {
        val reciters = listOf(
            Reciter(
                id = "a",
                name = "A",
                nameArabic = null,
                imageUrl = null,
                rewayat = listOf(
                    recording("a-hafs", "a", RewayahId.HAFS, listOf(1, 2)),
                    recording("a-warsh", "a", RewayahId.WARSH, listOf(1), hasTimings = false),
                ),
            ),
            Reciter("b", "B", null, null, listOf(recording("b-hafs", "b", RewayahId.HAFS, listOf(1)))),
        )
        assertEquals("a-warsh", chosenMushafRecording(reciters, "a-warsh")?.id)
        assertNull("No recording stands in for a missing choice", chosenMushafRecording(reciters, null))
        assertNull(chosenMushafRecording(reciters, "no-longer-in-the-catalogue"))
        assertFalse(chosenMushafRecording(reciters, "a-warsh")!!.covers(2))
        assertTrue(chosenMushafRecording(reciters, "a-hafs")!!.covers(2))
        assertEquals(
            "A recording without verse timings cannot play verse by verse",
            listOf("a-hafs", "b-hafs"),
            mushafReciterOptions(reciters).map { it.rewayatId },
        )
    }

    @Test
    fun pickingOneEndOfTheRangeMovesTheOtherWhenTheyWouldCross() {
        assertEquals(VerseKey(2, 9) to VerseKey(2, 9), rangeWithStart(VerseKey(2, 9), VerseKey(2, 5)))
        assertEquals(VerseKey(2, 1) to VerseKey(2, 5), rangeWithStart(VerseKey(2, 1), VerseKey(2, 5)))
        assertEquals(VerseKey(1, 7) to VerseKey(1, 7), rangeWithEnd(VerseKey(2, 1), VerseKey(1, 7)))
        assertEquals(VerseKey(2, 1) to VerseKey(3, 2), rangeWithEnd(VerseKey(2, 1), VerseKey(3, 2)))
    }

    private fun AudioCommand.PlayMushafFromVerse.range() = rangeStart!! to rangeEnd!!

    /** Captures commands; like the real player it changes no state until a session is published. */
    private class RecordingPlayerBridge : PlayerBridge {
        val commands = mutableListOf<AudioCommand>()
        override val uiState = MutableStateFlow(PlayerUiState())
        override val miniPlayerState = MutableStateFlow(MiniPlayerState())
        override val activeVerseKey = MutableStateFlow<VerseKey?>(null)

        override fun dispatch(command: AudioCommand) {
            commands += command
        }

        fun singleStart(): AudioCommand.PlayMushafFromVerse =
            commands.filterIsInstance<AudioCommand.PlayMushafFromVerse>().single()

        fun playMushaf(
            entry: VerseKey,
            hafsKeys: List<String> = listOf(entry.asKeyString()),
            status: PlaybackStatus = PlaybackStatus.PLAYING,
            range: Pair<VerseKey, VerseKey>? = null,
            verseRepeat: Int = 1,
            channel: FfiAudioChannel = FfiAudioChannel.MUSHAF,
            hasTimings: Boolean = status != PlaybackStatus.LOADING,
            paused: Boolean = status == PlaybackStatus.PAUSED,
            ignoredStart: String? = null,
            rewayatId: String = "playing",
        ) {
            uiState.value = PlayerUiState(
                activeSource = AudioSourceKind.MUSHAF.takeIf { channel == FfiAudioChannel.MUSHAF },
                activeChannel = channel,
                status = status,
                mushafState = FfiMushafPlaybackSnapshot(
                    active = true,
                    paused = paused,
                    rewayatId = rewayatId,
                    reciterId = null,
                    reciterName = "",
                    currentSurah = entry.surah.toUShort(),
                    currentAyah = entry.ayah.toUShort(),
                    rate = 1.0f,
                    inBasmalaIntro = false,
                    hasTimestamps = hasTimings,
                    numberingMode = FfiTimingNumberingMode.HAFS,
                    currentVerseKeys = hafsKeys,
                    currentVerseLabel = entry.asKeyString(),
                    rangeStartSurah = range?.first?.surah?.toUShort(),
                    rangeStartAyah = range?.first?.ayah?.toUShort(),
                    rangeEndSurah = range?.second?.surah?.toUShort(),
                    rangeEndAyah = range?.second?.ayah?.toUShort(),
                    verseRepeatCount = verseRepeat.toUInt(),
                    rangeRepeatCount = 1u,
                    versePlayCount = 1u,
                    rangePlayCount = 1u,
                    durationMs = 0uL,
                    positionMs = 0uL,
                    ignoredStartVerseKey = ignoredStart,
                ),
            )
        }
    }
    // @ai-end
}
