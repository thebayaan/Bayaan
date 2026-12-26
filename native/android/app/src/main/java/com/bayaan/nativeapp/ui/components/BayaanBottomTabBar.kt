package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/**
 * Exact 5 `origin/develop` top-level tab keys in canonical order
 * (`develop-ref/app/(tabs)/_layout.tsx:170-180`).
 *
 * Mushaf (`/mushaf`) is always a full-screen stack route above tabs, never a bottom tab,
 * and no 6th `Hifz` tab exists in `origin/develop`.
 */
val CANONICAL_TOP_LEVEL_TAB_KEYS: List<String> = listOf(
    "home",
    "surahs",
    "search",
    "collection",
    "settings",
)

/** One entry of the floating tab bar / tablet sidebar. */
@Immutable
data class TabBarItem(
    val key: String,
    val label: String,
    val icon: BayaanIcon,
)

/** `QuranIcon` is rendered 1.2x inside the fixed 22.dp icon box so labels stay aligned. */
internal fun tabIconSize(icon: BayaanIcon): androidx.compose.ui.unit.Dp =
    if (icon == BayaanIcon.Quran) BayaanDimens.TabIconBox * 1.2f else BayaanDimens.TabIconBox

/**
 * Production Floating Capsule Bottom Tab Bar (`components/BottomTabBar.tsx`):
 *
 * - Strictly 5 `origin/develop` tabs (`Home`, `Surahs`, `Search`, `Collection`, `Settings`).
 * - Full capsule, `55.dp` tall and taller at large font sizes (`100.dp` radius), `6.dp` elevation, `#ffffff` in light / reading
 *   background + 8% white in dark (`useFloatingPillStyle`).
 * - Inner row `paddingHorizontal = 8.dp`, each tab `paddingVertical = 7.dp`.
 * - `22.dp` icon box; active = filled icon in `text`, inactive = outline in `text @ 50%`.
 * - `10.sp` label, `3.dp` above; active `Manrope-SemiBold text @ 85%`, inactive `Medium text @ 50%`.
 *
 * Placement (`10.dp` horizontal margin, nav-bar inset) is applied by the host.
 */
@Composable
fun BayaanBottomTabBar(
    items: List<TabBarItem>,
    selectedKey: String?,
    onSelect: (TabBarItem) -> Unit,
    modifier: Modifier = Modifier,
) {
    require(items.map { it.key } == CANONICAL_TOP_LEVEL_TAB_KEYS) {
        "BayaanBottomTabBar enforces strictly the 5 origin/develop tabs $CANONICAL_TOP_LEVEL_TAB_KEYS, got ${items.map { it.key }}"
    }
    FloatingPillSurface(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = BayaanDimens.TabBarHeight),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = BayaanDimens.TabBarHeight)
                // As tall as the tallest item, so the items can fill the capsule.
                .height(IntrinsicSize.Min)
                .padding(horizontal = BayaanDimens.TabBarInnerPaddingHorizontal),
        ) {
            items.forEach { item ->
                BayaanTabItem(
                    item = item,
                    selected = item.key == selectedKey,
                    onClick = { onSelect(item) },
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

@Composable
private fun BayaanTabItem(
    item: TabBarItem,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val iconColor = if (selected) colors.text else colors.text(0.5f)
    val labelColor = if (selected) colors.text(0.85f) else colors.text(0.5f)
    val interaction = remember { MutableInteractionSource() }
    Column(
        modifier = modifier
            .fillMaxHeight()
            .semantics { this.selected = selected }
            .clickable(
                interactionSource = interaction,
                indication = null,
                role = Role.Tab,
                onClick = onClick,
            )
            .padding(vertical = BayaanDimens.TabItemPaddingVertical),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Box(
            modifier = Modifier.size(BayaanDimens.TabIconBox),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = item.icon,
                contentDescription = null,
                tint = iconColor,
                filled = selected,
                modifier = Modifier.requiredSize(tabIconSize(item.icon)),
            )
        }
        Text(
            text = item.label,
            style = Bayaan.type.tabLabel(selected),
            color = labelColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = 3.dp),
        )
    }
}
