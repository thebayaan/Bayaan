package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border // @ai
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp // @ai
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

// @ai-start
/**
 * The floating capsule of the bottom tab bar as `components/BottomTabBar.tsx` draws it on Android: a full
 * capsule (`100.dp` radius) filled with the theme's card colour (`FrostedView.tsx`), outlined with `1.dp` of
 * `text @ 10%`, over an `8.dp` shadow. The mini-player and the Adhkar player look the same.
 */
// @ai-end
@Composable
fun FloatingPillSurface(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val shape = RoundedCornerShape(BayaanDimens.PillCornerRadius)
    val colors = Bayaan.colors // @ai
    val clickModifier = if (onClick != null) {
        Modifier.clickable(role = Role.Button, onClick = onClick)
    } else {
        Modifier
    }
    Box(
        modifier = modifier
            .shadow(
                elevation = BayaanDimens.PillElevation,
                shape = shape,
                clip = false,
                ambientColor = Color.Black,
                spotColor = Color.Black,
            )
            .clip(shape)
            // @ai-start
            .background(colors.card, shape)
            .border(1.dp, colors.text(0.10f), shape)
            // @ai-end
            .then(clickModifier),
        content = content,
    )
}
