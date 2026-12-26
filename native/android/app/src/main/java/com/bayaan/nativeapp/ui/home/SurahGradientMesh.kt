package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.FfiSurahMeshPalette

@Immutable
internal data class MeshBlobColors(
    val c0: Color,
    val c1: Color,
    val c2: Color,
    val c3: Color,
)

/**
 * Pure-Compose 4-blob radial gradient mesh matching `develop-ref/components/hero/SurahGradientMesh.tsx`,
 * hydrated strictly from Rust's [FfiSurahMeshPalette] (`BayaanEngine.meshPaletteForSurah` /
 * `meshPaletteForKey`) — zero duplicated Kotlin color palette tables.
 */
@Composable
fun SurahGradientMesh(
    palette: FfiSurahMeshPalette,
    isDark: Boolean,
    modifier: Modifier = Modifier,
) {
    val blobColors = remember(palette.colors, isDark) {
        if (palette.colors.isEmpty()) {
            null
        } else {
            val base = if (isDark) Color(0xFF0A0A0F) else Color(0xFFF5F4FA)
            val parsed = palette.colors.map { parseHexColor(it) }
            val c0 = parsed.getOrElse(0) { base }
            val c1 = parsed.getOrElse(1) { c0 }
            val c2 = parsed.getOrElse(2) { c1 }
            val c3 = parsed.getOrElse(3) { c0 }
            MeshBlobColors(c0 = c0, c1 = c1, c2 = c2, c3 = c3)
        }
    } ?: return

    SurahGradientMesh(
        colors = blobColors,
        isDark = isDark,
        modifier = modifier,
    )
}

/**
 * Pure-Compose 4-blob radial gradient mesh drawing the 4 overlapping elliptical blobs at
 * `(0.15, 0.20)`, `(0.85, 0.15)`, `(0.75, 0.85)`, and `(0.20, 0.80)`.
 *
 * Uses [Modifier.drawWithCache] so all 4 [Brush.radialGradient] shaders are allocated ONCE
 * per size/theme/palette change (zero per-frame draw allocations).
 */
@Composable
internal fun SurahGradientMesh(
    colors: MeshBlobColors,
    isDark: Boolean,
    modifier: Modifier = Modifier,
) {
    val base = if (isDark) Color(0xFF0A0A0F) else Color(0xFFF5F4FA)
    val blobOpacity = if (isDark) 0.30f else 0.22f

    Box(
        modifier = modifier.drawWithCache {
            val maxDim = size.maxDimension
            val center0 = Offset(size.width * 0.15f, size.height * 0.20f)
            val radius0 = maxDim * 0.65f
            val center1 = Offset(size.width * 0.85f, size.height * 0.15f)
            val radius1 = maxDim * 0.60f
            val center2 = Offset(size.width * 0.75f, size.height * 0.85f)
            val radius2 = maxDim * 0.65f
            val center3 = Offset(size.width * 0.20f, size.height * 0.80f)
            val radius3 = maxDim * 0.55f

            fun radialBrush(color: Color, center: Offset, radius: Float): Brush? =
                if (radius > 0f) {
                    Brush.radialGradient(
                        colorStops = arrayOf(
                            0.0f to color.copy(alpha = blobOpacity),
                            0.5f to color.copy(alpha = blobOpacity * 0.5f),
                            1.0f to color.copy(alpha = 0f),
                        ),
                        center = center,
                        radius = radius,
                    )
                } else {
                    null
                }

            val brush0 = radialBrush(colors.c0, center0, radius0)
            val brush1 = radialBrush(colors.c1, center1, radius1)
            val brush2 = radialBrush(colors.c2, center2, radius2)
            val brush3 = radialBrush(colors.c3, center3, radius3)

            onDrawBehind {
                drawRect(color = base)
                if (brush0 != null) drawCircle(brush = brush0, radius = radius0, center = center0)
                if (brush1 != null) drawCircle(brush = brush1, radius = radius1, center = center1)
                if (brush2 != null) drawCircle(brush = brush2, radius = radius2, center = center2)
                if (brush3 != null) drawCircle(brush = brush3, radius = radius3, center = center3)
            }
        },
    )
}
