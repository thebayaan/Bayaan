package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.isSpecified
import androidx.compose.ui.semantics.SemanticsPropertyKey
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import kotlin.math.abs
import kotlin.math.roundToInt

/** The text of a [QuranText] with its colours, which its `Text` no longer has. */
internal val QuranInk = SemanticsPropertyKey<AnnotatedString>("QuranInk")

/** Characters `[start, end)` in a colour of their own, or on one. */
internal data class InkRun(val start: Int, val end: Int, val color: Color)

/** The colours [colorOf] finds in the spans of [text], without overlaps: a later span lies over an earlier one. */
internal fun inkRuns(text: AnnotatedString, colorOf: (SpanStyle) -> Color): List<InkRun> {
    val colors = arrayOfNulls<Color>(text.length)
    for (span in text.spanStyles) {
        val color = colorOf(span.item)
        if (color.isSpecified) colors.fill(color, span.start, span.end)
    }
    val runs = ArrayList<InkRun>()
    var start = 0
    for (index in 1..colors.size) {
        if (index < colors.size && colors[index] == colors[start]) continue
        colors[start]?.let { runs += InkRun(start, index, it) }
        start = index
    }
    return runs
}

/** A mark with a colour of its own, and the letter with all its marks that it stands on. */
internal data class MarkInk(val mark: InkRun, val letterStart: Int, val letterEnd: Int)

/** The runs of [ink] that colour nothing but marks a [MarksFont] can draw. */
internal fun marksWithInk(text: String, ink: List<InkRun>): List<MarkInk> = ink.mapNotNull { run ->
    if (run.start == 0 || (run.start until run.end).any { text[it] !in MarksFont.MARKS }) return@mapNotNull null
    var start = run.start
    while (start > 0 && isMark(text[start])) start--
    var end = run.end
    while (end < text.length && isMark(text[end])) end++
    MarkInk(run, start, end)
}

private fun isMark(character: Char): Boolean = Character.getType(character) == Character.NON_SPACING_MARK.toInt()

/** [ink] without the letters under [marks], which would lend those marks a colour that is not theirs. */
internal fun withoutLetters(ink: List<InkRun>, marks: List<MarkInk>): List<InkRun> = ink.flatMap { run ->
    val covered = marks.filter { it.letterStart < run.end && it.letterEnd > run.start }
    var start = run.start
    buildList {
        for (mark in covered) {
            if (mark.letterStart > start) add(run.copy(start = start, end = mark.letterStart))
            start = maxOf(start, mark.letterEnd)
        }
        if (start < run.end) add(run.copy(start = start))
    }
}

/** [text] without the colours of its spans. */
internal fun withoutInk(text: AnnotatedString): AnnotatedString = AnnotatedString(
    text = text.text,
    spanStyles = text.spanStyles.mapNotNull { span ->
        val rest = span.item.copy(color = Color.Unspecified, background = Color.Unspecified)
        if (rest == SpanStyle()) null else AnnotatedString.Range(rest, span.start, span.end)
    },
)

/**
 * Quran text whose spans colour parts of words. Android shapes every span apart from the letters around it,
 * so a mark at its edge would move to another place or vanish, which changes what is read. Here the text is
 * shaped once without its colours, and each colour is that same text, cut to the place of its letters.
 * A mark with a colour of its own is drawn again over its letter, in a [MarksFont].
 */
@Composable
internal fun QuranText(
    text: AnnotatedString,
    color: Color,
    fontSizeSp: Float,
    modifier: Modifier = Modifier,
    textWeight: MushafTextWeight = MushafTextWeight.NORMAL,
    style: TextStyle = LocalTextStyle.current,
    fontFamily: FontFamily? = null,
    fontWeight: FontWeight? = null,
    lineHeight: TextUnit = TextUnit.Unspecified,
    letterSpacing: TextUnit = TextUnit.Unspecified,
    textAlign: TextAlign? = null,
    overflow: TextOverflow = TextOverflow.Clip,
    softWrap: Boolean = true,
    maxLines: Int = Int.MAX_VALUE,
    onTextLayout: (TextLayoutResult) -> Unit = {},
) {
    val shaped = remember(text) { withoutInk(text) }
    val ink = remember(text, color) { inkRuns(text) { it.color }.filter { it.color != color } }
    val tints = remember(text) { inkRuns(text) { it.background } }
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val marks = remember(text, ink) { marksWithInk(text.text, ink) }
    val marksFont = rememberMarksFont(fontFamily ?: style.fontFamily, isNeeded = marks.isNotEmpty())
    val measurer = rememberTextMeasurer(cacheSize = 0)
    val marksLayout = remember(layout, marksFont, marks) {
        layout?.takeIf { marksFont != null && marks.isNotEmpty() && it.layoutInput.text == shaped }?.let { shown ->
            val input = shown.layoutInput
            measurer.measure(
                text = shaped,
                style = input.style.copy(fontFamily = marksFont),
                overflow = input.overflow,
                softWrap = input.softWrap,
                maxLines = input.maxLines,
                constraints = input.constraints,
                layoutDirection = input.layoutDirection,
                density = input.density,
            )
        }
    }
    val drawnMarks = remember(marksLayout, marks) {
        marks.filter { mark -> marksLayout != null && layout?.let { isSamePlace(it, marksLayout, mark) } == true }
    }
    val letters = remember(ink, marks, drawnMarks) { withoutLetters(ink, marks - drawnMarks.toSet()) }
    Text(
        text = shaped,
        color = color,
        fontSize = fontSizeSp.sp,
        fontFamily = fontFamily,
        fontWeight = fontWeight,
        lineHeight = lineHeight,
        letterSpacing = letterSpacing,
        textAlign = textAlign,
        overflow = overflow,
        softWrap = softWrap,
        maxLines = maxLines,
        style = style,
        onTextLayout = {
            layout = it
            onTextLayout(it)
        },
        // From the outside in: the marks lie over all that is drawn before them.
        modifier = modifier
            .semantics { this[QuranInk] = text }
            .markInk(drawnMarks, marksLayout, textWeight, fontSizeSp)
            .ink(letters, tints, color, textWeight, fontSizeSp) { layout },
    )
}

/** Whether the letter of [mark] stands in both layouts at the same place. */
private fun isSamePlace(text: TextLayoutResult, marks: TextLayoutResult, mark: MarkInk): Boolean {
    if (text.lineCount != marks.lineCount || mark.letterEnd > text.getLineEnd(text.lineCount - 1, visibleEnd = true)) return false
    val one = text.getPathForRange(mark.letterStart, mark.letterEnd).getBounds()
    val other = marks.getPathForRange(mark.letterStart, mark.letterEnd).getBounds()
    return abs(one.left - other.left) < 0.5f && abs(one.right - other.right) < 0.5f && abs(one.top - other.top) < 0.5f
}

/** Draws [marks] over the text in their own colours, from [layout], which shows nothing but marks. */
private fun Modifier.markInk(
    marks: List<MarkInk>,
    layout: TextLayoutResult?,
    weight: MushafTextWeight,
    fontSizeSp: Float,
): Modifier = if (marks.isEmpty() || layout == null) {
    this
} else {
    drawWithContent {
        drawContent()
        val reach = fontSizeSp.sp.toPx() * 0.3f
        for (mark in marks) {
            val letter = layout.getPathForRange(mark.letterStart, mark.letterEnd).getBounds()
            // A mark reaches over the letter's sides, and above its line.
            clipRect(letter.left - reach, letter.top - reach, letter.right + reach, letter.bottom + reach) {
                drawText(layout, color = mark.mark.color, drawStyle = Fill)
                if (weight != MushafTextWeight.NORMAL) {
                    drawText(layout, color = mark.mark.color, drawStyle = Stroke((fontSizeSp * weight.strokeEm).sp.toPx()))
                }
            }
        }
    }
}

/** Draws the text of [layout]: [tints] behind it, [ink] in its colours and the rest in [base]. */
internal fun Modifier.ink(
    ink: List<InkRun>,
    tints: List<InkRun>,
    base: Color,
    weight: MushafTextWeight,
    fontSizeSp: Float,
    layout: () -> TextLayoutResult?,
): Modifier = if (ink.isEmpty() && tints.isEmpty()) {
    arabicTextWeight(weight, fontSizeSp, layout)
} else {
    drawWithContent {
        // The layout of the text before this one would put the colours on other letters.
        val text = layout()
        if (text == null || (ink + tints).any { it.end > text.layoutInput.text.length }) {
            drawContent()
            return@drawWithContent
        }
        val outline = if (weight == MushafTextWeight.NORMAL) {
            null
        } else {
            Stroke(width = (fontSizeSp * weight.strokeEm).sp.toPx())
        }
        for (tint in tints) {
            for (place in placesOf(text, tint, reachesOut = false)) {
                drawRect(tint.color, place.topLeft, Size(place.width, place.height))
            }
        }
        val everyPlace = Path()
        val placeOfColor = LinkedHashMap<Color, Path>()
        for (run in ink) {
            for (place in placesOf(text, run, reachesOut = true)) {
                placeOfColor.getOrPut(run.color) { Path() }.addRect(place)
                everyPlace.addRect(place)
            }
        }
        clipPath(everyPlace, ClipOp.Difference) {
            this@drawWithContent.drawContent()
            if (outline != null) drawText(text, color = base, drawStyle = outline)
        }
        for ((color, place) in placeOfColor) {
            clipPath(place) {
                // Said outright: the text's paint keeps the outline of the last time.
                drawText(text, color = color, drawStyle = Fill)
                if (outline != null) drawText(text, color = color, drawStyle = outline)
            }
        }
    }
}

/**
 * Where the letters of [run] stand, in whole pixels so that two neighbours meet without a seam. With
 * [reachesOut], what hangs over the start or the end of a line belongs to the letter there.
 */
private fun placesOf(layout: TextLayoutResult, run: InkRun, reachesOut: Boolean): List<Rect> {
    val lastLine = layout.lineCount - 1
    if (lastLine < 0) return emptyList()
    val places = ArrayList<Rect>()
    for (line in layout.getLineForOffset(run.start)..layout.getLineForOffset(run.end - 1)) {
        val lineStart = layout.getLineStart(line)
        val lineEnd = layout.getLineEnd(line, visibleEnd = true)
        val start = maxOf(run.start, lineStart)
        val end = minOf(run.end, lineEnd)
        if (start >= end) continue
        val bounds = layout.getPathForRange(start, end).getBounds()
        if (bounds.width < 0.5f) continue
        val overhang = if (reachesOut) layout.layoutInput.style.fontSize.value * layout.layoutInput.density.density else 0f
        places += Rect(
            left = (bounds.left - if (end == lineEnd) overhang else 0f).roundToInt().toFloat(),
            top = (layout.getLineTop(line) - if (line == 0) overhang else 0f).roundToInt().toFloat(),
            right = (bounds.right + if (start == lineStart) overhang else 0f).roundToInt().toFloat(),
            bottom = (layout.getLineBottom(line) + if (line == lastLine) overhang else 0f).roundToInt().toFloat(),
        )
    }
    return places
}
