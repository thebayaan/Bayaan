package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.bayaanImageVector
import com.bayaan.nativeapp.ui.theme.Bayaan

/** Exact Material 3 / monochrome flat-card Settings visual tokens (`VISUAL_SPEC_M8_M9_ANDROID.json`). */
object SettingsTokens {
    val CardRadiusPhone: Dp = 14.dp
    val CardRadiusTablet: Dp = 12.dp
    val SplitMinWidthDp: Int = 900
    val SplitListWidth: Dp = 340.dp
    val DetailMaxWidth: Dp = 640.dp
    val DestructiveRed: Color = Color(0xFFEF4444)

    @Composable
    fun cardFill(): Color = Bayaan.colors.text(0.04f)

    @Composable
    fun cardBorder(): BorderStroke = BorderStroke(1.dp, Bayaan.colors.text(0.06f))

    @Composable
    fun dividerColor(): Color = Bayaan.colors.text(0.06f)

    @Composable
    fun tabletDividerColor(): Color = Bayaan.colors.text(0.08f)

    @Composable
    fun selectedTileFill(): Color = Bayaan.colors.text(0.08f)

    @Composable
    fun iconTileFill(): Color = Bayaan.colors.text(0.06f)
}

/** Uppercase section label (`10.5.sp SemiBold`, letter spacing gated by Rust `allowsLetterSpacing`). */
@Composable
fun SettingsSectionHeader(
    title: String,
    modifier: Modifier = Modifier,
    useTertiaryColor: Boolean = false,
    topPadding: Dp = 18.dp,
    bottomPadding: Dp = 8.dp,
    horizontalPadding: Dp = 20.dp,
) {
    Text(
        text = title.uppercase(),
        style = Bayaan.type.style(
            size = 10.5f,
            weight = FontWeight.SemiBold,
            letterSpacing = 1.2.sp,
        ),
        color = if (useTertiaryColor) Bayaan.colors.textTertiary else Bayaan.colors.textSecondary,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier.padding(
            start = horizontalPadding,
            end = horizontalPadding,
            top = topPadding,
            bottom = bottomPadding,
        ),
    )
}

/** Flat Material 3 Settings grouped card (`text@4%` fill, `1.dp text@6%` border, `14.dp` radius). */
@Composable
fun SettingsGroupedCard(
    modifier: Modifier = Modifier,
    cornerRadius: Dp = SettingsTokens.CardRadiusPhone,
    horizontalMargin: Dp = 16.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalMargin),
        shape = RoundedCornerShape(cornerRadius),
        color = SettingsTokens.cardFill(),
        border = SettingsTokens.cardBorder(),
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
    ) {
        Column(modifier = Modifier.fillMaxWidth(), content = content)
    }
}

/** Convenience wrapper combining [SettingsSectionHeader] + [SettingsGroupedCard]. */
@Composable
fun SettingsSection(
    title: String,
    modifier: Modifier = Modifier,
    cornerRadius: Dp = SettingsTokens.CardRadiusPhone,
    useTertiaryHeader: Boolean = false,
    headerTopPadding: Dp = 18.dp,
    headerBottomPadding: Dp = 8.dp,
    headerHorizontalPadding: Dp = 20.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(modifier = modifier.fillMaxWidth()) {
        SettingsSectionHeader(
            title = title,
            useTertiaryColor = useTertiaryHeader,
            topPadding = headerTopPadding,
            bottomPadding = headerBottomPadding,
            horizontalPadding = headerHorizontalPadding,
        )
        SettingsGroupedCard(cornerRadius = cornerRadius, content = content)
    }
}

@Composable
fun GroupedDivider(
    insetStart: Dp = 16.dp,
    insetEnd: Dp = 16.dp,
    thickness: Dp = 1.dp,
    color: Color = SettingsTokens.dividerColor(),
) {
    HorizontalDivider(
        modifier = Modifier.padding(start = insetStart, end = insetEnd),
        thickness = thickness,
        color = color,
    )
}

/**
 * Standard Settings navigation / action row matching `develop-ref/app/(tabs)/(d.settings)/index.tsx`:
 * - Bare monochrome outline icon (`22.dp` custom SVG / `20.dp` Feather) inside a transparent `24.dp` slot
 *   tinted `colors.text` (ZERO rounded badge container on Phone Hub).
 * - `SettingsVectors.ChevronRight` (`autoMirror = true`) flips automatically in Arabic RTL.
 * - `SettingsVectors.ExternalLink` (`autoMirror = false`) stays unflipped in Arabic RTL.
 */
@Composable
fun SettingsRow(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    iconTint: Color = Bayaan.colors.text,
    iconSize: Dp = 22.dp,
    value: String? = null,
    showChevron: Boolean = false,
    isExternalLink: Boolean = false,
    destructive: Boolean = false,
    enabled: Boolean = true,
    busy: Boolean = false,
    minHeight: Dp = 52.dp,
    horizontalPadding: Dp = 16.dp,
    verticalPadding: Dp = 14.dp,
    trailingSpacing: Dp = 8.dp,
    /** With [onToggle], makes the whole row one switch that says whether it is on. */
    toggleValue: Boolean? = null,
    onToggle: ((Boolean) -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    onClick: (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val titleColor = if (destructive) SettingsTokens.DestructiveRed else colors.text
    val resolvedIconTint = if (destructive) SettingsTokens.DestructiveRed else iconTint

    Row(
        modifier = modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.45f)
            .let { base ->
                if (toggleValue != null && onToggle != null) {
                    base.toggleable(
                        value = toggleValue,
                        enabled = enabled && !busy,
                        role = Role.Switch,
                        onValueChange = onToggle,
                    )
                } else if (onClick != null && enabled && !busy) {
                    base.clickable(role = Role.Button, onClick = onClick)
                } else {
                    base
                }
            }
            .let { base -> if (minHeight > 0.dp) base.heightIn(min = minHeight) else base }
            .padding(horizontal = horizontalPadding, vertical = verticalPadding),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Box(
                modifier = Modifier.size(24.dp),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = resolvedIconTint,
                    modifier = Modifier.size(iconSize),
                )
            }
            Spacer(Modifier.width(12.dp))
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = Bayaan.type.style(13.5f, FontWeight.Medium),
                color = titleColor,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(Modifier.height(1.dp))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11f, FontWeight.Normal, lineHeight = 15f),
                    color = colors.textSecondary,
                )
            }
        }
        if (busy) {
            Spacer(Modifier.width(trailingSpacing))
            CircularProgressIndicator(
                modifier = Modifier.size(18.dp),
                strokeWidth = 2.dp,
                color = if (destructive) SettingsTokens.DestructiveRed else colors.text(0.65f),
            )
        } else {
            if (!value.isNullOrBlank()) {
                Spacer(Modifier.width(trailingSpacing))
                Text(
                    text = value,
                    style = Bayaan.type.style(13f, FontWeight.Medium),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (trailing != null) {
                Spacer(Modifier.width(trailingSpacing))
                trailing()
            } else if (isExternalLink) {
                Spacer(Modifier.width(trailingSpacing))
                Icon(
                    imageVector = SettingsVectors.ExternalLink,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            } else if (showChevron) {
                Spacer(Modifier.width(trailingSpacing))
                Icon(
                    imageVector = SettingsVectors.ChevronRight,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}

/**
 * Monochrome Android Switch matching `develop-ref/components/native/NativeSwitch.android.tsx`:
 * - checked track `text@65%`, white thumb (`#FFFFFF`)
 * - unchecked track `text@10%`, thumb & border `text@45%`
 * - optional `scale` (`0.8f` on Phone Settings Analytics row & compact subpage toggles)
 */
@Composable
fun BayaanSwitch(
    checked: Boolean,
    /** `null` when the surrounding row is the toggle, so TalkBack finds one control, not two. */
    onCheckedChange: ((Boolean) -> Unit)?,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    scale: Float = 1.0f,
) {
    val colors = Bayaan.colors
    Switch(
        checked = checked,
        onCheckedChange = onCheckedChange,
        enabled = enabled,
        modifier = if (scale != 1.0f) modifier.scale(scale) else modifier,
        colors = SwitchDefaults.colors(
            checkedThumbColor = Color.White,
            checkedTrackColor = colors.text(0.65f),
            checkedBorderColor = Color.Transparent,
            uncheckedThumbColor = colors.text(0.45f),
            uncheckedTrackColor = colors.text(0.10f),
            uncheckedBorderColor = colors.text(0.45f),
            disabledCheckedThumbColor = Color.White.copy(alpha = 0.5f),
            disabledCheckedTrackColor = colors.text(0.25f),
            disabledUncheckedThumbColor = colors.text(0.25f),
            disabledUncheckedTrackColor = colors.text(0.06f),
            disabledUncheckedBorderColor = colors.text(0.18f),
        ),
    )
}

@Composable
fun SettingsToggleRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    iconSize: Dp = 20.dp,
    switchScale: Float = 0.8f,
    enabled: Boolean = true,
    minHeight: Dp = 52.dp,
    horizontalPadding: Dp = 16.dp,
    verticalPadding: Dp = 14.dp,
    trailingSpacing: Dp = 8.dp,
) {
    SettingsRow(
        title = title,
        subtitle = subtitle,
        icon = icon,
        iconSize = iconSize,
        enabled = enabled,
        minHeight = minHeight,
        horizontalPadding = horizontalPadding,
        verticalPadding = verticalPadding,
        trailingSpacing = trailingSpacing,
        modifier = modifier,
        toggleValue = checked,
        onToggle = onCheckedChange,
        trailing = {
            BayaanSwitch(
                checked = checked,
                onCheckedChange = null,
                enabled = enabled,
                scale = switchScale,
                modifier = Modifier.minimumInteractiveComponentSize(),
            )
        },
    )
}

/**
 * Monochrome pill segmented control matching `develop-ref/components/native/NativeSegmentedControl.tsx`:
 * `36.dp` capsule (`18.dp` outer / `15.dp` inner radius), selected fill `text@12%`, zero border box.
 */
@Composable
fun <T> BayaanSegmentedControl(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    val colors = Bayaan.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(36.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(colors.text(0.04f))
            .padding(3.dp)
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        options.forEach { (item, label) ->
            val isSelected = item == selected
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(15.dp))
                    .background(if (isSelected) colors.text(0.12f) else Color.Transparent)
                    .selectable(selected = isSelected, enabled = enabled, role = Role.Tab) { onSelect(item) }
                    .padding(horizontal = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = label,
                    style = Bayaan.type.style(
                        size = 13f,
                        weight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                    ),
                    color = if (isSelected) colors.text else colors.text(0.60f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/**
 * 3-button Light / Dark / Auto Appearance picker matching `develop-ref/components/settings/ThemePicker.tsx`:
 * exact custom `SunIcon`, `MoonIcon`, `AutoThemeIcon` (`20.dp`), `8.dp` gap, `12.dp` radius,
 * `12.dp` vertical padding, `6.dp` icon-to-label gap, subtle `1.dp` border (`15%` active / `6%` inactive).
 */
@Composable
fun SettingsThemePicker(
    selectedMode: AppearanceMode,
    onSelectMode: (AppearanceMode) -> Unit,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
    horizontalPadding: Dp = 16.dp,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val items = listOf(
        Triple(AppearanceMode.LIGHT, strings.get("settings:themePicker.light"), bayaanImageVector(BayaanIcon.Sun)),
        Triple(AppearanceMode.DARK, strings.get("settings:themePicker.dark"), bayaanImageVector(BayaanIcon.Moon)),
        Triple(AppearanceMode.SYSTEM, strings.get("settings:themePicker.system"), SettingsVectors.AutoTheme),
    )
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = if (compact) 0.dp else horizontalPadding)
            .selectableGroup()
            .testTag("settings_theme_picker"),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items.forEach { (mode, label, icon) ->
            val selected = mode == selectedMode
            Surface(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(12.dp))
                    .selectable(selected = selected, role = Role.RadioButton) { onSelectMode(mode) }
                    .testTag("theme_picker_${mode.rustWireValue}"),
                shape = RoundedCornerShape(12.dp),
                color = if (selected) colors.text(0.10f) else colors.text(0.04f),
                border = BorderStroke(
                    width = 1.dp,
                    color = if (selected) colors.text(0.15f) else colors.text(0.06f),
                ),
                tonalElevation = 0.dp,
                shadowElevation = 0.dp,
            ) {
                Column(
                    modifier = Modifier.padding(vertical = 12.dp, horizontal = 6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Icon(
                        imageVector = icon,
                        // The label below names the option.
                        contentDescription = null,
                        tint = if (selected) colors.text else colors.text(0.35f),
                        modifier = Modifier.size(20.dp),
                    )
                    Text(
                        text = label,
                        style = Bayaan.type.style(
                            size = 11.5f,
                            weight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                        ),
                        color = if (selected) colors.text(0.85f) else colors.text(0.35f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

/** Confirmation dialog styled with active Bayaan theme colors (Material 3 solid surface). */
@Composable
fun SettingsConfirmDialog(
    title: String,
    message: String,
    confirmLabel: String,
    cancelLabel: String,
    destructive: Boolean = true,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = Bayaan.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.background,
        titleContentColor = colors.text,
        textContentColor = colors.text(0.75f),
        title = {
            Text(
                text = title,
                style = Bayaan.type.style(18f, FontWeight.Bold),
                color = colors.text,
            )
        },
        text = {
            Text(
                text = message,
                style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
                color = colors.text(0.75f),
            )
        },
        confirmButton = {
            TextButton(onClick = onConfirm) {
                Text(
                    text = confirmLabel,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = if (destructive) SettingsTokens.DestructiveRed else colors.readablePrimary,
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(
                    text = cancelLabel,
                    style = Bayaan.type.style(14f, FontWeight.Medium),
                    color = colors.text(0.70f),
                )
            }
        },
    )
}

/** One-button notice in the style of [SettingsConfirmDialog]. */
@Composable
fun SettingsMessageDialog(
    title: String,
    message: String,
    buttonLabel: String,
    onDismiss: () -> Unit,
) {
    val colors = Bayaan.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.background,
        titleContentColor = colors.text,
        textContentColor = colors.text(0.75f),
        title = {
            Text(
                text = title,
                style = Bayaan.type.style(18f, FontWeight.Bold),
                color = colors.text,
            )
        },
        text = {
            Text(
                text = message,
                style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
                color = colors.text(0.75f),
            )
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text(
                    text = buttonLabel,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.readablePrimary,
                )
            }
        },
    )
}

/** Circular status/color dot indicator used in Storage legend and Allah-name swatches. */
@Composable
fun ColorDot(
    color: Color,
    size: Dp = 10.dp,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .size(size)
            .clip(CircleShape)
            .background(color),
    )
}

/** Parses `#RRGGBB` or `#AARRGGBB` hex strings returned by Rust metadata (`colorHex`, `gradientStartHex`). */
fun parseHexColor(hex: String?, fallback: Color = Color(0xFF4CAF50)): Color {
    val cleaned = hex?.trim()?.removePrefix("#").orEmpty()
    val parsed = cleaned.toLongOrNull(16) ?: return fallback
    return when (cleaned.length) {
        6 -> Color((0xFF000000L or parsed).toInt())
        8 -> Color(parsed.toInt())
        else -> fallback
    }
}

/**
 * Renders `<brand>...</brand>` tagged localization strings (e.g. `settings:whatsNew.title`)
 * highlighting the brand name with [brandColor].
 */
fun parseBrandAnnotatedString(
    raw: String,
    brandColor: Color,
): AnnotatedString {
    val startTag = "<brand>"
    val endTag = "</brand>"
    val startIdx = raw.indexOf(startTag)
    val endIdx = raw.indexOf(endTag)
    if (startIdx < 0 || endIdx <= startIdx) {
        return AnnotatedString(raw.replace(startTag, "").replace(endTag, ""))
    }
    return buildAnnotatedString {
        append(raw.substring(0, startIdx))
        withStyle(SpanStyle(color = brandColor, fontWeight = FontWeight.Bold)) {
            append(raw.substring(startIdx + startTag.length, endIdx))
        }
        append(raw.substring(endIdx + endTag.length))
    }
}
