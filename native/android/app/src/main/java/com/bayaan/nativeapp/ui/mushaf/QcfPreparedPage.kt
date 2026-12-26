package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Typeface as AndroidTypeface
import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiQcfLineType
import com.bayaan.core.ffi.FfiQcfPage
import com.bayaan.core.ffi.FfiQcfPlacedLine
import com.bayaan.nativeapp.core.model.VerseKey
import kotlin.math.max

// ── Precomputed Off-Main QCF Draw Structures ──────────────────────────────────

@Immutable
internal class PreparedQcfWord(
    val wordId: Long,
    val verseKey: VerseKey,
    val position: Int,
    val wordKey: String,
    val glyph: String,
    val isAyahEnd: Boolean,
    val xPx: Float,
    val widthPx: Float,
)

@Immutable
internal class PreparedQcfLine(
    val lineNumber: Int,
    val lineType: FfiQcfLineType,
    val surahNumber: Int?,
    val yTopPx: Float,
    val heightPx: Float,
    val baselinePx: Float,
    val fontSizePx: Float,
    /** Width of the space between words. */
    val gapPx: Float,
    val words: List<PreparedQcfWord>,
) {
    /** How far from a word a touch still counts for it (`QCFPageLayout.ts:qcfWordAt`). */
    val hitSlackPx: Float get() = max(gapPx, fontSizePx * 0.25f)
}

@Immutable
internal class PreparedQcfPage(
    val lineLeftPx: Float,
    val lineWidthPx: Float,
    val primaryTypeface: AndroidTypeface,
    val lines: List<PreparedQcfLine>,
)

internal fun prepareQcfPage(
    qcfPage: FfiQcfPage,
    placedLines: List<FfiQcfPlacedLine>,
    lineLeftPx: Float,
    lineWidthPx: Float,
    density: Float,
    primaryTypeface: AndroidTypeface,
): PreparedQcfPage {
    val linesOut = ArrayList<PreparedQcfLine>(placedLines.size)
    for (placed in placedLines) {
        val lineIdx = placed.lineIndex.toInt()
        val rawLine = qcfPage.lines.getOrNull(lineIdx)
        val rawWords = rawLine?.words.orEmpty()
        val wordsOut = ArrayList<PreparedQcfWord>(rawWords.size)
        val xs = placed.wordXs
        val widths = placed.wordWidths
        val count = minOf(rawWords.size, xs.size, widths.size)
        for (k in 0 until count) {
            val w = rawWords[k]
            val surah = w.surah.toInt()
            val ayah = w.ayah.toInt()
            val pos = w.position.toInt()
            wordsOut.add(
                PreparedQcfWord(
                    wordId = w.id.toLong(),
                    verseKey = VerseKey(surah = surah, ayah = ayah),
                    position = pos,
                    wordKey = "$surah:$ayah:$pos",
                    glyph = w.glyph,
                    isAyahEnd = w.isAyahEnd,
                    xPx = xs[k] * density,
                    widthPx = widths[k] * density,
                ),
            )
        }
        wordsOut.sortBy { it.xPx }
        linesOut.add(
            PreparedQcfLine(
                lineNumber = placed.lineNumber.toInt(),
                lineType = placed.lineType,
                surahNumber = placed.surahNumber?.toInt(),
                yTopPx = placed.yTop * density,
                heightPx = placed.height * density,
                baselinePx = placed.baseline * density,
                fontSizePx = max(10f, placed.fontSize) * density,
                gapPx = placed.gap * density,
                words = wordsOut,
            ),
        )
    }
    return PreparedQcfPage(
        lineLeftPx = lineLeftPx,
        lineWidthPx = lineWidthPx,
        primaryTypeface = primaryTypeface,
        lines = linesOut,
    )
}
