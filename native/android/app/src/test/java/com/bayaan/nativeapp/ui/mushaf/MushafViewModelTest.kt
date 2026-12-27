package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Live host-JNI ViewModel tests for the 3-mode Android Mushaf Reader backed directly by
 * real `libbayaan_ffi.so` + `/cache/staged-assets/bayaan_data` via [StagedRustTestHarness].
 * Playing from the reader is in [MushafViewModelPlaybackTest].
 */
@OptIn(ExperimentalCoroutinesApi::class)
class MushafViewModelTest : MushafViewModelTestBase() { // @ai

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

                // A new install reads The Clear Quran; add Saheeh International as a second edition + inline WBW
                assertEquals(listOf("clear-quran"), verseRows.first().translations.map { it.editionId })
                viewModel.toggleTranslationEdition("saheeh")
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
}
