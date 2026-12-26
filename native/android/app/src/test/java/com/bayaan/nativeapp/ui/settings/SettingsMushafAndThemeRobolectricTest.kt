// @ai-generated
package com.bayaan.nativeapp.ui.settings

import androidx.compose.ui.test.assertTextContains
import android.app.Application
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertCountEquals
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
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.Density
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.models.ReadingThemeMode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.QuranInk
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowToast

/** The Mushaf settings and the reading themes. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SettingsMushafAndThemeRobolectricTest : SettingsRobolectricTestBase() {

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
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h340dp-xxhdpi")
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

    // @ai-start
    @Test
    fun theSampleVerseEndsWithTheSignTheReaderDraws() = withSettingsHarness("mushaf_sample") {
        show { Mushaf() }
        composeRule.onNodeWithTag("arabic_font_preview").assertTextContains(" \u06DD\u0661", substring = true)
    }
    // @ai-end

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
            .config[QuranInk].spanStyles.map { it.item.color }.toSet()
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
}
