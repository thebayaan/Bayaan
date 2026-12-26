package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import coil.compose.AsyncImage
import com.bayaan.nativeapp.ui.theme.Bayaan

/** Deterministic soft two-tone gradient used when no artwork is available (`ReciterImage` fallback). */
fun artworkFallbackBrush(seed: String, isDark: Boolean): Brush {
    val palettes = listOf(
        0xFF4F46E5L to 0xFF7C3AEDL,
        0xFF059669L to 0xFF10B981L,
        0xFFF59E0BL to 0xFFF97316L,
        0xFFEC4899L to 0xFF8B5CF6L,
        0xFF06B6D4L to 0xFF3B82F6L,
        0xFF0D9488L to 0xFF22C55EL,
    )
    val index = (seed.hashCode().toLong() and 0x7FFFFFFFL).toInt() % palettes.size
    val (a, b) = palettes[index]
    val alpha = if (isDark) 0.85f else 1f
    return Brush.linearGradient(listOf(Color(a).copy(alpha = alpha), Color(b).copy(alpha = alpha)))
}

/** First visible letter of [label] for the artwork fallback. */
fun artworkInitial(label: String): String =
    label.trim().firstOrNull { it.isLetterOrDigit() }?.uppercaseChar()?.toString().orEmpty()

/**
 * Round (or rounded-rect) artwork with a gradient + initial fallback, loaded with Coil. Used for
 * reciter portraits in the mini-player, queue, home carousels.
 */
@Composable
fun CircularArtwork(
    url: String?,
    fallbackLabel: String,
    modifier: Modifier = Modifier,
    size: Dp,
    shape: Shape = CircleShape,
) {
    val colors = Bayaan.colors
    Box(
        modifier = modifier
            .size(size)
            .clip(shape)
            .background(artworkFallbackBrush(fallbackLabel, colors.isDark), shape),
        contentAlignment = Alignment.Center,
    ) {
        val initial = artworkInitial(fallbackLabel)
        if (initial.isNotEmpty()) {
            Text(
                text = initial,
                style = Bayaan.type.style(size.value * 0.42f, FontWeight.Bold),
                color = Color.White.copy(alpha = 0.92f),
            )
        }
        if (!url.isNullOrBlank()) {
            AsyncImage(
                model = url,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

/** Rounded-square artwork variant (queue rows, panel art: `48.dp`, `8.dp` radius). */
@Composable
fun RoundedArtwork(
    url: String?,
    fallbackLabel: String,
    modifier: Modifier = Modifier,
    size: Dp,
    cornerRadius: Dp,
) {
    CircularArtwork(
        url = url,
        fallbackLabel = fallbackLabel,
        modifier = modifier,
        size = size,
        shape = RoundedCornerShape(cornerRadius),
    )
}
