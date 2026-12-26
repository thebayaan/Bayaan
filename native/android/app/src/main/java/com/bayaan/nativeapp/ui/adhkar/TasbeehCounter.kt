package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/**
 * Exact Feather `refresh-cw` dual-arrow stroke vector (`24x24`, `strokeWidth = 2`, rounded caps/joins)
 * matching `develop-ref/components/adhkar/TasbeehCounter.tsx:169`.
 */
internal val FeatherRefreshCwVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherRefreshCw",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        // Top-right arrowhead: polyline points="23 4 23 10 17 10"
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(23f, 4f)
            verticalLineTo(10f)
            horizontalLineTo(17f)
        }
        // Bottom-left arrowhead: polyline points="1 20 1 14 7 14"
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(1f, 20f)
            verticalLineTo(14f)
            horizontalLineTo(7f)
        }
        // Dual clockwise arcs: M3.51 9 a9 9 0 0 1 14.85-3.36 L23 10 M1 14 l4.64 4.36 A9 9 0 0 0 20.49 15
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(3.51f, 9f)
            arcTo(
                horizontalEllipseRadius = 9f,
                verticalEllipseRadius = 9f,
                theta = 0f,
                isMoreThanHalf = false,
                isPositiveArc = true,
                x1 = 18.36f,
                y1 = 5.64f,
            )
            lineTo(23f, 10f)
            moveTo(1f, 14f)
            lineTo(5.64f, 18.36f)
            arcTo(
                horizontalEllipseRadius = 9f,
                verticalEllipseRadius = 9f,
                theta = 0f,
                isMoreThanHalf = false,
                isPositiveArc = false,
                x1 = 20.49f,
                y1 = 15f,
            )
        }
    }.build()
}

/**
 * Exact Feather `check-circle` open-arc stroke vector (`24x24`, `strokeWidth = 2`, rounded caps/joins)
 * matching `develop-ref/components/adhkar/TasbeehCounter.tsx:134-138`:
 * - Open arc: `M22 11.08V12a10 10 0 1 1-5.93-9.14` (absolute endpoint `(16.07, 2.86)`)
 * - Checkmark polyline: `M22 4 L12 14.01 L9 11.01`
 */
internal val FeatherCheckCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherCheckCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        // Open circular arc: M22 11.08 V12 a10 10 0 1 1 -5.93 -9.14
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(22f, 11.08f)
            verticalLineTo(12f)
            arcTo(
                horizontalEllipseRadius = 10f,
                verticalEllipseRadius = 10f,
                theta = 0f,
                isMoreThanHalf = true,
                isPositiveArc = true,
                x1 = 16.07f,
                y1 = 2.86f,
            )
        }
        // Checkmark polyline: points="22 4 12 14.01 9 11.01"
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(22f, 4f)
            lineTo(12f, 14.01f)
            lineTo(9f, 11.01f)
        }
    }.build()
}

// ── 11. Exact Concentric Circular Tasbeeh Counter (STRICTLY ZERO SVG/Canvas Arc!) ─

/**
 * Exact concentric circular Tasbeeh counter matching `components/adhkar/TasbeehCounter.tsx`
 * and `VISUAL_SPEC_M5_M6_M7.json` (`m6_home_and_adhkar.tasbeeh_counter`):
 * - STRICTLY ZERO SVG or `Canvas.drawArc` progress ring!
 * - `200dp` outer circle (`4dp` border: `#22C55E` at target else active accent `@ 0.30`;
 *   fill `#22C55E @ 0.10` else active accent `@ 0.08`) + full-size translucent circle overlay
 *   (`#22C55E @ 0.15` else active accent `@ 0.10`)
 * - `170dp` inner circle (`theme.card`, `1dp` border `border @ 0.20`)
 * - Forced-LTR numeric display: `count / target` (`52sp` Bold / `24sp` Regular / `24sp` Medium)
 * - Status indicator: green check-circle + `Complete` at target, else `Tap to count`
 * - Percentage label (`11sp`, `textSecondary @ 0.70`)
 * - Tap scale animation (`1.0 -> 0.95` 50ms -> `1.0` 100ms) + single haptic per tap
 *   (light tick on normal tap, double-pulse success on exact target completion, medium on reset)
 * - Centered Reset button (`refresh-cw` + `Reset`), persisted strictly in Rust `UserDb`.
 */
@Composable
fun TasbeehCounter(
    count: Int,
    targetCount: Int,
    onIncrement: () -> Int,
    onReset: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val coroutineScope = rememberCoroutineScope()

    val safeTarget = targetCount.coerceAtLeast(1)
    val safeCount = count.coerceAtLeast(0)
    val targetReached = safeCount >= safeTarget
    val progress = (safeCount.toFloat() / safeTarget.toFloat()).coerceIn(0f, 1f)
    val percentInt = (progress * 100f).roundToInt()

    val scaleAnim = remember { Animatable(1f) }
    val interactionSource = remember { MutableInteractionSource() }
    val activeAccent = colors.adhkarActiveAccent()

    val outerBg = if (targetReached) {
        TASBEEH_SUCCESS_GREEN.copy(alpha = 0.10f)
    } else {
        activeAccent.copy(alpha = 0.08f)
    }
    val outerBorder = if (targetReached) {
        TASBEEH_SUCCESS_GREEN
    } else {
        activeAccent.copy(alpha = 0.30f)
    }
    val overlayBg = if (targetReached) {
        TASBEEH_SUCCESS_GREEN.copy(alpha = 0.15f)
    } else {
        activeAccent.copy(alpha = 0.10f)
    }
    val countColor = if (targetReached) TASBEEH_SUCCESS_GREEN else activeAccent

    val countStr = bayaanNumber(safeCount)
    val targetStr = bayaanNumber(safeTarget)
    val percentStr = bayaanString(
        "player:adhkar.tasbeeh.percent",
        mapOf("value" to bayaanNumber(percentInt)),
    )
    val a11yLabel = bayaanString(
        "player:adhkar.tasbeeh.a11yLabel",
        mapOf("current" to countStr, "target" to targetStr),
    )
    val a11yHint = bayaanString("player:adhkar.tasbeeh.a11yHint")
    val completeLabel = bayaanString("player:adhkar.tasbeeh.complete")
    val tapToCountLabel = bayaanString("player:adhkar.tasbeeh.tapToCount")
    val resetLabel = bayaanString("common:actions.reset")
    val resetA11yLabel = bayaanString("player:adhkar.tasbeeh.resetA11yLabel")

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = 20.dp)
            .testTag("tasbeeh_counter"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // Concentric circular tap area (200dp outer + translucent overlay + 170dp inner card)
        Box(
            modifier = Modifier
                .scale(scaleAnim.value)
                .size(200.dp)
                .clip(CircleShape)
                .background(outerBg)
                .border(width = 4.dp, color = outerBorder, shape = CircleShape)
                .testTag("tasbeeh_tap_circle")
                .semantics {
                    role = Role.Button
                    contentDescription = a11yLabel
                    stateDescription = if (targetReached) completeLabel else a11yHint
                }
                .clickable(
                    interactionSource = interactionSource,
                    indication = null,
                    onClickLabel = a11yHint,
                ) {
                    coroutineScope.launch {
                        scaleAnim.animateTo(0.95f, animationSpec = tween(durationMillis = 50))
                        scaleAnim.animateTo(1.0f, animationSpec = tween(durationMillis = 100))
                    }
                    val newCount = onIncrement()
                    if (newCount == safeTarget) {
                        AdhkarHaptics.targetComplete(context, haptic)
                    } else {
                        AdhkarHaptics.lightTap(context, haptic)
                    }
                },
            contentAlignment = Alignment.Center,
        ) {
            // Translucent progress overlay (matches TasbeehCounter.tsx:109-118 — NO SVG arc!)
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(CircleShape)
                    .background(overlayBg),
            )

            // Inner 170dp circle
            Column(
                modifier = Modifier
                    .size(170.dp)
                    .clip(CircleShape)
                    .background(colors.card)
                    .border(width = 1.dp, color = colors.border.copy(alpha = 0.20f), shape = CircleShape)
                    .padding(horizontal = 12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                // Forced-LTR count / target display so Arabic RTL does not invert numerator/denominator
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Row(
                        verticalAlignment = Alignment.Bottom,
                        horizontalArrangement = Arrangement.Center,
                    ) {
                        Text(
                            text = countStr,
                            style = Bayaan.type.style(size = 52f, weight = FontWeight.Bold, lineHeight = 56f),
                            color = countColor,
                            modifier = Modifier.alignByBaseline(),
                        )
                        Text(
                            text = " / ",
                            style = Bayaan.type.style(size = 24f, weight = FontWeight.Normal),
                            color = colors.textSecondary,
                            modifier = Modifier.alignByBaseline(),
                        )
                        Text(
                            text = targetStr,
                            style = Bayaan.type.style(size = 24f, weight = FontWeight.Medium),
                            color = colors.textSecondary,
                            modifier = Modifier.alignByBaseline(),
                        )
                    }
                }

                Spacer(modifier = Modifier.height(6.dp))

                if (targetReached) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(
                            imageVector = FeatherCheckCircleVector,
                            contentDescription = null,
                            tint = TASBEEH_SUCCESS_GREEN,
                            modifier = Modifier.size(20.dp),
                        )
                        Text(
                            text = completeLabel,
                            style = Bayaan.type.style(size = 13f, weight = FontWeight.SemiBold),
                            color = TASBEEH_SUCCESS_GREEN,
                        )
                    }
                } else {
                    Text(
                        text = tapToCountLabel,
                        style = Bayaan.type.style(size = 13f, weight = FontWeight.Normal),
                        color = colors.textSecondary,
                    )
                }

                Spacer(modifier = Modifier.height(4.dp))

                Text(
                    text = percentStr,
                    style = Bayaan.type.style(size = 11f, weight = FontWeight.Normal),
                    color = colors.textSecondary(0.70f),
                )
            }
        }

        Spacer(modifier = Modifier.height(20.dp))

        // Centered Reset button (`TasbeehCounter.tsx:167-182`)
        Surface(
            shape = RoundedCornerShape(8.dp),
            color = colors.border.copy(alpha = 0.10f),
            modifier = Modifier.testTag("tasbeeh_reset_button"),
        ) {
            Row(
                modifier = Modifier
                    .clickable(onClickLabel = resetA11yLabel) {
                        onReset()
                        AdhkarHaptics.mediumImpact(context, haptic)
                    }
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(
                    imageVector = FeatherRefreshCwVector,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(18.dp),
                )
                Text(
                    text = resetLabel,
                    style = Bayaan.type.style(size = 14f, weight = FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
        }
    }
}
