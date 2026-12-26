// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.core.ffi.FfiShapedLine
import com.bayaan.core.models.MushafLineType
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.hifz.MushafRecitationActiveWord
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationRevealCursor
import com.bayaan.nativeapp.ui.hifz.MushafRecitationStatus
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.hifz.recitationOverlayColors
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MushafPageLayoutTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun withRepository(block: suspend (BayaanRepository) -> Unit) = runTest(timeout = 10.minutes) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            seedSampleTranslationsAndTafseer = false,
        ).use { block(it.repository) }
    }

    private fun metrics(
        width: Dp,
        height: Dp,
        isTablet: Boolean = false,
        isSpreadPane: Boolean = false,
        isLandscape: Boolean = width >= height,
        continuousLines: Int? = null,
        insetTop: Dp = 24.dp,
        insetBottom: Dp = 24.dp,
    ) = mushafPageMetrics(
        width = width,
        height = height,
        isTablet = isTablet,
        isLandscape = isLandscape,
        isSpreadPane = isSpreadPane,
        insetTop = insetTop,
        insetBottom = insetBottom,
        continuousLines = continuousLines,
    )

    // ── Page size and gutters ────────────────────────────────────────────────

    @Test
    fun aPhoneHeldSidewaysGetsAPageTallEnoughForItsGlyphs() {
        val page = metrics(915.dp, 412.dp)
        val line = (page.pageHeight!! - page.padTop - page.padBottom) / 15
        // The glyphs are about 0.053 of the page width.
        assertTrue("line $line", line.value >= 2.0f * 915f * 0.053f)
        assertTrue(page.pageHeight!! > 412.dp)
        assertEquals(915.dp, page.pageWidth)
    }

    @Test
    fun aPhoneHeldUprightFillsItsScreen() {
        val page = metrics(412.dp, 915.dp)
        assertNull(page.pageHeight)
        assertEquals(130.dp, page.padTop)
        assertEquals(100.dp, page.padBottom)
        assertEquals(95.dp, metrics(360.dp, 640.dp).padTop)
    }

    @Test
    fun theBarsLeaveEveryLineOfATabletSpreadClear() {
        val page = metrics(634.dp, 800.dp, isTablet = true, isSpreadPane = true, isLandscape = true)
        // Bar 60dp and the 24dp system inset.
        assertTrue("top ${page.padTop}", page.padTop >= 84.dp)
        assertTrue("bottom ${page.padBottom}", page.padBottom >= 84.dp)
        assertEquals(634.dp, page.pageWidth)
        assertEquals(640.dp, metrics(740.dp, 900.dp, isTablet = true, isSpreadPane = true).pageWidth)
    }

    @Test
    fun aSingleTabletPageStopsGrowing() {
        assertEquals(720.dp, metrics(1024.dp, 1366.dp, isTablet = true).pageWidth)
        assertEquals(600.dp, metrics(600.dp, 960.dp, isTablet = true).pageWidth)
        // The vertical scroll on a landscape tablet keeps the width of a spread's page.
        assertEquals(634.dp, metrics(1280.dp, 800.dp, isTablet = true).pageWidth)
    }

    @Test
    fun aPageOfTheVerticalScrollIsOnlyItsLines() {
        val page3 = metrics(412.dp, 915.dp, continuousLines = mushafLineCount(3))
        val page1 = metrics(412.dp, 915.dp, continuousLines = mushafLineCount(1))
        assertEquals(0.dp, page3.padTop)
        assertEquals(0.dp, page3.padBottom)
        assertEquals(15 * 39.6f, page3.pageHeight!!.value, 0.1f)
        assertEquals(8 * 39.6f, page1.pageHeight!!.value, 0.1f)
    }

    // ── Header names ─────────────────────────────────────────────────────────

    @Test
    fun theHeaderNamesEverySurahThatStartsOnThePage() = withRepository { repository ->
        suspend fun label(page: Int, isRtl: Boolean = false, script: MushafScript = MushafScript.MADANI_1421) =
            pageSurahLabel(
                repository.getPageDecorations(script, RewayahId.HAFS, page, NumberingSystem.LATN),
                isRtl,
            )
        assertEquals(3, label(604).split(" · ").size)
        assertEquals("الإخلاص · الفلق · الناس", label(604, isRtl = true))
        assertFalse("no second name on page 106: ${label(106)}", label(106).contains("·"))
        assertEquals(label(107), label(106))
        assertEquals("البقرة", label(3, isRtl = true))
        // Mushaf 1440 prints the title of an-Nisa on page 77, the 1421 layout on page 76.
        assertEquals("النساء", label(77, isRtl = true, script = MushafScript.QCF_V2))
    }

    // ── Glyphs the font does not have ────────────────────────────────────────

    @Test
    fun glyphZeroIsNeverDrawn() = withRepository { repository ->
        suspend fun ayahLines(renderer: MushafRenderer, page: Int): List<FfiShapedLine> =
            repository.shapeMushafPageForRenderer(renderer, RewayahId.HAFS, page, 390f, 680f, false, false)!!
                .page.lines.filter { it.lineType == MushafLineType.AYAH }

        var textWords = 0
        for (page in listOf(3, 6, 12, 50, 300)) {
            for (line in ayahLines(MushafRenderer.DK_INDOPAK, page)) {
                val asText = wordIdsWithMissingGlyphs(line)
                textWords += asText.size
                val lacking = line.words.filter { word -> word.text.any { it in "\u06E5\u06D7\u06E0\u06EC\u06E7\u065C\u06E3\u08F3" } }
                assertTrue("page $page line ${line.lineNumber}", asText.containsAll(lacking.map { it.wordId }))
                assertTrue(
                    "a missing glyph outside every word would leave out its mark: page $page line ${line.lineNumber}",
                    line.glyphs.none { it.glyphId.toInt() == 0 && it.wordId == null },
                )
                val batches = buildGlyphBatches(line, 0f, 0f, 1f, 1, emptyMap(), asText)
                assertFalse("page $page line ${line.lineNumber}", batches.any { batch -> batch.glyphIds.any { it == 0 } })
                val drawn = batches.sumOf { it.glyphCount }
                assertEquals(line.glyphs.count { g -> g.glyphId.toInt() != 0 && asText.none { it == g.wordId } }, drawn)
            }
            for (line in ayahLines(MushafRenderer.DK_INDOPAK, page)) {
                // With the Madani font at hand the engine's own glyphs draw every such character.
                assertTrue(wordIdsWithMissingGlyphs(line, hasMarkFont = true).isEmpty())
                assertTrue(line.fallbackGlyphs.none { it.glyphId.toInt() == 0 })
                val characters = line.words.sumOf { word -> word.text.count { it in "\u06E5\u06D7\u06E0\u06EC\u06E7\u065C\u06E3\u08F3" } }
                assertEquals("page $page line ${line.lineNumber}", characters, line.fallbackGlyphs.size)
            }
            for (line in ayahLines(MushafRenderer.DK_V2, page)) {
                assertTrue(wordIdsWithMissingGlyphs(line).isEmpty())
            }
        }
        assertTrue("IndoPak has words with missing glyphs", textWords > 0)
    }

    @Test
    fun aRunOfTextNeverStartsOnAMark() {
        // qaf, damma (coloured), waw: the damma's run holds its letter, which is drawn again on top.
        val text = "قُو"
        val runs = fallbackTextRuns(text) { if (it == 1) 7 else 1 }
        assertEquals(
            listOf(
                FallbackTextRun(start = 0, end = 2, clusterEnd = 2, colorArgb = 7),
                FallbackTextRun(start = 0, end = 1, clusterEnd = 2, colorArgb = 1),
                FallbackTextRun(start = 2, end = 3, clusterEnd = 3, colorArgb = 1),
            ),
            runs,
        )
        assertEquals(listOf(FallbackTextRun(0, 3, 3, 1)), fallbackTextRuns(text) { 1 })
    }

    @Test
    fun theNameInTheBasmalaIsFoundByItsPlace() {
        val basmala = "بسم الله الرحمن"
        assertEquals("الله", basmala.substring(allahNameWord(basmala) { it == "الله" }!!))
        assertNull(allahNameWord("بسم") { false })
    }

    // ── Search hits and late page data ───────────────────────────────────────

    @Test
    fun aSearchJumpFlashesItsWords() {
        val verse = VerseKey(2, 3)
        fun flashed(positions: Set<Int>, wordIds: Set<Long> = emptySet(), hit: VerseKey? = verse) =
            (1..4).filter { isSearchFlashed(100L + it, verse, it, hit, positions, wordIds) }
        assertEquals("the whole verse", listOf(1, 2, 3, 4), flashed(emptySet()))
        assertEquals("several words", listOf(2, 4), flashed(setOf(2, 4)))
        assertEquals("another verse", emptyList<Int>(), flashed(setOf(2), hit = VerseKey(2, 4)))
        assertEquals("no hit", emptyList<Int>(), flashed(emptySet(), hit = null))
        assertEquals("words of a verse numbered otherwise", listOf(3), flashed(setOf(2), wordIds = setOf(103L, 200L)))
    }

    @Test
    fun aFailedPageLoadsAgainOnceItsDataComes() = withRepository { repository ->
        val data = repository.getPageDecorations(MushafScript.MADANI_1421, RewayahId.HAFS, 3)
        assertTrue("the data came", hasNewPageData(null, data))
        assertFalse("still none", hasNewPageData(null, null))
        assertFalse("failed with this data: no loop", hasNewPageData(data, data))
    }

    // ── The reader's own recitation ──────────────────────────────────────────

    private val colors = recitationOverlayColors(Color.Black, isDarkMode = false)

    private fun mark(kind: FfiHifzWordMarkKind, word: Int, status: FfiHifzWordMarkStatus = FfiHifzWordMarkStatus.MISTAKE) =
        MushafRecitationWordMark(surah = 2, ayah = 3, wordIndex0Based = word, totalWords = 8, kind = kind, status = status)

    @Test
    fun hiddenWordsAreClearAndMistakesAreRedEvenWhileHidden() {
        val verse = VerseKey(2, 3)
        val page = PageRecitation(
            MushafRecitationOverlayState(
                status = MushafRecitationStatus.LISTENING,
                hideText = true,
                revealedThrough = MushafRecitationRevealCursor(2, 3, 2),
                activeWord = MushafRecitationActiveWord(2, 3, wordIndex0Based = 1, totalWords = 8),
                marks = listOf(mark(FfiHifzWordMarkKind.WRONG, 5), mark(FfiHifzWordMarkKind.ADDED, 3)),
            ),
            colors,
        )
        assertNull("revealed", page.inkOf(verse, 2, isAyahEnd = false))
        assertEquals("hidden", 0, page.inkOf(verse, 3, isAyahEnd = false))
        assertNull("the ayah marker stays", page.inkOf(verse, 9, isAyahEnd = true))
        assertEquals("a mistake shows", colors.mistakeInk.toArgb(), page.inkOf(verse, 6, isAyahEnd = false))
        assertEquals("an added word reddens nothing", 0, page.inkOf(verse, 4, isAyahEnd = false))
        assertTrue(page.isUnderlined(verse, 6))
        assertTrue(page.hasCaret(verse, 4))
        assertEquals(colors.activeWordHighlight.toArgb(), page.activeWordTintOf(verse, 2))
        assertEquals(0, page.activeWordTintOf(verse, 3))
    }

    @Test
    fun aFlaggedAyahHasItsBandWhileTheTakeRuns() {
        fun page(status: MushafRecitationStatus) = PageRecitation(
            MushafRecitationOverlayState(status = status),
            colors,
            flaggedVerseKeys = setOf("2:5"),
        )
        val live = page(MushafRecitationStatus.PAUSED)
        assertTrue(live.hasFlags)
        assertEquals(colors.ayahFlagBand.toArgb(), live.flagTintOf(VerseKey(2, 5)))
        assertEquals(0, live.flagTintOf(VerseKey(2, 6)))
        val ended = page(MushafRecitationStatus.OFF)
        assertFalse(ended.hasFlags)
        assertEquals(0, ended.flagTintOf(VerseKey(2, 5)))
    }

    @Test
    fun aTapFindsTheMarkOfItsWordAndTheAddedMarkInTheGap() {
        val wrong = mark(FfiHifzWordMarkKind.WRONG, 0)
        val added = mark(FfiHifzWordMarkKind.ADDED, 2)
        val page = PageRecitation(MushafRecitationOverlayState(marks = listOf(added, wrong)), colors)
        // Right to left: word 1 at 200, word 2 at 100, word 3 at 0, 20 between words.
        val boxes = listOf(3 to 0f, 2 to 100f, 1 to 200f)
            .map { (position, left) -> RecitationWordBox(RecitationWord(VerseKey(2, 3), position), left, left + 80f) }
        assertEquals(wrong, page.markAt(240f, boxes, slackPx = 20f))
        assertEquals(added, page.markAt(40f, boxes, slackPx = 20f))
        assertEquals("in the gap, nearer the word before", added, page.markAt(95f, boxes, slackPx = 20f))
        assertNull("an unmarked word", page.markAt(140f, boxes, slackPx = 20f))
        assertNull("far from any word", page.markAt(500f, boxes, slackPx = 20f))
    }

    @Test
    fun tilawasWordsFollowTheMushafButInOneAyah() {
        assertEquals(1, recitedWordPosition(2, 3, wordIndex = 0, totalWords = 8))
        assertEquals(listOf(1, 2, 3, 3), (0..3).map { recitedWordPosition(37, 130, it, totalWords = 4) })
    }

    @Test
    fun theTextLeavesTheSameRoomAsInReactNative() {
        fun text(page: MushafPageMetrics, edges: Int) =
            page.pageWidth - BookEdgeOffsets.last() * edges - page.textPadding(edges) * 2
        val phone = metrics(412.dp, 915.dp)
        assertEquals(396.dp, text(phone, edges = 0))
        assertEquals(396.dp, text(phone, edges = 1))
        val tablet = metrics(1024.dp, 1366.dp, isTablet = true)
        assertEquals(672.dp, text(tablet, edges = 2))
        val spread = metrics(640.dp, 1024.dp, isTablet = true, isSpreadPane = true)
        assertEquals(592.dp, text(spread, edges = 1))
    }

    @Test
    fun theBottomBarNeverCutsThePageNumber() {
        val pages = listOf(
            metrics(412.dp, 915.dp),
            metrics(360.dp, 640.dp),
            metrics(634.dp, 800.dp, isTablet = true, isSpreadPane = true, isLandscape = true),
            metrics(800.dp, 1280.dp, isTablet = true),
        )
        for (page in pages) for (isBook in listOf(true, false)) {
            val bottom = page.pageNumberBottom(isBook)
            assertTrue("$page $bottom", bottom >= page.bottomBarTop || bottom + 16.dp <= page.bottomBarTop)
            assertTrue("$page $bottom", bottom + 16.dp <= page.padBottom)
            if (isBook) assertTrue("in the card", bottom >= page.bookInset)
        }
        // A tablet's book page has it where RN has it: 24 + (108 - 24) / 2 - 8, behind the bar.
        assertEquals(58.dp, pages.last().pageNumberBottom(isBook = true))
    }

    // @ai-start
    @Test
    fun gesturesAndThreeButtonsBothLeaveThePageNumberAndTheTextInView() {
        for (insetBottom in listOf(0.dp, 16.dp, 24.dp, 48.dp)) for (insetTop in listOf(24.dp, 52.dp)) {
            fun page(width: Dp, height: Dp, isTablet: Boolean = false, isSpreadPane: Boolean = false) = metrics(
                width,
                height,
                isTablet = isTablet,
                isSpreadPane = isSpreadPane,
                isLandscape = isSpreadPane || width >= height,
                insetTop = insetTop,
                insetBottom = insetBottom,
            )
            val phone = page(412.dp, 915.dp)
            val small = page(360.dp, 640.dp)
            val tablet = page(800.dp, 1280.dp, isTablet = true)
            val spread = page(634.dp, 800.dp, isTablet = true, isSpreadPane = true)
            // The cutout is at its side then.
            val sideways = metrics(915.dp, 412.dp, insetBottom = insetBottom)
            val where = "insets $insetTop $insetBottom"
            for (shown in listOf(phone, tablet, spread, sideways)) {
                assertTrue("$where: the bar covers no line of $shown", shown.padBottom >= shown.bottomBarTop)
                assertTrue("$where: the toolbar covers no line of $shown", shown.padTop >= shown.bookInset + 60.dp)
            }
            for (isBook in listOf(true, false)) {
                assertTrue("$where: above the bar", phone.pageNumberBottom(isBook) >= phone.bottomBarTop)
                // A small phone with a deep cutout has no room for the number beside the bar, as in RN.
                for (shown in listOfNotNull(phone, small.takeIf { insetTop == 24.dp }, tablet, spread, sideways)) {
                    val bottom = shown.pageNumberBottom(isBook)
                    assertTrue("$where: with the bars hidden, over Android's own: $shown", bottom >= insetBottom)
                    assertTrue("$where: not cut: $shown", bottom >= shown.bottomBarTop || bottom + 16.dp <= shown.bottomBarTop)
                    assertTrue("$where: below the text: $shown", bottom + 16.dp <= shown.padBottom)
                }
            }
        }
        val gestures = metrics(412.dp, 915.dp)
        val buttons = metrics(412.dp, 915.dp, insetBottom = 48.dp)
        assertEquals("RN's gutter", 100.dp, gestures.padBottom)
        assertEquals("as far above the bar as with gestures", 124.dp, buttons.padBottom)
    }
    // @ai-end

    @Test
    fun theVerticalScrollBringsTheRecitedVerseBackIntoView() {
        fun scroll(pageTop: Int, lines: IntRange, pageHeight: Int = 1_500) =
            scrollToRecitedLines(pageTop, pageHeight, viewHeight = 1_800, lines = lines, lineCount = 15)
        assertEquals("in view", 0, scroll(pageTop = -300, lines = 3..5))
        assertEquals("above the view: to the top of the page", -300, scroll(pageTop = -300, lines = 1..2))
        assertEquals("below the view", 900, scroll(pageTop = 900, lines = 8..9))
        // Held sideways a page is taller than the view: the verse's first line leads.
        assertEquals(2_000, scroll(pageTop = 0, lines = 10..11, pageHeight = 3_000))
        assertEquals(0, scroll(pageTop = -2_000, lines = 10..14, pageHeight = 3_000))
    }

    // @ai-start
    @Test
    fun theToolbarNeverCutsThePagesLabels() {
        for (statusBar in 24..54) for (scale in listOf(1f, 1.087f)) {
            val metrics = mushafPageMetrics(
                width = 411.dp,
                height = 914.dp,
                isTablet = false,
                isLandscape = false,
                isSpreadPane = false,
                insetTop = statusBar.dp,
                insetBottom = 24.dp,
                barScale = scale,
            )
            val bar = statusBar.dp + TopBarHeight * scale
            val bottom = metrics.labelTop + 16.dp
            val where = "status bar $statusBar, scale $scale"
            // Under it, or behind it. Within two dp the text's own margin is all it can touch.
            assertTrue(where, metrics.labelTop >= bar - 2.dp || bottom <= bar)
            assertTrue(where, bottom <= metrics.padTop)
        }
    }
    // @ai-end
}
