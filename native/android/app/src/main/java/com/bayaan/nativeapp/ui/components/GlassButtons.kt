package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/**
 * Frosted translucent card used by the Full Player floating Header and Controls overlays:
 * continuous `38.dp` corner, hairline border `text @ 10%`, frosted backdrop.
 */
@Composable
fun FrostedOverlayCard(
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(BayaanDimens.PlayerOverlayRadius),
    content: @Composable BoxScope.() -> Unit,
) {
    val colors = Bayaan.colors
    Box(
        modifier = modifier
            .clip(shape)
            .background(colors.frostedSurface, shape)
            .border(width = 1.dp, color = colors.hairline, shape = shape),
        content = content,
    )
}

/** Column variant of [FrostedOverlayCard] (controls card stacks track info + transport). */
@Composable
fun FrostedOverlayColumn(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    FrostedOverlayCard(modifier = modifier.fillMaxWidth()) {
        Column(content = content)
    }
}

/**
 * Frosted glass circular pill button (`44.dp` / `38.dp`) used for Player header + control buttons.
 * Fill = `text @ 6%` (`8%` when [active]), no border.
 */
@Composable
fun GlassCircleButton(
    icon: BayaanIcon,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = BayaanDimens.GlassButton,
    iconSize: Dp = 22.dp,
    active: Boolean = false,
    filledIcon: Boolean = false,
    enabled: Boolean = true,
    tint: Color = Bayaan.colors.text,
) {
    val colors = Bayaan.colors
    Box(
        modifier = modifier
            .size(size)
            .clip(CircleShape)
            .background(colors.text(if (active) 0.12f else 0.06f), CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { this.contentDescription = contentDescription },
        contentAlignment = Alignment.Center,
    ) {
        BayaanIconImage(
            icon = icon,
            contentDescription = null,
            tint = if (enabled) tint else tint.copy(alpha = 0.35f),
            filled = filledIcon,
            modifier = Modifier.size(iconSize),
        )
    }
}

/** Frosted rounded-square button (`44.dp`, `14.dp` radius) used by Speed/Repeat/Timer/Ambient/FollowAlong. */
@Composable
fun GlassSquareButton(
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = BayaanDimens.GlassButton,
    radius: Dp = BayaanDimens.ControlButtonRadius,
    active: Boolean = false,
    enabled: Boolean = true,
    content: @Composable BoxScope.() -> Unit,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(radius)
    Box(
        modifier = modifier
            .size(size)
            .clip(shape)
            .background(if (active) colors.text(0.08f) else Color.Transparent, shape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { this.contentDescription = contentDescription },
        contentAlignment = Alignment.Center,
        content = content,
    )
}
