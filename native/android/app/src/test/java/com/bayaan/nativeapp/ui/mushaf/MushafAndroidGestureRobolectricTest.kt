package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.content.Context
import android.content.pm.ActivityInfo
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.assertIsNamed
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

/**
 * Robolectric 4.16.1 Compose gesture & hardware-Back tests verifying exact `origin/develop`
 * Android Mushaf interaction semantics:
 * - Single tap -> `toggleImmersive()`
 * - 400 ms `LongPress` (`maxDistance = 20dp`) -> single-unit Rust selection -> `VerseActionsSheet` Hub
 * - Movement > 20dp during hold cancels cleanly (pager-safe)
 * - `reader:verseUnits.preparing` toast on unready long-press
 * - Fatiha unnumbered Basmala (`1:0`) silent no-op on non-Hafs (Warsh)
 * - Hafs-only IndoPak gating
 * - Android hardware Back-button stepping (`sub-screen -> Actions Hub -> dismiss`)
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class MushafAndroidGestureRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    @Test
    fun mushafAndroidGesturesDistinguishesSingleTap400msLongPressAndDragSlop() {
        var singleTapCount = 0
        val longPressPoints = mutableListOf<Offset>()

        composeRule.setContent {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("mushaf_gesture_surface")
                    .mushafAndroidGestures(
                        gestureKey = "test_page_1",
                        onSingleTap = { singleTapCount += 1 },
                        onLongPressAt = { offset -> longPressPoints += offset },
                    ),
            )
        }

        // 1. Short single tap (< 400ms) -> toggles immersive chrome, zero long-press
        composeRule.onNodeWithTag("mushaf_gesture_surface").performTouchInput {
            down(center)
            advanceEventTime(90L)
            up()
        }
        composeRule.waitForIdle()
        assertEquals("Single tap must invoke onSingleTap", 1, singleTapCount)
        assertTrue("Single tap must NOT invoke onLongPressAt", longPressPoints.isEmpty())

        // 2. 400ms LongPress within 20dp movement slop -> invokes onLongPressAt, NOT onSingleTap
        composeRule.onNodeWithTag("mushaf_gesture_surface").performTouchInput {
            down(center)
            advanceEventTime(430L)
            up()
        }
        composeRule.waitForIdle()
        assertEquals("Long-press must NOT fire onSingleTap", 1, singleTapCount)
        assertEquals("400ms hold must fire onLongPressAt once", 1, longPressPoints.size)

        // 3. Moving finger > 20dp during hold cancels BOTH single-tap and long-press (pager-safe)
        composeRule.onNodeWithTag("mushaf_gesture_surface").performTouchInput {
            down(center)
            advanceEventTime(120L)
            moveBy(Offset(x = 180f, y = 0f)) // > 20dp at xxhdpi (60px)
            advanceEventTime(450L)
            up()
        }
        composeRule.waitForIdle()
        assertEquals("Pager drag must NOT fire onSingleTap", 1, singleTapCount)
        assertEquals("Pager drag > 20dp must NOT fire onLongPressAt", 1, longPressPoints.size)
    }

    @Test
    fun mushafLongPressSelectionPreparingToastFatihaBasmalaNoOpAndIndoPakGatingWorkInLiveUi() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("robo_mushaf"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val viewModel = MushafViewModel(
                initialPage = 1,
                initialHighlightedVerse = null,
                repository = session.repository,
                playerBridge = InMemoryPlayerBridge(),
            )
            val catalog = session.repository.getReadingThemeCatalog()

            // Wait for initial page 1 shaping
            composeRule.waitUntil(timeoutMillis = 5_000L) {
                viewModel.uiState.value.pageDataMap[1]?.shapedPage != null
            }

            // 1. Single tap -> toggleChrome (immersive mode)
            assertTrue(viewModel.uiState.value.isChromeVisible)
            viewModel.toggleChrome()
            assertFalse(viewModel.uiState.value.isChromeVisible)
            viewModel.toggleChrome()
            assertTrue(viewModel.uiState.value.isChromeVisible)

            // 2. Unready long-press emits reader:verseUnits.preparing toast
            viewModel.onLongPressNotReady()
            assertEquals("reader:verseUnits.preparing", viewModel.uiState.value.toast?.i18nKey)
            viewModel.dismissToast()

            // 3. Valid Hafs 400ms long-press hit selects single verse unit via Rust and opens Actions Hub
            val page1 = runBlocking {
                session.repository.getMushafPage(1, MushafScript.MADANI_1421, RewayahId.HAFS)
            }
            val firstWord = page1.lines.flatMap { it.words }.first()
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
            composeRule.waitUntil(timeoutMillis = 5_000L) {
                viewModel.uiState.value.selectedVerse != null
            }
            assertEquals(VerseKey(1, 1), viewModel.uiState.value.selectedVerse)
            assertNull(viewModel.uiState.value.selectedWordPosition)

            // Mount VerseActionsSheet for that selection & confirm Actions Hub grouped cards display
            var sheetDismissed = false
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(
                        readingTheme = catalog.defaultLight,
                        themeCatalog = catalog,
                    ) {
                        var showSheet by remember { mutableStateOf(true) }
                        if (showSheet) {
                            VerseActionsSheet(
                                verseKey = VerseKey(1, 1),
                                pageNumber = 1,
                                isBookmarked = false,
                                activeHighlight = null,
                                repository = session.repository,
                                onPlayVerse = {},
                                onJumpToVerse = {},
                                onDismiss = {
                                    showSheet = false
                                    sheetDismissed = true
                                },
                                readingTheme = catalog.defaultLight,
                                selectedTranslationIds = listOf("saheeh"),
                            )
                        }
                    }
                }
            }
            // Flush Dialog window attachment and complete M3 ModalBottomSheet slide-in animation
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(1_000L)
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Play from Here", useUnmergedTree = true)
                .performScrollTo()
                .assertIsDisplayed()
            composeRule.onNodeWithText("Translation", useUnmergedTree = true)
                .performScrollTo()
                .assertIsDisplayed()
            composeRule.onNodeWithText("Tafseer", useUnmergedTree = true)
                .performScrollTo()
                .assertIsDisplayed()

            // 4. Drill into Translation sub-screen, then press Android Back -> returns to Hub (NOT dismissed)
            composeRule.onNodeWithText("Translation", useUnmergedTree = true)
                .performScrollTo()
                .performClick()
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            assertFalse("Drilling into sub-screen must keep sheet open", sheetDismissed)

            composeRule.runOnUiThread {
                val activeDialog = ShadowDialog.getLatestDialog() as? ComponentDialog
                if (activeDialog != null && activeDialog.isShowing) {
                    activeDialog.onBackPressedDispatcher.onBackPressed()
                } else {
                    composeRule.activity.onBackPressedDispatcher.onBackPressed()
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            assertFalse("First Back from sub-screen must step back to Hub, not dismiss sheet", sheetDismissed)
            composeRule.onNodeWithText("Tafseer", useUnmergedTree = true)
                .performScrollTo()
                .assertIsDisplayed()

            // 5. Press Android Back on Actions Hub -> dismisses sheet cleanly
            composeRule.runOnUiThread {
                val activeDialog = ShadowDialog.getLatestDialog() as? ComponentDialog
                if (activeDialog != null && activeDialog.isShowing) {
                    activeDialog.onBackPressedDispatcher.onBackPressed()
                } else {
                    composeRule.activity.onBackPressedDispatcher.onBackPressed()
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            assertTrue("Second Back from Actions Hub must dismiss sheet", sheetDismissed)

            // 6. Fatiha unnumbered Basmala (1:0) silent no-op on Warsh + Hafs-only IndoPak gating
            viewModel.dismissVerseSelection()
            viewModel.setRewayah(RewayahId.WARSH)
            composeRule.waitUntil(timeoutMillis = 5_000L) {
                viewModel.uiState.value.rewayah == RewayahId.WARSH
            }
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
            composeRule.waitForIdle()
            assertNull(viewModel.uiState.value.selectedVerse)
            assertNull(viewModel.uiState.value.toast)

            // Attempt IndoPak under Warsh -> gated with Hafs-only notice toast
            viewModel.setRenderer(MushafRenderer.DK_INDOPAK)
            composeRule.waitUntil(timeoutMillis = 5_000L) {
                viewModel.uiState.value.toast?.i18nKey == "settings:mushafSettings.indopakHafsOnly"
            }
            assertEquals(MushafRenderer.DK_V1, viewModel.uiState.value.renderer)
            assertNotNull(viewModel.uiState.value.toast)
        }
    }

    @Test
    fun readingListWordTapStepsBackToHubPhoneRestoresPortraitSearchTwoStepBackAndArabicTransportStaysLtr() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("robo_repair_contracts"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val catalog = session.repository.getReadingThemeCatalog()
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )

            // 1. MAJOR-2: Reading List word tap opens WORD_STUDY with wordStudyOnly=false -> 1st Back -> Hub, 2nd Back -> dismiss
            var hubDismissed = false
            var showWordSheet by mutableStateOf(true)
            var showSearchOverlay by mutableStateOf(false)
            var searchDismissed = false
            var showMushafHost by mutableStateOf(false)
            var showArabicBar by mutableStateOf(false)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(
                        readingTheme = catalog.defaultLight,
                        language = if (showArabicBar) LanguageCode.AR else LanguageCode.EN,
                        themeCatalog = catalog,
                    ) {
                        if (showWordSheet) {
                            VerseActionsSheet(
                                verseKey = VerseKey(1, 1),
                                pageNumber = 1,
                                isBookmarked = false,
                                activeHighlight = null,
                                repository = session.repository,
                                onPlayVerse = {},
                                onJumpToVerse = {},
                                onDismiss = {
                                    showWordSheet = false
                                    hubDismissed = true
                                },
                                initialWordPosition = 1,
                                initialScreen = VerseSheetScreen.WORD_STUDY,
                                wordStudyOnly = false,
                                readingTheme = catalog.defaultLight,
                                selectedTranslationIds = listOf("saheeh"),
                            )
                        }
                        if (showSearchOverlay) {
                            MushafSearchView(
                                currentPage = 1,
                                script = MushafScript.MADANI_1421,
                                bookmarks = emptyList(),
                                repository = session.repository,
                                themeSpec = catalog.defaultLight,
                                isTablet = false,
                                onJumpToPage = {},
                                onJumpToSurah = {},
                                onJumpToVerse = {},
                                onJumpToJuz = {},
                                onDismiss = {
                                    showSearchOverlay = false
                                    searchDismissed = true
                                },
                            )
                        }
                        if (showMushafHost) {
                            MushafScreen(
                                initialPage = 1,
                                initialHighlightedVerse = null,
                                repository = session.repository,
                                playerBridge = InMemoryPlayerBridge(),
                                onNavigateBack = { showMushafHost = false },
                            )
                        }
                        if (showArabicBar) {
                            MushafBottomChromeBar(
                                visible = true,
                                activeSurahName = "الفاتحة",
                                activePlayingVerse = VerseKey(1, 1),
                                isAudioPlaying = true,
                                isAudioActive = true,
                                themeSpec = catalog.defaultLight,
                                onOpenSearch = {},
                                onTogglePlayPause = {},
                                onSkipPrevious = {},
                                onSkipNext = {},
                                onOpenAudioOptions = {},
                                onStopAudio = {},
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(1_000L)
            composeRule.waitForIdle()

            // First Back steps WORD_STUDY -> MENU (Hub)
            composeRule.runOnUiThread {
                val dlg = ShadowDialog.getLatestDialog() as? ComponentDialog
                if (dlg != null && dlg.isShowing) {
                    dlg.onBackPressedDispatcher.onBackPressed()
                } else {
                    composeRule.activity.onBackPressedDispatcher.onBackPressed()
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            assertFalse("First Back from Word Study (wordStudyOnly=false) must step to Hub", hubDismissed)
            composeRule.onNodeWithText("Play from Here", useUnmergedTree = true)
                .performScrollTo()
                .assertIsDisplayed()

            // Second Back dismisses sheet cleanly
            composeRule.runOnUiThread {
                val dlg = ShadowDialog.getLatestDialog() as? ComponentDialog
                if (dlg != null && dlg.isShowing) {
                    dlg.onBackPressedDispatcher.onBackPressed()
                } else {
                    composeRule.activity.onBackPressedDispatcher.onBackPressed()
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            assertTrue("Second Back from Hub must dismiss sheet", hubDismissed)

            // 2. MAJOR-7: MushafSearchView two-step Back (clears active search first, dismisses on 2nd Back)
            showSearchOverlay = true
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_search_input").assertIsNamed().performClick()
            composeRule.onNodeWithTag("mushaf_search_input").performTextInput("2:255")
            composeRule.waitForIdle()

            composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertFalse("First Back must exit active search, not dismiss Quick Jump", searchDismissed)

            composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertTrue("Second Back in browse mode must dismiss Quick Jump", searchDismissed)

            // 3. MAJOR-6: Phone MushafScreen restores SCREEN_ORIENTATION_PORTRAIT on dispose
            showMushafHost = true
            composeRule.waitForIdle()
            showMushafHost = false
            composeRule.waitForIdle()
            assertEquals(
                "Phone MushafScreen onDispose must restore SCREEN_ORIENTATION_PORTRAIT",
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT,
                composeRule.activity.requestedOrientation,
            )

            // 4. MAJOR-8 / V-05: Active audio transport stays visually LTR even under Arabic RTL locale
            i18n.setLanguage(LanguageCode.AR)
            showArabicBar = true
            composeRule.waitForIdle()
            val prevBounds = composeRule.onNodeWithTag("mushaf_transport_prev").getUnclippedBoundsInRoot()
            val playBounds = composeRule.onNodeWithTag("mushaf_transport_play_pause").getUnclippedBoundsInRoot()
            val nextBounds = composeRule.onNodeWithTag("mushaf_transport_next").getUnclippedBoundsInRoot()
            assertTrue(
                "Expected physical-LTR transport prev < play < next in Arabic RTL, got $prevBounds, $playBounds, $nextBounds",
                prevBounds.left < playBounds.left && playBounds.left < nextBounds.left,
            )
        }
    }

    // @ai-start
    @Test
    fun theVerticalListGoesBackIntoTheEndOfThePageBefore() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("list_back"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            runBlocking {
                session.repository.updateAppSettings(
                    appSettingsPatch().copy(viewMode = "list", scrollDirection = "vertical"),
                )
            }
            val catalog = session.repository.getReadingThemeCatalog()
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        MushafScreen(
                            initialPage = 4,
                            initialHighlightedVerse = null,
                            repository = session.repository,
                            playerBridge = InMemoryPlayerBridge(),
                            onNavigateBack = {},
                        )
                    }
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithTag("reading_list_row_2:17").fetchSemanticsNodes().isNotEmpty()
            }

            // Slowly, so that the list does not run on when the finger leaves it.
            composeRule.onRoot().performTouchInput {
                swipeDown(startY = height * 0.4f, endY = height * 0.6f, durationMillis = 2_000)
            }
            composeRule.waitForIdle()

            // Page 3 ends with 2:16, right above the first verse of page 4.
            val last = composeRule.onNodeWithTag("reading_list_row_2:16").assertIsDisplayed().fetchSemanticsNode()
            val first = composeRule.onNodeWithTag("reading_list_row_2:17").assertIsDisplayed().fetchSemanticsNode()
            assertTrue(last.boundsInRoot.top < first.boundsInRoot.top)
        }
    }
    // @ai-end

    @Test
    fun arabicRtlBookModeUsesPhysicalOuterEdgesAndSearchHistoryPersistsUnderMushafScope() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("r2_rtl_and_history"),
            ioDispatcher = Dispatchers.IO,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = catalog.defaultLight
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.AR,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val vmStore = ViewModelStore()
            val viewModel = ViewModelProvider(
                vmStore,
                MushafViewModel.factory(
                    initialPage = 1,
                    initialHighlightedVerse = null,
                    repository = session.repository,
                    playerBridge = InMemoryPlayerBridge(),
                ),
            )[MushafViewModel::class.java]

            try {
                var activeBookPage by mutableStateOf(1)
                var showSearch by mutableStateOf(false)
                var jumpedVerse by mutableStateOf<VerseKey?>(null)

                composeRule.setContent {
                    BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                        BayaanTheme(readingTheme = theme, language = LanguageCode.AR, themeCatalog = catalog) {
                            if (showSearch) {
                                MushafSearchView(
                                    currentPage = 1,
                                    script = MushafScript.MADANI_1421,
                                    bookmarks = emptyList(),
                                    repository = session.repository,
                                    themeSpec = theme,
                                    isTablet = false,
                                    autoFocusSearch = true,
                                    onJumpToPage = { showSearch = false },
                                    onJumpToSurah = { showSearch = false },
                                    onJumpToVerse = { vk ->
                                        // Mirror production MushafScreen.kt:547-550: synchronously dismiss overlay on jump!
                                        showSearch = false
                                        jumpedVerse = vk
                                    },
                                    onJumpToJuz = { showSearch = false },
                                    onDismiss = { showSearch = false },
                                )
                            } else {
                                MushafPageFrame(
                                    pageNumber = activeBookPage,
                                    pageData = null,
                                    repository = session.repository,
                                    renderer = MushafRenderer.DK_V2,
                                    rewayah = RewayahId.HAFS,
                                    pageDesign = MushafPageDesign.BOOK,
                                    themeSpec = theme,
                                    tajweedEnabled = true,
                                    showRewayahDiffs = false,
                                    allahNameHighlightEnabled = false,
                                    allahNameColor = null,
                                    activePlayingVerses = emptySet(), // @ai
                                    selectedVerseKeys = emptySet(),
                                    searchHighlightedVerse = null,
                                    highlightsByVerse = emptyMap(),
                                    bookmarkedVerses = emptySet(),
                                    arabicTextWeight = MushafTextWeight.NORMAL,
                                    onViewportMeasured = { _, _ -> },
                                    onToggleImmersive = {},
                                    onLongPressDk = {},
                                    onLongPressQcf = { _, _, _ -> },
                                    onLongPressNotReady = {},
                                    modifier = Modifier.fillMaxSize(),
                                )
                            }
                        }
                    }
                }

                // R2-MAJOR-1: Under Arabic RTL (`LayoutDirection.Rtl`), Book page geometry MUST remain
                // strictly physical: odd Page 1 spine flush at physical left (0dp) & stepped outer edge at right (12dp).
                composeRule.waitForIdle()
                val rootBounds = composeRule.onRoot().getUnclippedBoundsInRoot()
                val oddBounds = composeRule.onNodeWithTag("mushaf_paper_sheet_1").getUnclippedBoundsInRoot()
                assertTrue(
                    "Arabic RTL odd Page 1 must keep spine flush at physical left (~0dp), got left=${oddBounds.left}",
                    oddBounds.left.value < 1.5f,
                )
                assertTrue(
                    "Arabic RTL odd Page 1 must reserve ~12dp stepped edge on physical right, got gap=${rootBounds.right - oddBounds.right}",
                    (rootBounds.right - oddBounds.right).value in 10.5f..13.5f,
                )

                // Even Page 2: stepped outer edge at physical left (12dp) & spine flush at physical right (0dp)
                activeBookPage = 2
                composeRule.waitForIdle()
                val evenBounds = composeRule.onNodeWithTag("mushaf_paper_sheet_2").getUnclippedBoundsInRoot()
                assertTrue(
                    "Arabic RTL even Page 2 must reserve ~12dp stepped edge on physical left, got left=${evenBounds.left}",
                    evenBounds.left.value in 10.5f..13.5f,
                )
                assertTrue(
                    "Arabic RTL even Page 2 must keep spine flush at physical right (~0dp), got gap=${rootBounds.right - evenBounds.right}",
                    (rootBounds.right - evenBounds.right).value < 1.5f,
                )

                // R3-MAJOR-1 (Path A — ViewModel-surviving scope): synchronously dismissing showSearch = false
                // on jump under real async Dispatchers.IO MUST still persist search history under scope="mushaf".
                showSearch = true
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("mushaf_search_input").performTextInput("2:255")
                composeRule.waitUntil(timeoutMillis = 3_000L) {
                    composeRule.onAllNodesWithTag("mushaf_search_smart_jump").fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithTag("mushaf_search_input").performImeAction()
                composeRule.waitForIdle()
                assertFalse("MushafSearchView must be dismissed synchronously on jump", showSearch)
                assertEquals(VerseKey(2, 255), jumpedVerse)

                // @ai-start
                // The search saves the place that was opened, not the text that was typed.
                fun openedVerses(count: Int): List<VerseKey?> = runBlocking {
                    withTimeout(3_000L) {
                        var history = decodeSearchHistory(session.repository.getPreference(MUSHAF_SEARCH_HISTORY_KEY))
                        while (history.size < count) {
                            delay(25L)
                            history = decodeSearchHistory(session.repository.getPreference(MUSHAF_SEARCH_HISTORY_KEY))
                        }
                        history.map { it.hafsAnchor?.verseKey }
                    }
                }
                assertEquals(listOf(VerseKey(2, 255)), openedVerses(1))
                // @ai-end

                // R3-MAJOR-1 (Path B — standalone MushafSearchView without ViewModel callback):
                // NonCancellable persistence completes even when onJumpToVerse synchronously sets showSearch = false.
                jumpedVerse = null
                showSearch = true
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("mushaf_search_input").performTextInput("1:5")
                composeRule.waitUntil(timeoutMillis = 3_000L) {
                    composeRule.onAllNodesWithTag("mushaf_search_smart_jump").fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithTag("mushaf_search_smart_jump").performClick()
                composeRule.waitUntil(timeoutMillis = 3_000L) {
                    !showSearch && jumpedVerse == VerseKey(1, 5)
                }
                composeRule.waitForIdle()
                assertFalse("Standalone MushafSearchView must be dismissed on jump", showSearch)
                assertEquals(VerseKey(1, 5), jumpedVerse)

                // @ai-start
                assertEquals(listOf(VerseKey(1, 5), VerseKey(2, 255)), openedVerses(2))
                // @ai-end
            } finally {
                vmStore.clear()
            }
        }
    }
}
