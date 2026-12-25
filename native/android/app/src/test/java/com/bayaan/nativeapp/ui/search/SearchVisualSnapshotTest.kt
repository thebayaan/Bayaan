package com.bayaan.nativeapp.ui.search

import android.app.Application
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextReplacement
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.reciters.LocalReciterSyncImageLoad
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot & Compose
 * behavioral verification suite for Android A5B Universal Search.
 *
 * Loads genuine staged `Manrope`, `IBMPlexSansArabic`, `surah_names.ttf`, `DigitalKhattFont.otf`,
 * and `UthmanicHafs1Ver18.ttf` fonts (ZERO Roboto fallback), live Rust `bayaan-i18n` `en`/`ar`
 * bundles, real Rust 14 themes, and live Rust `BayaanEngine` search + WAL `UserDb` recents.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SearchVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotFilePath(name: String): String =
        "build/outputs/roborazzi/$name"

    private fun stageReciterImagesIntoContext(context: Context, assetsDir: File) {
        ReciterPortraitAssets.clearCache()
        val src = File(assetsDir, "reciter-images")
        if (!src.isDirectory) return
        val dst = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
        src.listFiles()?.forEach { file ->
            if (file.isFile && file.length() > 0L) {
                val target = File(dst, file.name)
                if (!target.isFile || target.length() != file.length()) {
                    file.copyTo(target, overwrite = true)
                }
            }
        }
    }

    private fun withHydratedSearchHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (
            session: StagedRustSession,
            gateway: RustUniversalSearchGateway,
            i18n: BayaanLocalizationController,
            fontProvider: LocaleFontProvider,
        ) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            stageReciterImagesIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val gateway = RustUniversalSearchGateway(
                engine = session.nativeEngine.engine,
                ioDispatcher = Dispatchers.Unconfined,
            )
            block(session, gateway, i18n, fontProvider)
        }
    }

    @Composable
    private fun SearchSnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            LocalReciterSyncImageLoad provides true,
        ) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(
                    readingTheme = themeSpec,
                    language = language,
                    themeCatalog = catalog,
                ) {
                    content()
                }
            }
        }
    }

    private fun seedRustRecents(gateway: RustUniversalSearchGateway) = runBlocking {
        gateway.pushRecentItem(
            SearchRecentItem(
                kind = SearchRecentKind.SURAH,
                targetId = "18",
                positions = emptyList(),
                displayLabel = "Al-Kahf",
                timestampMs = 1_000L,
            ),
        )
        gateway.pushRecentItem(
            SearchRecentItem(
                kind = SearchRecentKind.RECITER,
                targetId = "3aed26b2-eb4a-4daf-be85-34284d37bc57",
                positions = emptyList(),
                displayLabel = "Mahmoud Khalil Al-Hussary",
                timestampMs = 2_000L,
            ),
        )
        gateway.pushRecentItem(
            SearchRecentItem(
                kind = SearchRecentKind.VERSE,
                targetId = "2:255",
                positions = listOf(1, 2),
                displayLabel = "Al-Baqarah 2:255",
                timestampMs = 3_000L,
            ),
        )
    }

    // ── 1. Explore Browse Mode (Phone Light, 2-Column Bento + 12 Rust System Playlists) ──

    @Test
    fun searchExplorePhoneLight() {
        withHydratedSearchHarness("snap_search_explore_light") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        debounceMs = 0L,
                        initialQuery = "",
                        initialSearchActive = false,
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithTag("search_explore_bento").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("explore_tile_all_reciters").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("explore_tile_all_surahs").fetchSemanticsNodes().size)
            assertTrue(
                "ReciteToSearchRow must be absent on default Android builds",
                composeRule.onAllNodesWithTag("search_recite_to_search_row").fetchSemanticsNodes().isEmpty(),
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("search_explore_phone_light.png"))
        }
    }

    // ── 2. Idle Search with Rust-Persisted Recents (Phone Light) ─────────────

    @Test
    fun searchIdleRecentsPhoneLight() {
        withHydratedSearchHarness("snap_search_idle_recents") { session, gateway, i18n, fontProvider ->
            seedRustRecents(gateway)
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()
            val appContext = ApplicationProvider.getApplicationContext<Context>()
            assertEquals(1, composeRule.onAllNodesWithTag("search_recent_section").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_recent_surah_18").fetchSemanticsNodes().size)
            assertEquals(
                1,
                composeRule
                    .onAllNodesWithTag("search_recent_reciter_3aed26b2-eb4a-4daf-be85-34284d37bc57")
                    .fetchSemanticsNodes()
                    .size,
            )
            assertEquals(1, composeRule.onAllNodesWithTag("search_recent_verse_2:255").fetchSemanticsNodes().size)
            assertTrue(
                "Legacy bayaan_recent_searches SharedPreferences must NEVER be created",
                !File(appContext.applicationInfo.dataDir, "shared_prefs/bayaan_recent_searches.xml").exists(),
            )
            assertTrue(
                "ReciteToSearchRow must emit 0 nodes when RECITATION_AVAILABLE == false",
                composeRule.onAllNodesWithTag("search_recite_to_search_row").fetchSemanticsNodes().isEmpty(),
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("search_idle_recents_phone_light.png"))
        }
    }

    // ── 3. Active Query Results (Phone Light, Offline Quran Postings + Catalog) ──

    @Test
    fun searchActiveResultsPhoneLight() {
        withHydratedSearchHarness("snap_search_results_light") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "الكهف",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithTag("search_results_list").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_surah_row_18").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_quran_section_header").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_verse_hit_18:9").fetchSemanticsNodes().size)
            composeRule.onRoot().captureRoboImage(snapshotFilePath("search_active_results_phone_light.png"))
        }
    }

    // ── 4. Active Query Results (Phone Dark) ─────────────────────────────────

    @Test
    fun searchActiveResultsPhoneDark() {
        withHydratedSearchHarness("snap_search_results_dark") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "الكهف",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithTag("search_results_list").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_surah_row_18").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_quran_section_header").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_verse_hit_18:9").fetchSemanticsNodes().size)
            composeRule.onRoot().captureRoboImage(snapshotFilePath("search_active_results_phone_dark.png"))
        }
    }

    // ── 5. Active Query Results (Arabic RTL, IBMPlexSansArabic + Arab Digits) ─

    @Test
    fun searchActiveResultsRtlArabic() {
        withHydratedSearchHarness(
            testName = "snap_search_results_rtl_ar",
            language = LanguageCode.AR,
        ) { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "الكهف",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithTag("search_results_list").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_surah_row_18").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_quran_section_header").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_verse_hit_18:9").fetchSemanticsNodes().size)
            composeRule.onRoot().captureRoboImage(snapshotFilePath("search_active_results_rtl_ar.png"))
        }
    }

    // ── 6. Tablet Search Results (1280x800dp Light, Scopes + 2-Column Top Card) ─

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun searchActiveResultsTabletLight() {
        withHydratedSearchHarness("snap_search_results_tablet") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "الرحمن",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithTag("tablet_search_results").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("tablet_search_scope_bar").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("tablet_search_scope_all").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("tablet_search_scope_ayahs").fetchSemanticsNodes().size)
            // M-03 & A5B-V11: Built-in default Play & More buttons always render on Tablet Surah TopResultCard
            assertEquals(1, composeRule.onAllNodesWithTag("tablet_top_result_play").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("tablet_top_result_more").fetchSemanticsNodes().size)
            composeRule.onRoot().captureRoboImage(snapshotFilePath("search_active_results_tablet_light.png"))
        }
    }

    // ── 7. Behavioral Parity Checks (Recitation Gate, No RFC-024 Bleed, Recents CRUD) ─

    @Test
    fun reciteToSearchRowGateRespectsAvailabilityAndZeroRfc024JumpUi() {
        withHydratedSearchHarness("behav_recite_and_rfc024") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        debounceMs = 0L,
                        initialQuery = "",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()
            val reciteNodes = composeRule.onAllNodesWithTag("search_recite_to_search_row").fetchSemanticsNodes()
            if (BuildConfig.ENABLE_ANDROID_RECITATION) {
                assertEquals(1, reciteNodes.size)
            } else {
                assertTrue("Default Android build MUST hide ReciteToSearchRow", reciteNodes.isEmpty())
            }
        }
    }

    @Test
    fun noResultsAndRfc024ReferenceQueryShowVerifiedI18nWithoutCommandJump() {
        withHydratedSearchHarness("behav_no_results") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "2:255",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()
            assertTrue(
                "Universal Search must NEVER emit RFC-024 Jump UI for '2:255'",
                composeRule.onAllNodesWithText("Jump to", substring = true).fetchSemanticsNodes().isEmpty(),
            )
            assertEquals(1, composeRule.onAllNodesWithTag("search_no_results").fetchSemanticsNodes().size)
            assertEquals(
                "No results state must render verified common:status.noResults string",
                1,
                composeRule.onAllNodesWithText("No results found").fetchSemanticsNodes().size,
            )
        }
    }

    @Test
    fun recentItemRemoveAndClearMutateRustUserDbCleanly() {
        withHydratedSearchHarness("behav_recents_ui_crud") { session, gateway, i18n, fontProvider ->
            seedRustRecents(gateway)
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()

            // A5B-V11: Idle recent rows match origin/develop SearchView.tsx (NO per-row X remove buttons)
            assertTrue(
                "Idle recent rows must not render unauthorized per-row remove buttons (A5B-V11)",
                composeRule.onAllNodesWithTag("search_recent_surah_remove_18").fetchSemanticsNodes().isEmpty(),
            )
            assertTrue(
                "Idle reciter recent row must not render per-row remove button (A5B-V11)",
                composeRule
                    .onAllNodesWithTag("search_recent_reciter_remove_3aed26b2-eb4a-4daf-be85-34284d37bc57")
                    .fetchSemanticsNodes()
                    .isEmpty(),
            )

            // Single-item Rust UserDb removal works cleanly via gateway
            runBlocking {
                assertTrue(gateway.removeRecentItem(SearchRecentKind.SURAH, "18"))
                val afterRemove = gateway.listRecentItems()
                assertEquals(2, afterRemove.size)
                assertTrue(afterRemove.none { it.kind == SearchRecentKind.SURAH && it.targetId == "18" })
            }

            // Clear all remaining recent items via section-level Clear button in UI
            composeRule.onNodeWithTag("search_clear_recents_button").performClick()
            composeRule.waitForIdle()
            runBlocking {
                assertTrue("Clear button must empty Rust UserDb recents", gateway.listRecentItems().isEmpty())
            }
            assertEquals(1, composeRule.onAllNodesWithTag("search_empty_recents_state").fetchSemanticsNodes().size)
        }
    }

    @Test
    fun liveTypingDebounceAndRapidKeystrokesConvergeOnFinalRustResults() {
        withHydratedSearchHarness("behav_live_typing_debounce") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 150L,
                        initialQuery = "",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()

            // Simulate rapid sequential keystrokes through the real SearchScreen input field (M-07)
            val input = composeRule.onNodeWithTag("search_input_field")
            input.performTextReplacement("ا")
            input.performTextReplacement("ال")
            input.performTextReplacement("الرح")
            input.performTextReplacement("الكهف")

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithTag("search_surah_row_18").fetchSemanticsNodes().isNotEmpty() &&
                    composeRule.onAllNodesWithTag("search_verse_hit_18:9").fetchSemanticsNodes().isNotEmpty()
            }
            assertEquals(1, composeRule.onAllNodesWithTag("search_surah_row_18").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("search_verse_hit_18:9").fetchSemanticsNodes().size)
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun tabletTopResultMoreButtonOpensBuiltInSurahOptionsSheetWithoutExternalCallbacks() {
        withHydratedSearchHarness("behav_tablet_top_result_options") { session, gateway, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SearchSnapshotShell(session, i18n, fontProvider, theme) {
                    SearchScreen(
                        repository = session.repository,
                        onOpenPage = {},
                        onOpenVerse = {},
                        onOpenSurah = {},
                        searchGateway = gateway,
                        recitationAvailable = false,
                        debounceMs = 0L,
                        initialQuery = "الرحمن",
                        initialSearchActive = true,
                    )
                }
            }
            composeRule.waitForIdle()

            assertEquals(1, composeRule.onAllNodesWithTag("tablet_top_result_play").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("tablet_top_result_more").fetchSemanticsNodes().size)

            // M-03: Tapping More without external onSurahOptions callback opens built-in SurahOptionsModalSheet
            composeRule.onNodeWithTag("tablet_top_result_more").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText("Play Now").fetchSemanticsNodes().isNotEmpty()
            }
            assertTrue(composeRule.onAllNodesWithText("Play Now").fetchSemanticsNodes().isNotEmpty())
            assertTrue(composeRule.onAllNodesWithText("Share").fetchSemanticsNodes().isNotEmpty())
        }
    }
}
