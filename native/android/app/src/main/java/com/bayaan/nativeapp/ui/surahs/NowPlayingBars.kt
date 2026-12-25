package com.bayaan.nativeapp.ui.surahs

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * 3-bar audio equalizer matching `develop-ref/components/NowPlayingIndicator.tsx`.
 * Uses deterministic Rust mesh colors for [surahId] and pauses cleanly when [isPlaying] is false.
 */
@Composable
fun NowPlayingBars(
    isPlaying: Boolean,
    paletteHexColors: List<String>,
    modifier: Modifier = Modifier,
    barWidth: Dp = 3.dp,
    maxHeight: Dp = 16.dp,
    gap: Dp = 2.dp,
) {
    val barColors = remember(paletteHexColors) {
        val c0 = paletteHexColors.getOrNull(0)?.let { parseHexColor(it) } ?: Color(0xFF38BDF8)
        val c1 = paletteHexColors.getOrNull(1)?.let { parseHexColor(it) } ?: Color(0xFF818CF8)
        listOf(c0, c1)
    }
    val h1: Float
    val h2: Float
    val h3: Float
    // The transition exists only while playing, so a paused row requests no frames.
    if (isPlaying) {
        val infinite = rememberInfiniteTransition(label = "nowPlayingBars")
        val a1 by infinite.animateFloat(
            initialValue = 0.22f,
            targetValue = 0.55f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 520, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar1",
        )
        val a2 by infinite.animateFloat(
            initialValue = 0.95f,
            targetValue = 0.55f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 440, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar2",
        )
        val a3 by infinite.animateFloat(
            initialValue = 0.48f,
            targetValue = 0.18f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 580, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar3",
        )
        h1 = a1
        h2 = a2
        h3 = a3
    } else {
        h1 = 0.22f
        h2 = 0.22f
        h3 = 0.22f
    }
    val brush = remember(barColors) { Brush.verticalGradient(barColors) }

    Row(
        modifier = modifier.height(maxHeight),
        horizontalArrangement = Arrangement.spacedBy(gap),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        listOf(h1, h2, h3).forEach { frac ->
            Box(
                modifier = Modifier
                    .width(barWidth)
                    .fillMaxHeight(frac.coerceIn(0.18f, 1f))
                    .clip(RoundedCornerShape(2.dp))
                    .background(brush),
            )
        }
    }
}
