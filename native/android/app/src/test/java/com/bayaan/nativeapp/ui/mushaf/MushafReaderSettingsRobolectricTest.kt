// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToKey
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.core.view.WindowCompat
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.assertIsNamed
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationStatus
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.arabicLevelToScale
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

/** The reader's settings sheet, playback options and bars as a reader and TalkBack meet them. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-notnight-xxhdpi")
class MushafReaderSettingsRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private fun withEngine(
        language: LanguageCode = LanguageCode.EN,
        block: (UniFfiBayaanNativeEngine, BayaanLocalizationController, ReadingThemeCatalog) -> Unit,
    ) {
        val dir = tempFolder.newFolder()
        UniFfiBayaanNativeEngine(
            initialEngine = BayaanEngine.openFast(
                assetsDir = dir.absolutePath,
                userDbPath = File(dir, "user.db").absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
            assetsRootDir = dir,
        ).use { engine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = language,
            )
            block(engine, i18n, ReadingThemeCatalog.fromFfi(engine.getReadingThemes()))
        }
    }

    private fun show(
        i18n: BayaanLocalizationController,
        catalog: ReadingThemeCatalog,
        content: @Composable () -> Unit,
    ) {
        composeRule.setContent {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, content = content)
            }
        }
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(500L)
        composeRule.waitForIdle()
    }

    private fun showSettings(
        engine: UniFfiBayaanNativeEngine,
        i18n: BayaanLocalizationController,
        catalog: ReadingThemeCatalog,
        state: MushafUiState,
        onAllahColor: (String?) -> Unit = {},
        onFontScale: (Float) -> Unit = {},
        onTransliteration: (Boolean) -> Unit = {},
    ) = show(i18n, catalog) {
        MushafSettingsSheet(
            uiState = state,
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
            onSelectAllahNameColor = onAllahColor,
            onSelectTextWeight = {},
            onSetFontScale = onFontScale,
            onSetTranslationFontScale = {},
            onSetShowTranslationsInVerseMode = {},
            onSetWbwInlineEnabled = {},
            onSetWbwShowTranslation = {},
            onSetWbwShowTransliteration = {},
            onToggleTranslationEdition = {},
            onDismiss = {},
            onSetShowTransliteration = onTransliteration,
            engine = engine.engine,
        )
    }

    private fun scrollTo(key: String) {
        composeRule.onNodeWithTag("mushaf_settings_list").performScrollToKey(key)
        composeRule.waitForIdle()
    }

    private fun edition(id: String, name: String) =
        TranslationEdition(id, "en", name, name, "text", TextDirection.LTR)

    @Test
    fun selectedOptionsAreExposedToTalkBack() = withEngine { engine, i18n, catalog ->
        showSettings(
            engine,
            i18n,
            catalog,
            MushafUiState(
                themeCatalog = catalog,
                activeReadingThemeId = catalog.defaultLight.id,
                scrollMode = MushafScrollMode.HORIZONTAL,
                tajweedEnabled = true,
                allahNameHighlightColorKey = "blue",
                allahNameHighlightOptions = engine.getAllahNameHighlightOptions(),
            ),
        )
        scrollTo("scroll_direction")
        composeRule.onNodeWithText("Horizontal").assertIsSelected()
        composeRule.onNodeWithText("Vertical").assertIsNotSelected()
        scrollTo("highlights_section")
        composeRule.onNodeWithContentDescription("Blue").performScrollTo().assertIsSelected()
        composeRule.onNodeWithContentDescription("Gold").assertIsNotSelected()
        composeRule.onNodeWithText("Thematic Highlighting", substring = true).performScrollTo().assertIsOff()
        scrollTo("font_section")
        composeRule.onNodeWithTag("mushaf_tajweed_toggle").performScrollTo().assertIsOn()
    }

    @Test
    fun highlightReturnsInTheColourChosenLast() = withEngine { engine, i18n, catalog ->
        val chosen = mutableListOf<String?>()
        showSettings(
            engine,
            i18n,
            catalog,
            MushafUiState(themeCatalog = catalog, lastAllahNameColorKey = "emerald"),
            onAllahColor = { chosen.add(it) },
        )
        scrollTo("highlights_section")
        composeRule.onNodeWithText("Highlight Allah / Rabb", substring = true).performScrollTo().performClick()
        assertEquals(listOf<String?>("emerald"), chosen.toList())
    }

    @Test
    fun listModeOffersScrollDirectionTransliterationAndFontLevels() = withEngine { engine, i18n, catalog ->
        val scales = mutableListOf<Float>()
        val transliteration = mutableListOf<Boolean>()
        showSettings(
            engine,
            i18n,
            catalog,
            MushafUiState(
                themeCatalog = catalog,
                readingMode = MushafReadingMode.VERSE_BY_VERSE,
                selectedTranslationIds = listOf("one"),
                availableTranslations = (1..8).map { edition("not-here-$it", "Not here $it") } +
                    edition("one", "Selected edition"),
            ),
            onFontScale = { scales.add(it) },
            onTransliteration = { transliteration.add(it) },
        )
        scrollTo("scroll_direction")
        composeRule.onNodeWithText("Vertical").assertIsDisplayed()
        scrollTo("list_translations")
        composeRule.onNodeWithTag("mushaf_arabic_font_size")
            .performScrollTo()
            .assertContentDescriptionEquals("Arabic Font Size")
            .performSemanticsAction(SemanticsActions.SetProgress) { it(7f) }
        assertEquals(listOf(arabicLevelToScale(7)), scales.toList())
        composeRule.onNodeWithTag("mushaf_list_transliteration").performScrollTo().assertIsOff().performClick()
        assertEquals(listOf(true), transliteration.toList())
        composeRule.onNodeWithText("Selected edition").performScrollTo().assertIsOn()
        assertTrue(composeRule.onAllNodesWithText("Not here 1").fetchSemanticsNodes().isEmpty())
    }

    @Test
    fun warshExplainsBothColoursAndListsTheRewayatWithoutText() = withEngine { engine, i18n, catalog ->
        showSettings(
            engine,
            i18n,
            catalog,
            MushafUiState(themeCatalog = catalog, rewayah = RewayahId.WARSH, showRewayahDiffs = false),
        )
        scrollTo("rewayah_section")
        composeRule.onNodeWithText("colors silah marks", substring = true).performScrollTo().assertIsDisplayed()
        composeRule.onNodeWithTag("mushaf_rewayah_legend_toggle").performScrollTo().performClick()
        composeRule.onNodeWithText("Word variant").performScrollTo().assertIsDisplayed()
        composeRule.onNodeWithText("Silah").performScrollTo().assertIsDisplayed()
        composeRule.onNodeWithTag("mushaf_rewayah_accordion").performScrollTo().performClick()
        composeRule.waitUntil(10_000L) {
            composeRule.onAllNodesWithTag("mushaf_rewayah_unavailable_hisham").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithTag("mushaf_rewayah_unavailable_hisham").performScrollTo().assertIsDisplayed()
    }

    @Test
    fun readingThemePreviewShowsTheRewayahsOwnWords() = withEngine { engine, i18n, catalog ->
        showSettings(
            engine,
            i18n,
            catalog,
            MushafUiState(
                themeCatalog = catalog,
                rewayah = RewayahId.WARSH,
                activeReadingThemeId = catalog.defaultLight.id,
                appearanceMode = AppearanceMode.LIGHT,
            ),
        )
        scrollTo("reading_theme_nav")
        composeRule.onNodeWithTag("mushaf_settings_reading_theme_row").performScrollTo().performClick()
        composeRule.waitForIdle()
        val expected = engine.engine
            .readingThemePreviewContent(com.bayaan.core.models.RewayahId.WARSH)
            .joinedVersesText
        composeRule.waitUntil(10_000L) {
            composeRule.onAllNodesWithTag("reading_theme_surah_verses").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText(expected).assertIsDisplayed()
        composeRule.onNodeWithTag("theme_chip_${catalog.defaultLight.id}").performScrollTo().assertIsSelected()
        composeRule.onNodeWithTag("appearance_mode_light").assertIsSelected()
        composeRule.onNodeWithTag("appearance_mode_dark").assertIsNotSelected()
    }

    @Test
    fun darkSheetOnALightPhoneKeepsLightBarIcons() = withEngine { engine, i18n, catalog ->
        showSettings(
            engine,
            i18n,
            catalog,
            MushafUiState(themeCatalog = catalog, activeReadingThemeId = catalog.defaultDark.id),
        )
        val window = ShadowDialog.getLatestDialog().window!!
        assertFalse(WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars)
    }

    private fun option(id: String, name: String) = MushafReciterOption(
        rewayatId = id,
        reciterName = name,
        reciterNameArabic = null,
        rewayahId = RewayahId.HAFS,
        rewayahName = "Hafs",
        style = RecitationStyle.MURATTAL,
    )

    @Test
    fun reciterPickerSearchesAndReturnsTheChoice() = withEngine { _, i18n, catalog ->
        val selected = mutableListOf<String>()
        show(i18n, catalog) {
            MushafAudioOptionsSheet(
                reciters = listOf(option("husary", "Mahmoud Khalil Al-Husary"), option("ajmi", "Ahmad Al-Ajmi")),
                selectedRewayatId = "husary",
                playbackRate = 1f,
                autoPageTurnEnabled = true,
                hasActiveAbRepeat = false,
                defaultRangeStart = VerseKey(2, 1),
                defaultRangeEnd = VerseKey(2, 5),
                defaultVerseRepeatCount = 1,
                defaultRangeRepeatCount = 1,
                themeSpec = catalog.defaultLight,
                onSelectReciter = { selected.add(it) },
                onSetPlaybackRate = {},
                onToggleAutoPageTurn = {},
                onPlayRange = { _, _, _, _, _ -> },
                onClearAbRepeat = {},
                onDismiss = {},
                isTablet = false,
            )
        }
        composeRule.onNodeWithTag("mushaf_reciter_row").performScrollTo().performClick()
        composeRule.onNodeWithTag("mushaf_reciter_husary").assertIsSelected()
        // @ai-start
        // Only recordings with verse timings are offered (`mushafReciterOptions`), and the picker says so.
        composeRule.onNodeWithText("Reciters with verse-by-verse audio").assertIsDisplayed()
        // @ai-end
        composeRule.onNodeWithTag("mushaf_reciter_search").assertIsNamed().performTextInput("ajmi")
        composeRule.waitForIdle()
        assertTrue(composeRule.onAllNodesWithTag("mushaf_reciter_husary").fetchSemanticsNodes().isEmpty())
        composeRule.onNodeWithTag("mushaf_reciter_ajmi").performClick()
        composeRule.waitForIdle()
        assertEquals(listOf("ajmi"), selected.toList())
        composeRule.onNodeWithTag("mushaf_options_play").assertIsDisplayed()

        composeRule.onNodeWithTag("mushaf_reciter_row").performScrollTo().performClick()
        composeRule.onNodeWithTag("mushaf_reciter_search").performTextInput("zzzz")
        composeRule.waitForIdle()
        composeRule.onNodeWithText("No reciters found").assertIsDisplayed()
    }

    @Test
    fun headerNamesThePageBeforeItsDataLoads() = withEngine(LanguageCode.AR) { _, i18n, catalog ->
        show(i18n, catalog) {
            MushafTopChromeBar(
                visible = true,
                pageNumber = 582,
                decorations = null,
                rewayah = RewayahId.BAZZI,
                themeSpec = catalog.defaultLight,
                onNavigateBack = {},
                onOpenQuickJump = {},
                onOpenSettings = {},
            )
        }
        composeRule.onNodeWithText("٣٠", substring = true).assertIsDisplayed()
        composeRule.onNodeWithText("البزي", substring = true).assertIsDisplayed()
        assertTrue(composeRule.onAllNodesWithText("عن ابن كثير", substring = true).fetchSemanticsNodes().isEmpty())
        composeRule.onNodeWithText("النبإ", substring = true).assertIsDisplayed()
    }

    @Test
    fun aTouchBetweenTheButtonsOfABarStaysOnTheBar() = withEngine { _, i18n, catalog ->
        var pageTaps = 0
        show(i18n, catalog) {
            Box(Modifier.fillMaxSize()) {
                Box(Modifier.fillMaxSize().clickable { pageTaps += 1 })
                MushafTopChromeBar(
                    visible = true,
                    pageNumber = 582,
                    decorations = null,
                    rewayah = RewayahId.HAFS,
                    themeSpec = catalog.defaultLight,
                    onNavigateBack = {},
                    onOpenQuickJump = {},
                    onOpenSettings = {},
                    modifier = Modifier.testTag("bar"),
                )
            }
        }
        composeRule.onNodeWithTag("bar").performTouchInput { click(Offset(centerX, 2f)) }
        composeRule.waitForIdle()
        assertEquals(0, pageTaps)
    }

    @Test
    fun recitingBarHasStopPeekAndHideText() = withEngine { _, i18n, catalog ->
        val calls = mutableListOf<String>()
        show(i18n, catalog) {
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
                recitationOverlayState = MushafRecitationOverlayState(
                    status = MushafRecitationStatus.LISTENING,
                    hideText = true,
                    statusLabel = "Al-Baqarah 2:3",
                ),
                onToggleRecitationMic = { calls.add("mic") },
                onStopRecitation = { calls.add("stop") },
                onPeekAyah = { calls.add("ayah") },
                onPeekWord = { calls.add("word") },
                onToggleRecitationHideText = { calls.add("hide") },
                recitationAvailable = true,
            )
        }
        composeRule.onNodeWithText("Al-Baqarah 2:3").assertIsDisplayed()
        listOf(
            "mushaf_recitation_stop",
            "mushaf_recitation_peek_ayah",
            "mushaf_recitation_peek_word",
            "mushaf_recitation_hide_text",
        ).forEach { composeRule.onNodeWithTag(it).performClick() }
        assertEquals(listOf("stop", "ayah", "word", "hide"), calls.toList())
    }

    @Test
    fun anErrorThatPlayCannotClearOffersAnotherReciter() = withEngine { _, i18n, catalog ->
        var changed = 0
        show(i18n, catalog) {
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
                playbackError = "No verse timings",
                onChangeReciter = { changed++ },
            )
        }
        composeRule.onNodeWithText("No verse timings").assertIsDisplayed()
        composeRule.onNodeWithTag("mushaf_change_reciter").performClick()
        assertEquals(1, changed)
        assertTrue(composeRule.onAllNodesWithTag("mushaf_bottom_play_idle").fetchSemanticsNodes().isEmpty())
    }
}
