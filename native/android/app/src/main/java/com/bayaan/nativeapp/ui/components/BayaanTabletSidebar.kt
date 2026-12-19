package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Tablet & unfolded-foldable breakpoints matching `develop-ref/utils/responsive.ts` &
 * `develop-ref/components/tablet/sidebarNav.ts`:
 * - Tablet shell activates at `min(widthDp, heightDp) >= 600dp` (`sw600dp`), keeping landscape
 *   phones on the phone shell and giving unfolded foldables + tablets the sidebar shell.
 * - Below `900dp` wide (or when collapsed) the sidebar renders as an `88dp` icon rail;
 *   from `900dp` (`240dp` wide) and `1280dp` (`280dp` wide) it renders labelled rows.
 */
object TabletLayout {
    val TabletMinShortestSide: Dp = 600.dp
    val LabelledRailMinWidth: Dp = 900.dp
    val LargeRailMinWidth: Dp = 1280.dp
    val IconRailWidth: Dp = 88.dp
    val LabelledRailWidth: Dp = 240.dp
    val LargeLabelledRailWidth: Dp = 280.dp

    fun usesSidebar(widthDp: Int, heightDp: Int): Boolean =
        minOf(widthDp, heightDp) >= TabletMinShortestSide.value.toInt()

    fun usesLabelledRail(widthDp: Int, collapsed: Boolean = false): Boolean =
        widthDp >= LabelledRailMinWidth.value.toInt() && !collapsed

    fun railWidth(widthDp: Int, labelled: Boolean): Dp = when {
        !labelled -> IconRailWidth
        widthDp >= LargeRailMinWidth.value.toInt() -> LargeLabelledRailWidth
        else -> LabelledRailWidth
    }
}

/**
 * Resolves the sidebar collapse/expand chevron direction for the active layout direction:
 * - LTR (sidebar docked on left edge): expanded -> [BayaanIcon.ChevronLeft], collapsed -> [BayaanIcon.ChevronRight]
 * - RTL (sidebar docked on right edge): expanded -> [BayaanIcon.ChevronRight], collapsed -> [BayaanIcon.ChevronLeft]
 */
internal fun sidebarToggleIcon(labelled: Boolean, isRtl: Boolean): BayaanIcon =
    if (labelled xor isRtl) BayaanIcon.ChevronLeft else BayaanIcon.ChevronRight

/**
 * Tablet & foldable leading sidebar hosting strictly the 5 `origin/develop` top-level tabs
 * (`Home`, `Surahs`, `Search`, `Collection`, `Settings`) with `TabletDockedPlayer` anchored
 * in the footer.
 */
@Composable
fun BayaanTabletSidebar(
    items: List<TabBarItem>,
    selectedKey: String?,
    onSelect: (TabBarItem) -> Unit,
    labelled: Boolean,
    modifier: Modifier = Modifier,
    widthDp: Int = TabletLayout.LabelledRailMinWidth.value.toInt(),
    canToggleCollapse: Boolean = false,
    onToggleCollapsed: (() -> Unit)? = null,
    dockedPlayer: (@Composable () -> Unit)? = null,
) {
    require(items.map { it.key } == CANONICAL_TOP_LEVEL_TAB_KEYS) {
        "BayaanTabletSidebar enforces strictly the 5 origin/develop tabs $CANONICAL_TOP_LEVEL_TAB_KEYS, got ${items.map { it.key }}"
    }
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val width = TabletLayout.railWidth(widthDp, labelled)
    Column(
        modifier = modifier
            .width(width)
            .fillMaxHeight()
            .background(colors.backgroundSecondary)
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(horizontal = 10.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (canToggleCollapse && onToggleCollapsed != null) {
            val toggleIcon = sidebarToggleIcon(labelled = labelled, isRtl = isRtl)
            val toggleDescription = if (labelled) {
                strings.get("common:actions.hideSidebar", fallback = "Hide sidebar")
            } else {
                strings.get("common:actions.showSidebar", fallback = "Show sidebar")
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp),
                horizontalArrangement = if (labelled) Arrangement.End else Arrangement.Center,
            ) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .testTag("tablet_sidebar_toggle_button")
                        .clickable(role = Role.Button, onClick = onToggleCollapsed),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = toggleIcon,
                        contentDescription = toggleDescription,
                        tint = colors.text(0.65f),
                        modifier = Modifier
                            .size(18.dp)
                            .testTag("tablet_sidebar_toggle_${toggleIcon.name.lowercase()}"),
                    )
                }
            }
        }
        items.forEach { item ->
            val selected = item.key == selectedKey
            val shape = RoundedCornerShape(14.dp)
            if (labelled) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                        .clip(shape)
                        .background(if (selected) colors.text(0.08f) else Color.Transparent, shape)
                        .semantics { this.selected = selected }
                        .clickable(role = Role.Tab, onClick = { onSelect(item) })
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Box(modifier = Modifier.size(24.dp), contentAlignment = Alignment.Center) {
                        BayaanIconImage(
                            icon = item.icon,
                            contentDescription = null,
                            tint = if (selected) colors.text else colors.text(0.55f),
                            filled = selected,
                            modifier = Modifier.requiredSize(tabIconSize(item.icon)),
                        )
                    }
                    Text(
                        text = item.label,
                        style = Bayaan.type.style(14f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
                        color = if (selected) colors.text(0.95f) else colors.text(0.8f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(shape)
                        .background(if (selected) colors.text(0.08f) else Color.Transparent, shape)
                        .semantics { this.selected = selected }
                        .clickable(role = Role.Tab, onClick = { onSelect(item) })
                        .padding(vertical = 8.dp, horizontal = 4.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Box(modifier = Modifier.size(24.dp), contentAlignment = Alignment.Center) {
                        BayaanIconImage(
                            icon = item.icon,
                            contentDescription = null,
                            tint = if (selected) colors.text else colors.text(0.55f),
                            filled = selected,
                            modifier = Modifier.requiredSize(tabIconSize(item.icon)),
                        )
                    }
                    Text(
                        text = item.label,
                        style = Bayaan.type.tabLabel(selected),
                        color = if (selected) colors.text(0.95f) else colors.text(0.65f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        Spacer(modifier = Modifier.weight(1f))
        dockedPlayer?.invoke()
    }
}
