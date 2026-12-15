package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.PopupProperties
import com.bayaan.nativeapp.ui.theme.Bayaan

/** How the user invoked an options surface (`develop-ref/components/sheets/options/OptionsMenu.tsx`). */
enum class MenuTriggerKind {
    /** Tap on a `•••` overflow button or player tool trigger. */
    TAP,

    /** Long-press on a row or card. */
    LONG_PRESS,
}

/** Resolved Android presentation surface for an options / tool trigger (`ANDROID_SPEC.md` §3.2). */
enum class OptionsSurfaceKind {
    /** Anchored Material 3 [DropdownMenu] with `✓` checkmarks and [HorizontalDivider]s. */
    DROPDOWN_MENU,

    /** Centered or compact tablet [AdaptiveActionSheet] card (never iOS native popover/context menu). */
    ADAPTIVE_ACTION_SHEET,

    /** Full-width phone Material 3 [androidx.compose.material3.ModalBottomSheet]. */
    MODAL_BOTTOM_SHEET,
}

/**
 * Authoritative Android Phone vs Tablet options/menu/popover routing matrix matching
 * `develop-ref/components/sheets/options/OptionsMenu.tsx:14-27`,
 * `develop-ref/components/player/v2/ListeningMenus.tsx:18-35`,
 * `develop-ref/components/popovers/ToolPopovers.tsx:30-75`, and `ANDROID_SPEC.md` §3.2:
 *
 * - **8 Option Payloads (`surah`, `player`, `download`, `collection`, `upload`, `playlist-context`,
 *   `home-card`, `adhkar-session`):**
 *   - Android Phone (tap `•••` OR long-press) -> [OptionsSurfaceKind.MODAL_BOTTOM_SHEET]
 *   - Android Tablet + tap `•••` -> [OptionsSurfaceKind.DROPDOWN_MENU]
 *   - Android Tablet + long-press card/row -> [OptionsSurfaceKind.ADAPTIVE_ACTION_SHEET]
 * - **Player `PlaybackSpeedMenu` & `SleepTimerMenu`:**
 *   - BOTH Android Phone AND Android Tablet -> [OptionsSurfaceKind.DROPDOWN_MENU]
 * - **Ambient Sounds & Reading Settings (`Aa`) (`useNativePopover = false` on Android):**
 *   - Android Phone -> [OptionsSurfaceKind.MODAL_BOTTOM_SHEET]
 *   - Android Tablet -> [OptionsSurfaceKind.ADAPTIVE_ACTION_SHEET]
 */
object AndroidOptionsSurfacePolicy {
    fun resolveOptionsSurface(
        isTablet: Boolean,
        trigger: MenuTriggerKind = MenuTriggerKind.TAP,
    ): OptionsSurfaceKind = when {
        !isTablet -> OptionsSurfaceKind.MODAL_BOTTOM_SHEET
        trigger == MenuTriggerKind.TAP -> OptionsSurfaceKind.DROPDOWN_MENU
        else -> OptionsSurfaceKind.ADAPTIVE_ACTION_SHEET
    }

    fun resolveListeningMenuSurface(
        @Suppress("UNUSED_PARAMETER") isTablet: Boolean,
    ): OptionsSurfaceKind = OptionsSurfaceKind.DROPDOWN_MENU

    fun resolveToolPanelSurface(isTablet: Boolean): OptionsSurfaceKind =
        if (isTablet) OptionsSurfaceKind.ADAPTIVE_ACTION_SHEET else OptionsSurfaceKind.MODAL_BOTTOM_SHEET

    /** Mirrors `OptionsMenu.tsx:useNativeOptionsMenu(trigger)` on Android. */
    fun useNativeDropdownMenu(
        isTablet: Boolean,
        trigger: MenuTriggerKind = MenuTriggerKind.TAP,
    ): Boolean = isTablet && trigger == MenuTriggerKind.TAP
}

/** One entry in a [BayaanDropdownMenu] (`develop-ref/components/native/menuTypes.ts`). */
sealed interface BayaanMenuEntry {
    val id: String
}

/** Single actionable row in a [BayaanDropdownMenu] (supports `✓` checkmark, destructive tint, disabled state). */
@Immutable
data class BayaanMenuItem(
    override val id: String,
    val title: String,
    val checked: Boolean = false,
    val destructive: Boolean = false,
    val enabled: Boolean = true,
    val contentDescription: String? = null,
) : BayaanMenuEntry

/** Logical group of [items] rendered between [HorizontalDivider] separators (`NativeMenu.android.tsx:78-92`). */
@Immutable
data class BayaanMenuGroup(
    override val id: String,
    val title: String? = null,
    val items: List<BayaanMenuItem>,
) : BayaanMenuEntry

/**
 * Canonical monochrome Material 3 [DropdownMenu] matching
 * `develop-ref/components/native/NativeMenu.android.tsx`:
 *
 * - `PopupProperties(clippingEnabled = false)` so edge-to-edge windows never clip near status/nav bars.
 * - Monochrome `Bayaan.colors.card` container (`tonalElevation = 0.dp`, `16.dp` radius, hairline
 *   border) — never tinted by Material You dynamic colors.
 * - Trailing `✓` checkmark on active/checked items, `colors.error` tint on destructive items, and
 *   [HorizontalDivider] separators around [BayaanMenuGroup] sections.
 * - Full TalkBack semantics (`contentDescription`, `selected`).
 */
@Composable
fun BayaanDropdownMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    entries: List<BayaanMenuEntry>,
    onSelect: (id: String) -> Unit,
    modifier: Modifier = Modifier,
    offset: DpOffset = DpOffset.Zero,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type

    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismissRequest,
        modifier = modifier.testTag("bayaan_dropdown_menu"),
        offset = offset,
        properties = PopupProperties(clippingEnabled = false, focusable = true),
        shape = RoundedCornerShape(16.dp),
        containerColor = colors.card,
        tonalElevation = 0.dp,
        shadowElevation = 8.dp,
        border = BorderStroke(1.dp, colors.text(0.10f)),
    ) {
        var lastWasDivider = true // Suppress leading divider at top of menu
        entries.forEachIndexed { index, entry ->
            when (entry) {
                is BayaanMenuItem -> {
                    BayaanDropdownRow(
                        item = entry,
                        onClick = {
                            onDismissRequest()
                            onSelect(entry.id)
                        },
                    )
                    lastWasDivider = false
                }
                is BayaanMenuGroup -> {
                    if (entry.items.isEmpty()) return@forEachIndexed
                    if (index > 0 && !lastWasDivider) {
                        HorizontalDivider(color = colors.groupedSeparator)
                    }
                    if (!entry.title.isNullOrBlank()) {
                        Text(
                            text = entry.title,
                            style = type.style(11f, FontWeight.SemiBold),
                            color = colors.text(0.55f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                        )
                    }
                    entry.items.forEach { item ->
                        BayaanDropdownRow(
                            item = item,
                            onClick = {
                                onDismissRequest()
                                onSelect(item.id)
                            },
                        )
                    }
                    if (index < entries.lastIndex) {
                        HorizontalDivider(color = colors.groupedSeparator)
                        lastWasDivider = true
                    } else {
                        lastWasDivider = false
                    }
                }
            }
        }
    }
}

@Composable
private fun BayaanDropdownRow(
    item: BayaanMenuItem,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val inkColor = when {
        !item.enabled -> colors.text(0.38f)
        item.destructive -> colors.error
        else -> colors.text
    }

    DropdownMenuItem(
        text = {
            Text(
                text = item.title,
                style = type.style(14f, if (item.checked) FontWeight.SemiBold else FontWeight.Medium),
                color = inkColor,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        },
        onClick = onClick,
        enabled = item.enabled,
        trailingIcon = if (item.checked) {
            {
                Text(
                    text = "\u2713",
                    style = type.style(15f, FontWeight.Bold),
                    color = inkColor,
                )
            }
        } else {
            null
        },
        modifier = Modifier
            .testTag("bayaan_dropdown_item_${item.id}")
            .semantics {
                if (item.checked) {
                    selected = true
                }
                if (!item.contentDescription.isNullOrBlank()) {
                    contentDescription = item.contentDescription
                }
            },
    )
}

/**
 * Drop-in options host implementing the complete Android Phone/Tablet options matrix
 * ([AndroidOptionsSurfacePolicy]):
 * - On tablets with [MenuTriggerKind.TAP]: renders anchored [BayaanDropdownMenu].
 * - On tablets with [MenuTriggerKind.LONG_PRESS]: renders [AdaptiveActionSheet] (`MENU` card).
 * - On phones (any trigger): renders [AdaptiveActionSheet] (Material 3 `ModalBottomSheet`).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BayaanAdaptiveOptionsHost(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    entries: List<BayaanMenuEntry>,
    onSelect: (id: String) -> Unit,
    modifier: Modifier = Modifier,
    title: String? = null,
    trigger: MenuTriggerKind = MenuTriggerKind.TAP,
    isTabletOverride: Boolean? = null,
    menuAnchor: MenuAnchorPoint? = null,
    anchorContent: @Composable () -> Unit = {},
) {
    val configuration = LocalConfiguration.current
    val isTablet = isTabletOverride ?: AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val surface = AndroidOptionsSurfacePolicy.resolveOptionsSurface(
        isTablet = isTablet,
        trigger = trigger,
    )

    Box(modifier = modifier) {
        anchorContent()
        if (expanded) {
            when (surface) {
                OptionsSurfaceKind.DROPDOWN_MENU -> {
                    BayaanDropdownMenu(
                        expanded = true,
                        onDismissRequest = onDismissRequest,
                        entries = entries,
                        onSelect = onSelect,
                    )
                }
                OptionsSurfaceKind.ADAPTIVE_ACTION_SHEET,
                OptionsSurfaceKind.MODAL_BOTTOM_SHEET,
                -> {
                    AdaptiveActionSheet(
                        onDismiss = onDismissRequest,
                        title = title,
                        tabletPresentation = TabletSheetPresentation.MENU,
                        isTabletOverride = isTablet,
                        menuAnchor = menuAnchor,
                    ) {
                        AdaptiveMenuSheetList(
                            entries = entries,
                            onSelect = { id ->
                                onDismissRequest()
                                onSelect(id)
                            },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun AdaptiveMenuSheetList(
    entries: List<BayaanMenuEntry>,
    onSelect: (id: String) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("bayaan_adaptive_options_list"),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        var lastWasDivider = true
        entries.forEachIndexed { index, entry ->
            when (entry) {
                is BayaanMenuItem -> {
                    AdaptiveSheetOptionRow(item = entry, onClick = { onSelect(entry.id) })
                    lastWasDivider = false
                }
                is BayaanMenuGroup -> {
                    if (entry.items.isEmpty()) return@forEachIndexed
                    if (index > 0 && !lastWasDivider) {
                        HorizontalDivider(
                            color = colors.groupedSeparator,
                            modifier = Modifier.padding(vertical = 4.dp),
                        )
                    }
                    if (!entry.title.isNullOrBlank()) {
                        Text(
                            text = entry.title,
                            style = type.style(12f, FontWeight.SemiBold),
                            color = colors.text(0.55f),
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                    }
                    entry.items.forEach { item ->
                        AdaptiveSheetOptionRow(item = item, onClick = { onSelect(item.id) })
                    }
                    if (index < entries.lastIndex) {
                        HorizontalDivider(
                            color = colors.groupedSeparator,
                            modifier = Modifier.padding(vertical = 4.dp),
                        )
                        lastWasDivider = true
                    } else {
                        lastWasDivider = false
                    }
                }
            }
        }
    }
}

@Composable
private fun AdaptiveSheetOptionRow(
    item: BayaanMenuItem,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val inkColor = when {
        !item.enabled -> colors.text(0.38f)
        item.destructive -> colors.error
        else -> colors.text
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(
                enabled = item.enabled,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 12.dp, vertical = 14.dp)
            .testTag("bayaan_sheet_option_${item.id}")
            .semantics {
                if (item.checked) selected = true
                if (!item.contentDescription.isNullOrBlank()) {
                    contentDescription = item.contentDescription
                }
            },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = item.title,
            style = type.style(15f, if (item.checked) FontWeight.SemiBold else FontWeight.Medium),
            color = inkColor,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (item.checked) {
            Text(
                text = "\u2713",
                style = type.style(16f, FontWeight.Bold),
                color = inkColor,
                modifier = Modifier.padding(start = 12.dp),
            )
        }
    }
}
