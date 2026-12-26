package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets // @ai
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalMinimumInteractiveComponentSize // @ai
import androidx.compose.material3.ModalBottomSheet // @ai
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState // @ai
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider // @ai
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag // @ai
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.paneTitle // @ai
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp // @ai
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.core.ffi.FfiAvailableRewayatChip
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.rememberIsTabletSheet // @ai
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBars // @ai
import com.bayaan.nativeapp.ui.theme.windowDp

/** Filter state passed into [ReciterFilterModal] and mapped directly to Rust `FfiBrowseRecitersFilter`. */
@Immutable
data class ReciterAdvancedFilters(
    val styles: Set<String> = emptySet(),
    val rewayatKeys: Set<String> = emptySet(),
    val sortBy: FfiReciterBrowseSortMode = FfiReciterBrowseSortMode.ALPHABETICAL,
) {
    val activeCount: Int
        get() = styles.size + rewayatKeys.size + if (sortBy == FfiReciterBrowseSortMode.FAVORITES) 1 else 0
}

private data class StyleOption(val value: String, val labelKey: String)

/** `FilterModal.tsx`: the phone's panel is this share of the window's height. */
private const val PHONE_PANEL_HEIGHT = 0.82f // @ai

private val RECITATION_STYLE_OPTIONS = listOf(
    StyleOption("mojawwad", "common:styles.mojawwad"),
    StyleOption("molim", "common:styles.molim"),
    StyleOption("murattal", "common:styles.murattal"),
)

/**
 * Filter Modal matching `develop-ref/components/browse/FilterModal.tsx`:
 * - On a phone a panel 82% of the window high from its bottom, over a page that is not dimmed. On a tablet
 *   (the window's short side is 600dp or more), and where [isTablet] says the reciters' pane is that wide, a
 *   centered rounded dialog card.
 * - Recitation Styles + Rust `availableRewayatChips()` + pinned Reset / Apply footer.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ReciterFilterModal(
    isTablet: Boolean,
    initialFilters: ReciterAdvancedFilters,
    availableRewayat: List<FfiAvailableRewayatChip>,
    onApply: (ReciterAdvancedFilters) -> Unit,
    onDismiss: () -> Unit,
) {
    var draft by remember(initialFilters) { mutableStateOf(initialFilters) }
    // @ai-start
    // Beside the sidebar of a small tablet the pane is under 600; RN goes by the window's short side
    // (`useResponsive.ts`).
    val showsCard = isTablet || rememberIsTabletSheet()
    // @ai-end

    val panelContent: @Composable () -> Unit = {
        FilterModalInner(
            draft = draft,
            availableRewayat = availableRewayat,
            onToggleStyle = { style ->
                draft = draft.copy(
                    styles = if (style in draft.styles) draft.styles - style else draft.styles + style,
                )
            },
            onToggleRewayah = { key ->
                draft = draft.copy(
                    rewayatKeys = if (key in draft.rewayatKeys) {
                        draft.rewayatKeys - key
                    } else {
                        draft.rewayatKeys + key
                    },
                )
            },
            onReset = {
                draft = ReciterAdvancedFilters(sortBy = FfiReciterBrowseSortMode.ALPHABETICAL)
            },
            onApply = {
                onApply(draft)
                onDismiss()
            },
            onClose = onDismiss,
            isCard = showsCard, // @ai
        )
    }

    if (showsCard) { // @ai
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(
                shape = RoundedCornerShape(20.dp),
                color = Bayaan.colors.background,
                border = BorderStroke(1.dp, Bayaan.colors.hairline),
                modifier = Modifier
                    // `TabletDialog.tsx`: 560 by 640 of the window, or what it leaves.
                    .padding(24.dp)
                    .widthIn(max = windowDp(560f))
                    .fillMaxWidth()
                    .heightIn(max = windowDp(640f))
                    .fillMaxHeight()
                    .skipLayoutWithoutRoom(),
            ) {
                panelContent() // @ai
            }
        }
    } else {
        // @ai-start
        val colors = Bayaan.colors
        val title = bayaanString("home:filters.title")
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            modifier = Modifier
                .semantics { paneTitle = title }
                .testTag("reciters_filter_panel")
                .skipLayoutWithoutRoom(),
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            sheetMaxWidth = Dp.Unspecified,
            shape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp),
            containerColor = colors.background,
            contentColor = colors.text,
            tonalElevation = 0.dp,
            // RN does not dim the page. A tap above the panel still closes it.
            scrimColor = Color.Transparent,
            dragHandle = null,
            contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
        ) {
            DialogSystemBars(isDark = colors.isDark)
            Box(modifier = Modifier.fillMaxHeight(PHONE_PANEL_HEIGHT)) {
                panelContent()
            }
        }
        // @ai-end
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FilterModalInner(
    draft: ReciterAdvancedFilters,
    availableRewayat: List<FfiAvailableRewayatChip>,
    onToggleStyle: (String) -> Unit,
    onToggleRewayah: (String) -> Unit,
    onReset: () -> Unit,
    onApply: () -> Unit,
    onClose: () -> Unit,
    isCard: Boolean, // @ai
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val divider = colors.border.copy(alpha = 0.10f) // @ai

    Column(modifier = Modifier.fillMaxWidth()) {
        // @ai-start
        // Header: the close button's 48dp touch target makes it RN's 76dp high.
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 16.dp, end = 14.dp, top = 14.dp, bottom = 14.dp),
            // @ai-end
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = bayaanString("home:filters.title"),
                style = type.style(18f, FontWeight.SemiBold),
                color = colors.text,
            )
            IconButton(onClick = onClose) {
                Icon(
                    imageVector = A5FeatherIcons.Close,
                    contentDescription = bayaanString("common:actions.close"),
                    tint = colors.text,
                    modifier = Modifier.size(24.dp), // @ai
                )
            }
        }

        HorizontalDivider(color = divider) // @ai

        Column(
            modifier = Modifier
                .weight(1f) // @ai
                .verticalScroll(rememberScrollState())
                .padding(bottom = 16.dp), // @ai
        ) {
            // Section 1: Recitation Styles
            FilterSection(title = bayaanString("home:filters.recitationStyles")) { // @ai
                RECITATION_STYLE_OPTIONS.forEach { option ->
                    val selected = option.value in draft.styles
                    FilterOptionChip(
                        label = bayaanString(option.labelKey),
                        selected = selected,
                        onClick = { onToggleStyle(option.value) },
                    )
                }
            }

            // Section 2: Rewayat Types strictly from Rust availableRewayatChips()
            FilterSection(title = bayaanString("home:filters.rewayatTypes")) { // @ai
                availableRewayat.forEach { chip ->
                    val selected = chip.key in draft.rewayatKeys
                    val label = if (strings.isRtl) chip.labelAr else chip.labelEn
                    FilterOptionChip(
                        label = label,
                        selected = selected,
                        onClick = { onToggleRewayah(chip.key) },
                    )
                }
            }
        }

        HorizontalDivider(color = divider) // @ai

        // Pinned Reset / Apply Footer
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                // @ai-start
                // RN's 16 around the buttons, and 30 more below them on a phone, 20 on an iPad.
                .padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = if (isCard) 36.dp else 46.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            // @ai-end
        ) {
            Surface(
                onClick = onReset,
                shape = RoundedCornerShape(12.dp),
                color = Color.Transparent,
                border = BorderStroke(1.dp, colors.border.copy(alpha = 0.2f)), // @ai
                modifier = Modifier.weight(1f),
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 13.dp), // @ai
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = bayaanString("common:actions.reset"),
                        style = type.style(16f, FontWeight.Medium), // @ai
                        color = colors.text,
                    )
                }
            }
            Surface(
                onClick = onApply,
                shape = RoundedCornerShape(12.dp),
                color = colors.text(0.9f), // @ai
                modifier = Modifier.weight(2f),
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 13.dp), // @ai
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = bayaanString("common:actions.apply"),
                        style = type.style(16f, FontWeight.SemiBold), // @ai
                        color = colors.background,
                    )
                }
            }
        }
    }
}

// @ai-start
/** A heading over its chips, which wrap. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun FilterSection(title: String, chips: @Composable () -> Unit) {
    Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
        Text(
            text = title,
            style = Bayaan.type.style(16f, FontWeight.Medium),
            color = Bayaan.colors.text,
            modifier = Modifier.padding(bottom = 12.dp),
        )
        // RN's chips stand 8 apart. Without the layout minimum they can; a touch still has 48dp around each.
        CompositionLocalProvider(LocalMinimumInteractiveComponentSize provides Dp.Unspecified) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                chips()
            }
        }
    }
}
// @ai-end

@Composable
private fun FilterOptionChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Surface(
        checked = selected,
        onCheckedChange = { onClick() },
        modifier = Modifier.semantics { role = Role.Checkbox },
        shape = RoundedCornerShape(16.dp),
        // @ai-start
        color = if (selected) colors.text(0.10f) else colors.card.copy(alpha = 0.5f),
        border = BorderStroke(
            width = 1.dp,
            color = if (selected) colors.text(0.20f) else colors.border.copy(alpha = 0.10f),
        ),
    ) {
        Text(
            text = label,
            style = type.style(14f, if (selected) FontWeight.Medium else FontWeight.Normal),
            color = if (selected) colors.text else colors.textSecondary,
            // RN's 12 and 8 inside its border of 1.
            modifier = Modifier.padding(horizontal = 13.dp, vertical = 9.dp),
        )
        // @ai-end
    }
}
