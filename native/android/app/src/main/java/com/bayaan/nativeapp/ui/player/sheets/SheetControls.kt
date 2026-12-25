package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetState
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.player.playerActiveAccent
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import kotlinx.coroutines.launch

/** Android Material 3 player sheet top corner radius (`VISUAL_SPEC_M8_M9_ANDROID.json:3947`). */
internal val PlayerSheetTopCornerRadius: Dp = 32.dp

/**
 * Adaptive Material 3 sheet container shared by all Player audio sheets (`AmbientMixerSheet`,
 * `RepeatStudioSheet`, `SpeedPickerSheet`, `SleepTimerSheet`, `PlayerOptionsSheet`, `QueueSheet`):
 * - **Phones (`min(w, h) < 600dp`):** Material 3 `ModalBottomSheet` with clean `32.dp` top corners,
 *   `theme.background` container, `0.dp` tonal elevation (no Material You bleed), `0.5.dp` top &
 *   top-corner hairline border (`text @ 8%`), `40.dp × 2.5.dp` drag indicator (`text @ 30%`),
 *   centered `18.sp` Bold header + optional `14.sp` Medium subtitle + `1.dp` `text @ 6%` divider.
 * - **Tablets & Unfolded Foldables (`min(w, h) >= 600dp`):** Centered elevated [AdaptiveActionSheet]
 *   card capped at `560.dp × 760.dp` (`ANDROID_SPEC.md` §§3.1–3.2).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PlayerModalSheet(
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    sheetState: SheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    title: String? = null,
    subtitle: String? = null,
    showHeaderDivider: Boolean = true,
    horizontalPadding: Dp = 20.dp,
    bottomPadding: Dp = 24.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )

    if (isTablet) {
        AdaptiveActionSheet(
            onDismiss = onDismiss,
            modifier = modifier,
            title = null,
            paneLabel = title,
            tabletPresentation = TabletSheetPresentation.CARD,
            scrimAlpha = AdaptiveSheetMetrics.CardScrimAlpha,
            sheetState = sheetState,
            isTabletOverride = true,
        ) {
            if (title != null) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = title,
                        style = type.style(18f, FontWeight.Bold),
                        color = colors.text,
                        textAlign = TextAlign.Center,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!subtitle.isNullOrBlank()) {
                        Text(
                            text = subtitle,
                            style = type.style(13.5f, FontWeight.Medium),
                            color = colors.textSecondary,
                            textAlign = TextAlign.Center,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                if (showHeaderDivider) {
                    HorizontalDivider(thickness = 1.dp, color = colors.text(0.06f))
                }
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f, fill = false),
                content = content,
            )
        }
        return
    }

    val sheetShape = RoundedCornerShape(
        topStart = PlayerSheetTopCornerRadius,
        topEnd = PlayerSheetTopCornerRadius,
    )

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        modifier = modifier.skipLayoutWithoutRoom(),
        shape = sheetShape,
        containerColor = colors.background,
        contentColor = colors.text,
        scrimColor = Color.Black.copy(alpha = AdaptiveSheetMetrics.CardScrimAlpha),
        tonalElevation = 0.dp,
        dragHandle = null,
        contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
    ) {
        DialogSystemBars(isDark = colors.isDark)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(sheetShape)
                .playerSheetTopBorder(
                    color = colors.text(0.08f),
                    cornerRadius = PlayerSheetTopCornerRadius,
                )
                .navigationBarsPadding(),
        ) {
            // Drag indicator (`40.dp × 2.5.dp`, `text @ 30%`)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 10.dp, bottom = 4.dp),
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    modifier = Modifier
                        .size(width = BayaanDimens.SheetHandleWidth, height = BayaanDimens.SheetHandleHeight)
                        .clip(RoundedCornerShape(50))
                        .background(colors.text(0.30f)),
                )
            }

            if (title != null) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 14.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = title,
                        style = type.style(18f, FontWeight.Bold),
                        color = colors.text,
                        textAlign = TextAlign.Center,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!subtitle.isNullOrBlank()) {
                        Text(
                            text = subtitle,
                            style = type.style(13.5f, FontWeight.Medium),
                            color = colors.textSecondary,
                            textAlign = TextAlign.Center,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                if (showHeaderDivider) {
                    HorizontalDivider(thickness = 1.dp, color = colors.text(0.06f))
                }
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = horizontalPadding)
                    .padding(bottom = bottomPadding),
                content = content,
            )
        }
    }
}

/** Draws a crisp 0.5dp top + rounded-corner hairline border without a bottom stroke. */
private fun Modifier.playerSheetTopBorder(
    color: Color,
    cornerRadius: Dp,
): Modifier = drawWithCache {
    val strokePx = 0.75.dp.toPx()
    val half = strokePx / 2f
    val r = cornerRadius.toPx().coerceAtMost(minOf(size.width / 2f, size.height))
    val path = Path().apply {
        moveTo(half, r)
        arcTo(
            rect = Rect(left = half, top = half, right = half + r * 2f, bottom = half + r * 2f),
            startAngleDegrees = 180f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        lineTo(size.width - r - half, half)
        arcTo(
            rect = Rect(
                left = size.width - r * 2f - half,
                top = half,
                right = size.width - half,
                bottom = half + r * 2f,
            ),
            startAngleDegrees = 270f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
    }
    val stroke = Stroke(width = strokePx, cap = StrokeCap.Round)
    onDrawWithContent {
        drawContent()
        drawPath(
            path = path,
            color = color,
            style = stroke,
        )
    }
}

/** Production pill chip: `text @ 6%` fill, active = `text` fill with `background` ink, SemiBold. */
@Composable
internal fun SheetPillChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 40.dp,
    textSize: Float = 14f,
    horizontalPadding: Dp = 14.dp,
    contentDescription: String? = null,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(20.dp)
    Box(
        modifier = modifier
            .height(height)
            .clip(shape)
            .background(if (selected) colors.text else colors.text(0.06f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics {
                this.selected = selected
                if (contentDescription != null) this.contentDescription = contentDescription
            }
            .padding(horizontal = horizontalPadding),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(textSize, FontWeight.SemiBold),
            color = if (selected) colors.background else colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** Equal-width grid of chips (`columns` per row, `8.dp` gaps); the last row is padded with spacers. */
@Composable
internal fun <T> SheetChipGrid(
    items: List<T>,
    columns: Int,
    modifier: Modifier = Modifier,
    gap: Dp = 8.dp,
    chip: @Composable (item: T, modifier: Modifier) -> Unit,
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(gap),
    ) {
        items.chunked(columns.coerceAtLeast(1)).forEach { rowItems ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(gap),
            ) {
                rowItems.forEach { item -> chip(item, Modifier.weight(1f)) }
                repeat(columns - rowItems.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** 32dp round `text @ 6%` button with a text glyph (production stepper button). */
@Composable
internal fun SheetRoundButton(
    glyph: String,
    description: String,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Box(
        modifier = modifier
            .size(32.dp)
            .alpha(if (enabled) 1f else 0.5f)
            .clip(CircleShape)
            .background(colors.text(0.06f), CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = glyph,
            style = Bayaan.type.style(18f, FontWeight.SemiBold),
            color = if (enabled) colors.text else colors.text(0.30f),
            modifier = Modifier.clearAndSetSemantics { },
        )
    }
}

/** `-  value  +` stepper (32dp buttons, 15sp Bold value, `12.dp` gaps). */
@Composable
internal fun SheetStepper(
    valueText: String,
    canDecrement: Boolean,
    canIncrement: Boolean,
    onDecrement: () -> Unit,
    onIncrement: () -> Unit,
    decrementDescription: String,
    incrementDescription: String,
    modifier: Modifier = Modifier,
    valueMinWidth: Dp = 36.dp,
) {
    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        SheetRoundButton(
            glyph = "\u2212",
            description = decrementDescription,
            enabled = canDecrement,
            onClick = onDecrement,
        )
        Text(
            text = valueText,
            style = Bayaan.type.style(15f, FontWeight.Bold),
            color = Bayaan.colors.text,
            textAlign = TextAlign.Center,
            maxLines = 1,
            modifier = Modifier.widthIn(min = valueMinWidth),
        )
        SheetRoundButton(
            glyph = "+",
            description = incrementDescription,
            enabled = canIncrement,
            onClick = onIncrement,
        )
    }
}

/**
 * Forced-LTR Material 3 Slider (`VISUAL_SPEC_M8_M9_ANDROID.json:4020-4026` & `AmbientSoundsPanel.tsx:556-559`):
 * `40.dp` height, continuous `4.dp` rounded track (`text` active, `text @ 20%` inactive, zero gap),
 * and crisp `18.dp` solid circular `text` thumb matching Android SeekBar / develop-ref parity.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SheetSlider(
    value: Float,
    onValueChange: (Float) -> Unit,
    description: String,
    modifier: Modifier = Modifier,
    valueRange: ClosedFloatingPointRange<Float> = 0f..1f,
    steps: Int = 0,
) {
    val colors = Bayaan.colors
    val activeTrackColor = colors.text
    val inactiveTrackColor = colors.text(0.20f)
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Slider(
            value = value,
            onValueChange = onValueChange,
            modifier = modifier
                .height(40.dp)
                .semantics { contentDescription = description },
            valueRange = valueRange,
            steps = steps,
            thumb = {
                Box(
                    modifier = Modifier
                        .size(18.dp)
                        .background(colors.text, CircleShape),
                )
            },
            track = { sliderState ->
                val range = sliderState.valueRange.endInclusive - sliderState.valueRange.start
                val fraction = if (range > 0f) {
                    ((sliderState.value - sliderState.valueRange.start) / range).coerceIn(0f, 1f)
                } else {
                    0f
                }
                Canvas(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(4.dp),
                ) {
                    val stroke = size.height
                    val centerY = size.height / 2f
                    val startX = stroke / 2f
                    val endX = (size.width - stroke / 2f).coerceAtLeast(startX)
                    drawLine(
                        color = inactiveTrackColor,
                        start = Offset(startX, centerY),
                        end = Offset(endX, centerY),
                        strokeWidth = stroke,
                        cap = StrokeCap.Round,
                    )
                    if (fraction > 0f) {
                        val activeEndX = startX + (endX - startX) * fraction
                        drawLine(
                            color = activeTrackColor,
                            start = Offset(startX, centerY),
                            end = Offset(activeEndX, centerY),
                            strokeWidth = stroke,
                            cap = StrokeCap.Round,
                        )
                    }
                }
            },
        )
    }
}

/** Material 3 switch using the player's default Blue (`#2196F3`) / user-selected active accent. */
@Composable
internal fun SheetSwitch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    description: String,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Switch(
        checked = checked,
        onCheckedChange = onCheckedChange,
        modifier = modifier.semantics { contentDescription = description },
        colors = SwitchDefaults.colors(
            checkedThumbColor = Color.White,
            checkedTrackColor = colors.playerActiveAccent(),
            checkedBorderColor = Color.Transparent,
            uncheckedThumbColor = Color.White,
            uncheckedTrackColor = colors.text(0.18f),
            uncheckedBorderColor = Color.Transparent,
        ),
    )
}

/** `13sp` SemiBold `textSecondary` section label above a chip group. */
@Composable
internal fun SheetSectionLabel(text: String, modifier: Modifier = Modifier) {
    Text(
        text = text,
        style = Bayaan.type.style(13f, FontWeight.SemiBold),
        color = Bayaan.colors.textSecondary,
        modifier = modifier
            .fillMaxWidth()
            .padding(bottom = 10.dp),
    )
}

/** Full-width `52.dp` / `14.dp` radius action button: `text` fill, `background` ink, 16sp Bold. */
@Composable
internal fun SheetPrimaryButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingIcon: BayaanIcon? = null,
    height: Dp = 52.dp,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(14.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
            .clip(shape)
            .background(colors.text, shape)
            .clickable(role = Role.Button, onClick = onClick),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leadingIcon != null) {
            BayaanIconImage(
                icon = leadingIcon,
                contentDescription = null,
                tint = colors.background,
                modifier = Modifier.size(18.dp),
                filled = true,
            )
        }
        Text(
            text = label,
            style = Bayaan.type.style(16f, FontWeight.Bold),
            color = colors.background,
            maxLines = 1,
        )
    }
}

/** Borderless centered text action (e.g. "Turn Off Timer"): 16sp SemiBold `text` or `error`. */
@Composable
internal fun SheetTextAction(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    destructive: Boolean = false,
) {
    val colors = Bayaan.colors
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(top = 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(16f, FontWeight.SemiBold),
            color = if (destructive) colors.error else colors.text,
            modifier = Modifier
                .clip(RoundedCornerShape(25.dp))
                .clickable(role = Role.Button, onClick = onClick)
                .padding(horizontal = 24.dp, vertical = 12.dp),
        )
    }
}

/**
 * Returns a dismiss callback that slides [sheetState] out on phones before invoking [onDismiss],
 * or immediately dismisses centered tablet [AdaptiveActionSheet] dialogs where no bottom-sheet
 * anchor is attached.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun rememberAnimatedSheetDismiss(sheetState: SheetState, onDismiss: () -> Unit): () -> Unit {
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val scope = rememberCoroutineScope()
    val latestOnDismiss by rememberUpdatedState(onDismiss)
    return remember(sheetState, scope, isTablet) {
        val dismiss: () -> Unit = {
            if (isTablet) {
                latestOnDismiss()
            } else {
                scope.launch { sheetState.hide() }.invokeOnCompletion {
                    if (!sheetState.isVisible) latestOnDismiss()
                }
            }
            Unit
        }
        dismiss
    }
}
