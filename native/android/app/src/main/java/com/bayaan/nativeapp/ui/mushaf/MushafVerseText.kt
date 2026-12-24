package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.ui.study.digitalKhattTightTextStyle
import com.bayaan.nativeapp.ui.study.isAllahNameWord
import com.bayaan.nativeapp.ui.study.trimDigitalKhattVerticalPadding
import kotlin.math.abs

/** Where a word sits in the paragraph, and the Hafs word it is. */
@Immutable
internal data class WordCharRange(
    val start: Int,
    val end: Int,
    val verseKey: VerseKey,
    val wordPosition: Int,
    val isAyahEnd: Boolean,
)

/** One word in its colours: the Allah-name highlight for the whole word, else its tajweed. */
internal fun annotateMushafWord(
    word: FfiReadingWord,
    textColor: Color,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    isAllahName: (String) -> Boolean = ::isAllahNameWord,
): AnnotatedString {
    if (allahNameColor != null && !word.isAyahEnd && isAllahName(word.text)) {
        return AnnotatedString(word.text, SpanStyle(color = allahNameColor))
    }
    return buildAnnotatedQuranText(
        text = word.text,
        defaultColor = textColor,
        tajweedSpans = if (tajweedEnabled) word.tajweedSpans else emptyList(),
    )
}

/** Joins [words] with single spaces, exactly as the mushaf writes them, end marker included. */
internal fun buildMushafVerse(
    words: List<FfiReadingWord>,
    textColor: Color,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    isAllahName: (String) -> Boolean = ::isAllahNameWord,
): Pair<AnnotatedString, List<WordCharRange>> {
    val ranges = ArrayList<WordCharRange>(words.size)
    val text = buildAnnotatedString {
        for (word in words) {
            if (length > 0) append(' ')
            val start = length
            append(annotateMushafWord(word, textColor, tajweedEnabled, allahNameColor, isAllahName))
            ranges += WordCharRange(start, length, word.verseKey.toAppModel(), word.qulPosition.toInt(), word.isAyahEnd)
        }
    }
    return text to ranges
}

/** The word at a cursor offset (the offset after its last letter included), or null on the end marker. */
internal fun wordAt(ranges: List<WordCharRange>, offset: Int): WordCharRange? =
    ranges.firstOrNull { offset in it.start..it.end }?.takeUnless { it.isAyahEnd }

private fun wordAt(layout: TextLayoutResult, ranges: List<WordCharRange>, position: Offset): WordCharRange? {
    val line = layout.getLineForVerticalPosition(position.y)
    if (position.x !in layout.getLineLeft(line)..layout.getLineRight(line)) return null
    return wordAt(ranges, layout.getOffsetForPosition(position))
}

/**
 * Key of the footnote marker under a tap. A cursor offset is the nearest gap between letters, so the
 * marker can start at it or end at it.
 */
internal fun footnoteKeyAt(layout: TextLayoutResult, text: AnnotatedString, position: Offset): String? {
    val cursor = layout.getOffsetForPosition(position)
    return listOf(cursor - 1, cursor)
        .filter { it in text.indices }
        .mapNotNull { index ->
            text.getStringAnnotations(tag = "footnote", start = index, end = index + 1).firstOrNull()
                ?.let { it.item to abs(layout.getBoundingBox(index).center.x - position.x) }
        }
        .minByOrNull { it.second }
        ?.first
}

/** RN's text weight (`getArabicTextWeightStrokeWidth`): the fonts have one weight, so an outline thickens it. */
internal fun Modifier.arabicTextWeight(
    weight: MushafTextWeight,
    fontSizeSp: Float,
    layout: () -> TextLayoutResult?,
): Modifier {
    val strokeEm = when (weight) {
        MushafTextWeight.NORMAL -> return this
        MushafTextWeight.MEDIUM -> 0.015f
        MushafTextWeight.BOLD -> 0.028f
    }
    return drawWithContent {
        drawContent()
        layout()?.let { drawText(it, drawStyle = Stroke(width = (fontSizeSp * strokeEm).sp.toPx())) }
    }
}

/**
 * A verse as one right-to-left paragraph of the mushaf's words. A tap on a word reports that word's own
 * Hafs verse and position; any other tap is [onTap].
 */
@Composable
internal fun MushafVerseText(
    words: List<FfiReadingWord>,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    textColor: Color,
    textWeight: MushafTextWeight,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    onWordTap: (VerseKey, Int) -> Unit,
    onTap: () -> Unit,
    onLongPress: () -> Unit,
    modifier: Modifier = Modifier,
    textAlign: TextAlign = TextAlign.Start,
) {
    val (text, ranges) = remember(words, textColor, tajweedEnabled, allahNameColor) {
        buildMushafVerse(words, textColor, tajweedEnabled, allahNameColor)
    }
    var layout by remember(text) { mutableStateOf<TextLayoutResult?>(null) }
    val haptics = LocalHapticFeedback.current
    val latestOnWordTap by rememberUpdatedState(onWordTap)
    val latestOnTap by rememberUpdatedState(onTap)
    val latestOnLongPress by rememberUpdatedState(onLongPress)

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        Text(
            text = text,
            style = digitalKhattTightTextStyle(fontFamily, fontSizeSp, textColor)
                .copy(lineHeight = (fontSizeSp * 1.65f).sp, textAlign = textAlign),
            onTextLayout = { layout = it },
            modifier = modifier
                .fillMaxWidth()
                .trimDigitalKhattVerticalPadding(fontSizeSp = fontSizeSp, ascentEm = 1.20f, descentEm = 0.50f)
                .pointerInput(ranges) {
                    detectTapGestures(
                        onLongPress = {
                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                            latestOnLongPress()
                        },
                        onTap = { position ->
                            val hit = layout?.let { wordAt(it, ranges, position) }
                            if (hit != null) latestOnWordTap(hit.verseKey, hit.wordPosition) else latestOnTap()
                        },
                    )
                }
                .arabicTextWeight(textWeight, fontSizeSp) { layout },
        )
    }
}

/** One word (or end marker) of a word-by-word grid. */
@Composable
internal fun MushafWordText(
    word: FfiReadingWord,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    textColor: Color,
    textWeight: MushafTextWeight,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    modifier: Modifier = Modifier,
) {
    val text = remember(word, textColor, tajweedEnabled, allahNameColor) {
        annotateMushafWord(word, textColor, tajweedEnabled, allahNameColor)
    }
    var layout by remember(text) { mutableStateOf<TextLayoutResult?>(null) }
    Text(
        text = text,
        style = digitalKhattTightTextStyle(fontFamily, fontSizeSp, textColor),
        maxLines = 1,
        softWrap = false,
        onTextLayout = { layout = it },
        modifier = modifier
            .trimDigitalKhattVerticalPadding(fontSizeSp = fontSizeSp, ascentEm = 1.20f, descentEm = 0.50f)
            .arabicTextWeight(textWeight, fontSizeSp) { layout },
    )
}

/** The basmala above a surah, in the fonts' own wide basmala form. */
@Composable
internal fun MushafBasmalaText(
    text: String,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    textColor: Color,
    textWeight: MushafTextWeight,
    modifier: Modifier = Modifier,
) {
    var layout by remember(text) { mutableStateOf<TextLayoutResult?>(null) }
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        Text(
            text = text,
            style = digitalKhattTightTextStyle(fontFamily, fontSizeSp, textColor)
                .copy(textAlign = TextAlign.Center, fontFeatureSettings = "'basm' 1"),
            onTextLayout = { layout = it },
            modifier = modifier
                .fillMaxWidth()
                .trimDigitalKhattVerticalPadding(fontSizeSp = fontSizeSp, ascentEm = 1.20f, descentEm = 0.50f)
                .arabicTextWeight(textWeight, fontSizeSp) { layout },
        )
    }
}
