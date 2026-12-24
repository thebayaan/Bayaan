package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite
 * rendering real Rust-shaped Digital Khatt Mushaf pages, Dual-Page Tablet Spread, Reading List,
 * Settings Sheet, Quick Jump Overlay, and VerseActionsSheet (Actions Hub + Word Study) using
 * genuine staged databases, locales, 14 Rust themes, and Arabic calligraphy fonts.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class MushafVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createComposeRule()

    private fun snapshotFilePath(name: String): String =
        "build/outputs/roborazzi/$name"

    private fun withHydratedSnapshotHarness(
        testName: String,
        block: (session: StagedRustSession, i18n: BayaanLocalizationController, fontProvider: LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            block(session, i18n, fontProvider)
        }
    }

    private fun buildPageRenderData(
        session: StagedRustSession,
        pageNumber: Int,
        viewportWidthDp: Float,
        viewportHeightDp: Float,
        darkMode: Boolean,
        tajweedEnabled: Boolean = true,
    ): MushafPageRenderData = runBlocking {
        val repo = session.repository
        val shaped = repo.shapeMushafPageForRenderer(
            renderer = MushafRenderer.DK_V2,
            rewayah = RewayahId.HAFS,
            pageNumber = pageNumber,
            viewportWidth = viewportWidthDp,
            viewportHeight = viewportHeightDp,
            darkMode = darkMode,
            tajweedEnabled = tajweedEnabled,
        )?.page
        val decorations = repo.getPageDecorations(
            script = MushafScript.MADANI_1421,
            rewayah = RewayahId.HAFS,
            pageNumber = pageNumber,
            numbering = NumberingSystem.LATN,
        )
        val basmala = repo.getRewayahBasmalaText(RewayahId.HAFS, null)
        MushafPageRenderData(
            pageNumber = pageNumber,
            shapedPage = shaped,
            decorations = decorations,
            basmalaText = basmala,
        )
    }

    private fun buildVerseByVerseEntries(
        session: StagedRustSession,
        pageNumber: Int,
        darkMode: Boolean,
    ): List<VerseByVerseDisplayEntry> = runBlocking {
        val repo = session.repository
        val projection = repo.getVerseByVersePage(
            script = MushafScript.MADANI_1421,
            rewayah = RewayahId.HAFS,
            pageNumber = pageNumber,
            darkMode = darkMode,
            tajweedEnabled = true,
            numbering = NumberingSystem.LATN,
        )
        projection?.entries.orEmpty().map { entry ->
            when (entry) {
                is FfiReadingEntry.SurahHeader -> VerseByVerseDisplayEntry.SurahHeader(
                    banner = entry.banner,
                    basmala = entry.basmala,
                )
                is FfiReadingEntry.Verse -> {
                    val vk = entry.verse.verseKey.toAppModel()
                    val tr = runCatching { repo.getVerseTranslation(vk, "saheeh") }.getOrNull()
                    val wbw = runCatching { repo.wbwForVerse(vk, LanguageCode.EN) }.getOrDefault(emptyList())
                    VerseByVerseDisplayEntry.VerseRow(
                        readingVerse = entry.verse,
                        verseKey = vk,
                        translations = listOfNotNull(tr),
                        wbwWords = wbw,
                    )
                }
            }
        }
    }

    @Composable
    private fun SnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
            BayaanTheme(
                readingTheme = themeSpec,
                themeCatalog = catalog,
            ) {
                content()
            }
        }
    }

    // ── 1. Classic Mushaf Light (Cream) with Chrome Visible ──────────────────

    @Test
    fun mushafDkV2LightPhoneWithChrome() {
        withHydratedSnapshotHarness("snap_light") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val pageData = buildPageRenderData(session, pageNumber = 1, viewportWidthDp = 375f, viewportHeightDp = 675f, darkMode = false)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    Box(modifier = Modifier.fillMaxSize().background(theme.pageBg)) {
                        MushafPageFrame(
                            pageNumber = 1,
                            pageData = pageData,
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
                            searchHighlightedWordPosition = null,
                            highlightsByVerse = emptyMap(),
                            bookmarkedVerses = setOf(VerseKey(1, 5)),
                            arabicTextWeight = MushafTextWeight.NORMAL,
                            onViewportMeasured = { _, _ -> },
                            onToggleImmersive = {},
                            onLongPressDk = {},
                            onLongPressQcf = { _, _, _ -> },
                            onLongPressNotReady = {},
                            modifier = Modifier.fillMaxSize(),
                        )
                        MushafTopChromeBar(
                            visible = true,
                            pageNumber = 1,
                            decorations = pageData.decorations,
                            rewayah = RewayahId.HAFS,
                            themeSpec = theme,
                            onNavigateBack = {},
                            onOpenQuickJump = {},
                            onOpenSettings = {},
                            modifier = Modifier.align(Alignment.TopCenter).fillMaxWidth(),
                        )
                        MushafBottomChromeBar(
                            visible = true,
                            activeSurahName = pageData.decorations?.primarySurahNameEn.orEmpty(),
                            activePlayingVerse = null,
                            isAudioPlaying = false,
                            isAudioActive = false,
                            themeSpec = theme,
                            onOpenSearch = {},
                            onTogglePlayPause = {},
                            onSkipPrevious = {},
                            onSkipNext = {},
                            onOpenAudioOptions = {},
                            onStopAudio = {},
                            modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth(),
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("mushaf_dk_v2_light_phone.png"))
        }
    }

    // ── 2. Classic Mushaf Dark (Navy) with Chrome Visible (Full 15-Line Page 42) ──

    @Test
    fun mushafDkV2DarkPhoneWithChrome() {
        withHydratedSnapshotHarness("snap_dark") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            val pageData = buildPageRenderData(session, pageNumber = 42, viewportWidthDp = 375f, viewportHeightDp = 675f, darkMode = true)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    Box(modifier = Modifier.fillMaxSize().background(theme.pageBg)) {
                        MushafPageFrame(
                            pageNumber = 42,
                            pageData = pageData,
                            repository = session.repository,
                            renderer = MushafRenderer.DK_V2,
                            rewayah = RewayahId.HAFS,
                            pageDesign = MushafPageDesign.BOOK,
                            themeSpec = theme,
                            tajweedEnabled = true,
                            showRewayahDiffs = false,
                            allahNameHighlightEnabled = false,
                            allahNameColor = null,
                            activePlayingVerses = setOf(VerseKey(2, 255)), // @ai
                            selectedVerseKeys = emptySet(),
                            searchHighlightedVerse = null,
                            searchHighlightedWordPosition = null,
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
                        MushafTopChromeBar(
                            visible = true,
                            pageNumber = 42,
                            decorations = pageData.decorations,
                            rewayah = RewayahId.HAFS,
                            themeSpec = theme,
                            onNavigateBack = {},
                            onOpenQuickJump = {},
                            onOpenSettings = {},
                            modifier = Modifier.align(Alignment.TopCenter).fillMaxWidth(),
                        )
                        MushafBottomChromeBar(
                            visible = true,
                            activeSurahName = pageData.decorations?.primarySurahNameEn.orEmpty(),
                            activePlayingVerse = VerseKey(2, 255),
                            isAudioPlaying = true,
                            isAudioActive = true,
                            themeSpec = theme,
                            onOpenSearch = {},
                            onTogglePlayPause = {},
                            onSkipPrevious = {},
                            onSkipNext = {},
                            onOpenAudioOptions = {},
                            onStopAudio = {},
                            modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth(),
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("mushaf_dk_v2_dark_phone.png"))
        }
    }

    // ── 3. Classic Mushaf Sepia (Parchment) Immersive Mode (Chrome Hidden) ───

    @Test
    fun mushafSepiaPhoneImmersive() {
        withHydratedSnapshotHarness("snap_sepia") { session, i18n, fontProvider ->
            val catalog = session.repository.getReadingThemeCatalog()
            val sepiaTheme = catalog.byId("parchment") ?: catalog.defaultLight
            val pageData = buildPageRenderData(session, pageNumber = 42, viewportWidthDp = 375f, viewportHeightDp = 675f, darkMode = false)
            val highlights = mapOf(
                VerseKey(2, 255) to VerseHighlight(
                    id = "hl_2_255",
                    verseKey = VerseKey(2, 255),
                    wordFrom = null,
                    wordTo = null,
                    colorHex = "#FFF3B0",
                    createdAtMs = 1L,
                    updatedAtMs = 1L,
                ),
            )

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, sepiaTheme) {
                    MushafPageFrame(
                        pageNumber = 42,
                        pageData = pageData,
                        repository = session.repository,
                        renderer = MushafRenderer.DK_V2,
                        rewayah = RewayahId.HAFS,
                        pageDesign = MushafPageDesign.BOOK,
                        themeSpec = sepiaTheme,
                        tajweedEnabled = true,
                        showRewayahDiffs = false,
                        allahNameHighlightEnabled = false,
                        allahNameColor = null,
                        activePlayingVerses = emptySet(), // @ai
                        selectedVerseKeys = emptySet(),
                        searchHighlightedVerse = null,
                        searchHighlightedWordPosition = null,
                        highlightsByVerse = highlights,
                        bookmarkedVerses = setOf(VerseKey(2, 256)),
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
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("mushaf_sepia_phone.png"))
        }
    }

    // ── 4. Tablet 2-Page Facing RTL Spread (Pages 2 & 1) ─────────────────────

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun mushafSpreadTablet() {
        withHydratedSnapshotHarness("snap_tablet") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val page1 = buildPageRenderData(session, pageNumber = 1, viewportWidthDp = 570f, viewportHeightDp = 690f, darkMode = false)
            val page2 = buildPageRenderData(session, pageNumber = 2, viewportWidthDp = 570f, viewportHeightDp = 690f, darkMode = false)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    MushafSpreadView(
                        currentPage = 1,
                        pageDataMap = mapOf(1 to page1, 2 to page2),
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
                        searchHighlightedWordPosition = null,
                        highlightsByVerse = emptyMap(),
                        bookmarkedVerses = setOf(VerseKey(1, 1)),
                        arabicTextWeight = MushafTextWeight.NORMAL,
                        onViewportMeasured = { _, _ -> },
                        onSpreadSettled = {},
                        onToggleImmersive = {},
                        onLongPressDk = { _, _ -> },
                        onLongPressQcf = { _, _, _, _ -> },
                        onLongPressNotReady = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("mushaf_spread_tablet.png"))
        }
    }

    // ── 5. Verse-by-Verse Reading List (Light & Dark) ────────────────────────

    @Test
    fun mushafReadingListLightPhone() {
        withHydratedSnapshotHarness("snap_list_light") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val entries = buildVerseByVerseEntries(session, pageNumber = 1, darkMode = false)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    VerseByVerseScreen(
                        pageNumber = 1,
                        rewayah = RewayahId.HAFS,
                        entries = entries,
                        isLoading = false,
                        themeSpec = theme,
                        tajweedEnabled = true,
                        allahNameColor = null,
                        fontScale = 1.0f,
                        translationFontScale = 1.0f,
                        arabicTextWeight = MushafTextWeight.NORMAL,
                        showTranslations = true,
                        wbwInlineEnabled = true,
                        wbwShowTranslation = true,
                        wbwShowTransliteration = true,
                        activePlayingVerse = VerseKey(1, 2),
                        bookmarkedVerses = setOf(VerseKey(1, 1)),
                        notedVerses = setOf(VerseKey(1, 2)),
                        highlightsByVerse = emptyMap(),
                        selectedVerseKeys = emptySet(),
                        searchHighlightedVerse = null,
                        contentPadding = PaddingValues(top = 12.dp, bottom = 12.dp),
                        onWordTap = { _, _, _ -> },
                        onOpenVerseActions = {},
                        onNavigatePage = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("mushaf_reading_list_phone.png"))
        }
    }

    @Test
    fun mushafReadingListDarkPhone() {
        withHydratedSnapshotHarness("snap_list_dark") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            val entries = buildVerseByVerseEntries(session, pageNumber = 1, darkMode = true)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    VerseByVerseScreen(
                        pageNumber = 1,
                        rewayah = RewayahId.HAFS,
                        entries = entries,
                        isLoading = false,
                        themeSpec = theme,
                        tajweedEnabled = true,
                        allahNameColor = null,
                        fontScale = 1.0f,
                        translationFontScale = 1.0f,
                        arabicTextWeight = MushafTextWeight.NORMAL,
                        showTranslations = true,
                        wbwInlineEnabled = false,
                        wbwShowTranslation = true,
                        wbwShowTransliteration = true,
                        activePlayingVerse = null,
                        bookmarkedVerses = setOf(VerseKey(1, 1)),
                        notedVerses = emptySet(),
                        highlightsByVerse = emptyMap(),
                        selectedVerseKeys = emptySet(),
                        searchHighlightedVerse = null,
                        contentPadding = PaddingValues(top = 12.dp, bottom = 12.dp),
                        onWordTap = { _, _, _ -> },
                        onOpenVerseActions = {},
                        onNavigatePage = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("mushaf_reading_list_dark_phone.png"))
        }
    }

    // ── 6. Mushaf Settings Sheet ─────────────────────────────────────────────

    @Test
    fun mushafSettingsSheetPhone() {
        withHydratedSnapshotHarness("snap_settings") { session, i18n, fontProvider ->
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = catalog.defaultLight
            val allahOpts = session.repository.getAllahNameHighlightOptions()
            val rewayat = runBlocking { session.repository.getAllRewayahMeta() }
            val uiState = MushafUiState(
                currentPage = 42,
                renderer = MushafRenderer.DK_V2,
                rewayah = RewayahId.HAFS,
                themeCatalog = catalog,
                appearanceMode = AppearanceMode.LIGHT,
                activeReadingThemeId = theme.id,
                tajweedEnabled = true,
                allahNameHighlightColorKey = "gold",
                allahNameHighlightOptions = allahOpts,
                rewayahMetaList = rewayat,
            )

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    MushafSettingsSheet(
                        uiState = uiState,
                        isTablet = false,
                        onSelectReadingMode = {},
                        onSelectScrollMode = {},
                        onSelectPageDesign = {},
                        onSelectRenderer = {},
                        onSelectRewayah = {},
                        onSelectReadingTheme = {},
                        onSelectAppearanceMode = {},
                        onSetTajweedEnabled = {},
                        onSetShowRewayahDiffs = {},
                        onSetShowThemes = {},
                        onSelectAllahNameColor = {},
                        onSelectTextWeight = {},
                        onSetFontScale = {},
                        onSetTranslationFontScale = {},
                        onSetShowTranslationsInVerseMode = {},
                        onSetWbwInlineEnabled = {},
                        onSetWbwShowTranslation = {},
                        onSetWbwShowTransliteration = {},
                        onToggleTranslationEdition = {},
                        onDismiss = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(1_000L)
            composeRule.waitForIdle()
            composeRule.onNode(isDialog()).captureRoboImage(snapshotFilePath("mushaf_settings_sheet_phone.png"))
        }
    }

    // ── 7. Mushaf Quick Jump & Search Overlay ────────────────────────────────

    @Test
    fun mushafQuickJumpSheetPhone() {
        withHydratedSnapshotHarness("snap_quick_jump") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val bookmarks = listOf(
                Bookmark("bm_1_1", VerseKey(1, 1), 1, null, null, 100L, 100L),
                Bookmark("bm_2_255", VerseKey(2, 255), 42, null, null, 200L, 200L),
            )

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    QuickJumpSheet(
                        currentPage = 42,
                        script = MushafScript.MADANI_1421,
                        bookmarks = bookmarks,
                        repository = session.repository,
                        themeSpec = theme,
                        isTablet = false,
                        onJumpToPage = {},
                        onJumpToSurah = {},
                        onJumpToVerse = {},
                        onJumpToJuz = {},
                        onDismiss = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("mushaf_quick_jump_sheet_phone.png"))
        }
    }

    // ── 8. VerseActionsSheet Actions Hub (4 Grouped Vertical Cards) ──────────

    @Test
    fun verseActionsSheetHubPhone() {
        withHydratedSnapshotHarness("snap_verse_hub") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    VerseActionsSheet(
                        verseKey = VerseKey(2, 255),
                        pageNumber = 42,
                        isBookmarked = false,
                        activeHighlight = null,
                        repository = session.repository,
                        onPlayVerse = {},
                        onJumpToVerse = {},
                        onDismiss = {},
                        readingTheme = theme,
                        selectedTranslationIds = listOf("saheeh"),
                        tajweedEnabled = true,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(1_000L)
            composeRule.waitForIdle()
            composeRule.onNode(isDialog()).captureRoboImage(snapshotFilePath("verse_actions_sheet_hub_phone.png"))
        }
    }

    // ── 9. VerseActionsSheet Word Study Sub-Screen ───────────────────────────

    @Test
    fun verseActionsStudyWbwPhone() {
        withHydratedSnapshotHarness("snap_verse_wbw") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    VerseActionsSheet(
                        verseKey = VerseKey(1, 1),
                        pageNumber = 1,
                        isBookmarked = false,
                        activeHighlight = null,
                        repository = session.repository,
                        onPlayVerse = {},
                        onJumpToVerse = {},
                        onDismiss = {},
                        initialWordPosition = 1,
                        initialScreen = VerseSheetScreen.WORD_STUDY,
                        wordStudyOnly = false,
                        readingTheme = theme,
                        selectedTranslationIds = listOf("saheeh"),
                        tajweedEnabled = true,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(1_000L)
            composeRule.waitForIdle()
            composeRule.onNode(isDialog()).captureRoboImage(snapshotFilePath("verse_actions_study_wbw_phone.png"))
        }
    }
}
