package com.bayaan.nativeapp.ui.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafThemeMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BayaanThemeTest {

    private val catalog: ReadingThemeCatalog by lazy {
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            ReadingThemeCatalog.fromFfi(engine.getReadingThemes())
        }
    }

    private fun hex(color: Color) = ColorMath.toHex(color)

    private fun theme(id: String): ReadingThemeSpec = requireNotNull(catalog.byId(id)) { "Missing Rust theme: $id" }

    // ── 14 reading themes hydrated live from Rust `getReadingThemes()` ───────────────────────

    @Test
    fun fourteenReadingThemesSevenLightSevenDark() {
        assertEquals(14, catalog.all.size)
        assertEquals(7, catalog.lightThemes.size)
        assertEquals(7, catalog.darkThemes.size)
        assertTrue(catalog.lightThemes.none { it.isDark })
        assertTrue(catalog.darkThemes.all { it.isDark })
        assertEquals(14, catalog.all.map { it.id }.toSet().size)
    }

    @Test
    fun lightAndDarkListsArePairedPositionally() {
        val expected = listOf(
            "default" to "dark-default",
            "parchment" to "dark-sepia",
            "white" to "oled",
            "sage" to "dark-sage",
            "rose" to "charcoal",
            "cool" to "indigo",
            "sand" to "dark-amber",
        )
        expected.forEachIndexed { index, (light, dark) ->
            assertEquals(light, catalog.lightThemes[index].id)
            assertEquals(dark, catalog.darkThemes[index].id)
            assertEquals(dark, catalog.counterpartOf(catalog.lightThemes[index]).id)
            assertEquals(light, catalog.counterpartOf(catalog.darkThemes[index]).id)
        }
    }

    @Test
    fun everyReadingThemeMatchesProductionPalette() {
        val table = mapOf(
            "default" to listOf("#F4F3EC", "#EDEBE3", "#06151C", "#052C39", "#DCDEDA"),
            "dark-default" to listOf("#050B10", "#06151C", "#FFFFFF", "#B0B0B0", "#050B10"),
            "parchment" to listOf("#F5E6C8", "#EDDCBA", "#2C1810", "#5A3A28", "#E5D4B2"),
            "dark-sepia" to listOf("#140F0A", "#1C1610", "#D4C4A8", "#8A7A60", "#140F0A"),
            "white" to listOf("#FFFFFF", "#F5F5F5", "#1A1A1A", "#666666", "#EEEEEE"),
            "oled" to listOf("#000000", "#0A0A0A", "#E8E8E8", "#808080", "#000000"),
            "sage" to listOf("#E8EBE4", "#DFE3DB", "#1C2B1E", "#4A5C4E", "#D5D9D0"),
            "dark-sage" to listOf("#141A16", "#1A221C", "#C0CCC2", "#6E7E70", "#141A16"),
            "rose" to listOf("#F5ECE8", "#EDE2DD", "#241A18", "#6B4F47", "#E3D8D3"),
            "charcoal" to listOf("#1A1A1A", "#222222", "#E0E0E0", "#888888", "#1A1A1A"),
            "cool" to listOf("#EEF0F2", "#E4E7EA", "#1A1D21", "#5A5F66", "#D9DCE0"),
            "indigo" to listOf("#0E0C18", "#141120", "#D8D4E8", "#7A74A0", "#0E0C18"),
            "sand" to listOf("#F0D59A", "#E8C888", "#1A0800", "#5C3418", "#E0C07A"),
            "dark-amber" to listOf("#150E04", "#1E1508", "#E8D4A8", "#8A6E48", "#150E04"),
        )
        assertEquals(14, table.size)
        table.forEach { (id, values) ->
            val theme = catalog.byId(id)
            assertNotNull("missing theme $id", theme)
            requireNotNull(theme)
            assertEquals(values[0], hex(theme.background))
            assertEquals(values[1], hex(theme.backgroundSecondary))
            assertEquals(values[2], hex(theme.text))
            assertEquals(values[3], hex(theme.textSecondary))
            assertEquals(values[4], hex(theme.card))
        }
    }

    @Test
    fun readingThemeOverridesOnlyFiveTokensRestComeFromBaseScheme() {
        val light = BayaanColors.of(theme("sage"))
        val dark = BayaanColors.of(theme("indigo"))
        assertEquals("#48646B", hex(light.textTertiary))
        assertEquals("#888888", hex(dark.textTertiary))
        assertEquals("#DC2626", hex(light.error))
        assertEquals("#EF4444", hex(dark.error))
        assertEquals("#5645A1", hex(light.accent))
        assertEquals("#00623A", hex(dark.accent))
        assertFalse(light.isDark)
        assertTrue(dark.isDark)
    }

    @Test
    fun legacyMushafThemeModeMapsToProductionThemes() {
        assertEquals("default", MushafThemeMode.LIGHT.resolveIn(catalog).id)
        assertEquals("dark-default", MushafThemeMode.DARK.resolveIn(catalog).id)
        assertEquals("parchment", MushafThemeMode.SEPIA.resolveIn(catalog).id)
        assertEquals("default", MushafThemeMode.PARCHMENT.resolveIn(catalog).id)
    }

    // ── 18 accents + readableAccent ──────────────────────────────────────────────────────────

    @Test
    fun eighteenAccentsWithBlueDefault() {
        assertEquals(18, PrimaryAccent.entries.size)
        assertEquals(18, PrimaryAccent.entries.map { it.color }.toSet().size)
        // @ai-start
        assertEquals(PrimaryAccent.Blue, PrimaryAccent.Default)
        assertEquals("#2196F3", hex(PrimaryAccent.Default.color))
        for (spec in listOf(ReadingThemeSpec.PreHydrationLight, ReadingThemeSpec.PreHydrationDark)) {
            assertEquals("#2196f3", spec.accentHex)
            assertEquals("#2196f3", spec.highlightTintHex)
        }
        // @ai-end
        val expected = mapOf(
            "Blue" to "#2196F3", "Green" to "#4CAF50", "Red" to "#F44336", "Orange" to "#FF9800",
            "Purple" to "#673AB7", "DeepBlue" to "#1565C0", "Teal" to "#009688", "Cyan" to "#00BCD4",
            "Indigo" to "#3F51B5", "DeepOrange" to "#FF5722", "Rose" to "#E91E63", "Amber" to "#FFC107",
            "Brown" to "#795548", "Pink" to "#FF4081", "Lime" to "#CDDC39", "DeepPurple" to "#7E57C2",
            "Slate" to "#607D8B", "Steel" to "#455A64",
        )
        expected.forEach { (name, value) ->
            assertEquals(value, hex(requireNotNull(PrimaryAccent.fromId(name)).color))
        }
    }

    @Test
    fun readableAccentLeavesPassingAccentUntouched() {
        val colors = BayaanColors.of(theme("dark-default"), PrimaryAccent.Green)
        assertEquals(PrimaryAccent.Green.color, colors.readablePrimary)
    }

    @Test
    fun readableAccentReachesWcagContrastOnEveryThemeAndAccent() {
        for (theme in catalog.all) {
            for (accent in PrimaryAccent.entries) {
                val colors = BayaanColors.of(theme, accent)
                val text = colors.readablePrimary
                val icon = colors.readablePrimaryIcon
                assertTrue(
                    "${accent.id} text on ${theme.id}",
                    ColorMath.contrast(text, colors.background) >= TEXT_CONTRAST - 0.001 ||
                        text == colors.text,
                )
                assertTrue(
                    "${accent.id} icon on ${theme.id}",
                    ColorMath.contrast(icon, colors.background) >= ICON_CONTRAST - 0.001 ||
                        icon == colors.text,
                )
            }
        }
    }

    @Test
    fun readableAccentFixesAmberOnLightAndPurpleOnDark() {
        val amberLight = BayaanColors.of(theme("default"), PrimaryAccent.Amber)
        assertTrue(ColorMath.contrast(PrimaryAccent.Amber.color, amberLight.background) < TEXT_CONTRAST)
        assertTrue(amberLight.readablePrimary != PrimaryAccent.Amber.color)

        val purpleDark = BayaanColors.of(theme("dark-default"), PrimaryAccent.Purple)
        assertTrue(ColorMath.contrast(PrimaryAccent.Purple.color, purpleDark.background) < TEXT_CONTRAST)
        assertTrue(purpleDark.readablePrimary != PrimaryAccent.Purple.color)
    }

    @Test
    fun readableAccentFallsBackToTextWhenNothingReads() {
        val grey = Color(0xFF777777)
        val result = readableAccent(
            primary = grey,
            text = grey,
            backgrounds = listOf(Color(0xFF7A7A7A)),
        )
        assertEquals(grey, result)
    }

    // ── Pill / card tokens ───────────────────────────────────────────────────────────────────

    // @ai-start
    /** `FrostedView.tsx` fills the pills with the card colour of `styles/colorSchemes.ts` on Android. */
    @Test
    fun floatingPillFillIsTheCardColour() {
        assertEquals("#DCDEDA", hex(BayaanColors.of(theme("default")).card))
        assertEquals("#050B10", hex(BayaanColors.of(theme("dark-default")).card))
    }
    // @ai-end

    @Test
    fun groupedCardTokensMatchSettingsList() {
        val light = BayaanColors.of(theme("default"))
        val dark = BayaanColors.of(theme("dark-default"))
        assertEquals(Color.White, light.groupedCard)
        assertEquals(0.07f, dark.groupedCard.alpha, 0.005f)
        assertEquals(0.14f, light.groupedSeparator.alpha, 0.005f)
        assertEquals(0.55f, light.groupedHeader.alpha, 0.005f)
        assertEquals(24f, BayaanDimens.GroupedCardRadius.value, 0f)
        assertEquals(100f, BayaanDimens.PillCornerRadius.value, 0f)
        assertEquals(55f, BayaanDimens.TabBarHeight.value, 0f)
        assertEquals(50f, BayaanDimens.MiniPlayerHeight.value, 0f)
        assertEquals(36f, BayaanDimens.MiniPlayerAvatar.value, 0f)
        assertEquals(8f, BayaanDimens.PillElevation.value, 0f) // @ai
    }

    @Test
    fun miniPlayerAvatarIsConcentricWithCapsule() {
        // radius 25 - inset 7 = 18 = avatar / 2
        val radius = BayaanDimens.MiniPlayerHeight.value / 2f
        val inset = BayaanDimens.MiniPlayerPaddingStart.value
        assertEquals(BayaanDimens.MiniPlayerAvatar.value / 2f, radius - inset, 0f)
    }

    // ── Semantic overlays ────────────────────────────────────────────────────────────────────

    @Test
    fun bookmarkHighlightIsTeal034() {
        val c = BayaanSemantic.BookmarkHighlight
        assertEquals(64f / 255f, c.red, 0.005f)
        assertEquals(190f / 255f, c.green, 0.005f)
        assertEquals(190f / 255f, c.blue, 0.005f)
        assertEquals(0.34f, c.alpha, 0.01f)
    }

    @Test
    fun fiveHighlightSwatchesAtThirtyPercent() {
        assertEquals(5, BayaanSemantic.HighlightSwatches.size)
        BayaanSemantic.HighlightSwatches.forEach { assertEquals(0.3f, it.alpha, 0.01f) }
    }

    @Test
    fun tajweedPaletteHasEveryProductionRuleAndLightensInDark() {
        val required = listOf(
            "madda_necessary", "madda_obligatory_mottasel", "madda_obligatory_monfasel", "madda_permissible",
            "madda_normal", "custom-alef-maksora", "ghunnah", "idgham_ghunnah", "idgham_shafawi", "ikhafa",
            "ikhafa_shafawi", "iqlab", "qalaqah", "tafkhim", "idgham_mutajanisayn", "idgham_mutaqaribayn",
            "idgham_wo_ghunnah", "slnt", "ham_wasl", "laam_shamsiyah", "silah",
        )
        required.forEach { assertNotNull(it, TajweedPalette.lightColor(it)) }
        assertEquals("#BF0100", hex(requireNotNull(TajweedPalette.color("madda_necessary", false))))
        assertNull(TajweedPalette.color("unknown_rule", true))
        val lightLum = ColorMath.luminance(requireNotNull(TajweedPalette.color("madda_necessary", false)))
        val darkLum = ColorMath.luminance(requireNotNull(TajweedPalette.color("madda_necessary", true)))
        assertTrue(darkLum > lightLum)
    }

    @Test
    fun allahHighlightFourOptionsWithDarkVariants() {
        assertEquals(4, BayaanSemantic.AllahHighlight.entries.size)
        assertEquals("#A86A00", hex(BayaanSemantic.AllahHighlight.Gold.color(false)))
        assertEquals("#F6C453", hex(BayaanSemantic.AllahHighlight.Gold.color(true)))
        assertEquals(BayaanSemantic.AllahHighlight.Gold, BayaanSemantic.AllahHighlight.fromId("nope"))
    }

    // ── Typography ───────────────────────────────────────────────────────────────────────────

    @Test
    fun noLetterSpacingScriptsAlwaysGetZero() {
        val noSpacing = listOf(
            LanguageCode.AR, LanguageCode.UR, LanguageCode.FA, LanguageCode.BN,
            LanguageCode.HI, LanguageCode.ML, LanguageCode.TA,
        )
        noSpacing.forEach { assertEquals(0.sp, TypographyRules.letterSpacing(it, 1.5.sp)) }
        assertEquals(1.5.sp, TypographyRules.letterSpacing(LanguageCode.EN, 1.5.sp))
        assertEquals(1.5.sp, TypographyRules.letterSpacing(LanguageCode.RU, 1.5.sp))
    }

    @Test
    fun uiFontStrategyFollowsLanguageRegistry() {
        listOf(LanguageCode.AR, LanguageCode.UR, LanguageCode.FA).forEach {
            assertEquals(UiFontStrategy.PLEX_SANS_ARABIC, TypographyRules.uiFontStrategy(it))
        }
        listOf(
            LanguageCode.BN, LanguageCode.HI, LanguageCode.HA,
            LanguageCode.UZ, LanguageCode.ML, LanguageCode.TA,
        ).forEach { assertEquals(UiFontStrategy.SYSTEM, TypographyRules.uiFontStrategy(it)) }
        listOf(
            LanguageCode.EN, LanguageCode.ID, LanguageCode.TR, LanguageCode.FR, LanguageCode.MS,
            LanguageCode.ES, LanguageCode.DE, LanguageCode.RU, LanguageCode.SW, LanguageCode.BS, LanguageCode.NL,
        ).forEach { assertEquals(UiFontStrategy.MANROPE, TypographyRules.uiFontStrategy(it)) }
    }

    @Test
    fun typeScaleClampsOnTablets() {
        assertEquals(1f, TypographyRules.scaleFactor(375f), 0.0001f)
        assertEquals(430f / 375f, TypographyRules.scaleFactor(430f), 0.0001f)
        assertEquals(430f / 375f, TypographyRules.scaleFactor(900f), 0.0001f)
    }
}
