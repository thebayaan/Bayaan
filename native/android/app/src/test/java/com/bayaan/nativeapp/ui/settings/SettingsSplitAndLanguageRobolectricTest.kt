package com.bayaan.nativeapp.ui.settings

import android.app.Application
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.net.ConnectivityManager
import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.UploadFile
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasImeAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Density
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
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.ReadingThemeMode
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.Reciter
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
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.resilience.ExternalLinkLaunchResult
import com.bayaan.nativeapp.ui.resilience.PlayReviewHelper
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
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
            // @ai-start
            // Warsh's data marks silah too, and the legend stays when the differences are switched off.
            composeRule.onNodeWithText("Silah").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText(
                i18n.strings.value.get("settings:mushafSettings.legendV2.descriptions.silahDifference"),
            ).performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("Show Differences").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertFalse(bridge.state.value.rewayahHighlights)
            composeRule.onNodeWithTag("mushaf_rewayah_legend_toggle").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("Silah").performScrollTo().assertIsDisplayed()
            // @ai-end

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
            // @ai-start
            composeRule.onNodeWithTag("about_app_icon")
                .assertContentDescriptionEquals(engine.settingsAboutMetadata().appName)
            // @ai-end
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

    // @ai-start
    private class RecordingDownloads(installedIds: Set<String> = emptySet()) : DownloadsController {
        override val tasks = MutableStateFlow<List<DownloadTask>>(emptyList())
        override val installed: StateFlow<Set<String>> = MutableStateFlow(installedIds)
        override val enqueueFailures = MutableSharedFlow<String>(extraBufferCapacity = 4)
        val enqueued = mutableListOf<String>()
        override fun enqueueEdition(identifier: String) {
            enqueued += identifier
        }
        override fun removeEdition(identifier: String) = Unit

        /** `<action> <id>` of each row action, and whether any ran on the main thread. */
        val rowActions = CopyOnWriteArrayList<String>()

        @Volatile
        var actedOnMain = false

        /** Runs before an action is recorded, so a test can hold it. */
        @Volatile
        var beforeAct: (String) -> Unit = {}
        private fun act(action: String) {
            if (Looper.myLooper() == Looper.getMainLooper()) actedOnMain = true
            beforeAct(action)
            rowActions += action
        }
        override fun pause(id: String) = act("pause $id")
        override fun resume(id: String) = act("resume $id")
        override fun cancel(id: String) = act("cancel $id")

        fun emit(id: String, state: DownloadState, done: Long = 1, total: Long = 2) {
            tasks.value = listOf(
                DownloadTask(id, id, "", StorageCategory.TRANSLATIONS, done, total, state),
            )
        }
    }

    private fun showContentManager(
        session: StagedRustSession,
        downloads: DownloadsController,
        language: LanguageCode,
    ) {
        val engine = session.nativeEngine.engine
        val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, language)
        val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
        val catalog = session.repository.getReadingThemeCatalog()
        composeRule.setContent {
            CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = language, themeCatalog = catalog) {
                        ContentManagerPage(
                            repository = session.repository,
                            bridge = bridge,
                            downloads = downloads,
                            onBack = {},
                            engine = engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun countInRow(rowTag: String, matcher: SemanticsMatcher): Int =
        composeRule.onAllNodes(matcher and hasAnyAncestor(hasTestTag(rowTag)), useUnmergedTree = true)
            .fetchSemanticsNodes().size

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aTafsirWithOneSurahStaysAmongTheDownloadsUntilAllAreThere() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("tafsir_incomplete"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val downloads = RecordingDownloads(installedIds = setOf("16"))
            downloads.emit("tafseer_group:16", DownloadState.RUNNING)
            showContentManager(session, downloads, LanguageCode.AR)
            val strings = BayaanLocalizationController(
                UniFfiRustI18nBridge { session.nativeEngine.engine },
                LanguageCode.AR,
            ).strings.value
            val delete = hasContentDescription(strings.get("common:actions.delete"))
            val download = hasContentDescription(strings.get("common:actions.download"))
            val spinner = hasTestTag("edition_downloading_spinner")

            composeRule.onNodeWithTag("installed_edition_16").assertDoesNotExist()
            assertEquals(1, countInRow("remote_edition_16", spinner))
            assertEquals(1, countInRow("remote_edition_16", hasText(strings.localizeDigits("50%"))))
            assertEquals(0, countInRow("remote_edition_16", delete))

            downloads.emit("tafseer_group:16", DownloadState.FAILED)
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("installed_edition_16").assertDoesNotExist()
            assertEquals(0, countInRow("remote_edition_16", spinner))
            assertEquals(1, countInRow("remote_edition_16", download))
            // Nothing was asked for on this visit, so an old failure stays quiet.
            composeRule.onNodeWithText(strings.get("home:translations.downloadFailedTitle")).assertDoesNotExist()

            downloads.emit("tafseer_group:16", DownloadState.COMPLETED)
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("installed_edition_16").assertExists()
            composeRule.onNodeWithTag("remote_edition_16").assertDoesNotExist()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aDownloadThatFailsOrCannotStartSaysSo() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_failure"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val id = tag.removePrefix("remote_edition_")
            val spinner = hasTestTag("edition_downloading_spinner")

            fun expectFailureMessage() {
                composeRule.waitForIdle()
                composeRule.onNodeWithText("Download Failed").assertExists()
                composeRule.onNodeWithText("Unable to download this translation", substring = true).assertExists()
                composeRule.onNodeWithText("OK").performClick()
                composeRule.waitForIdle()
                composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
            }

            // The spinner shows before any task exists, and a second tap does not enqueue again.
            row.performClick()
            composeRule.waitForIdle()
            row.performClick()
            composeRule.waitForIdle()
            assertEquals(listOf(id), downloads.enqueued)
            assertEquals(1, countInRow(tag, spinner))

            downloads.emit("translation:$id", DownloadState.RUNNING)
            composeRule.waitForIdle()
            downloads.emit("translation:$id", DownloadState.FAILED)
            expectFailureMessage()
            assertEquals(0, countInRow(tag, spinner))

            // Retrying over the old FAILED task spins again; no download could be started.
            row.performClick()
            composeRule.waitForIdle()
            assertEquals(1, countInRow(tag, spinner))
            composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
            assertTrue(downloads.enqueueFailures.tryEmit(id))
            expectFailureMessage()
            assertEquals(0, countInRow(tag, spinner))

            val connectivity = ApplicationProvider.getApplicationContext<Context>()
                .getSystemService(ConnectivityManager::class.java)
            shadowOf(connectivity).setDefaultNetworkActive(false)
            row.performClick()
            expectFailureMessage()
            assertEquals(listOf(id, id), downloads.enqueued)
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aDownloadShowsItsPercentageBesideTheSpinner() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_progress"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val id = tag.removePrefix("remote_edition_")
            fun assertShown(percent: String) {
                composeRule.waitForIdle()
                assertEquals(1, countInRow(tag, hasText(percent)))
            }

            // Asked for, but no task yet.
            row.performClick()
            assertShown("0%")
            downloads.emit("translation:$id", DownloadState.RUNNING, done = 2, total = 5)
            assertShown("40%")
            // The size is not always known.
            downloads.emit("translation:$id", DownloadState.RUNNING, done = 9, total = 0)
            assertShown("0%")
            downloads.emit("translation:$id", DownloadState.FAILED, done = 2, total = 5)
            composeRule.waitForIdle()
            assertEquals(0, countInRow(tag, hasText("40%")))
            composeRule.onNodeWithText("OK").performClick()
            composeRule.waitForIdle()

            // A retry does not show what the failed attempt had reached.
            row.performClick()
            assertShown("0%")
        }
    }

    @Test
    fun aTafsirPercentageCountsChaptersNotTheEstimatedBytes() {
        fun group(subtitle: String, state: DownloadState = DownloadState.RUNNING) = listOf(
            // Two thirds of the estimated bytes are in while only the first chapter is done.
            DownloadTask("tafseer_group:16", "", subtitle, StorageCategory.TRANSLATIONS, 2, 3, state),
        )

        assertEquals(1, editionProgressPercent("16", true, group("1/114")))
        assertEquals(50, editionProgressPercent("16", true, group("57/114")))
        assertEquals(0, editionProgressPercent("16", true, group("57/114", DownloadState.FAILED)))
    }

    @Test
    fun theDataMigrationRowIgnoresTheQueueOfAWidgetOnAFreshInstall() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_row"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val widgets = context.getSharedPreferences(
                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            val sqliteDir = File(context.filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR)
            val annotations = File(sqliteDir, "verse-annotations.db")
            widgets.edit()
                .putString("pendingTasbeeh", """[{"dhikrId":"91","count":11,"day":"2026-11-19","reset":false}]""")
                .commit()
            try {
                val runner = EngineLegacyMigrationRunner(engine)
                assertFalse(
                    "A widget's own queue is no evidence of RN data",
                    runBlocking { runner.hasLegacyData(LegacyInventory.buildAndroidMigrationPaths(context)) },
                )
                val asked = AtomicInteger()
                val countingRunner = object : LegacyMigrationRunner by runner {
                    override suspend fun isCompleted(): Boolean {
                        asked.incrementAndGet()
                        return runner.isCompleted()
                    }
                }
                fun migrator() = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge(engine),
                    discovery = AndroidLegacyMigrationDiscovery(context),
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                )
                val current = mutableStateOf(migrator())
                val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
                val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
                val catalog = session.repository.getReadingThemeCatalog()
                composeRule.setContent {
                    CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                        BayaanLocalizationProvider(controller = i18n) {
                            BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                                SettingsScreen(
                                    repository = session.repository,
                                    onLanguageChanged = {},
                                    settingsBridge = bridge,
                                    engine = engine,
                                    migrationRunner = countingRunner,
                                    localizationController = i18n,
                                    upgradeMigrator = current.value,
                                )
                            }
                        }
                    }
                }
                composeRule.waitUntil(10_000L) {
                    composeRule.waitForIdle()
                    asked.get() > 0
                }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("hub_row_migration").assertDoesNotExist()

                sqliteDir.mkdirs()
                SQLiteDatabase.openOrCreateDatabase(annotations, null).use { db ->
                    db.execSQL(
                        "CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, " +
                            "surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL)",
                    )
                    db.execSQL("INSERT INTO bookmarks VALUES ('b1', '2:255', 2, 255, 1730000000000)")
                }
                current.value = migrator()
                composeRule.waitUntil(10_000L) {
                    composeRule.waitForIdle()
                    composeRule.onAllNodesWithTag("hub_row_migration").fetchSemanticsNodes().isNotEmpty()
                }
            } finally {
                widgets.edit().clear().commit()
                annotations.delete()
            }
        }
    }

    @Test
    fun aVerifiedImportHidesRerunAndReportsLowerCountsAsRemovals() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_verified"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            var itemsRemoved = false
            val stagedBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport {
                    val real = realBridge.verifyAndroidRnV2Migration(paths)
                    if (!itemsRemoved) return real
                    return real.copy(
                        passed = false,
                        categories = listOf(FfiCategoryVerification("bookmarks", 5u, 4u, false, null)),
                        mismatches = listOf("category 'bookmarks' count mismatch: source=5, migrated=4"),
                    )
                }
            }
            fun migrator() = AndroidUpgradeMigrator(
                engine = stagedBridge,
                discovery = AndroidLegacyMigrationDiscovery(context),
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )
            val current = mutableStateOf(migrator())
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        key(current.value) {
                            MigrationPage(
                                runner = null,
                                onBack = {},
                                upgradeMigrator = current.value,
                                settingsBridge = bridge,
                                engine = engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitUntil(30_000L) {
                composeRule.waitForIdle()
                current.value.state.value is AndroidUpgradeState.Completed
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").assertDoesNotExist()

            // A later visit in a new process knows only what UserDb says.
            itemsRemoved = true
            current.value = migrator()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").assertDoesNotExist()
            composeRule.onNodeWithTag("migration_verify_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            // Said once for the report and once on the category that lost rows.
            composeRule.onAllNodesWithText("Items removed since the import").assertCountEquals(2)
            composeRule.onNodeWithText("Some counts are now lower", substring = true)
                .performScrollTo()
                .assertIsDisplayed()
            composeRule.onNodeWithText("CHANGED SINCE IMPORT").assertExists()
            composeRule.onNodeWithText("VERIFICATION MISMATCHES").assertDoesNotExist()
            composeRule.onNodeWithTag("migration_error_banner").assertDoesNotExist()
            bridge.close()
        }
    }

    @Test
    fun mushafSettingsReadsAndWritesTheReadingAidsThroughTheRepository() {
        openFastEngine("mushaf_reading_aids").use { nativeEngine ->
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
            assertFalse(repo.observeReadingAids().value.showTransliteration)
            composeRule.onNodeWithTag("mushaf_list_transliteration_toggle").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertTrue(repo.observeReadingAids().value.showTransliteration)
            composeRule.onNodeWithTag("translit_font_level").assertExists()

            // Changed from the player or the reader: the page follows.
            runBlocking { repo.updateReadingAids(FfiReadingAidsPatch(showTransliteration = false)) }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("translit_font_level").assertDoesNotExist()

            bridge.close()
            repo.close()
        }
    }
    // @ai-end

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
            // @ai-start
            composeRule.onNodeWithTag("whats_new_app_icon").assertIsDisplayed()
            // @ai-end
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

    // @ai-start
    private fun showDefaultReciterPage(
        repository: BayaanRepository,
        bridge: RustSettingsBridge,
        engine: BayaanEngine,
    ) {
        val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
        val catalog = repository.getReadingThemeCatalog()
        composeRule.setContent {
            CompositionLocalProvider(LocalBayaanRepository provides repository) {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        DefaultReciterPage(
                            repository = repository,
                            bridge = bridge,
                            onBack = {},
                            hideBackButton = true,
                            engine = engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
        }
        composeRule.waitForIdle()
    }

    @Test
    fun defaultReciterPageShowsTheBuiltInReciterUntilOneIsPickedAndSavesHafs() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("default_reciter_fallback"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val reciters = runBlocking { session.repository.getReciters() }
            val builtIn = reciters.first { it.id == BUILT_IN_DEFAULT_RECITER_ID }
            val abdulbasit = reciters.first { it.name.startsWith("Abdulbasit") }
            assertEquals(RewayahId.WARSH, abdulbasit.rewayat.first().rewayahId)
            showDefaultReciterPage(session.repository, bridge, engine)

            val card = composeRule.onNodeWithTag("default_reciter_current").assertIsDisplayed()
            card.assert(hasAnyDescendant(hasText(builtIn.name)))
            assertNull("The fallback must not be saved as a pick", bridge.state.value.defaultReciterId)

            val search = composeRule.onNodeWithTag("default_reciter_search_input")
            search.assert(hasImeAction(ImeAction.Search))
            search.performTextInput("Abdulbasit")
            composeRule.waitForIdle()
            search.performImeAction()
            composeRule.onNodeWithTag("default_reciter_row_${abdulbasit.id}")
                .assert(hasText("${abdulbasit.rewayat.size} rewayat available"))
                .performClick()
            composeRule.waitForIdle()
            runBlocking { bridge.awaitPendingWrites() }

            assertEquals(abdulbasit.id, bridge.state.value.defaultReciterId)
            assertEquals(
                abdulbasit.rewayat.first { it.rewayahId == RewayahId.HAFS }.id,
                engine.getAppSettings().defaultRewayatId,
            )
            card.assert(hasAnyDescendant(hasText(abdulbasit.name)))
            card.assert(hasAnyDescendant(hasText("Hafs", substring = true)))
            bridge.close()
        }
    }

    @Test
    fun defaultReciterPageWaitsForTheFirstLaunchUnpackingInsteadOfSayingNoReciters() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("default_reciter_unpacking"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val hydrated = MutableStateFlow(false)
            val repository = object : BayaanRepository by session.repository {
                override val isHydrated: StateFlow<Boolean> = hydrated
                override suspend fun getReciters(): List<Reciter> =
                    if (hydrated.value) session.repository.getReciters() else emptyList()
            }
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val noResults = engine.translate("settings:defaultReciter.noResults")
            composeRule.mainClock.autoAdvance = false
            showDefaultReciterPage(repository, bridge, engine)
            composeRule.mainClock.advanceTimeBy(500)
            composeRule.onNodeWithText(noResults).assertDoesNotExist()
            composeRule.onNodeWithTag("default_reciter_current").assertDoesNotExist()

            hydrated.value = true
            composeRule.mainClock.autoAdvance = true
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("default_reciter_current").assertIsDisplayed()
            composeRule.onNodeWithText(noResults).assertDoesNotExist()
            assertTrue(
                composeRule.onAllNodes(hasTestTagPrefix("default_reciter_row_")).fetchSemanticsNodes().isNotEmpty(),
            )
            bridge.close()
        }
    }

    private fun hasTestTagPrefix(prefix: String) = SemanticsMatcher("test tag starts with $prefix") { node ->
        node.config.getOrNull(SemanticsProperties.TestTag)?.startsWith(prefix) == true
    }
    // @ai-end

    // @ai-start
    /** A live engine, repository, settings bridge and English strings around [block]. */
    private fun withSettingsHarness(name: String, block: SettingsHarness.() -> Unit) {
        openFastEngine(name).use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val bridge = RustSettingsBridge(repo, { nativeEngine.engine }, Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            try {
                SettingsHarness(nativeEngine.engine, repo, bridge, i18n, catalog).block()
            } finally {
                bridge.close()
                repo.close()
            }
        }
    }

    private class SettingsHarness(
        val engine: BayaanEngine,
        val repo: RustBayaanRepository,
        val bridge: RustSettingsBridge,
        val i18n: BayaanLocalizationController,
        val catalog: ReadingThemeCatalog,
    ) {
        fun text(key: String) = i18n.strings.value.get(key)

        @androidx.compose.runtime.Composable
        fun Themed(content: @androidx.compose.runtime.Composable () -> Unit) {
            CompositionLocalProvider(LocalBayaanRepository provides repo) {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, content = content)
                }
            }
        }

        @androidx.compose.runtime.Composable
        fun Screen() = SettingsScreen(
            repository = repo,
            onLanguageChanged = {},
            settingsBridge = bridge,
            engine = engine,
            localizationController = i18n,
        )

        @androidx.compose.runtime.Composable
        fun Mushaf() = MushafSettingsPage(
            repository = repo,
            bridge = bridge,
            onOpenReadingTheme = {},
            onBack = {},
            engine = engine,
            ioDispatcher = Dispatchers.Unconfined,
        )
    }

    private fun SettingsHarness.show(content: @androidx.compose.runtime.Composable () -> Unit) {
        composeRule.setContent { Themed(content) }
        composeRule.waitForIdle()
    }

    private fun click(tag: String) {
        composeRule.onNodeWithTag(tag).performScrollTo().performClick()
        composeRule.waitForIdle()
    }

    private fun goBack() {
        composeRule.onNodeWithTag("settings_subpage_back_button").performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun theHubThemePickerChangesOnlyTheModeAndSaysWhichOneIsOn() = withSettingsHarness("hub_mode") {
        val light = catalog.lightThemes[2].id
        val dark = catalog.darkThemes[4].id
        bridge.update {
            it.copy(readingThemeId = light, darkReadingThemeId = dark, appearanceMode = AppearanceMode.LIGHT)
        }
        show { Screen() }

        composeRule.onNodeWithTag("theme_picker_light").assertIsSelected()
        composeRule.onNodeWithTag("theme_picker_dark").assertIsNotSelected().performClick()
        composeRule.waitForIdle()

        composeRule.onNodeWithTag("theme_picker_dark").assertIsSelected()
        assertEquals(AppearanceMode.DARK, bridge.state.value.appearanceMode)
        assertEquals(light, bridge.state.value.readingThemeId)
        assertEquals(dark, bridge.state.value.darkReadingThemeId)
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-night-xxhdpi")
    fun readingThemePagePairsOnlyWhenTheLookChanges() = withSettingsHarness("reading_theme_pairing") {
        val light = catalog.lightThemes[2].id
        val dark = catalog.darkThemes[4].id
        bridge.update {
            it.copy(readingThemeId = light, darkReadingThemeId = dark, appearanceMode = AppearanceMode.LIGHT)
        }
        show {
            ReadingThemePage(
                repository = repo,
                bridge = bridge,
                onBack = {},
                engine = engine,
                ioDispatcher = Dispatchers.Unconfined,
            )
        }
        fun segment(key: String) = composeRule.onNode(
            hasText(text(key)) and hasAnyAncestor(hasTestTag("reading_theme_mode_segmented")),
        )
        composeRule.onNodeWithTag("reading_theme_chip_$light").assertIsSelected()
        segment("settings:readingTheme.light").assertIsSelected()

        // Forced Light on a dark device: System has nothing to pair with yet.
        segment("settings:readingTheme.system").assertIsNotSelected().performClick()
        composeRule.waitForIdle()
        segment("settings:readingTheme.system").assertIsSelected()
        assertEquals(AppearanceMode.SYSTEM, bridge.state.value.appearanceMode)
        assertEquals(light, bridge.state.value.readingThemeId)
        assertEquals(dark, bridge.state.value.darkReadingThemeId)

        bridge.update { it.copy(appearanceMode = AppearanceMode.LIGHT) }
        composeRule.waitForIdle()
        val paired = engine.switchReadingThemeMode(currentId = light, targetMode = ReadingThemeMode.DARK).id
        assertNotEquals(dark, paired)
        segment("settings:readingTheme.dark").performClick()
        composeRule.waitForIdle()
        assertEquals(paired, bridge.state.value.darkReadingThemeId)
        assertEquals(light, bridge.state.value.readingThemeId)
        composeRule.onNodeWithTag("reading_theme_chip_$paired").assertIsSelected()
    }

    @Test
    fun theOpenSettingsPageSurvivesLeavingTheTab() = withSettingsHarness("restore_page") {
        val restoration = StateRestorationTester(composeRule)
        restoration.setContent { Themed { Screen() } }
        composeRule.waitForIdle()
        click("hub_row_${SettingsRoutes.STORAGE}")
        composeRule.onNodeWithTag("settings_storage_page").assertIsDisplayed()

        restoration.emulateSavedInstanceStateRestore()
        composeRule.waitForIdle()

        composeRule.onNodeWithTag("settings_storage_page").assertIsDisplayed()
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h500dp-xxhdpi")
    fun goingBackKeepsTheHubsScrollAndAReopenedPageStartsAtTheTop() = withSettingsHarness("hub_scroll") {
        val sections = engine.settingsCreditsSections()
        val first = "credits_section_${sections.first().id}"
        val creditsRow = "hub_row_${SettingsRoutes.CREDITS}"
        show { Screen() }
        composeRule.onNodeWithTag(creditsRow).assertIsNotDisplayed()

        click(creditsRow)
        composeRule.onNodeWithTag("credits_section_${sections.last().id}").performScrollTo()
        composeRule.onNodeWithTag(first).assertIsNotDisplayed()
        goBack()

        composeRule.onNodeWithTag(creditsRow).assertIsDisplayed().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag(first).assertIsDisplayed()
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h400dp-xxhdpi")
    fun comingBackFromReadingThemeKeepsTheMushafSettingsScroll() = withSettingsHarness("mushaf_scroll") {
        val row = "mushaf_open_reading_theme_row"
        show { Screen() }
        click("hub_row_${SettingsRoutes.MUSHAF_SETTINGS}")
        composeRule.onNodeWithTag(row).assertIsNotDisplayed()
        click(row)
        composeRule.onNodeWithTag("settings_reading_theme_page").assertIsDisplayed()
        goBack()
        composeRule.onNodeWithTag(row).assertIsDisplayed()
    }

    private fun textLayout(node: androidx.compose.ui.semantics.SemanticsNode): TextLayoutResult {
        val results = mutableListOf<TextLayoutResult>()
        composeRule.runOnUiThread { node.config[SemanticsActions.GetTextLayoutResult].action?.invoke(results) }
        return results.single()
    }

    /** No line dropped or ellipsised. */
    private fun assertNothingCutOff() {
        composeRule.onAllNodes(
            SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult),
            useUnmergedTree = true,
        ).fetchSemanticsNodes().forEach { node ->
            val layout = textLayout(node)
            // Not hasVisualOverflow: the rebuilt layout of a short label reports a width overflow.
            val cut = layout.multiParagraph.didExceedMaxLines ||
                (0 until layout.lineCount).any { layout.isLineEllipsized(it) }
            assertFalse("Cut off: ${layout.layoutInput.text}", cut)
        }
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    @Config(sdk = [34], application = Application::class, qualifiers = "w360dp-h800dp-xhdpi")
    fun longSettingsTextsAreShownWhole() = withSettingsHarness("no_ellipsis") {
        var page by mutableStateOf(0)
        val appName = engine.settingsAboutMetadata().appName
        val analytics = i18n.strings.value.format("settings:index.analytics.description", mapOf("appName" to appName))
        show {
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, fontScale = 1.3f),
            ) {
                when (page) {
                    0 -> Screen()
                    1 -> CreditsPage(onBack = {}, engine = engine)
                    else -> TabletSettingsListColumn(
                        isSplitMode = false,
                        selectedRoute = null,
                        appearanceMode = AppearanceMode.SYSTEM,
                        analyticsConsent = true,
                        appName = appName,
                        canRateApp = true,
                        showMigrationRow = true,
                        onSelectAppearanceMode = {},
                        onSelectRoute = {},
                        onOpenExternalLink = {},
                        onToggleAnalyticsConsent = {},
                        modifier = Modifier.width(280.dp),
                    )
                }
            }
        }
        val note = composeRule.onNodeWithText(analytics, useUnmergedTree = true).fetchSemanticsNode()
        assertFalse(textLayout(note).hasVisualOverflow)

        page = 1
        composeRule.waitForIdle()
        val tanzil = composeRule.onNodeWithText("CC BY 3.0", substring = true, useUnmergedTree = true)
            .fetchSemanticsNode()
        assertTrue("The credit must need more than the old three lines", textLayout(tanzil).lineCount > 3)
        assertFalse(textLayout(tanzil).hasVisualOverflow)

        page = 2
        composeRule.waitForIdle()
        assertNothingCutOff()
    }

    @Test
    fun talkBackCanReadAndChangeTheMushafSettings() = withSettingsHarness("mushaf_a11y") {
        bridge.update { it.copy(tajweed = false, allahHighlight = AllahHighlight.GOLD, fontScale = 1.0f) }
        runBlocking { repo.updateReadingAids(FfiReadingAidsPatch(showTransliteration = true)) }
        show { Mushaf() }

        composeRule.onNodeWithTag("mushaf_view_mode_mushaf").assertIsSelected()
        composeRule.onNodeWithTag("mushaf_view_mode_list").assertIsNotSelected()
        composeRule.onNodeWithTag("mushaf_tajweed_toggle").assertIsOff()
        click("mushaf_tajweed_toggle")
        composeRule.onNodeWithTag("mushaf_tajweed_toggle").assertIsOn()
        composeRule.onNodeWithTag("allah_swatch_gold").assertIsSelected()
            .assertContentDescriptionEquals(text("content:allahHighlight.gold"))
        composeRule.onNodeWithTag("allah_swatch_rose").assertIsNotSelected()
            .assertContentDescriptionEquals(text("content:allahHighlight.rose"))

        val arabic = composeRule.onNodeWithTag("arabic_font_adjuster")
        arabic.assertContentDescriptionEquals(text("settings:mushafSettings.arabicFontSize"))
        arabic.performSemanticsAction(SemanticsActions.SetProgress) { it(6f) }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("arabic_font_level").assertTextEquals("6")
        listOf("arabic_font_minus", "arabic_font_plus").forEach { tag ->
            composeRule.onNodeWithTag(tag)
                .assert(SemanticsMatcher.keyIsDefined(SemanticsProperties.HideFromAccessibility))
        }
        composeRule.onNodeWithTag("translit_font_adjuster").assertContentDescriptionEquals(
            text("settings:mushafSettings.transliteration") + ", " + text("settings:mushafSettings.fontSize"),
        )

        // A switch row is one control that says its own state.
        val thematic = composeRule.onNodeWithTag("mushaf_thematic_toggle")
        val showThemes = bridge.state.value.showThemes
        if (showThemes) thematic.assertIsOn() else thematic.assertIsOff()
        click("mushaf_thematic_toggle")
        if (showThemes) thematic.assertIsOff() else thematic.assertIsOn()
        assertEquals(!showThemes, bridge.state.value.showThemes)
        composeRule.onNodeWithTag("mushaf_list_transliteration_toggle").assertIsOn()
        listOf("mushaf_thematic_toggle", "mushaf_list_transliteration_toggle").forEach { tag ->
            composeRule.onAllNodes(isToggleable() and hasAnyAncestor(hasTestTag(tag)), useUnmergedTree = true)
                .assertCountEquals(0)
        }
    }

    @Test
    fun talkBackSaysWhichLanguageAndReciterMethodAreSelected() = withSettingsHarness("selected_state") {
        bridge.update { it.copy(languageChoice = AppLanguageChoice.EN, askEveryTime = false) }
        var page by mutableStateOf(0)
        show {
            if (page == 0) {
                LanguageSettingsPage(bridge = bridge, onLanguageChanged = {}, onBack = {}, engine = engine)
            } else {
                ReciterChoicePage(bridge = bridge, onBack = {})
            }
        }
        composeRule.onNodeWithTag("language_option_en").assertIsSelected()
        composeRule.onNodeWithTag("language_option_ar").assertIsNotSelected()

        page = 1
        composeRule.waitForIdle()
        val method = "reciter_choice_${BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT}"
        composeRule.onNodeWithTag(method).assertIsNotSelected().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag(method).assertIsSelected()
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    @Config(sdk = [34], application = Application::class, qualifiers = "w360dp-h480dp-xhdpi")
    fun aLongTourPageScrollsToItsLastLine() = withSettingsHarness("tour_scroll") {
        val longest = engine.settingsWhatsNewAllPages()
            .maxByOrNull { text(it.descriptionI18nKey).length }!!
        show {
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, fontScale = 2f),
            ) {
                WhatsNewModalContent(pages = listOf(longest), appName = "Bayaan", onDismiss = {})
            }
        }
        val description = composeRule.onNodeWithTag("whats_new_page_description_0")
        fun bottom() = description.getUnclippedBoundsInRoot().bottom
        val dotsTop = composeRule.onNodeWithTag("whats_new_dot_indicator").getUnclippedBoundsInRoot().top
        assertTrue("The page must be too long for this window", bottom() > dotsTop)

        composeRule.onNode(
            SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange) and
                hasAnyDescendant(hasTestTag("whats_new_page_description_0")),
        ).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 100_000f) }
        composeRule.waitForIdle()

        description.assertIsDisplayed()
        assertTrue(bottom() <= dotsTop)
    }

    @Test
    fun everyTourAndChangelogIconHasItsOwnDrawing() = withSettingsHarness("tour_icons") {
        val pages = engine.settingsWhatsNewAllPages().filter { it.icon != "app-icon" }
            .map { it.icon to it.customIconName }
        val highlights = engine.settingsChangelogReleases()
            .flatMap { release -> release.highlights.map { it.icon to null } }
        (pages + highlights).forEach { (icon, custom) ->
            assertNotEquals("$icon / $custom", Icons.Outlined.AutoAwesome, resolveWhatsNewIcon(icon, custom))
        }
        assertEquals(Icons.Outlined.UploadFile, resolveWhatsNewIcon("cloud-upload-outline", null))
        assertEquals(Icons.Outlined.BookmarkBorder, resolveWhatsNewIcon("bookmark-outline", null))
        assertEquals(
            BayaanMushafIcons.StackedVolumes,
            resolveWhatsNewIcon("language-outline", "StackedVolumesIcon"),
        )
    }

    @Test
    fun storageRowActionsRunOffTheMainThreadAndAFailedDownloadCanBeRetried() =
        withSettingsHarness("storage_row_actions") {
            val downloads = RecordingDownloads()
            fun task(id: String, state: DownloadState) =
                DownloadTask(id, id, "", StorageCategory.AUDIO, 1, 2, state)
            show {
                StoragePageContent(
                    snapshot = null,
                    isLoading = false,
                    isClearingDownloads = false,
                    isClearingCache = false,
                    feedbackBanner = null,
                    activeDownloads = listOf(
                        task("running", DownloadState.RUNNING),
                        task("failed", DownloadState.FAILED),
                    ),
                    downloads = downloads,
                    engine = engine,
                    hideBackButton = false,
                    onBack = {},
                    onRequestRemoveDownloads = {},
                    onRequestClearCache = {},
                )
            }
            fun acts(node: androidx.compose.ui.test.SemanticsNodeInteraction, expected: String) {
                node.performScrollTo().performClick()
                composeRule.waitUntil(20_000) {
                    composeRule.waitForIdle()
                    expected in downloads.rowActions
                }
            }
            // A second action waits for the first, as it did when both ran in the click handler.
            val release = CountDownLatch(1)
            downloads.beforeAct = { if (it == "pause running") release.await(10, TimeUnit.SECONDS) }
            composeRule.onNodeWithContentDescription(text("common:actions.pause")).performScrollTo().performClick()
            composeRule.onNodeWithContentDescription(text("common:actions.retry")).performScrollTo().performClick()
            composeRule.waitForIdle()
            Thread.sleep(300)
            assertEquals(emptyList<String>(), downloads.rowActions.toList())
            release.countDown()
            composeRule.waitUntil(20_000) {
                composeRule.waitForIdle()
                downloads.rowActions.size == 2
            }
            assertEquals(listOf("pause running", "resume failed"), downloads.rowActions.toList())
            acts(composeRule.onAllNodesWithContentDescription(text("common:actions.cancel"))[1], "cancel failed")
            assertFalse(downloads.actedOnMain)
        }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aPausedEditionSaysSoAndATapResumesIt() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("paused_edition"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val id = tag.removePrefix("remote_edition_")

            downloads.emit("translation:$id", DownloadState.PAUSED)
            composeRule.waitForIdle()
            assertEquals(1, countInRow(tag, hasContentDescription("Play")))
            assertEquals(0, countInRow(tag, hasContentDescription("Download")))

            row.performClick()
            composeRule.waitForIdle()
            // The spinner holds until the resumed task is seen.
            assertEquals(listOf(id), downloads.enqueued)
            assertEquals(1, countInRow(tag, hasTestTag("edition_downloading_spinner")))
        }
    }
    // @ai-end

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

    // @ai-start
    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w360dp-h640dp-xhdpi")
    fun theTourIsACardOverTheDimmedAppAndItsButtonsStayOnIt() = withSettingsHarness("tour_card") {
        val pages = engine.settingsWhatsNewAllPages()
        show { WhatsNewModalContent(pages = pages, appName = "Bayaan", onDismiss = {}) }

        val window = composeRule.onNodeWithTag("whats_new_modal").getUnclippedBoundsInRoot()
        val card = composeRule.onNodeWithTag("whats_new_card").getUnclippedBoundsInRoot()
        assertTrue("narrower than the window: $card in $window", card.width < window.width - 40.dp)
        assertTrue("no taller than 72% of it: $card", card.bottom - card.top <= (window.bottom - window.top) * 0.72f + 1.dp)
        assertTrue("centred: $card", card.left > window.left && card.top > window.top && card.bottom < window.bottom)
        listOf("whats_new_skip_button", "whats_new_dot_indicator", "whats_new_cta_button").forEach { tag ->
            val part = composeRule.onNodeWithTag(tag).assertIsDisplayed().getUnclippedBoundsInRoot()
            assertTrue(
                "$tag is on the card: $part in $card",
                part.left >= card.left && part.right <= card.right && part.top >= card.top && part.bottom <= card.bottom,
            )
        }

        composeRule.onNodeWithTag("whats_new_page_title_0").assertIsDisplayed()
        composeRule.onNodeWithTag("whats_new_cta_button").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("whats_new_page_title_1").assertIsDisplayed()
        composeRule.onNodeWithTag("whats_new_page_title_0").assertIsNotDisplayed()
    }

    @Test
    fun theTourCardAndItsDotsFitTheWindow() {
        assertEquals(312.dp, whatsNewCardSize(360.dp, 640.dp, 1f).width)
        assertEquals(420.dp, whatsNewCardSize(900.dp, 1200.dp, 1f).width)
        assertEquals(461f, whatsNewCardSize(360.dp, 640.dp, 1f).height.value, 1f)
        assertEquals(1f, whatsNewDotFit(5, 240.dp), 0f)
        // 20 gaps of 8 + 6 and the wide dot: 300dp for 21 pages.
        assertEquals(0.8f, whatsNewDotFit(21, 240.dp), 0.001f)
    }

    @Test
    fun theTourDialogDimsOnlyOnceAndSettles() = withSettingsHarness("tour_dialog") {
        val pages = engine.settingsWhatsNewAllPages()
        show { WhatsNewModal(pages = pages, appName = "Bayaan", onDismiss = {}) }

        composeRule.onNodeWithTag("whats_new_card").assertIsDisplayed()
        val window = org.robolectric.shadows.ShadowDialog.getLatestDialog().window!!
        assertEquals("the content draws the scrim", 0f, window.attributes.dimAmount, 0f)
        val bars = androidx.core.view.WindowCompat.getInsetsController(window, window.decorView)
        assertFalse("light icons over the scrim", bars.isAppearanceLightStatusBars)
    }

    @Test
    fun theLanguagePageDoesNotAskForARestart() = withSettingsHarness("no_restart_note") {
        show { LanguageSettingsPage(bridge = bridge, onLanguageChanged = {}, onBack = {}, engine = engine) }
        composeRule.onNodeWithTag("language_option_en").assertIsDisplayed()
        composeRule.onNodeWithText(text("common:language.restartNote")).assertDoesNotExist()
    }

    @Test
    fun theAboutPageShowsTheVersionWithoutTheBuildNumber() = withSettingsHarness("about_version") {
        show { AboutPage(onBack = {}, engine = engine) }
        val label = i18n.strings.value.format(
            "settings:version.label",
            mapOf("version" to com.bayaan.nativeapp.BuildConfig.VERSION_NAME),
        )
        composeRule.onNodeWithText(label).assertExists()
    }

    @Test
    fun aReadingThemeChipIsReadAsItsNameOnly() = withSettingsHarness("chip_semantics") {
        show {
            ReadingThemePage(
                repository = repo,
                bridge = bridge,
                onBack = {},
                engine = engine,
                ioDispatcher = Dispatchers.Unconfined,
            )
        }
        composeRule.onNodeWithTag("reading_theme_chip_${catalog.lightThemes[0].id}").assertExists()
        composeRule.onAllNodesWithText("ب", useUnmergedTree = true).assertCountEquals(0)
    }

    @Test
    fun theArabicSampleShowsTajweedAndTheDivineNameColour() = withSettingsHarness("arabic_sample") {
        show { Mushaf() }
        fun colours() = composeRule.onNodeWithTag("arabic_font_preview").fetchSemanticsNode()
            .config[SemanticsProperties.Text].single().spanStyles.map { it.item.color }.toSet()
        assertEquals(emptySet<androidx.compose.ui.graphics.Color>(), colours())

        val gold = allahHighlightColor(AllahHighlight.GOLD, engine.allahNameHighlightOptions(), isDark = false)!!
        bridge.update { it.copy(allahHighlight = AllahHighlight.GOLD) }
        composeRule.waitForIdle()
        assertTrue("the divine name is coloured: ${colours()}", gold in colours())

        bridge.update { it.copy(allahHighlight = AllahHighlight.OFF, tajweed = true) }
        composeRule.waitForIdle()
        assertTrue("tajweed adds rule colours: ${colours()}", colours().size > 1)
        assertFalse(gold in colours())
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aTapThatNothingAnswersStopsSpinning() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_unanswered"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val spinner = hasTestTag("edition_downloading_spinner")

            row.performClick()
            composeRule.waitForIdle()
            assertEquals(1, countInRow(tag, spinner))

            composeRule.mainClock.advanceTimeBy(DOWNLOAD_ANSWER_TIMEOUT_MS + 500)
            composeRule.waitForIdle()
            assertEquals(0, countInRow(tag, spinner))
            composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aDownloadThatFailedWhileThePageWasClosedIsReportedWhenItOpensAgain() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_failed_closed"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val downloads = RecordingDownloads()
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val open = mutableStateOf(true)
            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            if (open.value) {
                                ContentManagerPage(
                                    repository = session.repository,
                                    bridge = bridge,
                                    downloads = downloads,
                                    onBack = {},
                                    engine = engine,
                                    ioDispatcher = Dispatchers.Unconfined,
                                )
                            }
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val id = row.fetchSemanticsNode().config[SemanticsProperties.TestTag].removePrefix("remote_edition_")
            row.performClick()
            composeRule.waitForIdle()
            downloads.emit("translation:$id", DownloadState.RUNNING)
            composeRule.waitForIdle()

            open.value = false
            composeRule.waitForIdle()
            downloads.emit("translation:$id", DownloadState.FAILED)
            open.value = true
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Download Failed").assertExists()
            composeRule.onNodeWithText("OK").performClick()
            // Reported once: the next visit says nothing.
            open.value = false
            composeRule.waitForIdle()
            open.value = true
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
            bridge.close()
        }
    }
    // @ai-end

    // @ai-start
    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun thePhoneToggleRowIsOneSwitchWithItsNameAndState() = withSettingsHarness("phone_toggle") {
        show { Screen() }
        composeRule.onAllNodes(isToggleable(), useUnmergedTree = true).assertCountEquals(1)
        val row = composeRule.onNodeWithTag("settings_analytics_toggle")
        row.assert(hasText(text("settings:index.analytics.title")))
        row.assertIsOn().performClick()
        composeRule.waitForIdle()
        row.assertIsOff()
        // The hub's appearance buttons say the option's name once.
        composeRule.onNodeWithTag("theme_picker_light")
            .assert(SemanticsMatcher.keyNotDefined(SemanticsProperties.ContentDescription))
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun theTabletListSaysThePageOnShowItsHeadingsAndTheAnalyticsState() = withSettingsHarness("tablet_list") {
        var split by mutableStateOf(true)
        val consentChanges = mutableListOf<Boolean>()
        show {
            TabletSettingsListColumn(
                isSplitMode = split,
                selectedRoute = SettingsRoutes.STORAGE,
                appearanceMode = AppearanceMode.SYSTEM,
                analyticsConsent = true,
                appName = "Bayaan",
                canRateApp = true,
                showMigrationRow = false,
                onSelectAppearanceMode = {},
                onSelectRoute = {},
                onOpenExternalLink = {},
                onToggleAnalyticsConsent = { consentChanges += it },
            )
        }
        composeRule.onNodeWithTag("split_row_${SettingsRoutes.STORAGE}").assertIsSelected()
        composeRule.onNodeWithTag("split_row_${SettingsRoutes.MUSHAF_SETTINGS}").assertIsNotSelected()
        val heading = SemanticsMatcher.keyIsDefined(SemanticsProperties.Heading)
        composeRule.onNodeWithText(text("common:tabs.settings")).assert(heading)
        composeRule.onNodeWithText(text("settings:index.sections.audio").uppercase()).assert(heading)

        composeRule.onAllNodes(isToggleable(), useUnmergedTree = true).assertCountEquals(1)
        val analytics = composeRule.onNodeWithTag("settings_analytics_toggle")
        analytics.assert(hasText(text("settings:index.analytics.title")))
        analytics.assertIsOn().performScrollTo().performClick()
        composeRule.waitForIdle()
        assertEquals(listOf(false), consentChanges)

        // The stacked list has no page on show.
        split = false
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("hub_row_${SettingsRoutes.STORAGE}")
            .assert(SemanticsMatcher.keyNotDefined(SemanticsProperties.Selected))
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun theReleaseStripSaysWhichReleaseIsShownAndArabicDatesStartWithTheDay() =
        withSettingsHarness("release_pills") {
            val releases = engine.settingsChangelogReleases()
            show { WhatsNewPage(onBack = {}, engine = engine) }
            fun pill(index: Int) = composeRule.onNodeWithTag("whats_new_release_${releases[index].version}")
            pill(0).assertIsSelected()
            pill(1).assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            pill(1).assertIsSelected()
            pill(0).assertIsNotSelected()

            assertEquals("October 18, 2026", formatUtcReleaseDate("2026-10-18", LanguageCode.EN, null))
            assertEquals(
                "\u0661\u0668 \u0623\u0643\u062a\u0648\u0628\u0631 \u0662\u0660\u0662\u0666",
                formatUtcReleaseDate("2026-10-18", LanguageCode.AR, engine),
            )
        }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
    fun theReadingThemeMiniatureIgnoresTheSystemFontSize() = withSettingsHarness("preview_font_scale") {
        show {
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, fontScale = 2f),
            ) {
                ReadingThemePage(
                    repository = repo,
                    bridge = bridge,
                    onBack = {},
                    engine = engine,
                    ioDispatcher = Dispatchers.Unconfined,
                )
            }
        }
        val texts = composeRule.onAllNodes(
            SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult) and
                hasAnyAncestor(hasTestTag("reading_theme_preview_card")),
            useUnmergedTree = true,
        ).fetchSemanticsNodes()
        assertTrue("The basmala and the verses must be shown", texts.size >= 2)
        texts.forEach { assertEquals(1f, textLayout(it).layoutInput.density.fontScale, 0f) }
        val card = composeRule.onNodeWithTag("reading_theme_preview_card").getUnclippedBoundsInRoot()
        val verses = composeRule.onNodeWithTag("reading_theme_surah_verses", useUnmergedTree = true)
            .getUnclippedBoundsInRoot()
        assertTrue("Verses end at ${verses.bottom}, the card at ${card.bottom}", verses.bottom <= card.bottom)
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aFailedOrUnsizedDownloadSaysSoOnTheStoragePage() = withSettingsHarness("storage_row_states") {
        fun task(id: String, state: DownloadState, done: Long, total: Long) =
            DownloadTask(id, id, "", StorageCategory.AUDIO, done, total, state)
        val strings = i18n.strings.value
        show {
            StoragePageContent(
                snapshot = null,
                isLoading = false,
                isClearingDownloads = false,
                isClearingCache = false,
                feedbackBanner = null,
                activeDownloads = listOf(
                    task("failed", DownloadState.FAILED, 1, 2),
                    task("waiting", DownloadState.QUEUED, 0, 0),
                ),
                downloads = RecordingDownloads(),
                engine = engine,
                hideBackButton = false,
                onBack = {},
                onRequestRemoveDownloads = {},
                onRequestClearCache = {},
            )
        }
        composeRule.onNodeWithText("Download Failed").assertExists()
        composeRule.onNodeWithContentDescription(text("common:actions.retry")).assertExists()
        // Only the waiting row has a bar, and it names no size.
        composeRule.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo))
            .assertCountEquals(1)
        composeRule.onAllNodesWithText("/", substring = true).assertCountEquals(0)

        val unsized = downloadTaskByteLabel(task("a", DownloadState.RUNNING, 1_258_291, 0), engine, strings)
        assertTrue(unsized.isNotEmpty())
        assertFalse(unsized, "/" in unsized)
        assertEquals("", downloadTaskByteLabel(task("b", DownloadState.QUEUED, 0, 0), engine, strings))
        assertTrue("/" in downloadTaskByteLabel(task("c", DownloadState.RUNNING, 1, 2), engine, strings))
    }
    // @ai-end
}
