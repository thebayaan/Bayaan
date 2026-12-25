package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

/** What a screen reader says for a swatch. The colour names are shared with the playlist colours. */
private fun highlightColorName(strings: BayaanStrings, color: FfiHighlightColor): String =
    strings.get("native:playlistColors.${color.name.lowercase()}")

/** 5-color Highlights filter chip bar (`All` + exact 5 Rust palette colors). */
@Composable
internal fun HighlightColorFilterRow(
    palette: List<HighlightColorChoice>,
    selected: FfiHighlightColor?,
    onSelect: (FfiHighlightColor?) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current

    LazyRow(
        modifier = Modifier.fillMaxWidth().selectableGroup(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        item(key = "hl_filter_all") {
            val isAll = selected == null
            val shape = CircleShape
            Box(
                modifier = Modifier
                    .height(34.dp)
                    .clip(shape)
                    .background(if (isAll) colors.text else colors.text(0.06f), shape)
                    .selectable(selected = isAll, role = Role.RadioButton) { onSelect(null) }
                    .padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = strings.get("home:browse.allChip", "All"),
                    style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                    color = if (isAll) colors.background else colors.text,
                )
            }
        }

        items(palette, key = { it.id }) { choice ->
            val isSelected = selected == choice.color
            val colorName = highlightColorName(strings, choice.color)
            val swatchColor = parseHexColor(choice.rgbHex, Color(choice.tintArgb))
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .background(swatchColor, CircleShape)
                    .border(
                        width = if (isSelected) 2.5.dp else 1.dp,
                        color = if (isSelected) colors.text else colors.text(0.18f),
                        shape = CircleShape,
                    )
                    .selectable(selected = isSelected, role = Role.RadioButton) {
                        onSelect(if (isSelected) null else choice.color)
                    }
                    .semantics { contentDescription = colorName },
                contentAlignment = Alignment.Center,
            ) {
                if (isSelected) {
                    BayaanIconImage(
                        icon = BayaanIcon.Check,
                        contentDescription = null,
                        tint = Color(0xFF111827),
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}

@Composable
internal fun HighlightColorPickerSheet(
    highlight: ResolvedHighlight,
    palette: List<HighlightColorChoice>,
    onDismiss: () -> Unit,
    onSelectColor: (FfiHighlightColor) -> Unit,
    onRemove: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val ref = formatSavedVerseRef(strings, highlight)

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:highlight.title", "Highlight Color"),
        subtitle = "${highlight.surahName} · $ref",
    ) {
        Text(
            text = strings.get("sheets:highlight.chooseColor", "CHOOSE COLOR"),
            style = Bayaan.type.style(11f, FontWeight.SemiBold),
            color = colors.textSecondary,
            modifier = Modifier.padding(bottom = 12.dp),
        )

        Row(
            modifier = Modifier.fillMaxWidth().selectableGroup(),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            palette.forEach { choice ->
                val isSelected = choice.color == highlight.color
                val colorName = highlightColorName(strings, choice.color)
                val swatch = parseHexColor(choice.rgbHex, Color(choice.tintArgb))
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(swatch, CircleShape)
                        .border(
                            width = if (isSelected) 2.5.dp else 1.dp,
                            color = if (isSelected) colors.text else colors.text(0.18f),
                            shape = CircleShape,
                        )
                        .selectable(selected = isSelected, role = Role.RadioButton) { onSelectColor(choice.color) }
                        .semantics { contentDescription = colorName },
                    contentAlignment = Alignment.Center,
                ) {
                    if (isSelected) {
                        BayaanIconImage(
                            icon = BayaanIcon.Check,
                            contentDescription = null,
                            tint = Color(0xFF111827),
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
        }

        Spacer(Modifier.height(18.dp))

        CollectionOptionsCard(
            actions = listOf(
                CollectionOptionAction(
                    label = strings.get("sheets:highlight.remove", "Remove Highlight"),
                    icon = BayaanIcon.Trash,
                    destructive = true,
                    onClick = onRemove,
                ),
            ),
            onActionExecuted = onDismiss,
        )
    }
}
