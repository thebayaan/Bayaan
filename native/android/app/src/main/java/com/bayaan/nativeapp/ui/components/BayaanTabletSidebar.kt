package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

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
 * Tablet & foldable leading sidebar (`components/tablet/TabletSidebar.tsx`): Home, Surahs, Search,
 * Adhkar when [onOpenAdhkar] is given, then Collection, or in the labelled sidebar a Collection
 * header with [sections]. Settings stays at the bottom, above the docked player. [items] are
 * strictly the 5 top-level tabs.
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
    adhkarLabel: String? = null,
    onOpenAdhkar: (() -> Unit)? = null,
    sections: List<SidebarSection> = emptyList(),
    onSelectSection: (key: String) -> Unit = {},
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
        val showToggle = canToggleCollapse && onToggleCollapsed != null
        if (labelled || showToggle) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = if (labelled) Arrangement.spacedBy(8.dp) else Arrangement.Center,
            ) {
                if (labelled) {
                    Text(
                        text = stringResource(R.string.app_name),
                        style = Bayaan.type.style(18f, FontWeight.SemiBold),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier
                            .weight(1f)
                            .padding(start = 12.dp),
                    )
                }
                if (showToggle) {
                    val toggleIcon = sidebarToggleIcon(labelled = labelled, isRtl = isRtl)
                    val toggleDescription = if (labelled) {
                        strings.get("common:actions.hideSidebar", fallback = "Hide sidebar")
                    } else {
                        strings.get("common:actions.showSidebar", fallback = "Show sidebar")
                    }
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .testTag("tablet_sidebar_toggle_button")
                            .clickable(role = Role.Button, onClick = { onToggleCollapsed?.invoke() }),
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
        }
        val tabItem: @Composable (TabBarItem) -> Unit = { item ->
            val selected = item.key == selectedKey
            SidebarEntry(
                key = item.key,
                label = item.label,
                selected = selected,
                labelled = labelled,
                onClick = { onSelect(item) },
            ) { tint ->
                BayaanIconImage(
                    icon = item.icon,
                    contentDescription = null,
                    tint = tint,
                    filled = selected,
                    modifier = Modifier.requiredSize(tabIconSize(item.icon)),
                )
            }
        }
        // The last tab is Settings, pinned below the list; the one before it is Collection.
        val collection = items[items.lastIndex - 1]
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            items.take(items.lastIndex - 1).forEach { tabItem(it) }
            if (onOpenAdhkar != null && adhkarLabel != null) {
                SidebarEntry(
                    key = "adhkar",
                    label = adhkarLabel,
                    selected = selectedKey == "adhkar",
                    labelled = labelled,
                    onClick = onOpenAdhkar,
                ) { tint ->
                    BayaanIconImage(
                        icon = BayaanIcon.Tasbih,
                        contentDescription = null,
                        tint = tint,
                        modifier = Modifier.requiredSize(BayaanDimens.TabIconBox),
                    )
                }
            }
            if (labelled && sections.isNotEmpty()) {
                Text(
                    // Letter case and spacing would break up Arabic script.
                    text = if (strings.isRtl) collection.label else collection.label.uppercase(),
                    style = Bayaan.type.style(13f, FontWeight.Bold).copy(
                        letterSpacing = if (strings.isRtl) 0.sp else 0.6.sp,
                    ),
                    color = colors.text(0.55f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .padding(start = 12.dp, end = 12.dp, top = 16.dp, bottom = 4.dp)
                        .testTag("sidebar_collection_header")
                        .semantics { heading() },
                )
                sections.forEach { section ->
                    val selected = section.key == selectedKey
                    SidebarEntry(
                        key = section.key,
                        label = section.label,
                        selected = selected,
                        labelled = true,
                        onClick = { onSelectSection(section.key) },
                    ) { tint ->
                        Icon(
                            imageVector = if (selected) section.selectedIcon else section.icon,
                            contentDescription = null,
                            tint = tint,
                            modifier = Modifier.requiredSize(BayaanDimens.TabIconBox),
                        )
                    }
                }
            } else {
                tabItem(collection)
            }
        }
        tabItem(items.last())
        dockedPlayer?.invoke()
    }
}

/** One of Collection's sections in the labelled sidebar. */
@Immutable
data class SidebarSection(
    val key: String,
    val label: String,
    val icon: ImageVector,
    val selectedIcon: ImageVector = icon,
)

/** A sidebar item: a row in the labelled sidebar, icon over label in the rail. */
@Composable
private fun SidebarEntry(
    key: String,
    label: String,
    selected: Boolean,
    labelled: Boolean,
    onClick: () -> Unit,
    icon: @Composable (tint: Color) -> Unit,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(14.dp)
    val tint = if (selected) colors.text else colors.text(0.55f)
    val itemModifier = Modifier
        .fillMaxWidth()
        .testTag("sidebar_item_$key")
        .clip(shape)
        .background(if (selected) colors.text(0.08f) else Color.Transparent, shape)
        .semantics { this.selected = selected }
        .clickable(role = Role.Tab, onClick = onClick)
    if (labelled) {
        Row(
            modifier = itemModifier
                .heightIn(min = 48.dp)
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(modifier = Modifier.size(24.dp), contentAlignment = Alignment.Center) { icon(tint) }
            Text(
                text = label,
                style = Bayaan.type.style(14f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
                color = if (selected) colors.text(0.95f) else colors.text(0.8f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    } else {
        Column(
            modifier = itemModifier
                .heightIn(min = 48.dp)
                .padding(vertical = 8.dp, horizontal = 4.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Box(modifier = Modifier.size(24.dp), contentAlignment = Alignment.Center) { icon(tint) }
            Text(
                text = label,
                style = Bayaan.type.tabLabel(selected),
                color = if (selected) colors.text(0.95f) else colors.text(0.65f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
