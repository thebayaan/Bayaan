package com.bayaan.nativeapp.ui.home

import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/** Exact `ProfileIcon(filled = false)` from `develop-ref/components/Icons.tsx:155-158`. */
internal val ProfileOutlineVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "ProfileOutline",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2.5f,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(4f, 18f)
            curveTo(4f, 15.7908f, 5.79086f, 14f, 8f, 14f)
            horizontalLineTo(16f)
            curveTo(18.2091f, 14f, 20f, 15.7908f, 20f, 18f)
            curveTo(20f, 19.1045f, 19.1046f, 20f, 18f, 20f)
            horizontalLineTo(6f)
            curveTo(4.89543f, 20f, 4f, 19.1045f, 4f, 18f)
            close()
        }
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2.5f,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 4f)
            arcTo(3f, 3f, 0f, false, true, 12f, 10f)
            arcTo(3f, 3f, 0f, false, true, 12f, 4f)
            close()
        }
    }.build()
}

/** Exact Feather `plus-circle` icon (`HomeCardOptionsSheet.tsx:212`). */
internal val FeatherPlusCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherPlusCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 2f)
            arcTo(10f, 10f, 0f, false, true, 12f, 22f)
            arcTo(10f, 10f, 0f, false, true, 12f, 2f)
            close()
            moveTo(12f, 8f)
            verticalLineTo(16f)
            moveTo(8f, 12f)
            horizontalLineTo(16f)
        }
    }.build()
}

/** Exact Feather `minus-circle` icon (`HomeCardOptionsSheet.tsx:226`). */
internal val FeatherMinusCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherMinusCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 2f)
            arcTo(10f, 10f, 0f, false, true, 12f, 22f)
            arcTo(10f, 10f, 0f, false, true, 12f, 2f)
            close()
            moveTo(8f, 12f)
            horizontalLineTo(16f)
        }
    }.build()
}

/** Exact Feather `x-circle` icon (`AdhkarSessionOptionsSheet.tsx:51`). */
internal val FeatherXCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherXCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 2f)
            arcTo(10f, 10f, 0f, false, true, 12f, 22f)
            arcTo(10f, 10f, 0f, false, true, 12f, 2f)
            close()
            moveTo(15f, 9f)
            lineTo(9f, 15f)
            moveTo(9f, 9f)
            lineTo(15f, 15f)
        }
    }.build()
}
