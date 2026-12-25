package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.core.ffi.findTextAllahNameSpans
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.ui.study.digitalKhattTightTextStyle
import com.bayaan.nativeapp.ui.study.isAllahNameWord
import com.bayaan.nativeapp.ui.study.trimDigitalKhattVerticalPadding
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import kotlin.math.abs

/** Where a word sits in the paragraph, and the Hafs word it is. */
@Immutable
internal data class WordCharRange(
    val start: Int,
    val end: Int,
    val verseKey: VerseKey,
    val wordPosition: Int,
    val isAyahEnd: Boolean,
    val wordId: UInt,
)

/** The characters of each divine name in [text], without the letters joined to its front. */
internal fun allahNameRanges(text: String): List<IntRange> =
    runCatching { findTextAllahNameSpans(text).map { it.startChar.toInt() until it.endChar.toInt() } }
        .getOrDefault(emptyList())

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

/**
 * Joins [words] with single spaces, exactly as the mushaf writes them, end marker included. The silah
 * marks of [silahSpans] (by word id) lie over the tajweed and the divine names over both.
 */
internal fun buildMushafVerse(
    words: List<FfiReadingWord>,
    textColor: Color,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    silahSpans: Map<Long, List<IntRange>> = emptyMap(),
    silahColor: Color? = null,
    allahNames: (String) -> List<IntRange> = ::allahNameRanges,
): Pair<AnnotatedString, List<WordCharRange>> {
    val ranges = ArrayList<WordCharRange>(words.size)
    val text = buildAnnotatedString {
        fun colour(color: Color, start: Int, end: Int) {
            if (end > start) addStyle(SpanStyle(color = color), start, end)
        }
        for (word in words) {
            if (length > 0) append(' ')
            val start = length
            append(annotateMushafWord(word, textColor, tajweedEnabled, allahNameColor = null))
            if (silahColor != null) {
                for (span in silahSpans[word.wordId.toLong()].orEmpty()) {
                    colour(silahColor, start + span.first, minOf(start + span.last + 1, length))
                }
            }
            ranges += WordCharRange(
                start = start,
                end = length,
                verseKey = word.verseKey.toAppModel(),
                wordPosition = word.qulPosition.toInt(),
                isAyahEnd = word.isAyahEnd,
                wordId = word.wordId,
            )
        }
        if (allahNameColor != null) {
            for (name in allahNames(words.joinToString(" ") { it.text })) {
                colour(allahNameColor, name.first, minOf(name.last + 1, length))
            }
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
 * Key of the footnote marker at a tap, or just beside it: markers are small. A cursor offset is only the
 * nearest gap between letters, also for a tap far from any text, so the marker's own place decides.
 */
internal fun footnoteKeyAt(layout: TextLayoutResult, text: AnnotatedString, position: Offset): String? {
    val cursor = layout.getOffsetForPosition(position)
    return (cursor - 2..cursor + 1)
        .filter { it in text.indices }
        .mapNotNull { index ->
            val key = text.getStringAnnotations(tag = "footnote", start = index, end = index + 1).firstOrNull()?.item
            val box = layout.getBoundingBox(index)
            key?.takeIf { box.inflate(box.height * 0.3f).contains(position) }
                ?.let { it to abs(box.center.x - position.x) }
        }
        .minByOrNull { it.second }
        ?.first
}

/** A tint behind the letters of [ranges], as `SkiaVerseText.tsx` marks the words that differ from Hafs. */
private fun Modifier.tintBehind(
    ranges: List<WordCharRange>,
    color: Color,
    fontSizeSp: Float,
    layout: () -> TextLayoutResult?,
): Modifier = if (ranges.isEmpty()) {
    this
} else {
    drawBehind {
        val text = layout() ?: return@drawBehind
        val em = fontSizeSp.sp.toPx()
        for (range in ranges) {
            for (line in text.getLineForOffset(range.start)..text.getLineForOffset(range.end - 1)) {
                val start = maxOf(range.start, text.getLineStart(line))
                val end = minOf(range.end, text.getLineEnd(line, visibleEnd = true))
                if (start >= end) continue
                val bounds = text.getPathForRange(start, end).getBounds()
                drawRoundRect(
                    color = color,
                    topLeft = Offset(bounds.left, text.getLineBaseline(line) - 1.05f * em),
                    size = Size(bounds.width, 1.5f * em),
                    cornerRadius = CornerRadius(4.dp.toPx()),
                )
            }
        }
    }
}

/** RN's text weight (`getArabicTextWeightStrokeWidth`): the fonts have one weight, so an outline thickens it. */
internal fun Modifier.arabicTextWeight(
    weight: MushafTextWeight,
    fontSizeSp: Float,
    layout: () -> TextLayoutResult?,
): Modifier {
    if (weight == MushafTextWeight.NORMAL) return this
    return drawWithContent {
        drawContent()
        layout()?.let { drawText(it, drawStyle = Stroke(width = (fontSizeSp * weight.strokeEm).sp.toPx())) }
    }
}

internal val MushafTextWeight.strokeEm: Float
    get() = when (this) {
        MushafTextWeight.NORMAL -> 0f
        MushafTextWeight.MEDIUM -> 0.015f
        MushafTextWeight.BOLD -> 0.028f
    }

/**
 * A verse as one right-to-left paragraph of the mushaf's words. A tap on a word reports that word's own
 * Hafs verse and position; any other tap is [onTap]. The words of [markedWordIds] read differently from
 * Hafs and are tinted; [silahSpans] are character ranges inside a word's text, by word id.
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
    onLongPress: (() -> Unit)?,
    modifier: Modifier = Modifier,
    textAlign: TextAlign = TextAlign.Start,
    markedWordIds: Set<UInt> = emptySet(),
    markedWordColor: Color = BayaanSemantic.RewayahDiffBackground,
    silahSpans: Map<Long, List<IntRange>> = emptyMap(),
    silahColor: Color? = null,
) {
    val (text, ranges) = remember(words, textColor, tajweedEnabled, allahNameColor, silahSpans, silahColor) {
        buildMushafVerse(words, textColor, tajweedEnabled, allahNameColor, silahSpans, silahColor)
    }
    val marked = remember(ranges, markedWordIds) { markedRanges(ranges, markedWordIds) }
    var layout by remember(text.text) { mutableStateOf<TextLayoutResult?>(null) }
    val haptics = LocalHapticFeedback.current
    val latestOnWordTap by rememberUpdatedState(onWordTap)
    val latestOnTap by rememberUpdatedState(onTap)
    val latestOnLongPress by rememberUpdatedState(onLongPress)

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        QuranText(
            text = text,
            color = textColor,
            fontSizeSp = fontSizeSp,
            textWeight = textWeight,
            style = digitalKhattTightTextStyle(fontFamily, fontSizeSp, textColor)
                .copy(
                    // As far apart as Skia sets them, so that marks of two lines never meet.
                    lineHeight = (fontSizeSp * 2.4f).sp,
                    lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None),
                    textAlign = textAlign,
                ),
            onTextLayout = { layout = it },
            modifier = modifier
                .fillMaxWidth()
                .pointerInput(ranges) {
                    detectTapGestures(
                        onLongPress = {
                            latestOnLongPress?.let { open ->
                                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                open()
                            }
                        },
                        onTap = { position ->
                            val hit = layout?.let { wordAt(it, ranges, position) }
                            if (hit != null) latestOnWordTap(hit.verseKey, hit.wordPosition) else latestOnTap()
                        },
                    )
                }
                .tintBehind(marked, markedWordColor, fontSizeSp) { layout },
        )
    }
}

/** The words of [markedWordIds]; never the end marker, which no reading changes. */
internal fun markedRanges(ranges: List<WordCharRange>, markedWordIds: Set<UInt>): List<WordCharRange> =
    if (markedWordIds.isEmpty()) {
        emptyList()
    } else {
        ranges.filter { it.wordId in markedWordIds && !it.isAyahEnd && it.end > it.start }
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
    QuranText(
        text = text,
        color = textColor,
        fontSizeSp = fontSizeSp,
        textWeight = textWeight,
        style = digitalKhattTightTextStyle(fontFamily, fontSizeSp, textColor),
        maxLines = 1,
        softWrap = false,
        modifier = modifier
            .trimDigitalKhattVerticalPadding(fontSizeSp = fontSizeSp, ascentEm = 1.20f, descentEm = 0.50f),
    )
}

/** The basmala above a surah, in the fonts' own wide basmala form, smaller where one line would not hold it. */
@Composable
internal fun MushafBasmalaText(
    text: String,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    textColor: Color,
    textWeight: MushafTextWeight,
    modifier: Modifier = Modifier,
    allahNameColor: Color? = null,
) {
    var layout by remember(text) { mutableStateOf<TextLayoutResult?>(null) }
    val name = remember(text, allahNameColor) {
        val range = allahNameColor?.let { allahNameRanges(text).firstOrNull() }
        listOfNotNull(range?.let { InkRun(it.first, it.last + 1, allahNameColor) })
    }
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        BoxWithConstraints(modifier = modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            fun style(sizeSp: Float) = digitalKhattTightTextStyle(fontFamily, sizeSp, textColor)
                .copy(textAlign = TextAlign.Center, fontFeatureSettings = "'basm' 1")
            val measurer = rememberTextMeasurer()
            val room = constraints.maxWidth
            val density = LocalDensity.current
            val sizeSp = remember(text, fontFamily, fontSizeSp, room, density) {
                val needed = measurer.measure(text, style(fontSizeSp), softWrap = false).size.width
                // In pixels, because sp do not grow evenly with a large system font. A little less than the
                // room, as widths are rounded.
                if (needed > room) {
                    with(density) { (fontSizeSp.sp.toPx() * room / needed * 0.98f).toSp().value }
                } else {
                    fontSizeSp
                }
            }
            Text(
                text = text,
                style = style(sizeSp),
                maxLines = 1,
                softWrap = false,
                onTextLayout = { layout = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .trimDigitalKhattVerticalPadding(fontSizeSp = sizeSp, ascentEm = 1.20f, descentEm = 0.50f)
                    .ink(name, tints = emptyList(), textColor, textWeight, sizeSp) { layout },
            )
        }
    }
}
