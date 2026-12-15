package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.models.MushafRenderer as FfiMushafRenderer
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import java.io.File
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI integration tests verifying Android's Mushaf FFI contract directly against
 * the real compiled Rust `libbayaan_ffi.so` and real staged parity assets
 * (`/cache/staged-assets/bayaan_data`):
 * - All 4 canonical 604p renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`)
 * - Strict 604-page bounds across every script
 * - All 8 Rewayat (`hafs`, `warsh`, `qalun`, `doori`, `soosi`, `shouba`, `qumbul`, `bazzi`)
 * - Pure-Rust `patchQcfFontVariant` (`v4`, `v4-dark`, `v4-mono`)
 * - `qcfRecordTypefaceLoaded` 24-typeface LRU eviction
 * - Legacy `QCF2\d{3}.ttf` font sweep (`qcfSweepLegacyFonts`)
 * - Rewayah diffs (`getPageRewayahDiffs`), Allah/Rabb spans (`getPageAllahNameSpansColored`),
 *   Theme zebra (`getPageThemeZebraEntries`), Surah banners/decorations (`getPageDecorations`),
 *   and Fatiha Basmala verse-unit selection (`selectVerseUnitsInRange`)
 * - Cooperative `FfiCancellationToken` abort on shaping & search
 */
class MushafRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun allFourCanonicalRenderersAndStrict604PageBoundsWorkOnLiveStagedAssets() = runTest(timeout = 180.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("renderers"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            assertTrue("Expected real Mushaf DBs hydrated from staged assets", session.hydrationReport.mushafLoaded)
            assertTrue("Expected real Mushaf fonts hydrated from staged assets", session.hydrationReport.fontsLoadedCount > 0u)

            // Strict 604-page bounds across all canonical scripts
            for (script in listOf(
                MushafScript.MADANI_1405,
                MushafScript.MADANI_1421,
                MushafScript.INDO_PAK,
                MushafScript.QCF_V2,
            )) {
                assertTrue("$script must allow page 1", repo.validateMushafPage(script, 1))
                assertTrue("$script must allow page 604", repo.validateMushafPage(script, TOTAL_MUSHAF_PAGES))
                assertFalse("$script must reject page 0", repo.validateMushafPage(script, 0))
                assertFalse("$script must reject page 605", repo.validateMushafPage(script, TOTAL_MUSHAF_PAGES + 1))

                val spreadFirst = repo.getPageSpread(script, 1)
                assertEquals(1u.toUShort(), spreadFirst.rightPage)
                assertEquals(2u.toUShort(), spreadFirst.leftPage)
                val spreadLast = repo.getPageSpread(script, TOTAL_MUSHAF_PAGES)
                assertEquals(603u.toUShort(), spreadLast.rightPage)
                assertEquals(604u.toUShort(), spreadLast.leftPage)
            }

            // Shape pages 1, 42, and 604 across all 3 Digital Khatt renderers (dk_v1, dk_v2, dk_indopak)
            for (renderer in listOf(MushafRenderer.DK_V1, MushafRenderer.DK_V2, MushafRenderer.DK_INDOPAK)) {
                for (page in listOf(1, 42, TOTAL_MUSHAF_PAGES)) {
                    val bundle = repo.shapeMushafPageForRenderer(
                        renderer = renderer,
                        rewayah = RewayahId.HAFS,
                        pageNumber = page,
                        viewportWidth = 360f,
                        viewportHeight = 620f,
                        darkMode = false,
                        tajweedEnabled = true,
                    )
                    assertNotNull("Expected shaped bundle for $renderer p$page", bundle)
                    val shaped = requireNotNull(bundle).page
                    assertEquals(page, shaped.pageNumber.toInt())
                    assertTrue("Expected shaped lines on $renderer p$page", shaped.lines.isNotEmpty())
                    val totalGlyphs = shaped.lines.sumOf { it.glyphs.size }
                    assertTrue("Expected rustybuzz glyphs > 0 on $renderer p$page", totalGlyphs > 0)
                }
            }

            // Verify Hafs Tajweed spans are produced on page 1 (Al-Fatihah)
            val fatihaLight = requireNotNull(
                repo.shapeMushafPageForRenderer(
                    renderer = MushafRenderer.DK_V2,
                    rewayah = RewayahId.HAFS,
                    pageNumber = 1,
                    viewportWidth = 360f,
                    viewportHeight = 620f,
                    darkMode = false,
                    tajweedEnabled = true,
                ),
            ).page
            assertTrue(
                "Expected Rust Tajweed spans on Hafs page 1",
                fatihaLight.lines.sumOf { it.tajweedSpans.size } > 0,
            )

            // Verify QCF V4 (qcf_v2) index & em-based page layout across pages 1, 42, 604
            for (page in listOf(1, 42, TOTAL_MUSHAF_PAGES)) {
                val qcfPage = repo.qcfGetPage(page)
                assertNotNull("Expected real FfiQcfPage from qcf-pages.json for p$page", qcfPage)
                assertTrue("Expected QCF lines on p$page", requireNotNull(qcfPage).lines.isNotEmpty())

                val placed = repo.layoutQcfPageByNumber(
                    pageNumber = page,
                    fontTtfBytes = null,
                    contentWidth = 360f,
                    contentHeight = 620f,
                    contentMarginLeft = 8f,
                    paddingTop = 6f,
                    baseLineHeight = 40f,
                    centerOpeningPages = true,
                )
                assertTrue("Expected QCF placed lines for p$page", placed.isNotEmpty())
            }

            // Hafs-only IndoPak gating via Rust resolveMushafRenderer
            val indopakHafs = repo.resolveMushafRenderer(MushafRenderer.DK_INDOPAK, RewayahId.HAFS)
            assertFalse(indopakHafs.hafsOnlyGated)
            assertEquals(FfiMushafRenderer.DK_INDOPAK, indopakHafs.effectiveRenderer)

            val indopakWarsh = repo.resolveMushafRenderer(MushafRenderer.DK_INDOPAK, RewayahId.WARSH)
            assertTrue("IndoPak must be Hafs-only gated for Warsh", indopakWarsh.hafsOnlyGated)
            assertEquals(FfiMushafRenderer.DK_V2, indopakWarsh.effectiveRenderer)
        }
    }

    @Test
    fun allEightRewayatShapeCleanlyAndExposeDiffsAndFatihaBasmalaSemantics() = runTest(timeout = 180.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("rewayat"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            val allMeta = repo.getAllRewayahMeta()
            assertEquals("Must expose all 8 canonical Rewayat", 8, allMeta.size)

            // Every single one of the 8 Rewayat shapes real pages cleanly via rustybuzz
            for (rewayah in RewayahId.entries) {
                val bundle = repo.shapeMushafPageForRenderer(
                    renderer = MushafRenderer.DK_V2,
                    rewayah = rewayah,
                    pageNumber = 1,
                    viewportWidth = 360f,
                    viewportHeight = 620f,
                    darkMode = false,
                    tajweedEnabled = true,
                )
                assertNotNull("Expected shaped page 1 for $rewayah", bundle)
                val shaped = requireNotNull(bundle).page
                assertTrue("Expected lines for $rewayah p1", shaped.lines.isNotEmpty())
                assertTrue("Expected glyphs for $rewayah p1", shaped.lines.sumOf { it.glyphs.size } > 0)
            }

            // Non-Hafs Rewayah diffs (Warsh differs from Hafs on Fatiha 1:4 مَٰلِكِ vs مَلِكِ and page 2)
            val warshDiffsP1 = repo.getPageRewayahDiffs(MushafScript.MADANI_1421, RewayahId.WARSH, 1)
            val warshDiffsP2 = repo.getPageRewayahDiffs(MushafScript.MADANI_1421, RewayahId.WARSH, 2)
            assertNotNull("Expected FfiPageRewayahDiffs on Warsh page 1", warshDiffsP1)
            val totalWarshDiffs = (warshDiffsP1?.wordDiffs?.size ?: 0) + (warshDiffsP2?.wordDiffs?.size ?: 0)
            assertTrue("Expected non-zero Warsh word diffs on pages 1-2, got $totalWarshDiffs", totalWarshDiffs > 0)

            // Verify Bazzi page 1 Silah (#8A4FFF) spans & Qalun diffs/silah across opening pages
            val bazziDiffsP1 = repo.getPageRewayahDiffs(MushafScript.MADANI_1421, RewayahId.BAZZI, 1)
            assertNotNull("Expected FfiPageRewayahDiffs on Bazzi page 1", bazziDiffsP1)
            assertTrue(
                "Expected #8A4FFF Silah spans on Bazzi page 1 (عَلَيْهِمُ / غَيْرِ)",
                requireNotNull(bazziDiffsP1).silahSpans.isNotEmpty(),
            )
            assertTrue(
                "Every Silah span must carry canonical #8A4FFF ARGB",
                bazziDiffsP1.silahSpans.all { it.colorArgb == 0xFF8A_4FFFu },
            )

            val qalunFeatures = (1..5).sumOf { p ->
                val d = repo.getPageRewayahDiffs(MushafScript.MADANI_1421, RewayahId.QALUN, p)
                (d?.wordDiffs?.size ?: 0) + (d?.silahSpans?.size ?: 0)
            }
            assertTrue("Expected non-zero Qalun diffs/silah spans across pages 1..5", qalunFeatures > 0)

            // Verify selectVerseUnitsInRange distinguishes Fatiha unnumbered Basmala (Warsh) vs numbered 1:1 (Hafs)
            val hafsPage1 = repo.getMushafPage(1, MushafScript.MADANI_1421, RewayahId.HAFS)
            val hafsFirstWord = hafsPage1.lines.flatMap { it.words }.first()
            val hafsSelection = repo.selectVerseUnitsInRange(
                script = MushafScript.MADANI_1421,
                rewayah = RewayahId.HAFS,
                pageNumber = 1,
                startWordId = hafsFirstWord.id,
                currentWordId = hafsFirstWord.id,
            )
            assertNotNull(hafsSelection)
            assertFalse("Hafs 1:1 Basmala is numbered", requireNotNull(hafsSelection).isUnnumberedFatihaBasmala)
            assertTrue(hafsSelection.hafsKeys.contains("1:1"))

            val warshPage1 = repo.getMushafPage(1, MushafScript.MADANI_1421, RewayahId.WARSH)
            // Warsh Fatiha Basmala is unnumbered (stored as Hafs 1:1 / Basmala line on page 1)
            val warshWordsP1 = warshPage1.lines.flatMap { it.words }
            val warshBasmalaWord = requireNotNull(
                warshWordsP1.firstOrNull { it.verseKey == VerseKey(1, 1) || it.verseKey == VerseKey(1, 0) },
            ) { "Expected Warsh page 1 Fatiha Basmala word in dk_words_warsh.db" }
            val warshBasmalaSel = repo.selectVerseUnitsInRange(
                script = MushafScript.MADANI_1421,
                rewayah = RewayahId.WARSH,
                pageNumber = 1,
                startWordId = warshBasmalaWord.id,
                currentWordId = warshBasmalaWord.id,
            )
            assertNotNull(warshBasmalaSel)
            assertTrue(
                "Warsh Fatiha Basmala must unconditionally flag isUnnumberedFatihaBasmala",
                requireNotNull(warshBasmalaSel).isUnnumberedFatihaBasmala,
            )

            // Warsh Fatiha Ayah 1 corresponds to Hafs 1:2 ("الحمد لله رب العالمين") — single-unit selection
            val warshAyah1Word = requireNotNull(
                warshWordsP1.firstOrNull { it.verseKey == VerseKey(1, 2) },
            ) { "Expected Warsh page 1 Fatiha Ayah 1 (Hafs 1:2) word" }
            val warshAyah1Sel = requireNotNull(
                repo.selectVerseUnitsInRange(
                    script = MushafScript.MADANI_1421,
                    rewayah = RewayahId.WARSH,
                    pageNumber = 1,
                    startWordId = warshAyah1Word.id,
                    currentWordId = warshAyah1Word.id,
                ),
            )
            assertFalse("Warsh Ayah 1 (Hafs 1:2) is a numbered verse", warshAyah1Sel.isUnnumberedFatihaBasmala)
            assertEquals(listOf("1:2"), warshAyah1Sel.hafsKeys)
        }
    }

    @Test
    fun qcfFontPatcherLruEvictionLegacySweepAndDownloadPlanMatchProductionSpec() = runTest(timeout = 180.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("qcf"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            val docsDir = session.documentsDir.absolutePath

            // 1. patchQcfFontVariant ("v4", "v4-dark", "v4-mono") on valid sfnt COLR/CPAL fixture
            val sourceTtf = StagedRustTestHarness.buildSyntheticColrCpalTtfBytes()
            val v4Bytes = repo.patchQcfFontVariant(sourceTtf, "v4")
            val v4DarkBytes = repo.patchQcfFontVariant(sourceTtf, "v4-dark")
            val v4MonoBytes = repo.patchQcfFontVariant(sourceTtf, "v4-mono")

            assertTrue("v4 must keep source bytes unchanged", sourceTtf.contentEquals(v4Bytes))
            assertFalse("v4-dark must patch CPAL palette colors for dark mode", sourceTtf.contentEquals(v4DarkBytes))
            assertFalse("v4-mono must patch table tags", sourceTtf.contentEquals(v4MonoBytes))

            val monoAscii = String(v4MonoBytes, Charsets.ISO_8859_1)
            assertTrue("v4-mono must rename COLR -> COLX", monoAscii.contains("COLX"))
            assertTrue("v4-mono must rename CPAL -> CPAX", monoAscii.contains("CPAX"))

            val darkAscii = String(v4DarkBytes, Charsets.ISO_8859_1)
            assertTrue("v4-dark must keep COLR table active", darkAscii.contains("COLR"))
            assertTrue("v4-dark must keep CPAL table active", darkAscii.contains("CPAL"))

            // 2. qcfRecordTypefaceLoaded 24-typeface LRU
            for (page in 1..24) {
                val res = repo.qcfRecordTypefaceLoaded(pageNumber = page, variant = "v4", byteSize = 64_000L)
                assertNull("No eviction expected while cache <= 24 (page $page)", res.evictedPage)
                assertEquals(page.toUInt(), res.liveCount)
            }
            val overflow = repo.qcfRecordTypefaceLoaded(pageNumber = 25, variant = "v4", byteSize = 64_000L)
            assertEquals("25th insert must evict LRU page 1", 1u.toUShort(), overflow.evictedPage)
            assertEquals("v4", overflow.evictedVariant)
            assertEquals(24u, overflow.liveCount)
            assertEquals(24u, overflow.capacity)

            // 3. RN v2 continuity path + download plan
            val expectedPath = repo.qcfFontPathForPage(docsDir, 42)
            assertTrue(
                "Expected <docsDir>/qcf-fonts/p42-v4.ttf, got $expectedPath",
                expectedPath.endsWith("/qcf-fonts/p42-v4.ttf"),
            )
            val plan = repo.planQcfPageDownload(docsDir, 42)
            assertEquals(1, plan.specs.size)
            assertTrue(plan.specs.first().url.startsWith("https://"))
            assertTrue(plan.specs.first().finalPath.endsWith("/qcf-fonts/p42-v4.ttf"))

            // 4. Legacy QCF2\d{3}.ttf(.download) sweep preserves current p{page}-v4.ttf
            val qcfDir = File(session.documentsDir, "qcf-fonts").apply { mkdirs() }
            val legacy1 = File(qcfDir, "QCF2001.ttf").apply { writeBytes(ByteArray(256) { 1 }) }
            val legacy2 = File(qcfDir, "QCF2604.ttf.download").apply { writeBytes(ByteArray(512) { 2 }) }
            val currentV4 = File(qcfDir, "p1-v4.ttf").apply { writeBytes(sourceTtf) }

            val report = repo.qcfSweepLegacyFonts(docsDir)
            assertEquals("Must remove both legacy QCF2 files", 2u, report.removedLegacyFiles + report.removedStaleParts)
            assertEquals(768uL, report.freedBytes)
            assertFalse("Legacy QCF2001.ttf must be deleted", legacy1.exists())
            assertFalse("Legacy QCF2604.ttf.download must be deleted", legacy2.exists())
            assertTrue("Current p1-v4.ttf must be preserved", currentV4.exists())
        }
    }

    @Test
    fun overlaysAllahNameSpansThemeZebraDecorationsAndCancellationTokenAbortWork() = runTest(timeout = 180.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("overlays"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository

            // 1. Allah/Rabb colored spans (light vs dark) + word keys
            val allahLight = repo.getPageAllahNameSpansColored(
                script = MushafScript.MADANI_1421,
                rewayah = RewayahId.HAFS,
                pageNumber = 1,
                colorKey = "gold",
                darkMode = false,
            )
            val allahDark = repo.getPageAllahNameSpansColored(
                script = MushafScript.MADANI_1421,
                rewayah = RewayahId.HAFS,
                pageNumber = 1,
                colorKey = "gold",
                darkMode = true,
            )
            assertTrue("Expected Allah/Rabb spans on page 1 (Al-Fatihah)", allahLight.isNotEmpty())
            assertTrue("Expected dark-mode Allah/Rabb spans on page 1", allahDark.isNotEmpty())
            assertNotEquals(
                "Dark & light gold Allah highlight hex should adapt for readability",
                allahLight.first().colorHex,
                allahDark.first().colorHex,
            )
            val allahWordKeys = repo.getPageAllahNameWordKeys(MushafScript.MADANI_1421, RewayahId.HAFS, 1)
            assertTrue("Expected Allah word keys on Al-Fatihah page 1", allahWordKeys.isNotEmpty())

            // 2. Theme zebra entries on page 42 (Surah Al-Baqarah including Ayat al-Kursi)
            val zebra = repo.getPageThemeZebraEntries(MushafScript.MADANI_1421, RewayahId.HAFS, 42)
            assertTrue("Expected real theme zebra entries on page 42", zebra.isNotEmpty())

            // 3. Page decorations (Surah banners, calligraphy glyph, Juz/Hizb, Arabic numeral)
            val decorations = repo.getPageDecorations(
                script = MushafScript.MADANI_1421,
                rewayah = RewayahId.HAFS,
                pageNumber = 1,
                numbering = NumberingSystem.ARAB,
            )
            assertNotNull(decorations)
            assertEquals("١", requireNotNull(decorations).pageNumberLocalized)
            assertTrue("Expected Surah Al-Fatihah banner on page 1", decorations.surahBanners.isNotEmpty())
            assertTrue(decorations.surahBanners.first().qcfCalligraphyChar.isNotEmpty())

            // 4. Cooperative FfiCancellationToken abort on shaping and search
            val cancelledToken = FfiCancellationToken()
            cancelledToken.cancel()
            var shapingCancelled = false
            try {
                repo.shapeMushafPageForRenderer(
                    renderer = MushafRenderer.DK_V2,
                    rewayah = RewayahId.HAFS,
                    pageNumber = 42,
                    viewportWidth = 360f,
                    viewportHeight = 620f,
                    darkMode = false,
                    tajweedEnabled = true,
                    cancel = cancelledToken,
                )
            } catch (_: CancellationException) {
                shapingCancelled = true
            } finally {
                cancelledToken.close()
            }
            assertTrue("Pre-cancelled FfiCancellationToken must abort shaping with CancellationException", shapingCancelled)

            val searchCancel = FfiCancellationToken()
            searchCancel.cancel()
            var searchCancelled = false
            try {
                repo.searchQuranCancellable(query = "الرحمن", limit = 20, offset = 0, cancel = searchCancel)
            } catch (_: CancellationException) {
                searchCancelled = true
            } finally {
                searchCancel.close()
            }
            assertTrue("Pre-cancelled FfiCancellationToken must abort searchQuranCancellable", searchCancelled)
        }
    }
}
