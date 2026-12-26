package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.ui.geometry.Offset
import com.bayaan.core.models.MushafLineType as FfiMushafLineType
import com.bayaan.nativeapp.core.model.VerseKey
import kotlin.math.abs

/**
 * O(1)-ish exact visual hit-test against precomputed rendered DK lines & words.
 * Matches exact rendered pixel bounds (`±4px` word tolerance, nearest word fallback on the line).
 */
internal fun hitTestPreparedDkPage(
    page: PreparedDkPage,
    tapPx: Offset,
): DkLongPressHit? {
    var targetLine: PreparedDkLine? = null
    for (line in page.lines) {
        if (tapPx.y >= line.yTopPx && tapPx.y <= line.yTopPx + line.slotHeightPx) {
            targetLine = line
            break
        }
    }
    val line = targetLine ?: return null
    if (line.lineType == FfiMushafLineType.SURAH_NAME) return null
    if (line.lineType == FfiMushafLineType.BASMALLAH) {
        // Fatiha unnumbered Basmala -> let ViewModel/Rust confirm no-op cleanly
        val first = line.words.firstOrNull()
        return DkLongPressHit(
            wordId = first?.wordId ?: 0L,
            verseKey = first?.verseKey ?: VerseKey(line.surahNumber ?: 1, 0),
            wordPosition = first?.position ?: 0,
            lineNumber = line.lineNumber,
            isBasmalaLine = true,
            surahNumber = line.surahNumber,
        )
    }
    if (line.words.isEmpty()) return null

    // Exact hit with small horizontal slop, else closest word on the line
    var bestWord: PreparedDkWord? = null
    var bestDist = Float.MAX_VALUE
    for (w in line.words) {
        if (tapPx.x >= w.leftPx - 6f && tapPx.x <= w.rightPx + 6f) {
            bestWord = w
            break
        }
        val center = (w.leftPx + w.rightPx) * 0.5f
        val dist = abs(tapPx.x - center)
        if (dist < bestDist) {
            bestDist = dist
            bestWord = w
        }
    }
    val word = bestWord ?: return null
    return DkLongPressHit(
        wordId = word.wordId,
        verseKey = word.verseKey,
        wordPosition = word.position,
        lineNumber = line.lineNumber,
        isBasmalaLine = false,
        surahNumber = word.verseKey.surah,
    )
}
