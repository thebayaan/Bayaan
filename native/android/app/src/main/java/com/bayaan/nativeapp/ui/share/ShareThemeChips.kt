package com.bayaan.nativeapp.ui.share

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.share.ShareCardMetrics
import com.bayaan.nativeapp.share.ShareCardPlanning
import com.bayaan.nativeapp.share.ShareCardTheme
import com.bayaan.nativeapp.share.ShareThemeMode
import com.bayaan.nativeapp.ui.theme.Bayaan

internal data class ThemeChipSpec(
    val key: String,
    val label: String,
    val theme: ShareCardTheme,
    val swatchFrom: Int,
    val swatchTo: Int,
)

internal fun buildRustThemeChips(
    planner: ShareCardPlanning,
    strings: BayaanStrings,
): List<ThemeChipSpec> {
    val lightStudio = planner.studioColors(isDarkMode = false)
    val darkStudio = planner.studioColors(isDarkMode = true)
    val readingThemes = planner.listReadingThemes()
    val chips = ArrayList<ThemeChipSpec>(2 + readingThemes.size + ShareCardMetrics.GRADIENT_PRESETS.size)
    chips.add(
        ThemeChipSpec(
            key = "classic-light",
            label = strings.get("settings:readingTheme.light", "Light"),
            theme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
            swatchFrom = lightStudio.background,
            swatchTo = lightStudio.background,
        ),
    )
    chips.add(
        ThemeChipSpec(
            key = "classic-dark",
            label = strings.get("settings:readingTheme.dark", "Dark"),
            theme = ShareCardTheme.Classic(ShareThemeMode.DARK),
            swatchFrom = darkStudio.background,
            swatchTo = darkStudio.background,
        ),
    )
    for (theme in readingThemes) {
        chips.add(
            ThemeChipSpec(
                key = "reading-${theme.id}",
                label = strings.get(ShareCardMetrics.readingThemeI18nKey(theme.id), theme.name),
                theme = ShareCardTheme.Reading(theme.id),
                swatchFrom = theme.background,
                swatchTo = theme.background,
            ),
        )
    }
    for (preset in ShareCardMetrics.GRADIENT_PRESETS) {
        val localized = if (preset.i18nKey.isNotEmpty()) {
            strings.get(preset.i18nKey, preset.label)
        } else {
            preset.label
        }
        chips.add(
            ThemeChipSpec(
                key = "gradient-${preset.id}",
                label = localized,
                theme = preset.theme,
                swatchFrom = preset.theme.from,
                swatchTo = preset.theme.to,
            ),
        )
    }
    return chips
}

@Composable
internal fun ThemeSwatchPill(
    label: String,
    swatchFrom: Int,
    swatchTo: Int,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(12.dp)
    val borderColor = if (selected) colors.text(0.25f) else colors.text(0.08f)
    val bgColor = if (selected) colors.text(0.12f) else colors.text(0.04f)

    Row(
        modifier = modifier
            .height(36.dp)
            .clip(shape)
            .background(bgColor, shape)
            .border(1.dp, borderColor, shape)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            modifier = Modifier
                .size(16.dp)
                .clip(CircleShape)
                .background(
                    brush = Brush.linearGradient(
                        listOf(Color(swatchFrom), Color(swatchTo)),
                    ),
                )
                .border(0.75.dp, colors.text(0.25f), CircleShape),
        )
        Text(
            text = label,
            style = type.style(13f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
            color = colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
