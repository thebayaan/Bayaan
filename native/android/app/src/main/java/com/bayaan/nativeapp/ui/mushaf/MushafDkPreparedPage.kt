package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Paint
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.toArgb
import com.bayaan.core.ffi.FfiLineAllahNameSpans
import com.bayaan.core.ffi.FfiPageRewayahDiffs
import com.bayaan.core.ffi.FfiPositionedGlyph
import com.bayaan.core.ffi.FfiRewayahSilahSpan
import com.bayaan.core.ffi.FfiShapedLine
import com.bayaan.core.ffi.FfiShapedPage
import com.bayaan.core.models.MushafLineType as FfiMushafLineType
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import kotlin.math.max

private fun isCombining(char: Char): Boolean = when (Character.getType(char).toByte()) {
    Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK, Character.FORMAT -> true
    else -> false
}

/**
 * Splits a word into runs of one colour that always start on a letter: a run that starts on a mark
 * has no letter to attach the mark to. A letter whose marks have another colour is drawn whole in
 * the mark's colour, then again without the mark in its own.
 */
internal fun fallbackTextRuns(text: String, colorAt: (Int) -> Int): List<FallbackTextRun> {
    val runs = ArrayList<FallbackTextRun>(2)
    var start = 0
    while (start < text.length) {
        var clusterEnd = start + 1
        while (clusterEnd < text.length && isCombining(text[clusterEnd])) clusterEnd++
        var end = clusterEnd
        while (end > start) {
            val color = colorAt(end - 1)
            var colorStart = end - 1
            while (colorStart > start && colorAt(colorStart - 1) == color) colorStart--
            val isWholeCluster = end == clusterEnd && colorStart == start
            val previous = runs.lastOrNull()
            if (isWholeCluster && previous != null && previous.end == start && previous.colorArgb == color) {
                runs[runs.lastIndex] = previous.copy(end = clusterEnd, clusterEnd = clusterEnd)
            } else {
                runs += FallbackTextRun(start, end, clusterEnd, color)
            }
            end = colorStart
        }
        start = clusterEnd
    }
    return runs
}

/**
 * Lays out a word's runs. Rust widens words with kashida, which this path cannot shape, so the
 * letters are stretched to the word's width instead of leaving a gap.
 */
internal fun prepareFallbackWord(
    text: String,
    runs: List<FallbackTextRun>,
    leftPx: Float,
    widthPx: Float,
    paint: Paint,
    stretches: Boolean,
): PreparedFallbackWord {
    val length = text.length
    fun advanceTo(offset: Int) = paint.getRunAdvance(text, 0, length, 0, length, true, offset)
    val natural = advanceTo(length)
    val scale = if (stretches && natural > 0f && widthPx > 0f) (widthPx / natural).coerceIn(0.8f, 1.35f) else 1f
    val right = leftPx + widthPx.coerceAtLeast(natural * scale)
    return PreparedFallbackWord(
        runs = runs,
        runLeftsPx = FloatArray(runs.size) { right - advanceTo(runs[it].clusterEnd) * scale },
        runRightsPx = FloatArray(runs.size) { right - advanceTo(runs[it].start) * scale },
        textScaleX = scale,
    )
}

// ── Precomputed Immutable Draw Structures (Built Off-Draw / Memoized) ─────────

@Immutable
internal class PreparedGlyphBatch(
    val colorArgb: Int,
    val glyphIds: IntArray,
    val positions: FloatArray,
    val glyphCount: Int,
) {
    /** The glyphs as the characters of a [GlyphFont]. */
    val characters: CharArray by lazy(LazyThreadSafetyMode.NONE) { CharArray(glyphCount) { GlyphFont.codeOf(glyphIds[it]) } }
}

/** Characters of a word drawn in one colour; [clusterEnd] is where its last letter's marks end. */
@Immutable
internal data class FallbackTextRun(
    val start: Int,
    val end: Int,
    val clusterEnd: Int,
    val colorArgb: Int,
)

/** A word for the text fallback: its runs in drawing order, scaled to the width Rust gave it. */
@Immutable
internal class PreparedFallbackWord(
    val runs: List<FallbackTextRun>,
    val runLeftsPx: FloatArray,
    val runRightsPx: FloatArray,
    val textScaleX: Float,
)

@Immutable
internal class PreparedDkWord(
    val wordId: Long,
    val verseKey: VerseKey,
    val position: Int,
    val text: String,
    val isAyahEnd: Boolean,
    val leftPx: Float,
    val rightPx: Float,
    /** Null when the word is drawn from Rust's glyphs. */
    val fallback: PreparedFallbackWord?,
)

@Immutable
internal class PreparedDkLine(
    val lineNumber: Int,
    val lineType: FfiMushafLineType,
    val surahNumber: Int?,
    val lineText: String,
    val basmFeatureEnabled: Boolean,
    val yTopPx: Float,
    val slotHeightPx: Float,
    val baselineYPx: Float,
    val fontSizePx: Float,
    val textLeftPx: Float,
    val textRightPx: Float,
    val words: List<PreparedDkWord>,
    val hasTextWords: Boolean,
    /** The colours of a line without words, the basmala, for where it is drawn as text. */
    val lineRuns: List<FallbackTextRun>,
    val glyphBatches: List<PreparedGlyphBatch>,
    /** Marks the line font lacks, drawn with the Madani font. */
    val markBatches: List<PreparedGlyphBatch>,
)

@Immutable
internal class PreparedDkPage(
    val contentLeftPx: Float,
    val contentWidthPx: Float,
    val lines: List<PreparedDkLine>,
)

internal fun prepareDkPage(
    shapedPage: FfiShapedPage,
    widthPx: Float,
    heightPx: Float,
    padHPx: Float,
    padTopPx: Float,
    padBottomPx: Float,
    density: Float,
    fontHandle: DkNativeFontHandle,
    hasMarkFont: Boolean,
    defaultTextArgb: Int,
    tajweedAllowed: Boolean,
    showRewayahDiffs: Boolean,
    rewayahDiffs: FfiPageRewayahDiffs?,
    allahNameSpans: List<FfiLineAllahNameSpans>,
    centerOpeningPages: Boolean,
    lineSlots: Int,
    recitationInk: Map<Long, Int>,
): PreparedDkPage {
    val lines = shapedPage.lines
    val contentWidthPx = max(1f, widthPx - padHPx * 2f)
    val contentHeightPx = max(1f, heightPx - padTopPx - padBottomPx)
    val baseLineHeightPx = contentHeightPx / lineSlots

    // Strictly 604p across all 4 renderers; opening pages 1-2 vertically centered in horizontal mode.
    val isShortCentered = centerOpeningPages && shapedPage.pageNumber.toInt() <= 2
    val totalBlockHeightPx = max(1, lines.size) * baseLineHeightPx
    val startYPx = if (isShortCentered) {
        padTopPx + max(0f, (contentHeightPx - totalBlockHeightPx) * 0.5f)
    } else {
        padTopPx
    }

    val shapedViewportWPx = max(1f, shapedPage.viewportWidth * density)
    val xShiftPx = padHPx + max(0f, (contentWidthPx - shapedViewportWPx) * 0.5f)

    val silahByLine: Map<Int, List<FfiRewayahSilahSpan>> =
        if (showRewayahDiffs && rewayahDiffs != null && rewayahDiffs.silahSpans.isNotEmpty()) {
            rewayahDiffs.silahSpans.groupBy { it.lineNumber.toInt() }
        } else {
            emptyMap()
        }

    val allahByLine: Map<Int, FfiLineAllahNameSpans> =
        if (allahNameSpans.isNotEmpty()) {
            allahNameSpans.associateBy { it.lineNumber.toInt() }
        } else {
            emptyMap()
        }

    val metricsPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = fontHandle.typeface
    }

    val drawsWithText = !fontHandle.drawsGlyphs

    val preparedLines = ArrayList<PreparedDkLine>(lines.size)
    for (idx in lines.indices) {
        val line = lines[idx]
        val lineNum = line.lineNumber.toInt()
        val slotIndex = if (isShortCentered) idx else max(0, lineNum - 1)
        val yTopPx = startYPx + slotIndex * baseLineHeightPx

        val fontSizePx = max(10f, line.effectiveFontSize) * density
        metricsPaint.textSize = fontSizePx
        val fm = metricsPaint.fontMetrics
        // Vertical optical centering inside the 1/15th page line slot
        val baselineYPx = yTopPx + (baseLineHeightPx - (fm.ascent + fm.descent)) * 0.5f

        // Per-cluster foreground color map (order: base -> Tajweed -> Silah -> Allah/Rabb)
        val clusterColorMap = HashMap<Int, Int>()
        // The basmala that opens a surah stays in one colour, as in RN.
        if (tajweedAllowed && line.lineType == FfiMushafLineType.AYAH && line.tajweedSpans.isNotEmpty()) {
            for (span in line.tajweedSpans) {
                val start = span.startChar.toInt()
                val end = span.endChar.toInt()
                val argb = span.colorArgb.toInt()
                for (c in start until end) {
                    clusterColorMap[c] = argb
                }
            }
        }
        val lineSilah = silahByLine[lineNum]
        if (!lineSilah.isNullOrEmpty()) {
            for (span in lineSilah) {
                val start = span.startChar.toInt()
                val end = span.endChar.toInt()
                val argb = span.colorArgb.toInt()
                for (c in start until end) {
                    clusterColorMap[c] = argb
                }
            }
        }
        val lineAllah = allahByLine[lineNum]
        if (lineAllah != null && lineAllah.spans.isNotEmpty()) {
            val allahArgb = MushafVisualTokens.parseHexColor(lineAllah.colorHex)?.toArgb()
                ?: defaultTextArgb
            for (span in lineAllah.spans) {
                val start = span.startChar.toInt()
                val end = span.endChar.toInt()
                for (c in start until end) {
                    clusterColorMap[c] = allahArgb
                }
            }
        }

        val wordStarts = wordStartsInLine(line)
        if (recitationInk.isNotEmpty() && line.lineType == FfiMushafLineType.AYAH) {
            line.words.forEachIndexed { index, word ->
                val ink = recitationInk[word.wordId.toLong()]
                val start = wordStarts[index]
                if (ink != null && start >= 0) {
                    for (c in start until start + word.text.length) {
                        clusterColorMap[c] = ink
                    }
                }
            }
        }

        val textWordIds = wordIdsWithMissingGlyphs(line, hasMarkFont)
        // Pack consecutive same-color Rust glyphs into flat IntArray/FloatArray batches
        val glyphBatches = buildGlyphBatches(
            line = line,
            xShiftPx = xShiftPx,
            baselineYPx = baselineYPx,
            density = density,
            defaultTextArgb = defaultTextArgb,
            clusterColorMap = clusterColorMap,
            textWordIds = textWordIds,
        )
        val markBatches = if (hasMarkFont) {
            buildGlyphBatches(
                line = line,
                xShiftPx = xShiftPx,
                baselineYPx = baselineYPx,
                density = density,
                defaultTextArgb = defaultTextArgb,
                clusterColorMap = clusterColorMap,
                textWordIds = textWordIds,
                glyphs = line.fallbackGlyphs,
            )
        } else {
            emptyList()
        }

        val preparedWords = buildPreparedWords(
            line = line,
            wordStarts = wordStarts,
            xShiftPx = xShiftPx,
            density = density,
            defaultTextArgb = defaultTextArgb,
            clusterColorMap = clusterColorMap,
            fallbackPaint = metricsPaint,
            drawsAllAsText = drawsWithText || line.glyphs.isEmpty(),
            textWordIds = textWordIds,
        )

        preparedLines.add(
            PreparedDkLine(
                lineNumber = lineNum,
                lineType = line.lineType,
                surahNumber = line.surahNumber?.toInt(),
                lineText = line.text,
                basmFeatureEnabled = line.basmFeatureEnabled,
                yTopPx = yTopPx,
                slotHeightPx = baseLineHeightPx,
                baselineYPx = baselineYPx,
                fontSizePx = fontSizePx,
                textLeftPx = xShiftPx + line.xOffset * density,
                textRightPx = xShiftPx + (line.xOffset + line.width) * density,
                words = preparedWords,
                hasTextWords = preparedWords.any { it.fallback != null },
                lineRuns = if (drawsWithText && line.words.isEmpty()) {
                    fallbackTextRuns(line.text) { clusterColorMap[it] ?: defaultTextArgb }
                } else {
                    emptyList()
                },
                glyphBatches = glyphBatches,
                markBatches = markBatches,
            ),
        )
    }

    return PreparedDkPage(
        contentLeftPx = padHPx,
        contentWidthPx = contentWidthPx,
        lines = preparedLines,
    )
}

/** Characters of the Hafs words that `DigitalKhattIndoPak.otf` has no glyph for (Rust `MARK_MODELS`). */
private const val INDOPAK_MISSING_CHARACTERS = "\u06E5\u06D7\u06E0\u06EC\u06E7\u065C\u06E3\u08F3"

/**
 * Words with a character their font has no glyph for, to draw as text, where the system fonts supply it.
 * With [hasMarkFont] the engine's [FfiShapedLine.fallbackGlyphs] draw those characters instead; without
 * them the mark would be left out, or print as the question mark that is glyph 0 of the IndoPak font.
 */
internal fun wordIdsWithMissingGlyphs(line: FfiShapedLine, hasMarkFont: Boolean = false): Set<UInt> {
    val words = line.glyphs.mapNotNullTo(HashSet()) { glyph -> glyph.wordId?.takeIf { glyph.glyphId.toInt() == 0 } }
    if (line.fontFamily?.contains("IndoPak", ignoreCase = true) == true) {
        val drawn = if (hasMarkFont) line.fallbackGlyphs.mapNotNullTo(HashSet()) { it.wordId } else emptySet()
        line.words
            .filter { word -> word.wordId !in drawn && word.text.any { it in INDOPAK_MISSING_CHARACTERS } }
            .mapTo(words) { it.wordId }
    }
    return words
}

internal fun buildGlyphBatches(
    line: FfiShapedLine,
    xShiftPx: Float,
    baselineYPx: Float,
    density: Float,
    defaultTextArgb: Int,
    clusterColorMap: Map<Int, Int>,
    /** Words left out because they are drawn as text. */
    textWordIds: Set<UInt> = emptySet(),
    glyphs: List<FfiPositionedGlyph> = line.glyphs,
): List<PreparedGlyphBatch> {
    if (glyphs.isEmpty()) return emptyList()

    val batches = ArrayList<PreparedGlyphBatch>(4)
    fun isDrawn(index: Int): Boolean {
        val glyph = glyphs[index]
        return glyph.glyphId.toInt() != 0 && glyph.wordId?.let { it in textWordIds } != true
    }
    fun colorOf(index: Int): Int = clusterColorMap[glyphs[index].cluster.toInt()] ?: defaultTextArgb

    var runStart = 0
    var isRunDrawn = isDrawn(0)
    var currentColor = colorOf(0)

    fun emitRun(start: Int, endExclusive: Int, color: Int) {
        val count = endExclusive - start
        if (count <= 0) return
        val ids = IntArray(count)
        val pos = FloatArray(count * 2)
        for (k in 0 until count) {
            val g = glyphs[start + k]
            ids[k] = g.glyphId.toInt()
            pos[k * 2] = xShiftPx + g.x * density
            pos[k * 2 + 1] = baselineYPx + g.y * density
        }
        batches.add(PreparedGlyphBatch(color, ids, pos, count))
    }

    for (i in 1 until glyphs.size) {
        val color = colorOf(i)
        if (color != currentColor || isDrawn(i) != isRunDrawn) {
            if (isRunDrawn) emitRun(runStart, i, currentColor)
            runStart = i
            isRunDrawn = isDrawn(i)
            currentColor = color
        }
    }
    if (isRunDrawn) emitRun(runStart, glyphs.size, currentColor)
    return batches
}

/** Start of each word of [line] in its text, or -1. */
private fun wordStartsInLine(line: FfiShapedLine): IntArray {
    var cursor = 0
    return IntArray(line.words.size) { index ->
        val text = line.words[index].text
        val start = if (text.isEmpty()) -1 else line.text.indexOf(text, cursor)
        if (start >= 0) cursor = start + text.length
        start
    }
}

private fun buildPreparedWords(
    line: FfiShapedLine,
    wordStarts: IntArray,
    xShiftPx: Float,
    density: Float,
    defaultTextArgb: Int,
    clusterColorMap: Map<Int, Int>,
    /** Set to the line's font and size. */
    fallbackPaint: Paint,
    drawsAllAsText: Boolean,
    /** Words drawn as text although the line's other words are drawn from Rust's glyphs. */
    textWordIds: Set<UInt>,
): List<PreparedDkWord> {
    val words = line.words
    if (words.isEmpty()) return emptyList()
    val out = ArrayList<PreparedDkWord>(words.size)
    words.forEachIndexed { index, w ->
        val left = xShiftPx + w.x * density
        val width = w.width * density
        val start = wordStarts[index]
        val fallback = if (w.text.isEmpty() || (!drawsAllAsText && w.wordId !in textWordIds)) {
            null
        } else {
            val runs = fallbackTextRuns(w.text) { offset ->
                if (start < 0) defaultTextArgb else clusterColorMap[start + offset] ?: defaultTextArgb
            }
            prepareFallbackWord(w.text, runs, left, width, fallbackPaint, stretches = drawsAllAsText)
        }
        out.add(
            PreparedDkWord(
                wordId = w.wordId.toLong(),
                verseKey = w.verseKey.toAppModel(),
                position = w.position.toInt(),
                text = w.text,
                isAyahEnd = w.isAyahEnd,
                leftPx = left,
                rightPx = left + width,
                fallback = fallback,
            ),
        )
    }
    // Sort ascending by visual leftPx once off-draw so onDraw merges contiguous highlight bands in O(n)
    out.sortBy { it.leftPx }
    return out
}
