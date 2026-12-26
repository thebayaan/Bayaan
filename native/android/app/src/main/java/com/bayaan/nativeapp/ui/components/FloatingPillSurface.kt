package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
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
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/**
 * Port of `hooks/useFloatingPillStyle.ts` (Android branch): a full capsule (`100.dp` radius)
 * with a solid white fill in light mode / the reading-theme background mixed 8% toward white in
 * dark mode, a single `6.dp` elevation shadow and **no border**.
 *
 * Shared by the bottom tab bar, the mini-player and the Adhkar floating player.
 */
@Composable
fun FloatingPillSurface(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val shape = RoundedCornerShape(BayaanDimens.PillCornerRadius)
    val fill = Bayaan.colors.pillSurface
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
            .background(fill, shape)
            .then(clickModifier),
        content = content,
    )
}
