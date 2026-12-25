package com.bayaan.nativeapp.ui.components

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** True for the pages behind the open full player: nothing needs to move there. */
internal val LocalPageCovered = compositionLocalOf { false }

/** One bar: it swings between two shares of the full height, and stands at [rest] while nothing plays. */
@Immutable
internal data class PlayingBar(val from: Float, val to: Float, val millis: Int, val rest: Float)

/**
 * The bars that move while something plays. The heights are read while drawing, in a layer of their own: a
 * frame paints these few points and neither composes nor lays out the row around them.
 */
@Composable
internal fun PlayingBars(
    bars: List<PlayingBar>,
    isMoving: Boolean,
    brush: Brush,
    barWidth: Dp,
    height: Dp,
    gap: Dp,
    modifier: Modifier = Modifier,
    corner: Dp = 1.dp,
    lowest: Float = 0f,
    isCentered: Boolean = false,
) {
    // The transition exists only while playing, so a paused row requests no frames.
    val moving = if (isMoving && !LocalPageCovered.current) {
        val transition = rememberInfiniteTransition(label = "playingBars")
        bars.map { bar ->
            transition.animateFloat(
                initialValue = bar.from,
                targetValue = bar.to,
                animationSpec = infiniteRepeatable(tween(bar.millis), RepeatMode.Reverse),
                label = "bar",
            )
        }
    } else {
        null
    }
    Spacer(
        modifier = modifier
            .size(width = barWidth * bars.size + gap * (bars.size - 1), height = height)
            .graphicsLayer()
            .drawBehind {
                val radius = CornerRadius(corner.toPx())
                bars.forEachIndexed { index, bar ->
                    val share = (moving?.get(index)?.value ?: bar.rest).coerceIn(lowest, 1f)
                    val barSize = Size(barWidth.toPx(), size.height * share)
                    val room = size.height - barSize.height
                    translate(left = index * (barWidth + gap).toPx(), top = if (isCentered) room / 2f else room) {
                        drawRoundRect(brush = brush, size = barSize, cornerRadius = radius)
                    }
                }
            },
    )
}
