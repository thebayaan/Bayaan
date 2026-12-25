package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan

internal val PaneSwitcherHeight = 40.dp

/** Picks what the pane shows on tablets (`PaneSwitcher`). */
@Composable
internal fun PlayerPaneSwitcher(
    selected: PlayerPane,
    showReciters: Boolean,
    onSelect: (PlayerPane) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Row(
        modifier = modifier
            .height(PaneSwitcherHeight)
            .clip(CircleShape)
            .background(colors.card)
            .border(1.dp, colors.text(0.10f), CircleShape)
            .padding(3.dp)
            .testTag("player_pane_switcher"),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        PlayerPane.entries.filter { it != PlayerPane.RECITERS || showReciters }.forEach { pane ->
            val isSelected = pane == selected
            val label = when (pane) {
                PlayerPane.TEXT -> strings.get("player:panes.text", fallback = "Text")
                PlayerPane.QUEUE -> strings.get("player:panes.queue", fallback = "Queue")
                PlayerPane.RECITERS -> strings.get("player:panes.reciters", fallback = "Reciters")
            }
            Box(
                modifier = Modifier
                    .fillMaxHeight()
                    .clip(CircleShape)
                    .background(if (isSelected) colors.text(0.10f) else Color.Transparent)
                    .selectable(selected = isSelected, role = Role.Tab) { onSelect(pane) }
                    .testTag("player_pane_${pane.name.lowercase()}")
                    .padding(horizontal = 18.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = label,
                    style = Bayaan.type.style(13f, FontWeight.SemiBold),
                    color = if (isSelected) colors.text else colors.textSecondary,
                    maxLines = 1,
                )
            }
        }
    }
}
