package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.SheetDragHandle
import com.bayaan.nativeapp.ui.components.clearOfStatusBar
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.theme.windowDp

/**
 * Draws the exact `AdaptiveActionSheet` hairline border strictly along the top edge, rounded top
 * corners, and left/right vertical edges — intentionally omitting the bottom edge so no stray
 * hairline stroke appears along the bottom of the screen (`HomeCardOptionsSheet.tsx:247-250`).
 */
internal fun Modifier.homeTopAndSidesSheetBorder(
    color: Color,
    cornerRadius: Dp = BayaanDimens.SheetCornerRadius,
    strokeWidth: Dp = 0.5.dp,
): Modifier = drawWithCache {
    val strokePx = strokeWidth.toPx().coerceAtLeast(1f)
    val half = strokePx / 2f
    val radius = cornerRadius.toPx().coerceAtMost(minOf(size.width / 2f, size.height))
    val path = Path().apply {
        moveTo(half, size.height)
        lineTo(half, radius)
        arcTo(
            rect = Rect(left = half, top = half, right = 2f * radius - half, bottom = 2f * radius - half),
            startAngleDegrees = 180f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        lineTo(size.width - radius, half)
        arcTo(
            rect = Rect(
                left = size.width - 2f * radius + half,
                top = half,
                right = size.width - half,
                bottom = 2f * radius - half,
            ),
            startAngleDegrees = 270f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        lineTo(size.width - half, size.height)
    }
    val stroke = Stroke(width = strokePx)
    onDrawWithContent {
        drawContent()
        drawPath(path = path, color = color, style = stroke)
    }
}

/**
 * Adaptive Material 3 sheet/dialog container matching `ANDROID_SPEC.md` §3.1 & `HomeCardOptionsSheet.tsx`:
 * - Phone: `ModalBottomSheet` (`20.dp` top corners, top/left/right `0.5dp` `text@0.08` hairline with
 *   zero bottom border, `SheetDragHandle`, `20.dp` horizontal padding, `40.dp` bottom padding).
 * - Tablet (`>= 600dp`): centered elevated card [Dialog] (`maxWidth = 560.dp`, `maxHeight = 760.dp`,
 *   `20.dp` all corners) — zero iOS Liquid Glass.
 */
@Composable
internal fun HomeAdaptiveSheetContainer(
    isTablet: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = Bayaan.colors
    if (isTablet) {
        val shape = RoundedCornerShape(20.dp)
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(
                modifier = modifier
                    .padding(24.dp)
                    .widthIn(min = 320.dp, max = windowDp(560f))
                    .heightIn(max = windowDp(760f))
                    .border(1.dp, colors.text(0.08f), shape)
                    .skipLayoutWithoutRoom(),
                shape = shape,
                color = colors.background,
                tonalElevation = 0.dp,
                shadowElevation = 12.dp,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 20.dp),
                    content = content,
                )
            }
        }
    } else {
        val sheetShape = RoundedCornerShape(
            topStart = BayaanDimens.SheetCornerRadius,
            topEnd = BayaanDimens.SheetCornerRadius,
        )
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            modifier = modifier.skipLayoutWithoutRoom(),
            containerColor = colors.background,
            contentColor = colors.text,
            shape = sheetShape,
            scrimColor = Color.Black.copy(alpha = AdaptiveSheetMetrics.CardScrimAlpha),
            tonalElevation = 0.dp,
            dragHandle = null,
            contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
        ) {
            DialogSystemBars(isDark = colors.isDark)
            Column(
                modifier = Modifier
                    .clearOfStatusBar()
                    .fillMaxWidth()
                    .homeTopAndSidesSheetBorder(
                        color = colors.text(0.08f),
                        cornerRadius = BayaanDimens.SheetCornerRadius,
                    )
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp)
                    .padding(bottom = 40.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                SheetDragHandle()
                content()
            }
        }
    }
}
