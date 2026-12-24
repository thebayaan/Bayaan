package com.bayaan.nativeapp.ui.settings

import android.app.Application
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import androidx.core.os.LocaleListCompat
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiCategoryVerification
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiMediaContinuityReport
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiMigrationJournalEntry
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import com.bayaan.nativeapp.migration.AndroidMigrationEngineBridge
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.bayaan.nativeapp.migration.UniFfiAndroidMigrationBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.resilience.ExternalLinkLaunchResult
import com.bayaan.nativeapp.ui.resilience.PlayReviewHelper
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowToast

/**
 * Live-JNI + Robolectric test suite verifying:
 * - `>= 900dp` Tablet 2-pane split-view vs `< 900dp` stacked phone hub (including sibling swap
 *   with no back button and nested `reading-theme` retaining its back button).
 * - In-app `System` / `English` / `العربية` language switching via `AppCompatDelegate`,
 *   RTL `LayoutDirection`, and Rust `UserDb` preference sync.
 * - Credits (6 sections / 26 items + Latin digit preservation in Arabic), WhatsNew (5-release
 *   changelog + 21-page onboarding), PlayReviewHelper (`market://` + HTTPS fallback + Rust
 *   `@Bayaan:hasRated`), and Recitation hidden gate in Mushaf Settings.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SettingsSplitAndLanguageRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @After
    fun resetAppLocales() {
        runCatching { AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList()) }
    }

    private fun openFastEngine(name: String): UniFfiBayaanNativeEngine {
        val dir = tempFolder.newFolder(name)
        val db = File(dir, "user.db")
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = db.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        return UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir)
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w800dp-h1000dp-xhdpi")
    fun below900dpRendersPhoneStackedHubNotSplitView() {
        openFastEngine("split_800").use { nativeEngine ->
            assertFalse(isSettingsSplitViewActive(widthDp = 800, engine = nativeEngine.engine))
            assertFalse(isSettingsSplitViewActive(widthDp = 899, engine = nativeEngine.engine))
            assertTrue(isSettingsSplitViewActive(widthDp = 900, engine = nativeEngine.engine))

            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            SettingsScreen(
                                repository = repo,
                                onLanguageChanged = {},
                                settingsBridge = bridge,
                                engine = nativeEngine.engine,
                                localizationController = i18n,
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_hub_phone").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_split_layout").assertDoesNotExist()

            bridge.close()
            repo.close()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun atLeast900dpRendersTwoPaneSplitViewWithSiblingSwapAndNestedReadingThemeBackButton() {
        openFastEngine("split_1280").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            SettingsScreen(
                                repository = repo,
                                onLanguageChanged = {},
                                settingsBridge = bridge,
                                engine = nativeEngine.engine,
                                localizationController = i18n,
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            // Split layout active with default mushaf-settings, 640dp detail cap, and NO back arrow.
            composeRule.onNodeWithTag("settings_split_layout").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_split_master_pane").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_split_detail_pane").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_mushaf_page").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_subpage_back_button").assertDoesNotExist()
            val detailContentWidth = composeRule.onNodeWithTag("settings_subpage_content")
                .getUnclippedBoundsInRoot().width
            assertTrue(
                "Detail content column must be capped <= 640dp (got $detailContentWidth)",
                detailContentWidth <= 641.dp,
            )
            if (!RecitationAvailability.isRecitationAvailable) {
                composeRule.onNodeWithTag("mushaf_recitation_section").assertDoesNotExist()
            }

            // Clicking sibling Storage swaps detail in-place with NO back arrow.
            composeRule.onNodeWithTag("split_row_storage").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_storage_page").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_subpage_back_button").assertDoesNotExist()

            // Returning to Mushaf Settings and pushing nested Reading Theme RETAINS back arrow.
            composeRule.onNodeWithTag("split_row_mushaf-settings").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_open_reading_theme_row").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_reading_theme_page").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_subpage_back_button").assertIsDisplayed()

            // Back pops nested Reading Theme back to Mushaf Settings (no back arrow again).
            composeRule.onNodeWithTag("settings_subpage_back_button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_mushaf_page").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_subpage_back_button").assertDoesNotExist()

            bridge.close()
            repo.close()
        }
    }

    @Test
    fun languageSettingsSyncsAppCompatLocalesRtlDirectionAndRustUserDb() = runBlocking {
        // On Android 13+ (API 33+), AppCompatDelegate.{set,get}ApplicationLocales resolves
        // LocaleManager through active AppCompatDelegate instances (created by MainActivity :
        // AppCompatActivity in production). Bind one to the test ComponentActivity for SDK 34.
        lateinit var appCompatDelegate: AppCompatDelegate
        composeRule.runOnUiThread {
            composeRule.activity.setTheme(androidx.appcompat.R.style.Theme_AppCompat_DayNight_NoActionBar)
            appCompatDelegate = AppCompatDelegate.create(composeRule.activity, null)
            appCompatDelegate.onCreate(null)
        }
        try {
            openFastEngine("lang_rtl").use { nativeEngine ->
                val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
                val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
                val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
                val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
                var observedDirection: LayoutDirection = LayoutDirection.Ltr
                val callbacks = mutableListOf<LanguageCode>()

                composeRule.setContent {
                    CompositionLocalProvider(LocalBayaanRepository provides repo) {
                        BayaanLocalizationProvider(controller = i18n) {
                            val activeStrings by i18n.strings.collectAsState()
                            BayaanTheme(
                                readingTheme = catalog.defaultLight,
                                language = activeStrings.language,
                                themeCatalog = catalog,
                            ) {
                                observedDirection = LocalLayoutDirection.current
                                LanguageSettingsPage(
                                    bridge = bridge,
                                    onLanguageChanged = { callbacks.add(it) },
                                    onBack = {},
                                    engine = nativeEngine.engine,
                                    localizationController = i18n,
                                )
                            }
                        }
                    }
                }

                composeRule.waitForIdle()
                assertEquals(LayoutDirection.Ltr, observedDirection)

                // 1. Switch to Arabic (العربية) -> RTL + AppCompatDelegate("ar") + Rust AR.
                composeRule.onNodeWithTag("language_option_ar").performClick()
                composeRule.waitForIdle()
                bridge.awaitPendingWrites()
                assertEquals(LayoutDirection.Rtl, observedDirection)
                assertEquals(LanguageCode.AR, i18n.activeLanguage.value)
                assertEquals(FfiLanguageCode.AR, nativeEngine.engine.currentLanguage())
                assertTrue(AppCompatDelegate.getApplicationLocales().toLanguageTags().startsWith("ar"))
                assertEquals("ar", nativeEngine.engine.getPreference(RustSettingsBridge.KEY_LANGUAGE_PREFERENCE))

                // 2. Switch to English -> LTR + AppCompatDelegate("en") + Rust EN.
                composeRule.onNodeWithTag("language_option_en").performClick()
                composeRule.waitForIdle()
                bridge.awaitPendingWrites()
                assertEquals(LayoutDirection.Ltr, observedDirection)
                assertEquals(LanguageCode.EN, i18n.activeLanguage.value)
                assertEquals(FfiLanguageCode.EN, nativeEngine.engine.currentLanguage())
                assertTrue(AppCompatDelegate.getApplicationLocales().toLanguageTags().startsWith("en"))
                assertEquals("en", nativeEngine.engine.getPreference(RustSettingsBridge.KEY_LANGUAGE_PREFERENCE))

                // 3. Switch to System default -> Empty LocaleListCompat + persisted "system".
                composeRule.onNodeWithTag("language_option_system").performClick()
                composeRule.waitForIdle()
                bridge.awaitPendingWrites()
                assertTrue(AppCompatDelegate.getApplicationLocales().isEmpty)
                assertEquals("system", nativeEngine.engine.getPreference(RustSettingsBridge.KEY_LANGUAGE_PREFERENCE))
                assertEquals(listOf(LanguageCode.AR, LanguageCode.EN, LanguageCode.EN), callbacks.take(3))

                bridge.close()
                repo.close()
            }
        } finally {
            composeRule.runOnUiThread {
                runCatching { AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList()) }
                appCompatDelegate.onDestroy()
            }
        }
    }

    @Test
    fun creditsWhatsNewAndPlayReviewHelperHydrateStrictlyFromRust() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        openFastEngine("meta_credits_review").use { nativeEngine ->
            val engine = nativeEngine.engine

            // 1. Credits: exact 6 categories & 26 items, preserving Latin digits in Arabic.
            val sections = engine.settingsCreditsSections()
            assertEquals("Credits must have exact 6 categories", 6, sections.size)
            assertEquals("Credits must have exact 26 items", 26, sections.sumOf { it.items.size })
            val preserveDigitItems = sections.flatMap { it.items }.filter { it.preserveLatinDigits }
            assertTrue("License/version credit items must mark preserveLatinDigits=true", preserveDigitItems.isNotEmpty())
            engine.setLanguage(FfiLanguageCode.AR)
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val licenseItem = preserveDigitItems.first { it.descriptionI18nKey.contains("wikipediaNames") }
            val resolvedDesc = resolveCreditDescription(
                item = licenseItem,
                engine = engine,
                strings = i18nAr.strings.value,
                appName = "Bayaan",
                supportUrl = "https://bayaan.app/support",
            )
            assertTrue(
                "CC BY-SA 4.0 must keep Latin digits in Arabic (got: $resolvedDesc)",
                resolvedDesc.contains("4.0"),
            )

            // 2. WhatsNew: 5 changelog releases, 3 user-facing display sections (zero technical), 21 onboarding pages.
            val releases = engine.settingsChangelogReleases()
            assertEquals("Changelog must contain 5 releases", 5, releases.size)
            val displaySections = engine.settingsChangelogDisplaySections()
            assertEquals(listOf("features", "improvements", "fixes"), displaySections.map { it.key })
            assertEquals("WhatsNew onboarding must contain 21 pages", 21, engine.settingsWhatsNewAllPages().size)

            // 3. PlayReviewHelper: primary market:// launch + HTTPS fallback + @Bayaan:hasRated persisted in Rust.
            assertFalse(PlayReviewHelper.hasUserRated(engine))
            val launchedUris = mutableListOf<String>()
            val primaryRes = PlayReviewHelper.openPlayStoreReview(
                context = context,
                engine = engine,
                intentLauncher = { intent: Intent -> launchedUris.add(intent.dataString.orEmpty()) },
            )
            assertTrue(primaryRes is ExternalLinkLaunchResult.OpenedPrimary)
            assertTrue(
                "Primary review URI must use market://details?id=com.bayaan.app",
                launchedUris.single().startsWith("market://details?id=com.bayaan.app"),
            )
            assertTrue(
                "@Bayaan:hasRated must persist in Rust UserDb",
                PlayReviewHelper.hasUserRated(engine),
            )

            // Simulate Play Store missing -> ActivityNotFoundException triggers HTTPS Play Store fallback.
            val fallbackUris = mutableListOf<String>()
            val fallbackRes = PlayReviewHelper.openPlayStoreReview(
                context = context,
                engine = engine,
                intentLauncher = { intent: Intent ->
                    val uri = intent.dataString.orEmpty()
                    fallbackUris.add(uri)
                    if (uri.startsWith("market://")) throw ActivityNotFoundException("No Play Store")
                },
            )
            assertTrue(fallbackRes is ExternalLinkLaunchResult.OpenedFallback)
            assertEquals(2, fallbackUris.size)
            assertTrue(fallbackUris[1].startsWith("https://play.google.com/store/apps/details?id=com.bayaan.app"))
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w960dp-h720dp-xhdpi")
    fun tablet960dpBeside240dpSidebarActivatesSplitView() {
        openFastEngine("split_960_sidebar").use { nativeEngine ->
            assertTrue(
                "960x720 tablet must activate split-view",
                isSettingsSplitViewActive(widthDp = 960, engine = nativeEngine.engine, heightDp = 720),
            )
            assertFalse(
                "915x412 landscape phone must NOT activate split-view",
                isSettingsSplitViewActive(widthDp = 915, engine = nativeEngine.engine, heightDp = 412),
            )

            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            // Simulate 240dp tablet sidebar leaving 720dp pane width for SettingsScreen
                            Box(modifier = Modifier.width(720.dp).fillMaxHeight()) {
                                SettingsScreen(
                                    repository = repo,
                                    onLanguageChanged = {},
                                    settingsBridge = bridge,
                                    engine = nativeEngine.engine,
                                    localizationController = i18n,
                                )
                            }
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_split_layout").assertIsDisplayed()
            bridge.close()
            repo.close()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w915dp-h412dp-xxhdpi")
    fun landscapePhone915x412RendersPhoneHubNotSplitView() {
        openFastEngine("phone_landscape_915").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            SettingsScreen(
                                repository = repo,
                                onLanguageChanged = {},
                                settingsBridge = bridge,
                                engine = nativeEngine.engine,
                                localizationController = i18n,
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_hub_phone").assertIsDisplayed()
            composeRule.onNodeWithTag("settings_split_layout").assertDoesNotExist()
            bridge.close()
            repo.close()
        }
    }

    @Test
    fun mushafSettingsEnforcesPageDesignGatingListSteppersAndHafsOnlyRewayahRules() {
        openFastEngine("mushaf_settings_ui").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            MushafSettingsPage(
                                repository = repo,
                                bridge = bridge,
                                onOpenReadingTheme = {},
                                onBack = {},
                                engine = nativeEngine.engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            // 1. Page Design visible in Mushaf + Horizontal mode, hidden when Vertical selected.
            composeRule.onNodeWithTag("mushaf_page_design_section").assertIsDisplayed()
            // 1b. A8-R2-V01 / A8-R3-V01: 3 font-size/transliteration/translation cards MUST be visible
            //     in default Mushaf mode with default Arabic level = 5 (NOT 4), while WBW inline toggle
            //     stays gated to List mode.
            composeRule.onNodeWithTag("mushaf_wbw_inline_toggle").assertDoesNotExist()
            composeRule.onNodeWithTag("mushaf_list_font_steppers").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("arabic_font_level").performScrollTo().assertTextEquals("5")
            composeRule.onNodeWithTag("arabic_font_preview").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("mushaf_list_transliteration_toggle").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("mushaf_list_translation_toggle").performScrollTo().assertIsDisplayed()

            val scaleBefore = bridge.state.value.fontScale
            composeRule.onNodeWithTag("arabic_font_plus").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertTrue("Tapping + must increase Arabic font scale", bridge.state.value.fontScale > scaleBefore)
            assertEquals(1.16f, bridge.state.value.fontScale, 0.001f)
            composeRule.onNodeWithTag("arabic_font_level").performScrollTo().assertTextEquals("6")

            composeRule.onNodeWithTag("mushaf_scroll_vertical").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_page_design_section").assertDoesNotExist()

            // 2. Switching to List mode reveals inline Word-by-Word toggle & keeps font steppers visible.
            composeRule.onNodeWithTag("mushaf_view_mode_list").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_wbw_inline_toggle").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("mushaf_list_font_steppers").performScrollTo().assertIsDisplayed()

            // 3. Expanding Rewayah accordion displays canonical unavailable header; selecting Warsh reveals
            //    Show Differences card + canonical Color legend & Word variant labels and disables the Tajweed row.
            bridge.update { it.copy(tajweed = true) }
            composeRule.onNodeWithTag("mushaf_rewayah_accordion").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_rewayah_unavailable_header").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("mushaf_rewayah_warsh").performScrollTo().performClick()
            composeRule.waitForIdle()
            runBlocking { bridge.awaitPendingWrites() }
            assertEquals(RewayahId.WARSH, repo.observePreferences().value.rewayah)
            assertTrue("Switching to Warsh must keep the Tajweed setting", bridge.state.value.tajweed)
            // @ai-start
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_tajweed_toggle").assertIsNotEnabled()
            assertEquals("Now reading: Warsh", ShadowToast.getTextOfLatestToast())
            // Choosing the rewayah already shown only closes the list, as in RN.
            composeRule.onNodeWithTag("mushaf_rewayah_accordion").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_rewayah_warsh").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_rewayah_warsh").assertDoesNotExist()
            assertEquals(1, ShadowToast.shownToastCount())
            // @ai-end
            composeRule.onNodeWithTag("mushaf_rewayah_diff_card").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("mushaf_rewayah_legend_toggle").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Color legend").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("Word variant").performScrollTo().assertIsDisplayed()

            bridge.close()
            repo.close()
        }
    }

    // @ai-start
    @Test
    fun mushafSettingsRestoresTheAllahColourAndSaysWhenTheRewayahCouldNotChange() {
        openFastEngine("mushaf_settings_colour_ui").use { nativeEngine ->
            val realRepo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            var failRewayah = false
            val repo = object : BayaanRepository by realRepo {
                override suspend fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot {
                    check(!failRewayah || patch.rewayah == null) { "Simulated UserDb write error" }
                    return realRepo.updateAppSettings(patch)
                }
            }
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.AR)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            MushafSettingsPage(
                                repository = repo,
                                bridge = bridge,
                                onOpenReadingTheme = {},
                                onBack = {},
                                engine = nativeEngine.engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()

            fun toggleAllahHighlight(): AllahHighlight {
                composeRule.onNodeWithTag("mushaf_allah_highlight_toggle").performScrollTo().performClick()
                composeRule.waitForIdle()
                return bridge.state.value.allahHighlight
            }
            assertEquals(AllahHighlight.GOLD, toggleAllahHighlight())
            composeRule.onNodeWithTag("allah_swatch_blue").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertEquals(AllahHighlight.OFF, toggleAllahHighlight())
            assertEquals(AllahHighlight.BLUE, toggleAllahHighlight())

            failRewayah = true
            composeRule.onNodeWithTag("mushaf_rewayah_accordion").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_rewayah_warsh").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertEquals(RewayahId.HAFS, repo.observePreferences().value.rewayah)
            assertEquals(
                "تعذّر تحميل رواية ورش\nما زالت رواية حفص معروضة.",
                ShadowToast.getTextOfLatestToast(),
            )

            bridge.close()
            realRepo.close()
        }
    }
    // @ai-end

    @Test
    fun readingThemeShowsActivePolarityOnlyAndPreservesSystemMode() = runBlocking {
        openFastEngine("reading_theme_ui").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            ReadingThemePage(
                                repository = repo,
                                bridge = bridge,
                                onBack = {},
                                engine = nativeEngine.engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            assertEquals(AppearanceMode.SYSTEM, bridge.state.value.appearanceMode)
            composeRule.onNodeWithTag("reading_theme_light_grid").assertIsDisplayed()
            composeRule.onNodeWithTag("reading_theme_dark_grid").assertDoesNotExist()
            composeRule.onNodeWithTag("reading_theme_chip_parchment").performClick()
            composeRule.waitForIdle()
            bridge.awaitPendingWrites()

            assertEquals("parchment", bridge.state.value.readingThemeId)
            assertEquals(
                "Selecting a theme chip in SYSTEM mode must NOT clobber appearanceMode to LIGHT",
                AppearanceMode.SYSTEM,
                bridge.state.value.appearanceMode,
            )

            bridge.close()
            repo.close()
        }
    }

    @Test
    fun reciterChoiceHidesSelectionMethodsWhenAskEveryTimeIsEnabled() = runBlocking {
        openFastEngine("reciter_choice_ui").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides repo) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            ReciterChoicePage(bridge = bridge, onBack = {})
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            assertTrue(bridge.state.value.askEveryTime)
            composeRule.onNodeWithTag("reciter_choice_methods_section").assertDoesNotExist()

            // Turn off Ask Every Time -> methods section appears and updates defaultReciterSelection
            composeRule.onNodeWithTag("reciter_choice_ask_every_time").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("reciter_choice_methods_section").assertIsDisplayed()
            // @ai-start
            assertNull("No method is selected until the user picks one", bridge.state.value.defaultReciterSelection)
            composeRule.onAllNodesWithTag("reciter_choice_selected", useUnmergedTree = true).assertCountEquals(0)
            // @ai-end
            composeRule.onNodeWithTag("reciter_choice_${BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT}").performClick()
            composeRule.waitForIdle()
            bridge.awaitPendingWrites()
            assertEquals(
                BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT,
                bridge.state.value.defaultReciterSelection,
            )
            // @ai-start
            composeRule.waitForIdle()
            composeRule.onAllNodesWithTag("reciter_choice_selected", useUnmergedTree = true).assertCountEquals(1)
            // @ai-end

            bridge.close()
            repo.close()
        }
    }

    @Test
    fun storagePageErrorStateAndConfirmationDialogRenderCleanlyWithoutLiteralPlaceholders() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("storage_ui_test"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val i18n = BayaanLocalizationController(
                UniFfiRustI18nBridge { session.nativeEngine.engine },
                LanguageCode.EN,
            )
            val catalog = session.repository.getReadingThemeCatalog()

            // Verify error state renders cleanly when snapshot fails to load (engine == null, snapshot == null)
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        StoragePage(
                            downloads = null,
                            onBack = {},
                            engine = null,
                            initialSnapshot = null,
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("storage_load_error").assertIsDisplayed()
            composeRule.onNodeWithTag("storage_clear_cache_row").performClick()
            composeRule.waitForIdle()
            // Confirmation dialog opens cleanly
            composeRule.onNodeWithText("Cancel").assertIsDisplayed()
        }
    }

    @Test
    fun aboutPageRendersLauncherIconWithoutUntranslatedDebugOrCoreLeaksInArabic() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("about_ar_rtl"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val catalog = session.repository.getReadingThemeCatalog()

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        AboutPage(onBack = {}, engine = engine)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("about_app_icon").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("Debug", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("Core", substring = true).fetchSemanticsNodes().isEmpty())
        }
    }

    @Test
    fun migrationPageRendersLocalizedArabicCopyWithoutHardcodedEnglish() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_ar_rtl"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val fakeRunner = object : LegacyMigrationRunner {
                override suspend fun hasLegacyData(paths: FfiAndroidMigrationPaths): Boolean = true
                override suspend fun isCompleted(): Boolean = true
                override suspend fun journal(): List<FfiMigrationJournalEntry> = listOf(
                    FfiMigrationJournalEntry(
                        stage = "verse_annotations",
                        status = "completed",
                        schemaVersion = 1u,
                        checksum = "abcdef0123456789",
                        rowsImported = 5u,
                        updatedAtMs = 1_700_000_000_000L,
                    ),
                )
                override suspend fun verifyAndroidMigration(
                    paths: FfiAndroidMigrationPaths,
                ): Result<FfiMigrationVerificationReport> = Result.success(
                    FfiMigrationVerificationReport(
                        passed = false,
                        migrationCompleted = true,
                        journalStagesCompleted = 10u,
                        journalStagesTotal = 10u,
                        categories = listOf(
                            FfiCategoryVerification(
                                category = "bookmarks",
                                sourceCount = 5u,
                                migratedCount = 5u,
                                passed = true,
                                note = "ok-note-english",
                            ),
                            FfiCategoryVerification(
                                category = "favorite_surahs",
                                sourceCount = 4u,
                                migratedCount = 4u,
                                passed = true,
                                note = null,
                            ),
                            FfiCategoryVerification(
                                category = "user_uploads",
                                sourceCount = 2u,
                                migratedCount = 2u,
                                passed = true,
                                note = null,
                            ),
                            FfiCategoryVerification(
                                category = "translation_editions",
                                sourceCount = 3u,
                                migratedCount = 2u,
                                passed = false,
                                note = "raw-english-mismatch",
                            ),
                            FfiCategoryVerification(
                                category = "downloaded_surahs",
                                sourceCount = 6u,
                                migratedCount = 6u,
                                passed = true,
                                note = null,
                            ),
                        ),
                        mediaContinuity = FfiMediaContinuityReport(
                            downloadedMp3FilesFound = 1u,
                            downloadedMp3TotalBytes = 1024UL,
                            stalePartFilesDetected = 0u,
                            qcfV4FontsPreserved = 2u,
                            legacyQcfV2FontsDetected = 0u,
                            userRecitationFilesFound = 1u,
                            tilawaOnnxModelsFound = 0u,
                            missingTrackedUploadFiles = emptyList(),
                        ),
                        verificationChecksum = "0123456789abcdef",
                        mismatches = emptyList(),
                    ),
                )
            }

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        MigrationPage(
                            runner = fakeRunner,
                            onBack = {},
                            settingsBridge = bridge,
                            engine = engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("نقل البيانات").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("Data Migration").fetchSemanticsNodes().isEmpty())

            // Trigger Verify and confirm canonical Rust bayaan-i18n Arabic glossary, RTL ← arrow, and stages/statuses.
            composeRule.onNodeWithTag("migration_verify_button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_verification_section").assertExists()
            composeRule.onNodeWithText("العلامات المرجعية").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("المحبّبة").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("الملفات المستوردة").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("الترجمات").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("التنزيلات").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("٥ ← ٥").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("العلامات والملاحظات والتظليلات").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("مكتمل").performScrollTo().assertIsDisplayed()
            assertTrue("Arabic RTL count transition must NEVER render LTR arrow '→'", composeRule.onAllNodesWithText("→", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("الإشارات المرجعية", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("السور المفضلة", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("التلاوات المرفوعة", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("التراجم", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("bookmarks").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("verse_annotations").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("completed").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("raw-english-mismatch").fetchSemanticsNodes().isEmpty())
            bridge.close()
        }
    }

    @Test
    fun migrationPageDisplaysLocalizedArabicFailureBannersAndClearsOnCompletion() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_ar_failures"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()

            val realBridge = UniFfiAndroidMigrationBridge(engine)
            var runAttempt = 0
            val stagedBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun migrateAndroidRnV2(
                    paths: FfiAndroidMigrationPaths,
                    cancel: FfiCancellationToken?,
                ): FfiRnV2FullMigrationReport {
                    runAttempt += 1
                    if (runAttempt == 1) {
                        throw BayaanException.Cancelled()
                    }
                    return realBridge.migrateAndroidRnV2(paths, cancel)
                }

                override fun listMigrationJournal(): List<FfiMigrationJournalEntry> {
                    if (runAttempt == 1) {
                        return listOf(
                            "verse_annotations",
                            "playlists",
                            "adhkar",
                            "uploads",
                            "recitation_log",
                        ).map { stage ->
                            FfiMigrationJournalEntry(
                                stage = stage,
                                status = AndroidUpgradeMigrator.JOURNAL_STATUS_COMPLETED,
                                schemaVersion = 1u,
                                checksum = "111122223333",
                                rowsImported = 1u,
                                updatedAtMs = 1_700_000_000_000L,
                            )
                        }
                    }
                    return realBridge.listMigrationJournal()
                }

                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport {
                    if (runAttempt == 2) {
                        return FfiMigrationVerificationReport(
                            passed = false,
                            migrationCompleted = true,
                            journalStagesCompleted = 10u,
                            journalStagesTotal = 10u,
                            categories = emptyList(),
                            mediaContinuity = FfiMediaContinuityReport(0u, 0uL, 0u, 0u, 0u, 0u, 0u, emptyList()),
                            verificationChecksum = "deadbeef",
                            mismatches = listOf("bm mismatch", "notes mismatch"),
                        )
                    }
                    return realBridge.verifyAndroidRnV2Migration(paths)
                }
            }
            val migrator = AndroidUpgradeMigrator(
                engine = stagedBridge,
                discovery = AndroidLegacyMigrationDiscovery(context),
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        MigrationPage(
                            runner = null,
                            onBack = {},
                            upgradeMigrator = migrator,
                            settingsBridge = bridge,
                            engine = engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
            composeRule.waitForIdle()

            // Attempt 1: Cancelled after 5/10 stages -> localized Arabic-Indic ٥ & ١٠, zero raw English.
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_error_banner").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("بعد ٥ من ١٠ مراحل", substring = true).performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("إعادة المحاولة", substring = true).performScrollTo().assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("Migration cancelled", substring = true).fetchSemanticsNodes().isEmpty())

            // Attempt 2: VerificationFailed with 2 mismatches -> localized Arabic-Indic (٢) + data-safety reassurance.
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_error_banner").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("تعذّر التحقق من اكتمال نقل البيانات (٢)", substring = true).performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("بياناتك السابقة محفوظة بأمان", substring = true).performScrollTo().assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("bm mismatch", substring = true).fetchSemanticsNodes().isEmpty())

            // Attempt 3: Completed -> stale error banner MUST clear cleanly.
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertTrue("Attempt 3 must reach Completed", migrator.state.value is AndroidUpgradeState.Completed)
            composeRule.onNodeWithTag("migration_error_banner").assertDoesNotExist()
            bridge.close()
        }
    }

    // @ai-start
    @Test
    fun manualImportSurvivesTheUpgradeOverlayReplacingTheMigrationPage() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_overlay"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val release = CountDownLatch(1)
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val slowBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun migrateAndroidRnV2(
                    paths: FfiAndroidMigrationPaths,
                    cancel: FfiCancellationToken?,
                ): FfiRnV2FullMigrationReport {
                    release.await(30, TimeUnit.SECONDS)
                    return realBridge.migrateAndroidRnV2(paths, cancel)
                }
            }
            val migrator = AndroidUpgradeMigrator(
                engine = slowBridge,
                discovery = AndroidLegacyMigrationDiscovery(context),
                ioDispatcher = Dispatchers.IO,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        // Same rule as MainActivity: the overlay replaces the page.
                        val state by migrator.state.collectAsState()
                        if (state is AndroidUpgradeState.Migrating || state is AndroidUpgradeState.Failed) {
                            Box(Modifier.testTag("upgrade_overlay"))
                        } else {
                            MigrationPage(
                                runner = null,
                                onBack = {},
                                upgradeMigrator = migrator,
                                settingsBridge = bridge,
                                engine = engine,
                                ioDispatcher = Dispatchers.IO,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            try {
                composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
                composeRule.waitUntil(10_000L) {
                    composeRule.onAllNodesWithTag("upgrade_overlay").fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithTag("settings_migration_page").assertDoesNotExist()
            } finally {
                release.countDown()
            }

            composeRule.waitUntil(30_000L) {
                composeRule.waitForIdle()
                migrator.state.value !is AndroidUpgradeState.Migrating
            }
            assertTrue(
                "Leaving the page must not cancel the import: ${migrator.state.value}",
                migrator.state.value is AndroidUpgradeState.Completed,
            )
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_migration_page").assertIsDisplayed()
            composeRule.onNodeWithTag("migration_error_banner").assertDoesNotExist()
            bridge.close()
        }
    }
    // @ai-end

    @Test
    fun contentManagerDefaultsToTafaseerInArabicAndHandlesPrefixedDownloadTaskIds() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("content_mgr_ar_rtl"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val remoteArabicTafseer = engine.listTafseerCatalog(FfiLanguageCode.AR).first { entry ->
                normalizeEditionLanguageCode(entry.language) == "ar" &&
                    entry.installState == FfiEditionInstallState.AVAILABLE
            }
            val fakeDownloads = object : DownloadsController {
                override val tasks: StateFlow<List<DownloadTask>> = MutableStateFlow(
                    listOf(
                        DownloadTask(
                            id = "tafseer_group:${remoteArabicTafseer.identifier}",
                            title = "Tafseer ${remoteArabicTafseer.identifier}",
                            subtitle = "1/114",
                            category = StorageCategory.TRANSLATIONS,
                            bytesDownloaded = 512,
                            totalBytes = 1024,
                            state = DownloadState.RUNNING,
                        ),
                    ),
                )
                override val installed: StateFlow<Set<String>> = MutableStateFlow(emptySet())
                override fun enqueueEdition(identifier: String) = Unit
                override fun removeEdition(identifier: String) = Unit
                override fun pause(id: String) = Unit
                override fun resume(id: String) = Unit
                override fun cancel(id: String) = Unit
            }

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18nAr) {
                        BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                            ContentManagerPage(
                                repository = session.repository,
                                bridge = bridge,
                                downloads = fakeDownloads,
                                onBack = {},
                                engine = engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_content_manager_page").assertIsDisplayed()
            composeRule.onNodeWithTag("content_manager_tabs").assertIsDisplayed()
            composeRule.onNodeWithTag("edition_downloading_spinner").assertIsDisplayed()
            // Verify normalized Arabic language chips render in Arabic with zero raw English language names.
            composeRule.onNodeWithText("العربية").assertIsDisplayed()
            composeRule.onNodeWithText("الإنجليزية").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("Arabic").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("English").fetchSemanticsNodes().isEmpty())
            bridge.close()
        }
    }

    @Test
    fun whatsNewModalRendersAll21PagesAndDismissesOnSkip() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("whats_new_modal_ui"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val catalog = session.repository.getReadingThemeCatalog()
            val pages = WhatsNewController.allPages(engine)
            assertEquals(21, pages.size)
            var dismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        WhatsNewModalContent(pages = pages, appName = "Bayaan", onDismiss = { dismissed = true })
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("whats_new_modal").assertIsDisplayed()
            composeRule.onNodeWithTag("whats_new_dot_indicator").assertIsDisplayed()
            composeRule.onNodeWithTag("whats_new_cta_button").assertIsDisplayed()
            composeRule.onNodeWithTag("whats_new_skip_button").performClick()
            composeRule.waitForIdle()
            assertTrue("Tapping Skip must invoke onDismiss", dismissed)
        }
    }

    @Test
    fun whatsNewPageRenders5Releases3NonTechnicalSectionsAndLocalizedUtcDates() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("whats_new_page_ui"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val catalog = session.repository.getReadingThemeCatalog()
            val releases = engine.settingsChangelogReleases()
            assertEquals(5, releases.size)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        WhatsNewPage(onBack = {}, engine = engine)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_whats_new_page").assertIsDisplayed()
            composeRule.onNodeWithTag("whats_new_release_pills").assertIsDisplayed()
            releases.forEach { rel ->
                composeRule.onNodeWithTag("whats_new_release_${rel.version}").assertExists()
            }
            composeRule.onNodeWithTag("whats_new_section_technical").assertDoesNotExist()
            val enDate = formatUtcReleaseDate(releases.first().releaseDate, LanguageCode.EN, engine)
            val arDate = formatUtcReleaseDate(releases.first().releaseDate, LanguageCode.AR, engine)
            assertTrue("EN UTC date must be non-blank", enDate.isNotBlank())
            assertTrue("AR UTC date must contain Arabic-Indic digits (got: $arDate)", arDate.any { it in '\u0660'..'\u0669' })
        }
    }

    @Test
    fun creditsPageRendersAll6SectionsAndPreservesLatinDigitsInArabic() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("credits_page_ui"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val catalog = session.repository.getReadingThemeCatalog()
            val sections = engine.settingsCreditsSections()
            assertEquals(6, sections.size)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        CreditsPage(onBack = {}, engine = engine)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_credits_page").assertIsDisplayed()
            sections.forEach { section ->
                composeRule.onNodeWithTag("credits_section_${section.id}").performScrollTo().assertIsDisplayed()
            }
            assertTrue(
                "CreditsPage must preserve Latin '4.0' license digits in Arabic UI",
                composeRule.onAllNodesWithText("4.0", substring = true).fetchSemanticsNodes().isNotEmpty(),
            )
        }
    }

    @Test
    fun defaultReciterPageRendersRecitersAndPopsBackOnPhoneSelection() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("default_reciter_page_ui"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val completeReciters = runBlocking { session.repository.getReciters() }.filter { reciter ->
                reciter.rewayat.any { it.surahTotal >= TOTAL_SURAHS || it.surahList.size >= TOTAL_SURAHS }
            }
            assertTrue("Staged assets must contain complete 114-surah reciters", completeReciters.isNotEmpty())
            val targetReciter = completeReciters.first()
            var poppedBack = false

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            DefaultReciterPage(
                                repository = session.repository,
                                bridge = bridge,
                                onBack = { poppedBack = true },
                                hideBackButton = false,
                                engine = engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_default_reciter_page").assertIsDisplayed()
            composeRule.onNodeWithTag("default_reciter_search_input").assertIsDisplayed()
            composeRule.onNodeWithTag("default_reciter_row_${targetReciter.id}").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            runBlocking { bridge.awaitPendingWrites() }
            assertEquals(targetReciter.id, bridge.state.value.defaultReciterId)
            assertTrue("Selecting a reciter on phone must pop back", poppedBack)
            bridge.close()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "ar-rEG-w411dp-h915dp-xxhdpi")
    fun systemLanguagePreservesSystemChoiceOnArabicDeviceAndMultiLocaleMatchesRust() = runBlocking {
        openFastEngine("system_ar_rtl").use { nativeEngine ->
            val engine = nativeEngine.engine
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialChoice = AppLanguageChoice.SYSTEM,
                systemLocaleTags = listOf("ar-EG"),
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var observedDirection: LayoutDirection = LayoutDirection.Ltr
            var observedAllowsLetterSpacing = true

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    val activeStrings = LocalBayaanStrings.current
                    BayaanTheme(
                        readingTheme = catalog.defaultLight,
                        language = activeStrings.language,
                        themeCatalog = catalog,
                    ) {
                        observedDirection = LocalLayoutDirection.current
                        observedAllowsLetterSpacing = activeStrings.allowsLetterSpacing
                        LanguageSettingsPage(
                            bridge = bridge,
                            onLanguageChanged = {},
                            onBack = {},
                            engine = engine,
                            localizationController = i18n,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            assertEquals(AppLanguageChoice.SYSTEM, i18n.languageChoice.value)
            assertEquals(LanguageCode.AR, i18n.activeLanguage.value)
            assertEquals(LayoutDirection.Rtl, observedDirection)
            assertFalse("Arabic SYSTEM UI must disable letter spacing", observedAllowsLetterSpacing)

            // Multi-locale ["fr-FR", "ar-EG"] must match Rust and resolve AR (no first-tag short-circuit).
            val multiResolved = applyLanguageSelection(
                choice = AppLanguageChoice.SYSTEM,
                engine = engine,
                bridge = bridge,
                localizationController = i18n,
                onLanguageChanged = {},
                deviceLocaleTags = listOf("fr-FR", "ar-EG"),
            )
            bridge.awaitPendingWrites()
            assertEquals(LanguageCode.AR, multiResolved)
            assertEquals(LanguageCode.AR, i18n.activeLanguage.value)
            assertEquals("system", engine.getPreference(RustSettingsBridge.KEY_LANGUAGE_PREFERENCE))

            bridge.close()
            repo.close()
        }
    }
}
