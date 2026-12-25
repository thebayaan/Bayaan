package com.bayaan.nativeapp.ui.surahs

import com.bayaan.nativeapp.ui.components.PlayingBar
import com.bayaan.nativeapp.ui.components.PlayingBars
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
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
    val brush = remember(barColors) { Brush.verticalGradient(barColors) }
    PlayingBars(
        bars = NowPlayingShape,
        isMoving = isPlaying,
        brush = brush,
        barWidth = barWidth,
        height = maxHeight,
        gap = gap,
        modifier = modifier,
        corner = 2.dp,
        lowest = 0.18f,
        isCentered = true,
    )
}

private val NowPlayingShape = listOf(
    PlayingBar(from = 0.22f, to = 0.55f, millis = 520, rest = 0.22f),
    PlayingBar(from = 0.95f, to = 0.55f, millis = 440, rest = 0.22f),
    PlayingBar(from = 0.48f, to = 0.18f, millis = 580, rest = 0.22f),
)
