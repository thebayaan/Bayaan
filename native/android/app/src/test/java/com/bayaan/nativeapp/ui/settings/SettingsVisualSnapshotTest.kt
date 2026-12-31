package com.bayaan.nativeapp.ui.settings

import android.app.Application
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import androidx.test.core.app.ApplicationProvider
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
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite
 * rendering all 6 canonical Android A8 Settings surfaces using genuine staged `Manrope`,
 * `IBMPlexSansArabic`, `DigitalKhattFont`, and `ScheherazadeNew` fonts (zero Roboto fallback)
 * and live Rust `BayaanEngine` locales, themes, and `IR-AND-002` storage metrics:
 *
 * 1. `settings_hub_phone_light.png`
 * 2. `settings_hub_phone_dark.png`
 * 3. `settings_hub_phone_rtl_ar.png`
 * 4. `settings_tablet_split_view.png` (`w1280dp-h800dp-xhdpi`)
 * 5. `settings_storage_5_segment_bar.png`
 * 6. `settings_reading_theme_14_grid.png`
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SettingsVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotFilePath(name: String): String = "build/outputs/roborazzi/$name"

    private fun withHydratedSnapshotHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (
            session: StagedRustSession,
            bridge: RustSettingsBridge,
            i18n: BayaanLocalizationController,
            fontProvider: LocaleFontProvider,
        ) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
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
            val bridge = RustSettingsBridge(
                repository = session.repository,
                engineProvider = { session.nativeEngine.engine },
                ioDispatcher = Dispatchers.Unconfined,
            )
            try {
                block(session, bridge, i18n, fontProvider)
            } finally {
                bridge.close()
            }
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
        CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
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

    // ── 1. Phone Settings Hub (Light, EN, Manrope) ───────────────────────────

    @Test
    fun settingsHubPhoneLight() {
        withHydratedSnapshotHarness("snap_settings_hub_light") { session, bridge, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    SettingsScreen(
                        repository = session.repository,
                        onLanguageChanged = {},
                        settingsBridge = bridge,
                        engine = session.nativeEngine.engine,
                        localizationController = i18n,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_hub_phone").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_theme_picker").assertIsDisplayed()
            assertTrue(
                "Phone Settings Hub must NOT render a redundant top 'Settings' title",
                composeRule.onAllNodesWithText("Settings").fetchSemanticsNodes().isEmpty(),
            )
            assertTrue(
                "Phone Settings Hub must NOT render a redundant bottom 'Version' footer",
                composeRule.onAllNodesWithText("Version", substring = true).fetchSemanticsNodes().isEmpty(),
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_hub_phone_light.png"))
        }
    }

    // ── 2. Phone Settings Hub (Dark, EN, Manrope) ────────────────────────────

    @Test
    fun settingsHubPhoneDark() {
        withHydratedSnapshotHarness("snap_settings_hub_dark") { session, bridge, i18n, fontProvider ->
            bridge.update { it.copy(appearanceMode = AppearanceMode.DARK) }
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    SettingsScreen(
                        repository = session.repository,
                        onLanguageChanged = {},
                        settingsBridge = bridge,
                        engine = session.nativeEngine.engine,
                        localizationController = i18n,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_hub_phone").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("Settings").fetchSemanticsNodes().isEmpty())
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_hub_phone_dark.png"))
        }
    }

    // ── 3. Phone Settings Hub (Arabic RTL, IBMPlexSansArabic) ────────────────

    @Test
    fun settingsHubPhoneRtlAr() {
        withHydratedSnapshotHarness("snap_settings_hub_rtl_ar", language = LanguageCode.AR) { session, bridge, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    SettingsScreen(
                        repository = session.repository,
                        onLanguageChanged = {},
                        settingsBridge = bridge,
                        engine = session.nativeEngine.engine,
                        localizationController = i18n,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_hub_phone").assertIsDisplayed()
            assertTrue(
                "Arabic Phone Settings Hub must NOT render a redundant top 'الإعدادات' title",
                composeRule.onAllNodesWithText("الإعدادات").fetchSemanticsNodes().isEmpty(),
            )
            // A8-R2-V02: Ensure 'عن BAYAAN' header sits comfortably inside viewport with zero bottom clipping.
            // The React Native app's Reminders row, under Quran, takes its own height and divider from that
            // budget; the rest of the hub must be no taller than it was.
            val rootBottom = composeRule.onRoot().getUnclippedBoundsInRoot().bottom
            val remindersRow = composeRule.onNodeWithTag("hub_row_reminders").getUnclippedBoundsInRoot()
            val aboutHeaderBounds = composeRule.onNodeWithText("عن BAYAAN").getUnclippedBoundsInRoot()
            val aboutBottomWithoutReminders = aboutHeaderBounds.bottom - remindersRow.height - 1.dp
            assertTrue(
                "Arabic 'عن BAYAAN' header must not clip at viewport bottom but for the Reminders row " +
                    "(aboutBottom=${aboutHeaderBounds.bottom}, remindersRow=${remindersRow.height}, rootBottom=$rootBottom)",
                aboutBottomWithoutReminders <= rootBottom - 16.dp,
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_hub_phone_rtl_ar.png"))
        }
    }

    // ── 4. Tablet 2-Pane Split-View (1280x800) ───────────────────────────────

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun settingsTabletSplitView() {
        withHydratedSnapshotHarness("snap_settings_tablet_split") { session, bridge, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    SettingsScreen(
                        repository = session.repository,
                        onLanguageChanged = {},
                        settingsBridge = bridge,
                        engine = session.nativeEngine.engine,
                        localizationController = i18n,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_split_layout").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_mushaf_page").assertIsDisplayed()
            // A8-R2-V01 / A8-R3-V01 / A8-R3-V02: Verify Arabic Font Size defaults to level 5 (not 4),
            // preview sits cleanly inset inside the '+' button, and READING THEME row matches WORD BY WORD height.
            composeRule.onNodeWithTag("mushaf_list_font_steppers").assertExists()
            composeRule.onNodeWithTag("arabic_font_level").assertTextEquals("5")
            composeRule.onNodeWithTag("mushaf_list_transliteration_toggle").assertExists()
            composeRule.onNodeWithTag("mushaf_list_translation_toggle").assertExists()
            val plusBounds = composeRule.onNodeWithTag("arabic_font_plus").getUnclippedBoundsInRoot()
            val previewBounds = composeRule.onNodeWithTag("arabic_font_preview").getUnclippedBoundsInRoot()
            assertTrue(
                "Arabic preview right edge (${previewBounds.right}) must sit cleanly inside '+' button right edge (${plusBounds.right})",
                previewBounds.right < plusBounds.right,
            )
            val readingThemeHeight = composeRule.onNodeWithTag("mushaf_open_reading_theme_row")
                .getUnclippedBoundsInRoot().height
            val wbwRowHeight = composeRule.onNodeWithTag("mushaf_wbw_translation_row")
                .getUnclippedBoundsInRoot().height
            assertTrue(
                "READING THEME row height ($readingThemeHeight) must match WORD BY WORD row height ($wbwRowHeight)",
                kotlin.math.abs((readingThemeHeight - wbwRowHeight).value) <= 1.5f,
            )
            val detailWidth = composeRule.onNodeWithTag("settings_subpage_content")
                .getUnclippedBoundsInRoot().width
            assertTrue("Tablet detail content column must be capped <= 640dp (got $detailWidth)", detailWidth <= 641.dp)
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_tablet_split_view.png"))
        }
    }

    // ── 5. Storage 5-Segment Stacked Bar (Live Rust IR-AND-002 Breakdown) ────

    @Test
    fun settingsStorageFiveSegmentBar() {
        withHydratedSnapshotHarness("snap_settings_storage_bar") { session, _, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val sandbox = tempFolder.newFolder("snap_storage_files")
            val filesDir = File(sandbox, "files").apply { mkdirs() }
            val cacheDir = File(sandbox, "cache").apply { mkdirs() }
            val bundledDir = File(filesDir, "bayaan_data").apply { mkdirs() }

            // Seed realistic app files so all 5 Rust storage segments render visibly.
            File(filesDir, "001_alafasy.mp3").writeBytes(ByteArray(256 * 1024))
            File(filesDir, "user-recitations/take1.m4a").apply {
                parentFile?.mkdirs()
                writeBytes(ByteArray(128 * 1024))
            }
            File(cacheDir, "http_cache.bin").writeBytes(ByteArray(96 * 1024))
            val paths = SafeStorageManager.buildPaths(filesDir = filesDir, cacheDir = cacheDir, bundledAssetsDir = bundledDir)

            val engine = session.nativeEngine.engine
            val summary = engine.storageUsageSummaryForDevice(
                paths = paths,
                deviceTotalBytes = 64UL * 1024UL * 1024UL * 1024UL,
                deviceFreeBytes = 24UL * 1024UL * 1024UL * 1024UL,
            )
            val snapshot = SafeStorageSnapshot(
                summary = summary,
                categories = engine.storageCategories(),
                protectedCacheExclusions = engine.storageProtectedCacheExclusions(),
            )

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    StoragePage(
                        downloads = null,
                        onBack = {},
                        engine = engine,
                        storagePathsOverride = paths,
                        initialSnapshot = snapshot,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("storage_five_segment_bar").assertIsDisplayed()
            composeRule.onNodeWithText("256 KB").assertIsDisplayed()
            assertTrue(
                "Storage legend MUST NEVER render literal '{{value}}' placeholders",
                composeRule.onAllNodesWithText("{{value}}", substring = true).fetchSemanticsNodes().isEmpty(),
            )
            composeRule.onNodeWithTag("storage_remove_downloads_row").assertIsDisplayed()
            composeRule.onNodeWithTag("storage_clear_cache_row").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_storage_5_segment_bar.png"))
        }
    }

    // ── 6. Reading Theme Active Light Polarity Grid + Live Surah An-Nas Preview ─

    @Test
    fun settingsReadingTheme14Grid() {
        withHydratedSnapshotHarness("snap_settings_reading_themes") { session, bridge, i18n, fontProvider ->
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = catalog.defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    ReadingThemePage(
                        repository = session.repository,
                        bridge = bridge,
                        onBack = {},
                        engine = session.nativeEngine.engine,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("reading_theme_surah_banner").assertIsDisplayed()
            composeRule.onNodeWithTag("reading_theme_surah_verses").assertIsDisplayed()
            val lightBannerBounds = composeRule.onNodeWithTag("reading_theme_surah_banner").getUnclippedBoundsInRoot()
            val lightVersesBounds = composeRule.onNodeWithTag("reading_theme_surah_verses").getUnclippedBoundsInRoot()
            assertTrue(
                "Surah banner must span full innerWidth (~355dp, got ${lightBannerBounds.width})",
                lightBannerBounds.width >= 340.dp,
            )
            assertTrue(
                "Surah banner must sit cleanly above verses without overlap",
                lightBannerBounds.bottom <= lightVersesBounds.top,
            )
            composeRule.onNodeWithTag("reading_theme_light_grid").assertIsDisplayed()
            composeRule.onNodeWithTag("reading_theme_dark_grid").assertDoesNotExist()
            catalog.lightThemes.forEach { spec ->
                composeRule.onNodeWithTag("reading_theme_chip_${spec.id}").assertIsDisplayed()
            }
            assertTrue(composeRule.onAllNodesWithText("DARK").fetchSemanticsNodes().isEmpty())
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_reading_theme_14_grid.png"))
        }
    }

    // ── 7. Reading Theme Active Dark Polarity Grid (7 Dark Themes) ───────────

    @Test
    fun settingsReadingThemeDarkGrid() {
        withHydratedSnapshotHarness("snap_settings_reading_themes_dark") { session, bridge, i18n, fontProvider ->
            bridge.update { it.copy(appearanceMode = AppearanceMode.DARK) }
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = catalog.defaultDark
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    ReadingThemePage(
                        repository = session.repository,
                        bridge = bridge,
                        onBack = {},
                        engine = session.nativeEngine.engine,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("reading_theme_surah_banner").assertIsDisplayed()
            composeRule.onNodeWithTag("reading_theme_surah_verses").assertIsDisplayed()
            val darkBannerBounds = composeRule.onNodeWithTag("reading_theme_surah_banner").getUnclippedBoundsInRoot()
            val darkVersesBounds = composeRule.onNodeWithTag("reading_theme_surah_verses").getUnclippedBoundsInRoot()
            assertTrue(
                "Dark Surah banner must span full innerWidth (~355dp, got ${darkBannerBounds.width})",
                darkBannerBounds.width >= 340.dp,
            )
            assertTrue(
                "Dark Surah banner must sit cleanly above verses without overlap",
                darkBannerBounds.bottom <= darkVersesBounds.top,
            )
            composeRule.onNodeWithTag("reading_theme_dark_grid").assertIsDisplayed()
            composeRule.onNodeWithTag("reading_theme_light_grid").assertDoesNotExist()
            catalog.darkThemes.forEach { spec ->
                composeRule.onNodeWithTag("reading_theme_chip_${spec.id}").assertIsDisplayed()
            }
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_reading_theme_dark_grid.png"))
        }
    }

    // @ai-start
    // ── 8. Default Reciter (Reciter Photos) ──────────────────────────────────

    @Test
    fun settingsDefaultReciter() {
        withHydratedSnapshotHarness("snap_settings_default_reciter") { session, bridge, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    CompositionLocalProvider(LocalReciterSyncImageLoad provides true) {
                        DefaultReciterPage(
                            repository = session.repository,
                            bridge = bridge,
                            onBack = {},
                            engine = session.nativeEngine.engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("default_reciter_current").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("settings_default_reciter.png"))
        }
    }
    // @ai-end
}
