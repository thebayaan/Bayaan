package com.bayaan.nativeapp.ui.surahs

import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI verification of Surahs tab parity against the real staged Rust `BayaanEngine`:
 * - All 114 surahs loaded from Rust
 * - Exact 3-way sort (`ASC`, `DESC`, `REVELATION`)
 * - All 30 Juz sections + sticky header indices (present on `ASC`/`DESC`, strictly absent on `REVELATION`)
 * - `surahOfTheDay`, `lastReadSurahForPage`, `meshPaletteForSurah(1..114)`
 * - Complete 114-surah calligraphic `SurahGlyphMap` PUA coverage (zero octagram icons)
 */
class SurahsRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun all114SurahsThreeWaySortAnd30JuzHeadersFromRust() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("surahs_3way_sort"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            val allSurahs = engine.surahs()
            assertEquals("Catalog must contain exactly 114 surahs", 114, allSurahs.size)
            assertEquals(1, allSurahs.first().id.toInt())
            assertEquals(114, allSurahs.last().id.toInt())

            // 30 Juz sections
            val allJuz = engine.allJuzSections()
            assertEquals("Quran must expose all 30 Juz sections", 30, allJuz.size)
            assertEquals(1, allJuz.first().juz.toInt())
            assertEquals(30, allJuz.last().juz.toInt())
            assertEquals(1, allJuz.first().startPage.toInt())
            assertTrue(
                "Juz 30 English label should reference 'Amma",
                engine.juzDisplayName(30u, false).contains("Amma", ignoreCase = true),
            )

            // 1. ASC sort with 28 distinct sticky Juz headers (no Surah starts in Juz 2 or Juz 5)
            val ascBuilt = engine.buildSurahListItems(
                mode = FfiSurahSortMode.ASC,
                surahIdsOverride = null,
                isListView = true,
                numColumns = 1u,
                juzHeaders = true,
            )
            val ascHeaders = ascBuilt.items.filterIsInstance<FfiSurahListRow.JuzHeader>()
            val ascSurahIds = ascBuilt.items
                .filterIsInstance<FfiSurahListRow.SurahRow>()
                .flatMap { row -> row.surahIds.map { it.toInt() } }
            assertEquals(28, ascHeaders.size)
            assertEquals(28, ascBuilt.stickyIndices.size)
            assertEquals((1..114).toList(), ascSurahIds)

            // 2. DESC sort with 28 distinct sticky Juz headers
            val descBuilt = engine.buildSurahListItems(
                mode = FfiSurahSortMode.DESC,
                surahIdsOverride = null,
                isListView = true,
                numColumns = 1u,
                juzHeaders = true,
            )
            val descHeaders = descBuilt.items.filterIsInstance<FfiSurahListRow.JuzHeader>()
            val descSurahIds = descBuilt.items
                .filterIsInstance<FfiSurahListRow.SurahRow>()
                .flatMap { row -> row.surahIds.map { it.toInt() } }
            assertEquals(28, descHeaders.size)
            assertEquals((114 downTo 1).toList(), descSurahIds)

            // 3. REVELATION order — strictly NO Juz headers; Surah 96 (Al-'Alaq) first
            val revBuilt = engine.buildSurahListItems(
                mode = FfiSurahSortMode.REVELATION,
                surahIdsOverride = null,
                isListView = true,
                numColumns = 1u,
                juzHeaders = false,
            )
            val revHeaders = revBuilt.items.filterIsInstance<FfiSurahListRow.JuzHeader>()
            val revSurahIds = revBuilt.items
                .filterIsInstance<FfiSurahListRow.SurahRow>()
                .flatMap { row -> row.surahIds.map { it.toInt() } }
            assertEquals(0, revHeaders.size)
            assertEquals(114, revSurahIds.size)
            assertEquals(96, revSurahIds.first())
            assertEquals((1..114).toSet(), revSurahIds.toSet())
            assertNotEquals(ascSurahIds, revSurahIds)

            // Multi-column Card Grid mode
            val cardGrid = engine.buildSurahListItems(
                mode = FfiSurahSortMode.ASC,
                surahIdsOverride = null,
                isListView = false,
                numColumns = 2u,
                juzHeaders = true,
            )
            val cardIds = cardGrid.items
                .filterIsInstance<FfiSurahListRow.SurahRow>()
                .flatMap { row -> row.surahIds.map { it.toInt() } }
            assertEquals((1..114).toList(), cardIds)

            // listSurahsSorted parity
            val sortedSections = engine.listSurahsSorted(FfiSurahSortMode.ASC)
            assertEquals(114, sortedSections.sumOf { it.surahs.size })
        }
    }

    @Test
    fun heroSurahOfTheDayLastReadAndMeshPalettesFromRust() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("surahs_hero_mesh"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            val sotd = engine.surahOfTheDay(buildLocalTimeContext()).toInt()
            assertTrue("surahOfTheDay must be in 1..114, got $sotd", sotd in 1..114)

            assertEquals(1, engine.lastReadSurahForPage(1u, null).toInt())
            assertEquals(2, engine.lastReadSurahForPage(2u, null).toInt())
            assertEquals(18, engine.lastReadSurahForPage(293u, 18u).toInt())

            for (id in 1..114) {
                val palette = engine.meshPaletteForSurah(id.toUShort())
                assertEquals("Surah $id mesh palette must have 4 hex stops", 4, palette.colors.size)
                palette.colors.forEach { hex ->
                    assertTrue("Invalid mesh hex color '$hex'", hex.startsWith("#") && hex.length == 7)
                }
            }
        }
    }

    @Test
    fun surahGlyphMapCoversAll114SurahsWithUniquePuaCodepoints() {
        assertEquals((1..114).toSet(), SurahGlyphMap.allMappedSurahIds())
        val glyphs = (1..114).map { SurahGlyphMap.glyphFor(it) }
        assertEquals("All 114 surahs must have distinct PUA glyphs", 114, glyphs.toSet().size)
        glyphs.forEach { glyph ->
            assertEquals(1, glyph.length)
            val cp = glyph[0].code
            assertTrue("Glyph codepoint 0x${cp.toString(16)} must be in PUA E900..E972", cp in 0xE900..0xE972)
        }
        // Verify specific non-contiguous slots from develop-ref/utils/surahGlyphMap.ts
        assertEquals("\uE904", SurahGlyphMap.glyphFor(1))
        assertEquals("\uE902", SurahGlyphMap.glyphFor(48))
        assertEquals("\uE900", SurahGlyphMap.glyphFor(59))
        assertEquals("\uE972", SurahGlyphMap.glyphFor(114))
        assertFalse(SurahGlyphMap.glyphFor(999).isNotEmpty())
    }

    @Test
    fun formatLocalizedJuzHeaderMatchesEnglishUppercaseAndArabicEasternDigits() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("surahs_localized_juz"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val enStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.EN,
            ).strings.value

            assertEquals("JUZ 1", formatLocalizedJuzHeader(1, enStrings))
            assertEquals("JUZ 15", formatLocalizedJuzHeader(15, enStrings))
            assertEquals("JUZ 'AMMA", formatLocalizedJuzHeader(30, enStrings))

            val arStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.AR,
            ).strings.value

            val arJuz1 = formatLocalizedJuzHeader(1, arStrings)
            val arJuz15 = formatLocalizedJuzHeader(15, arStrings)
            val arJuz30 = formatLocalizedJuzHeader(30, arStrings)
            assertEquals("الجزء ١", arJuz1)
            assertEquals("الجزء ١٥", arJuz15)
            assertEquals("جزء عمّ", arJuz30)
            assertFalse("Arabic Juz header must not contain ASCII digits: $arJuz15", arJuz15.any { it in '0'..'9' })
        }
    }
}
