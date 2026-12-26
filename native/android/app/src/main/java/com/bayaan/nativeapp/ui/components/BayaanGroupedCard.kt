package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/**
 * Production grouped card (`SettingsList` / `CollectionPanel`): `24.dp` continuous corner,
 * white fill in light mode and a 7% white wash in dark mode. Used by Settings, Collection, Home
 * panels, Reciter-of-the-Day and Surah panel lists.
 */
@Composable
fun BayaanGroupedCard(
    modifier: Modifier = Modifier,
    horizontalMargin: Dp = BayaanDimens.GroupedCardMarginHorizontal,
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(BayaanDimens.GroupedCardRadius)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalMargin)
            .clip(shape)
            .background(Bayaan.colors.groupedCard, shape),
        content = content,
    )
}

/** Section header above a grouped card: `12.sp` SemiBold, `text @ 55%`, `marginStart = 16.dp`. */
@Composable
fun BayaanSectionHeader(
    text: String,
    modifier: Modifier = Modifier,
    horizontalMargin: Dp = BayaanDimens.GroupedCardMarginHorizontal,
) {
    Text(
        text = text,
        style = Bayaan.type.style(12f, FontWeight.SemiBold),
        color = Bayaan.colors.groupedHeader,
        modifier = modifier
            .fillMaxWidth()
            .padding(
                start = horizontalMargin + BayaanDimens.GroupedRowInset,
                end = horizontalMargin,
                bottom = BayaanDimens.GroupedHeaderGap,
            ),
    )
}

/** A titled section: header + grouped card + `22.dp` trailing gap (`SECTION_GAP`). */
@Composable
fun BayaanGroupedSection(
    modifier: Modifier = Modifier,
    title: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(modifier = modifier.fillMaxWidth()) {
        if (title != null) BayaanSectionHeader(title)
        BayaanGroupedCard(content = content)
        Spacer(Modifier.size(BayaanDimens.GroupedSectionGap))
    }
}

/** Hairline between rows (`text @ 14%`, `0.5.dp`), inset past the leading icon/artwork, `16.dp` from the end. */
@Composable
fun BayaanHairlineDivider(
    modifier: Modifier = Modifier,
    startInset: Dp = BayaanDimens.GroupedRowInset,
) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = startInset, end = BayaanDimens.GroupedRowInset)
            .height(BayaanDimens.HairlineThickness)
            .background(Bayaan.colors.groupedSeparator),
    )
}

/** Inset of a divider that clears a [BayaanDimens.GroupedLeadingIcon] leading icon (`53.dp`). */
val DividerInsetPastIcon: Dp =
    BayaanDimens.GroupedRowInset + BayaanDimens.GroupedLeadingIcon + 16.dp

/** Inset of a divider that clears `PANEL_ART_SIZE` artwork (`76.dp`). */
val DividerInsetPastArtwork: Dp =
    BayaanDimens.GroupedRowInset + BayaanDimens.PanelArt + BayaanDimens.PanelArtGap

/** Standard settings-style row (`minHeight 56`, `padding 16 x 10`, `gap 16`, trailing chevron `text @ 35%`). */
@Composable
fun BayaanGroupedRow(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    leadingIcon: BayaanIcon? = null,
    destructive: Boolean = false,
    showChevron: Boolean = true,
    onClick: (() -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val inkColor: Color = if (destructive) colors.error else colors.text
    val clickable = if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier
    Row(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = BayaanDimens.GroupedRowMinHeight)
            .then(clickable)
            .padding(horizontal = BayaanDimens.GroupedRowInset, vertical = BayaanDimens.GroupedRowVertical),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(BayaanDimens.GroupedRowGap),
    ) {
        if (leadingIcon != null) {
            BayaanIconImage(
                icon = leadingIcon,
                contentDescription = null,
                tint = inkColor,
                modifier = Modifier.size(BayaanDimens.GroupedLeadingIcon),
            )
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = type.style(16f, FontWeight.Medium),
                color = inkColor,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (subtitle != null) {
                Text(
                    text = subtitle,
                    style = type.style(13f, FontWeight.Normal),
                    color = colors.text(0.55f),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        trailing?.invoke(this)
        if (showChevron && onClick != null) {
            BayaanChevron()
        }
    }
}

/** Trailing `18.dp` chevron, `text @ 35%`, mirrored in RTL. */
@Composable
fun BayaanChevron(modifier: Modifier = Modifier) {
    val mirror = LocalLayoutDirection.current == LayoutDirection.Rtl
    BayaanIconImage(
        icon = BayaanIcon.ChevronRight,
        contentDescription = null,
        tint = Bayaan.colors.text(0.35f),
        modifier = modifier
            .size(BayaanDimens.GroupedChevron)
            .scale(scaleX = if (mirror) -1f else 1f, scaleY = 1f),
    )
}
