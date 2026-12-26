package com.bayaan.nativeapp.ui.settings

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasImeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import androidx.core.os.LocaleListCompat
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.assertIsNamed
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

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
class SettingsSplitAndLanguageRobolectricTest : SettingsRobolectricTestBase() {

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
            composeRule.onNodeWithTag("default_reciter_search_input").assertIsDisplayed().assertIsNamed()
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
    fun defaultReciterSearchRanksOnlyRecitersWithTheWholeQuran() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("default_reciter_search"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val reciters = runBlocking { session.repository.getReciters() }
            // The best match, Sami Al-Dosari, has recorded 53 surahs and cannot be the default.
            assertEquals("Sami Al-Dosari", reciters.first { it.id == engine.rankReciters("sami dosari", 1u, null).single().reciterId }.name)
            showDefaultReciterPage(session.repository, bridge, engine)
            composeRule.onNodeWithTag("default_reciter_search_input").performTextInput("sami dosari")
            composeRule.waitForIdle()

            val yasser = reciters.first { it.name == "Yasser Al-Dosari" }
            composeRule.onNodeWithTag("default_reciter_row_${yasser.id}").assertIsDisplayed()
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
    fun theLanguagePageDoesNotAskForARestart() = withSettingsHarness("no_restart_note") {
        show { LanguageSettingsPage(bridge = bridge, onLanguageChanged = {}, onBack = {}, engine = engine) }
        composeRule.onNodeWithTag("language_option_en").assertIsDisplayed()
        composeRule.onNodeWithText(text("common:language.restartNote")).assertDoesNotExist()
    }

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
    // @ai-end
}
