package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.verticalDp
import kotlin.math.roundToInt

/**
 * Exact 7-color canonical Tajweed gradient (`develop-ref/components/MushafSettingsContent.tsx:407-419`
 * & `constants/tajweedColors.ts`).
 */
internal val MUSHAF_TAJWEED_GRADIENT = listOf(
    Color(0xFFBF0100),
    Color(0xFFFF3EAE),
    Color(0xFFF47215),
    Color(0xFFC38A07),
    Color(0xFF0CBF71),
    Color(0xFF57CFFF),
    Color(0xFF0088C7),
)

@Composable
internal fun MushafSectionHeader(title: String) {
    SettingsSectionHeader(
        title = title,
        useTertiaryColor = true,
        topPadding = 0.dp,
        bottomPadding = verticalDp(4f),
        horizontalPadding = 20.dp,
    )
}

@Composable
internal fun MushafSection(
    title: String,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(bottom = verticalDp(16f)),
    ) {
        MushafSectionHeader(title)
        SettingsGroupedCard(content = content)
    }
}

@Composable
internal fun MushafCardDivider() {
    GroupedDivider(
        insetStart = 14.dp,
        insetEnd = 14.dp,
        thickness = 0.5.dp,
        color = SettingsTokens.dividerColor(),
    )
}

@Composable
internal fun MushafRadioCheckIconRow(
    label: String,
    icon: ImageVector,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val iconTint = colors.text(0.70f)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = verticalDp(12f)),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.weight(1f),
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = iconTint,
                modifier = Modifier.size(20.dp),
            )
            Text(
                text = label,
                style = Bayaan.type.style(13.5f, FontWeight.Medium),
                color = colors.text(0.85f),
            )
        }
        if (selected) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = iconTint,
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
internal fun MushafCheckRow(
    title: String,
    checked: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .toggleable(value = checked, role = Role.Checkbox, onValueChange = { onClick() })
            .padding(horizontal = 14.dp, vertical = verticalDp(12f)),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(13.5f, FontWeight.Medium),
            color = colors.text(0.85f),
            modifier = Modifier.weight(1f),
        )
        if (checked) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = colors.text(0.70f),
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
internal fun MushafSwitchRow(
    title: String,
    subtitle: String?,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Column(
        modifier = modifier
            .fillMaxWidth()
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = verticalDp(8f)),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                text = title,
                style = Bayaan.type.style(13.5f, FontWeight.Medium),
                color = colors.text(0.85f),
                modifier = Modifier.weight(1f),
            )
            BayaanSwitch(
                checked = checked,
                onCheckedChange = null,
                scale = 0.8f,
            )
        }
        if (!subtitle.isNullOrBlank()) {
            Text(
                text = subtitle,
                style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 16f),
                color = colors.textTertiary,
                modifier = Modifier.padding(start = 30.dp, end = 30.dp, top = verticalDp(4f), bottom = verticalDp(8f)),
            )
        }
    }
}

@Composable
internal fun MushafRadioCircleRow(
    title: String,
    subtitle: String?,
    selected: Boolean,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.45f)
            .selectable(selected = selected, enabled = enabled, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = verticalDp(12f)),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(CircleShape)
                .border(
                    width = 1.5.dp,
                    color = if (selected) colors.text else colors.text(0.20f),
                    shape = CircleShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                Box(
                    modifier = Modifier
                        .size(10.dp)
                        .clip(CircleShape)
                        .background(colors.text),
                )
            }
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
                color = when {
                    !enabled -> colors.text(0.60f)
                    selected -> colors.text
                    else -> colors.text(0.85f)
                },
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(Modifier.height(verticalDp(1f)))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11f, FontWeight.Normal, lineHeight = 15f),
                    color = colors.textTertiary,
                )
            }
        }
        if (selected) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = colors.text(0.70f),
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
internal fun MushafFontStepperRow(
    label: String,
    level: Int,
    onLevelChange: (Int) -> Unit,
    testTagPrefix: String,
    accessibilityLabel: String = label,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val canDecrease = level > 1
    val canIncrease = level < 10

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = verticalDp(8f)),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(13.5f, FontWeight.Medium),
            color = colors.text(0.85f),
            modifier = Modifier.weight(1f),
        )
        // One adjustable control for TalkBack, as in RN, instead of two unlabelled buttons.
        Row(
            modifier = Modifier
                .testTag("${testTagPrefix}_adjuster")
                .semantics(mergeDescendants = true) {
                    contentDescription = accessibilityLabel
                    stateDescription = strings.formatNumber(level)
                    progressBarRangeInfo = ProgressBarRangeInfo(level.toFloat(), 1f..10f, 8)
                    setProgress { target ->
                        val next = target.roundToInt().coerceIn(1, 10)
                        if (next != level) onLevelChange(next)
                        true
                    }
                },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .alpha(if (canDecrease) 1f else 0.40f)
                    .clip(CircleShape)
                    .background(colors.text(0.04f))
                    .border(width = 1.dp, color = colors.text(0.06f), shape = CircleShape)
                    .clickable(enabled = canDecrease, role = Role.Button) { onLevelChange(level - 1) }
                    .testTag("${testTagPrefix}_minus")
                    .semantics { hideFromAccessibility() },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = SettingsVectors.Minus,
                    contentDescription = null,
                    tint = if (canDecrease) colors.text else colors.textSecondary(0.30f),
                    modifier = Modifier.size(16.dp),
                )
            }
            Text(
                text = strings.formatNumber(level),
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.text,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .widthIn(min = 24.dp)
                    .testTag("${testTagPrefix}_level")
                    // Its own node, so the adjuster does not read the number a second time.
                    .semantics(mergeDescendants = true) { hideFromAccessibility() },
            )
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .alpha(if (canIncrease) 1f else 0.40f)
                    .clip(CircleShape)
                    .background(colors.text(0.04f))
                    .border(width = 1.dp, color = colors.text(0.06f), shape = CircleShape)
                    .clickable(enabled = canIncrease, role = Role.Button) { onLevelChange(level + 1) }
                    .testTag("${testTagPrefix}_plus")
                    .semantics { hideFromAccessibility() },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = SettingsVectors.Plus,
                    contentDescription = null,
                    tint = if (canIncrease) colors.text else colors.textSecondary(0.30f),
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}

/** The colour the divine names take, from Rust's [options]; null when they are not highlighted. */
internal fun allahHighlightColor(
    highlight: AllahHighlight,
    options: List<FfiAllahNameHighlightOption>,
    isDark: Boolean,
): Color? {
    if (highlight == AllahHighlight.OFF) return null
    val option = options.firstOrNull { it.key.equals(highlight.name, ignoreCase = true) }
    return if (option != null) {
        Color(if (isDark) option.darkArgb.toInt() else option.lightArgb.toInt())
    } else {
        Color(highlight.hex ?: 0xFFA86A00)
    }
}

@Composable
internal fun MushafAllahSwatchesRow(
    rustOptions: List<FfiAllahNameHighlightOption>,
    active: AllahHighlight,
    isDark: Boolean,
    onSelect: (AllahHighlight) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val swatches = listOf(
        AllahHighlight.GOLD,
        AllahHighlight.EMERALD,
        AllahHighlight.BLUE,
        AllahHighlight.ROSE,
    )
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = verticalDp(12f)),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        swatches.forEach { option ->
            val selected = option == active
            val name = strings.get("content:allahHighlight.${option.name.lowercase()}", fallback = option.label)
            val swatchColor = allahHighlightColor(option, rustOptions, isDark) ?: colors.text
            Box(
                modifier = Modifier
                    .size(28.dp)
                    .scale(if (selected) 1.04f else 1f)
                    .clip(CircleShape)
                    .background(swatchColor)
                    .border(
                        width = if (selected) 2.dp else 1.dp,
                        color = if (selected) colors.text else colors.text(0.18f),
                        shape = CircleShape,
                    )
                    .selectable(selected = selected, role = Role.RadioButton) { onSelect(option) }
                    .semantics { contentDescription = name }
                    .testTag("allah_swatch_${option.name.lowercase()}"),
                contentAlignment = Alignment.Center,
            ) {
                if (selected) {
                    Icon(
                        imageVector = BayaanMushafIcons.Check,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(15.dp),
                    )
                }
            }
        }
    }
}

@Composable
internal fun MushafTajweedCapsule(
    enabled: Boolean,
    disabled: Boolean,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val active = !disabled && enabled
    val gradientColors = if (active) {
        MUSHAF_TAJWEED_GRADIENT
    } else {
        listOf(colors.textSecondary(0.20f), colors.textSecondary(0.10f))
    }

    Row(
        modifier = Modifier
            .alpha(if (disabled) 0.50f else 1f)
            .clip(RoundedCornerShape(16.dp))
            .background(colors.text(0.04f))
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .width(50.dp)
                .height(8.dp)
                .clip(RoundedCornerShape(4.dp))
                .background(Brush.horizontalGradient(gradientColors)),
        )
        Box(
            modifier = Modifier.widthIn(min = 28.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = if (active) {
                    strings.get("settings:mushafSettings.on", fallback = "ON")
                } else {
                    strings.get("settings:mushafSettings.off", fallback = "OFF")
                },
                style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                color = if (active) colors.text else colors.textSecondary,
            )
        }
    }
}
