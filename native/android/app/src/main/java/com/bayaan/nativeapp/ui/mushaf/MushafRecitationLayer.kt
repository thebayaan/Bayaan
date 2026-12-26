package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.Color as AndroidColor
import android.graphics.Paint
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.toArgb
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.hifz.MushafRecitationMarkDecoration
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationRevealCursor
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.hifz.RecitationOverlayColors
import com.bayaan.nativeapp.ui.hifz.recitationOverlayColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlin.math.max
import kotlin.math.min

/** A word of the page by its verse and 1-based position. */
@Immutable
internal data class RecitationWord(val verseKey: VerseKey, val position: Int)

/** A word as drawn, for finding the mark under a tap. */
internal class RecitationWordBox(val word: RecitationWord, val left: Float, val right: Float)

/**
 * The page position of Tilawa's word [wordIndex] (0-based). Tilawa divides verses as the mushaf
 * does but for 37:130, where it splits إِلْ يَاسِينَ in two (`recitedWord.ts:dkWordPosition`).
 */
internal fun recitedWordPosition(surah: Int, ayah: Int, wordIndex: Int, totalWords: Int): Int {
    val position = wordIndex.coerceAtLeast(0) + 1
    return if (surah == 37 && ayah == 130 && totalWords == 4) min(position, 3) else position
}

/** Follow-along of the reader's own recitation, as the page canvases draw it. */
@Immutable
internal class PageRecitation(
    state: MushafRecitationOverlayState,
    colors: RecitationOverlayColors,
    /** Ayat that may have been skipped, or read in place of a similar one ("2:5"). */
    flaggedVerseKeys: Set<String> = emptySet(),
) {
    private val isTakeActive = state.isTakeActive
    private val hidesText = isTakeActive && state.hideText
    private val revealedThrough: MushafRecitationRevealCursor? = state.revealedThrough
    private val activeWord: RecitationWord? = state.activeWord?.takeIf { isTakeActive }?.let {
        RecitationWord(
            VerseKey(it.surah, it.ayah),
            recitedWordPosition(it.surah, it.ayah, it.wordIndex0Based, it.totalWords),
        )
    }
    private val recitedVerses: Set<VerseKey> =
        if (isTakeActive) {
            state.recitedVerseKeys.mapNotNullTo(HashSet()) { VerseKey.parse(it) } - setOfNotNull(activeWord?.verseKey)
        } else {
            emptySet()
        }
    private val flaggedVerses: Set<VerseKey> =
        if (isTakeActive) flaggedVerseKeys.mapNotNullTo(HashSet()) { VerseKey.parse(it) } else emptySet()

    // Marks stay after the take ends, until the next one.
    private val marks: Map<RecitationWord, List<MushafRecitationWordMark>> = state.marks.groupBy {
        RecitationWord(
            VerseKey(it.surah, it.ayah),
            recitedWordPosition(it.surah, it.ayah, it.wordIndex0Based, it.totalWords),
        )
    }

    val hasMarks: Boolean = marks.isNotEmpty()
    val hasFlags: Boolean = flaggedVerses.isNotEmpty()
    val mistakeArgb: Int = colors.mistakeUnderline.toArgb()
    private val mistakeInkArgb = colors.mistakeInk.toArgb()
    private val flagArgb = colors.ayahFlagBand.toArgb()
    private val recitedArgb = colors.recitedAyahTint.toArgb()
    private val activeWordArgb = colors.activeWordHighlight.toArgb()

    /** The word's own ink: red for a mistake, transparent while hidden, null for the page's colours. */
    fun inkOf(verseKey: VerseKey, position: Int, isAyahEnd: Boolean): Int? {
        if (isAyahEnd) return null
        val isMistake = marks[RecitationWord(verseKey, position)]?.any { it.colorsWordLetters } == true
        return when {
            isMistake -> mistakeInkArgb
            hidesText && !isRevealed(verseKey, position) -> AndroidColor.TRANSPARENT
            else -> null
        }
    }

    /** The faint tint under an ayah already recited; it goes under every other band. */
    fun recitedTintOf(verseKey: VerseKey): Int = if (verseKey in recitedVerses) recitedArgb else 0

    /** The band over a flagged ayah; it goes over the verse's own tint. */
    fun flagTintOf(verseKey: VerseKey): Int = if (verseKey in flaggedVerses) flagArgb else 0

    /** The band on the word being recited; it goes over every other band. */
    fun activeWordTintOf(verseKey: VerseKey, position: Int): Int =
        if (activeWord != null && activeWord.position == position && activeWord.verseKey == verseKey) {
            activeWordArgb
        } else {
            0
        }

    fun isUnderlined(verseKey: VerseKey, position: Int): Boolean =
        hasDecoration(verseKey, position, MushafRecitationMarkDecoration.UNDERLINE)

    fun hasCaret(verseKey: VerseKey, position: Int): Boolean =
        hasDecoration(verseKey, position, MushafRecitationMarkDecoration.CARET)

    private fun hasDecoration(verseKey: VerseKey, position: Int, decoration: MushafRecitationMarkDecoration) =
        marks[RecitationWord(verseKey, position)]?.any { it.decoration == decoration } == true

    private fun isRevealed(verseKey: VerseKey, position: Int): Boolean {
        val through = revealedThrough ?: return false
        return when {
            verseKey.surah != through.surah -> verseKey.surah < through.surah
            verseKey.ayah != through.ayah -> verseKey.ayah < through.ayah
            else -> position <= through.position1Based
        }
    }

    /**
     * The mark a tap at [x] opens, or null. An added mark sits in the gap before its word, so a tap
     * there or on that word finds it; a red word comes first (`recitationTap.ts:markAtChar`).
     * @param boxes the line's words, left to right
     */
    fun markAt(x: Float, boxes: List<RecitationWordBox>, slackPx: Float): MushafRecitationWordMark? {
        if (!hasMarks) return null
        fun distance(box: RecitationWordBox) = max(0f, max(box.left - x, x - box.right))
        val nearest = boxes.minByOrNull(::distance)?.takeIf { distance(it) <= slackPx } ?: return null
        val onWord = marks[nearest.word].orEmpty()
        (onWord.firstOrNull { it.kind != FfiHifzWordMarkKind.ADDED } ?: onWord.firstOrNull())?.let { return it }
        if (x >= nearest.left) return null
        val wordAfterGap = boxes.lastOrNull { it.right <= x } ?: return null
        return marks[wordAfterGap.word]?.firstOrNull { it.kind == FfiHifzWordMarkKind.ADDED }
    }
}

/** Null when there is nothing to draw. Tilawa follows Hafs only. */
@Composable
internal fun rememberPageRecitation(
    state: MushafRecitationOverlayState,
    rewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
): PageRecitation? = remember(state, rewayah, themeSpec) {
    if (rewayah != RewayahId.HAFS || !state.isOverlayActive) {
        null
    } else {
        PageRecitation(state, recitationOverlayColors(themeSpec.text, themeSpec.isDark), state.flaggedVerseKeys)
    }
}

/** Dotted line under a marked word. */
internal fun drawMistakeUnderline(
    canvas: AndroidCanvas,
    left: Float,
    right: Float,
    bottom: Float,
    fontSizePx: Float,
    density: Float,
    argb: Int,
    paint: Paint,
) {
    val dot = max(1.5f * density, fontSizePx * 0.07f)
    paint.color = argb
    var x = left + dot
    while (x <= right - dot) {
        canvas.drawCircle(x, bottom - dot / 2f, dot / 2f, paint)
        x += dot * 2.2f
    }
}

/** Small caret in the gap before the word an added mark stands on. */
internal fun drawAddedCaret(
    canvas: AndroidCanvas,
    wordRight: Float,
    /** Left edge of the word before it on the line, or null when it is the line's first. */
    previousWordLeft: Float?,
    maxRight: Float,
    bottom: Float,
    fontSizePx: Float,
    density: Float,
    argb: Int,
    paint: Paint,
) {
    val half = fontSizePx * 0.1f
    val x = min(
        if (previousWordLeft != null) (wordRight + previousWordLeft) / 2f else wordRight + half * 1.5f,
        maxRight - half,
    )
    val top = bottom - fontSizePx * 0.28f
    val style = paint.style
    paint.color = argb
    paint.style = Paint.Style.STROKE
    paint.strokeCap = Paint.Cap.ROUND
    paint.strokeWidth = max(1.5f * density, fontSizePx * 0.07f)
    canvas.drawLine(x, top, x - half, bottom, paint)
    canvas.drawLine(x, top, x + half, bottom, paint)
    paint.style = style
}
