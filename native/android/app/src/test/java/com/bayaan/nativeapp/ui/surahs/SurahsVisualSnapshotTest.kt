package com.bayaan.nativeapp.ui.surahs

import android.app.Application
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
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
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite for the
 * Android Surahs tab using genuine staged `Manrope`, `IBMPlexSansArabic`, and `surah_names.ttf`
 * calligraphy fonts plus live Rust `BayaanEngine` catalog, Juz headers, and mesh palettes.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SurahsVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotPath(name: String): String = "build/outputs/roborazzi/$name"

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

    private fun withHydratedHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (StagedRustSession, BayaanLocalizationController, LocaleFontProvider) -> Unit,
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
            block(session, i18n, fontProvider)
        }
    }

    @Composable
    private fun SnapshotShell(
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

    @Test
    fun surahsListLightPhone() {
        withHydratedHarness("surahs_list_light") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("surahs_list_light.png"))
        }
    }

    @Test
    fun surahsCardGridLightPhone() {
        withHydratedHarness("surahs_card_light") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "card", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("surahs_card_light.png"))
        }
    }

    @Test
    fun surahsListDarkPhone() {
        withHydratedHarness("surahs_list_dark") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("dark-default") ?: catalog.defaultDark
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("surahs_list_dark.png"))
        }
    }

    @Test
    fun surahsListArabicRtlPhone() {
        withHydratedHarness("surahs_list_rtl_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec, language = LanguageCode.AR) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("الفاتحة", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("surahs_list_rtl_ar.png"))
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun surahsTabletLandscapeWithContinueListening() {
        withHydratedHarness("surahs_tablet_landscape") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            val firstReciter = engine.listRecitersSortedByName(false).first()
            engine.recordListeningHistory(
                entry = FfiListeningHistoryEntry(
                    id = "hist-18",
                    reciterId = firstReciter.id,
                    rewayatId = firstReciter.rewayat.firstOrNull()?.id,
                    surahNumber = 18u,
                    positionMs = 45_000uL,
                    durationMs = 300_000uL,
                    isUserUpload = false,
                    userRecitationId = null,
                    titleOverride = null,
                    artistOverride = firstReciter.name,
                    playCount = 1u,
                    updatedAtMs = 2_000L,
                ),
                incrementPlays = false,
            )
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("surahs_tablet_landscape.png"))
        }
    }

    // ── Behavioral Parity Tests (R2 Remediation) ──────────────────────────────

    @Test
    fun surahsControlsShowAllThreeSortPillsAndPersistSortAndViewModeToRustUserDb() {
        withHydratedHarness("surahs_behav_controls_persist") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            engine.setPreference("browseSortOption", "asc", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()

            // A5A-V01: No unauthorized "Surahs" top header above the hero card
            assertTrue(
                "SurahsScreen must not render an unauthorized 'Surahs' title header",
                composeRule.onAllNodesWithText("Surahs").fetchSemanticsNodes().isEmpty(),
            )
            // A5A-V04: All 3 explicit sort pills + view toggle must render simultaneously
            assertEquals(1, composeRule.onAllNodesWithTag("surah_sort_asc").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("surah_sort_desc").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("surah_sort_revelation").fetchSemanticsNodes().size)
            assertEquals(1, composeRule.onAllNodesWithTag("surah_controls_view_toggle").fetchSemanticsNodes().size)

            // Click Desc sort -> persists to Rust UserDb
            composeRule.onNodeWithTag("surah_sort_desc").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                engine.getPreference("browseSortOption") == "desc"
            }
            assertEquals("desc", engine.getPreference("browseSortOption"))

            // Click Revelation sort -> persists to Rust UserDb and places Al-'Alaq (96) first
            composeRule.onNodeWithTag("surah_sort_revelation").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                engine.getPreference("browseSortOption") == "revelation"
            }
            assertEquals("revelation", engine.getPreference("browseSortOption"))

            // Toggle list -> card view -> persists to Rust UserDb
            composeRule.onNodeWithTag("surah_controls_view_toggle").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                engine.getPreference("browseViewMode") == "card"
            }
            assertEquals("card", engine.getPreference("browseViewMode"))
        }
    }

    @Test
    fun surahsArabicRtlRendersLocalizedJuzHeadersWithEasternDigitsAndNoEnglishLeaks() {
        withHydratedHarness("surahs_behav_rtl_juz", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec, language = LanguageCode.AR) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("الجزء ١", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            assertTrue(
                "Arabic RTL Surahs screen must never leak English 'JUZ 1' header",
                composeRule.onAllNodesWithText("JUZ 1", ignoreCase = true).fetchSemanticsNodes().isEmpty(),
            )
            assertTrue(
                "Juz header must never leak trailing 'Page 1' label",
                composeRule.onAllNodesWithText("Page 1", substring = true).fetchSemanticsNodes().isEmpty(),
            )
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun surahsTabletMultiColumnListRendersInlineJuzHeaders() {
        withHydratedHarness("surahs_behav_tablet_juz") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenSurah = {},
                        onOpenPage = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("JUZ 1")
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            assertTrue(
                "Tablet multi-column Surahs list must render inline Juz headers (B-03)",
                composeRule.onAllNodesWithText("JUZ 1").fetchSemanticsNodes().isNotEmpty(),
            )
        }
    }
}
