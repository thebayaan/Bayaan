package com.bayaan.nativeapp.widget.ui

import android.content.Context
import android.content.res.Configuration
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import androidx.glance.LocalContext
import androidx.glance.LocalSize

/** How much text may grow with the system's font size where a widget has the least room. */
private const val MOST_GROWTH_IN_A_SMALL_CELL = 1.15f

/**
 * What a size in sp is multiplied with in a widget of [size]. A cell does not grow with the system's font: in a
 * low or narrow one text at twice its size is cut or pushes the buttons out, so there it grows only a little.
 */
internal fun widgetTextFactor(fontScale: Float, size: DpSize): Float {
    val isSmall = WidgetSizes.isShort(size) || size.width < WidgetSizes.MEDIUM.width
    return if (isSmall && fontScale > MOST_GROWTH_IN_A_SMALL_CELL) MOST_GROWTH_IN_A_SMALL_CELL / fontScale else 1f
}

@Composable
internal fun widgetTextFactor(context: Context = LocalContext.current): Float =
    widgetTextFactor(fontScaleOf(context), LocalSize.current)

/** The text size of a widget: sp that respect how little room a small cell has. */
val Int.widgetSp: TextUnit
    @Composable get() = (this * widgetTextFactor()).sp

/** A letter or a number that fills a box of fixed size, whatever the system's font size is. */
val Int.boxedSp: TextUnit
    @Composable get() = (this / fontScaleOf(LocalContext.current)).sp

val Float.boxedSp: TextUnit
    @Composable get() = (this / fontScaleOf(LocalContext.current)).sp

/**
 * Glance has no `LocalConfiguration`, so nothing is drawn again by itself when this changes. [WidgetFontSize] starts
 * that, and a widget that may be alive then uses this as the key of its content, which else keeps the old sizes.
 */
internal fun fontScaleOf(context: Context): Float = context.resources.configuration.fontScale

/** The font size the placed widgets were drawn for. Their texts are made for it, so a new one draws them again. */
internal class WidgetFontSize(private var drawnFor: Float) {
    fun hasChanged(newConfig: Configuration): Boolean {
        if (newConfig.fontScale == drawnFor) return false
        drawnFor = newConfig.fontScale
        return true
    }
}
