package com.bayaan.nativeapp.widget.ui

import android.content.Context
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.util.TypedValue
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceModifier
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.WidgetText
import kotlin.math.roundToInt

/** The names a surah can go by where there is little room: its own, then without the article. */
fun surahNames(name: String): List<String> = listOf(name, WidgetText.shortSurahName(name, 0)).distinct()

/** The names a reciter can go by where there is little room: his own, then without the first names. */
fun reciterNames(name: String): List<String> {
    val words = name.split(' ').filter { it.isNotBlank() }
    return words.indices.map { words.drop(it).joinToString(" ") }.ifEmpty { listOf(name) }
}

/**
 * A name that is never cut: it gets smaller down to [minSp] (as large as that is at the usual font size), then the next of [names] takes its place. Only when
 * nothing fits does the last one end in dots. A launcher cannot do this itself, so the width comes from here.
 */
@Composable
fun WholeText(
    context: Context,
    names: List<String>,
    widthDp: Float,
    maxSp: Int,
    color: ColorProvider,
    fontWeight: FontWeight = FontWeight.Bold,
    minSp: Int = (maxSp * 7 + 9) / 10,
    maxLines: Int = 1,
    textAlign: TextAlign? = null,
    modifier: GlanceModifier = GlanceModifier,
) {
    val factor = widgetTextFactor(context)
    val (name, sp) = remember(names, widthDp, maxSp, minSp, maxLines, fontWeight, factor) {
        fittingName(context, names, widthDp, maxSp * factor, minSp, maxLines, isBold = fontWeight != FontWeight.Normal)
    }
    Text(
        text = name,
        maxLines = maxLines,
        modifier = modifier,
        style = TextStyle(color = color, fontSize = sp.sp, fontWeight = fontWeight, textAlign = textAlign),
    )
}

internal fun fittingName(
    context: Context,
    names: List<String>,
    widthDp: Float,
    maxSp: Float,
    minSp: Int,
    maxLines: Int,
    isBold: Boolean,
): Pair<String, Float> {
    val metrics = context.resources.displayMetrics
    // The launcher rounds its own way: a little less than the whole width is safe.
    val widthPx = ((widthDp - 2f) * metrics.density).roundToInt().coerceAtLeast(1)
    val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
        typeface = if (isBold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }
    // The width does not grow with the system's font size, so the least size must not either.
    val leastSp = (minSp / context.resources.configuration.fontScale.coerceAtLeast(1f)).coerceAtMost(maxSp)
    for (name in names) {
        var sp = maxSp
        while (sp >= leastSp) {
            paint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, metrics)
            val layout = StaticLayout.Builder.obtain(name, 0, name.length, paint, widthPx).build()
            if (layout.lineCount <= maxLines && layout.breaksBetweenWords(name)) return name to sp
            sp -= 0.5f
        }
    }
    return names.last() to leastSp
}

/** A word too long for the line is broken anywhere: "Al-M", "unafiqun". */
private fun Layout.breaksBetweenWords(text: String): Boolean =
    (0 until lineCount - 1).all { text[getLineEnd(it) - 1].isWhitespace() }
