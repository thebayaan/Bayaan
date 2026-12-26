package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToKey
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import java.io.File
import kotlin.math.abs
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

/**
 * Robolectric + live-JNI verification suite closing Round 3 A9 Gate 2 `R3-MAJOR-2` for Mushaf sheets:
 * - `MushafSettingsSheet` (`Aa`) renders as a centered elevated `AdaptiveActionSheet` Dialog
 *   (`<= 560dp × 760dp`, horizontally centered, non-bottom-docked) on tablets (`w1280dp-h800dp`),
 *   preserving two-step hardware Back navigation (`ReadingThemeSubScreen` -> Settings -> dismiss).
 * - `MushafAudioOptionsSheet` renders as a centered elevated `AdaptiveActionSheet` Dialog on
 *   tablets and dismisses cleanly on hardware Back / scrim tap.
 * - On phones (`w411dp-h915dp`), both sheets preserve their exact `ModalBottomSheet` presentation
 *   with zero tablet dialog wrappers.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class MushafTabletAdaptiveSheetsRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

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

    private fun assertCenteredTabletCardGeometry() {
        val scrimBounds = composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim")
            .assertIsDisplayed()
            .getUnclippedBoundsInRoot()
        val cardBounds = composeRule.onNodeWithTag("adaptive_sheet_tablet_card")
            .assertIsDisplayed()
            .getUnclippedBoundsInRoot()

        val scrimWidth = (scrimBounds.right - scrimBounds.left).value
        val cardWidth = (cardBounds.right - cardBounds.left).value
        val cardHeight = (cardBounds.bottom - cardBounds.top).value
        val leftMargin = (cardBounds.left - scrimBounds.left).value
        val rightMargin = (scrimBounds.right - cardBounds.right).value
        val bottomMargin = (scrimBounds.bottom - cardBounds.bottom).value

        assertTrue("Expected tablet viewport width >= 1000dp, got $scrimWidth", scrimWidth >= 1000f)
        assertTrue("Expected tablet card width <= 560dp, got $cardWidth", cardWidth <= 560.5f)
        assertTrue("Expected tablet card width >= 360dp, got $cardWidth", cardWidth >= 360f)
        assertTrue("Expected tablet card height <= 760dp, got $cardHeight", cardHeight <= 760.5f)
        assertTrue(
            "Expected tablet card horizontally centered (left=$leftMargin, right=$rightMargin)",
            abs(leftMargin - rightMargin) <= 3f && leftMargin >= 200f,
        )
        assertTrue(
            "Expected tablet card centered above bottom edge (bottomMargin=$bottomMargin)",
            bottomMargin >= 20f,
        )
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun mushafSettingsSheetRendersCenteredTabletDialogWithTwoStepBackNavigation() {
        openFastEngine("mushaf_settings_tablet").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val theme = catalog.defaultLight
            val uiState = MushafUiState(
                currentPage = 42,
                renderer = MushafRenderer.DK_V2,
                rewayah = RewayahId.HAFS,
                themeCatalog = catalog,
                appearanceMode = AppearanceMode.LIGHT,
                activeReadingThemeId = theme.id,
                tajweedEnabled = true,
            )
            var showSettings by mutableStateOf(true)
            var dismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = theme, themeCatalog = catalog) {
                        if (showSettings) {
                            MushafSettingsSheet(
                                uiState = uiState,
                                isTablet = true,
                                onSelectReadingMode = {},
                                onSelectScrollMode = {},
                                onSelectPageDesign = {},
                                onSelectRenderer = {},
                                onSelectRewayah = {},
                                onSelectReadingTheme = {},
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
                                onDismiss = {
                                    dismissed = true
                                    showSettings = false
                                },
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithTag("mushaf_settings_list").assertIsDisplayed()

            // Drill into Reading Theme sub-screen inside tablet AdaptiveActionSheet
            composeRule.onNodeWithTag("mushaf_settings_list").performScrollToKey("reading_theme_nav")
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_settings_reading_theme_row").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("reading_theme_subscreen").assertIsDisplayed()

            // First Back steps back to main MushafSettingsSheet without dismissing dialog
            val dialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull("Expected tablet MushafSettingsSheet ComponentDialog", dialog)
            composeRule.runOnUiThread { dialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertFalse("First Back from Reading Theme must stay inside Settings", dismissed)
            assertTrue(composeRule.onAllNodesWithTag("reading_theme_subscreen").fetchSemanticsNodes().isEmpty())
            composeRule.onNodeWithTag("mushaf_settings_list").assertIsDisplayed()

            // Second Back dismisses tablet MushafSettingsSheet cleanly
            composeRule.runOnUiThread {
                val activeDialog = ShadowDialog.getLatestDialog() as? ComponentDialog
                assertNotNull(activeDialog)
                activeDialog!!.onBackPressedDispatcher.onBackPressed()
            }
            composeRule.waitForIdle()
            assertTrue("Second Back from main MushafSettingsSheet must dismiss dialog", dismissed)
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun mushafAudioOptionsSheetRendersCenteredTabletDialogAndDismissesOnBack() {
        openFastEngine("mushaf_audio_options_tablet").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val theme = catalog.byId("parchment") ?: catalog.defaultLight
            val reciters = listOf( // @ai
                reciterOption("alafasy-hafs", "Mishary Rashid Alafasy", RewayahId.HAFS), // @ai
                reciterOption("husary-warsh", "Mahmoud Khalil Al-Husary", RewayahId.WARSH), // @ai
            ) // @ai
            var showAudioOptions by mutableStateOf(true)
            var dismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = theme, themeCatalog = catalog) {
                        if (showAudioOptions) {
                            MushafAudioOptionsSheet(
                                reciters = reciters,
                                selectedRewayatId = "alafasy-hafs",
                                playbackRate = 1.0f,
                                autoPageTurnEnabled = true,
                                hasActiveAbRepeat = false,
                                defaultRangeStart = VerseKey(2, 255),
                                defaultRangeEnd = VerseKey(2, 256),
                                defaultVerseRepeatCount = 1,
                                defaultRangeRepeatCount = 1,
                                themeSpec = theme,
                                onSelectReciter = {},
                                onSetPlaybackRate = {},
                                onToggleAutoPageTurn = {},
                                onPlayRange = { _, _, _, _, _ -> },
                                onClearAbRepeat = {},
                                onDismiss = {
                                    dismissed = true
                                    showAudioOptions = false
                                },
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithTag("mushaf_reciter_row").performScrollTo() // @ai
            composeRule.onNodeWithText("Mishary Rashid Alafasy").assertIsDisplayed()

            val dialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull("Expected tablet MushafAudioOptionsSheet ComponentDialog", dialog)
            composeRule.runOnUiThread { dialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertTrue("Hardware Back on tablet MushafAudioOptionsSheet must dismiss", dismissed)
        }
    }

    @Test
    fun phoneMushafSettingsAndAudioOptionsPreserveBottomSheetPresentation() {
        openFastEngine("mushaf_phone_sheets_parity").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val theme = catalog.defaultLight
            val uiState = MushafUiState(
                currentPage = 1,
                renderer = MushafRenderer.DK_V2,
                rewayah = RewayahId.HAFS,
                themeCatalog = catalog,
                appearanceMode = AppearanceMode.LIGHT,
                activeReadingThemeId = theme.id,
            )
            var showSettings by mutableStateOf(true)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = theme, themeCatalog = catalog) {
                        if (showSettings) {
                            MushafSettingsSheet(
                                uiState = uiState,
                                isTablet = false,
                                onSelectReadingMode = {},
                                onSelectScrollMode = {},
                                onSelectPageDesign = {},
                                onSelectRenderer = {},
                                onSelectRewayah = {},
                                onSelectReadingTheme = {},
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
                        } else {
                            MushafAudioOptionsSheet(
                                reciters = emptyList(),
                                selectedRewayatId = null,
                                playbackRate = 1.0f,
                                autoPageTurnEnabled = true,
                                hasActiveAbRepeat = false,
                                defaultRangeStart = null,
                                defaultRangeEnd = null,
                                defaultVerseRepeatCount = 1,
                                defaultRangeRepeatCount = 1,
                                themeSpec = theme,
                                onSelectReciter = {},
                                onSetPlaybackRate = {},
                                onToggleAutoPageTurn = {},
                                onPlayRange = { _, _, _, _, _ -> },
                                onClearAbRepeat = {},
                                onDismiss = {},
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("mushaf_settings_list").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithTag("adaptive_sheet_tablet_card").fetchSemanticsNodes().isEmpty())

            showSettings = false
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            assertTrue(composeRule.onAllNodesWithTag("adaptive_sheet_tablet_card").fetchSemanticsNodes().isEmpty())
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun verseActionsSheetRendersCenteredTabletDialogWithTwoStepBackNavigation() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("verse_actions_tablet_adaptive"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = catalog.defaultLight
            var showVerseSheet by mutableStateOf(true)
            var dismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = theme, themeCatalog = catalog) {
                        if (showVerseSheet) {
                            VerseActionsSheet(
                                verseKey = VerseKey(1, 1),
                                pageNumber = 1,
                                isBookmarked = false,
                                activeHighlight = null,
                                repository = session.repository,
                                onPlayVerse = {},
                                onJumpToVerse = {},
                                onDismiss = {
                                    dismissed = true
                                    showVerseSheet = false
                                },
                                initialWordPosition = 1,
                                initialScreen = VerseSheetScreen.WORD_STUDY,
                                wordStudyOnly = false,
                                readingTheme = theme,
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithText("Play from Here").assertDoesNotExist()

            // First hardware Back steps WORD_STUDY -> Actions Hub (MENU) without dismissing tablet dialog
            val dialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull("Expected tablet VerseActionsSheet ComponentDialog", dialog)
            composeRule.runOnUiThread { dialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertFalse("First Back from WORD_STUDY must return to Actions Hub, not dismiss", dismissed)
            composeRule.onNodeWithText("Play from Here").assertIsDisplayed()

            // Second hardware Back dismisses tablet VerseActionsSheet cleanly
            composeRule.runOnUiThread {
                val activeDialog = ShadowDialog.getLatestDialog() as? ComponentDialog
                assertNotNull(activeDialog)
                activeDialog!!.onBackPressedDispatcher.onBackPressed()
            }
            composeRule.waitForIdle()
            assertTrue("Second Back from Actions Hub must dismiss tablet VerseActionsSheet", dismissed)
        }
    }

    @Test
    fun phoneVerseActionsSheetPreservesBottomSheetPresentation() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("verse_actions_phone_adaptive"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = catalog.defaultLight

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = theme, themeCatalog = catalog) {
                        VerseActionsSheet(
                            verseKey = VerseKey(1, 1),
                            pageNumber = 1,
                            isBookmarked = false,
                            activeHighlight = null,
                            repository = session.repository,
                            onPlayVerse = {},
                            onJumpToVerse = {},
                            onDismiss = {},
                            readingTheme = theme,
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Play from Here").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithTag("adaptive_sheet_tablet_card").fetchSemanticsNodes().isEmpty())
        }
    }

    // @ai-start
    private fun reciterOption(id: String, name: String, rewayah: RewayahId) = MushafReciterOption(
        rewayatId = id,
        reciterName = name,
        reciterNameArabic = null,
        rewayahId = rewayah,
        rewayahName = rewayah.shortLabel,
        style = RecitationStyle.MURATTAL,
    )

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w800dp-h360dp-land-xhdpi")
    fun phoneAudioOptionsScrollToRecitersAndPlayTheChosenRange() {
        openFastEngine("mushaf_audio_options_landscape").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val played = mutableListOf<List<Any>>()
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        MushafAudioOptionsSheet(
                            reciters = List(10) { reciterOption("rec-$it", "Reciter $it", RewayahId.WARSH) },
                            selectedRewayatId = "rec-0",
                            playbackRate = 1.0f,
                            autoPageTurnEnabled = true,
                            hasActiveAbRepeat = false,
                            defaultRangeStart = VerseKey(2, 1),
                            defaultRangeEnd = VerseKey(2, 5),
                            defaultVerseRepeatCount = 1,
                            defaultRangeRepeatCount = 1,
                            themeSpec = catalog.defaultLight,
                            onSelectReciter = {},
                            onSetPlaybackRate = {},
                            onToggleAutoPageTurn = {},
                            onPlayRange = { start, end, verse, range, _ -> played.add(listOf<Any>(start, end, verse, range)) },
                            onClearAbRepeat = {},
                            onDismiss = {},
                            isTablet = false,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.onNodeWithTag("mushaf_reciter_row").performScrollTo().performClick()
            composeRule.onNodeWithTag("mushaf_reciter_rec-0").assertIsDisplayed()
            composeRule.onNodeWithTag("mushaf_reciter_picker_back").performClick()
            composeRule.onNodeWithTag("mushaf_verse_repeat_3").performScrollTo().performClick()
            composeRule.onNodeWithTag("mushaf_options_play").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf(listOf<Any>(VerseKey(2, 1), VerseKey(2, 5), 3, 1)), played.toList())
        }
    }

    @Test
    fun bottomBarShowsTheRecitedVerseInArabicDigitsAndLocksPlayWhileLoading() {
        openFastEngine("mushaf_bar_loading").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.AR,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var toggles = 0
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        MushafBottomChromeBar(
                            visible = true,
                            activeSurahName = "البقرة",
                            activePlayingVerse = VerseKey(2, 255),
                            isAudioPlaying = false,
                            isAudioActive = true,
                            themeSpec = catalog.defaultLight,
                            onOpenSearch = {},
                            onTogglePlayPause = { toggles++ },
                            onSkipPrevious = {},
                            onSkipNext = {},
                            onOpenAudioOptions = {},
                            onStopAudio = {},
                            isAudioLoading = true,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("البقرة · ٢:٢٥٥").assertIsDisplayed()
            composeRule.onNodeWithTag("mushaf_transport_play_pause").assertIsNotEnabled().performClick()
            assertEquals(0, toggles)
        }
    }

    @Test
    fun thePageCountsTheBottomBarAtItsRealHeight() {
        openFastEngine("mushaf_bar_height").use { nativeEngine ->
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            composeRule.setContent {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                    MushafBottomChromeBar(
                        visible = true,
                        activeSurahName = "",
                        activePlayingVerse = null,
                        isAudioPlaying = false,
                        isAudioActive = false,
                        themeSpec = catalog.defaultLight,
                        onOpenSearch = {},
                        onTogglePlayPause = {},
                        onSkipPrevious = {},
                        onSkipNext = {},
                        onOpenAudioOptions = {},
                        onStopAudio = {},
                        modifier = Modifier.testTag("bar"),
                    )
                }
            }
            composeRule.waitForIdle()
            val bar = composeRule.onNodeWithTag("bar").getUnclippedBoundsInRoot()
            assertEquals(ToolbarHeight.value, (bar.bottom - bar.top).value, 0.5f)
        }
    }
    // @ai-end
}
