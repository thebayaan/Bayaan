package com.bayaan.nativeapp.ui.share

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/** Exact Feather `image` SVG icon matching `ShareContent.tsx` Share as Image button. */
internal val FeatherImageIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherImageIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(5f, 3f)
            horizontalLineTo(19f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 21f, 5f)
            verticalLineTo(19f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 19f, 21f)
            horizontalLineTo(5f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 3f, 19f)
            verticalLineTo(5f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 5f, 3f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(10f, 8.5f)
            arcTo(1.5f, 1.5f, 0f, isMoreThanHalf = true, isPositiveArc = true, 7f, 8.5f)
            arcTo(1.5f, 1.5f, 0f, isMoreThanHalf = true, isPositiveArc = true, 10f, 8.5f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(21f, 15f)
            lineTo(16f, 10f)
            lineTo(5f, 21f)
        }
    }.build()
}

/** Exact Feather `type` SVG icon matching `ShareContent.tsx` Share as Text button. */
internal val FeatherTypeIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherTypeIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(4f, 7f)
            verticalLineTo(4f)
            horizontalLineTo(20f)
            verticalLineTo(7f)
            moveTo(9f, 20f)
            horizontalLineTo(15f)
            moveTo(12f, 4f)
            verticalLineTo(20f)
        }
    }.build()
}

/** Exact Feather `link` SVG icon matching `ShareContent.tsx` Share Link button. */
internal val FeatherLinkIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherLinkIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(10f, 13f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 17.54f, 13.54f)
            lineTo(20.54f, 10.54f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 13.47f, 3.47f)
            lineTo(11.75f, 5.18f)
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(14f, 11f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 6.46f, 10.46f)
            lineTo(3.46f, 13.46f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 10.53f, 20.53f)
            lineTo(12.24f, 18.82f)
        }
    }.build()
}
