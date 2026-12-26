package com.bayaan.nativeapp.ui.components.icons

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

/** Every Bayaan icon is built on a 24x24 viewport so callers can size them uniformly. */
private const val ICON_VIEWPORT = 24f

/**
 * Builds a 24dp [ImageVector]. Icons whose source SVG used a different `viewBox` pass a
 * uniform [scale] plus [tx]/[ty] (centering, "xMidYMid meet") which wrap the content in one group.
 */
internal fun buildIcon(
    name: String,
    scale: Float = 1f,
    tx: Float = 0f,
    ty: Float = 0f,
    block: ImageVector.Builder.() -> Unit,
): ImageVector {
    val builder =
        ImageVector.Builder(
            name = "Bayaan.$name",
            defaultWidth = 24.dp,
            defaultHeight = 24.dp,
            viewportWidth = ICON_VIEWPORT,
            viewportHeight = ICON_VIEWPORT,
        )
    val fitted = scale != 1f || tx != 0f || ty != 0f
    if (fitted) {
        builder.addGroup(scaleX = scale, scaleY = scale, translationX = tx, translationY = ty)
    }
    builder.block()
    if (fitted) {
        builder.clearGroup()
    }
    return builder.build()
}

/**
 * Adds one SVG-style path in opaque black (callers tint through `Icon(tint = ...)`, which keeps
 * only alpha). [alpha] mirrors the SVG `opacity` attribute; [fillAlpha]/[strokeAlpha] override it.
 */
internal fun ImageVector.Builder.svgPath(
    d: String,
    fill: Boolean = false,
    stroke: Boolean = false,
    strokeWidth: Float = 1f,
    cap: StrokeCap = StrokeCap.Butt,
    join: StrokeJoin = StrokeJoin.Miter,
    alpha: Float = 1f,
    fillAlpha: Float = alpha,
    strokeAlpha: Float = alpha,
    evenOdd: Boolean = false,
): ImageVector.Builder =
    addPath(
        pathData = PathParser().parsePathString(d).toNodes(),
        pathFillType = if (evenOdd) PathFillType.EvenOdd else PathFillType.NonZero,
        fill = if (fill) SolidColor(Color.Black) else null,
        fillAlpha = fillAlpha,
        stroke = if (stroke) SolidColor(Color.Black) else null,
        strokeAlpha = strokeAlpha,
        strokeLineWidth = strokeWidth,
        strokeLineCap = cap,
        strokeLineJoin = join,
    )
