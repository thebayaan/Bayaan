package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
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
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.core.ffi.FfiAvailableRewayatChip
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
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

private val RECITATION_STYLE_OPTIONS = listOf(
    StyleOption("mojawwad", "common:styles.mojawwad"),
    StyleOption("molim", "common:styles.molim"),
    StyleOption("murattal", "common:styles.murattal"),
)

/**
 * Filter Modal matching `develop-ref/components/browse/FilterModal.tsx`:
 * - Bottom sheet on phone; centered rounded dialog card on tablets (`width >= 600dp`).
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
            fillsHeight = isTablet,
        )
    }

    if (isTablet) {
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
                Box(modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                    panelContent()
                }
            }
        }
    } else {
        BayaanModalSheet(onDismiss = onDismiss) {
            Box(modifier = Modifier.heightIn(max = 560.dp)) {
                panelContent()
            }
        }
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
    /** In a card of a fixed height the buttons stay at its bottom. */
    fillsHeight: Boolean,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current

    Column(modifier = Modifier.fillMaxWidth()) {
        // Header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp, vertical = 6.dp),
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
                    modifier = Modifier.size(20.dp),
                )
            }
        }

        HorizontalDivider(color = colors.hairline)

        Column(
            modifier = Modifier
                .weight(1f, fill = fillsHeight)
                .verticalScroll(rememberScrollState())
                .padding(vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            // Section 1: Recitation Styles
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = bayaanString("home:filters.recitationStyles"),
                    style = type.style(15.5f, FontWeight.Medium),
                    color = colors.text,
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    RECITATION_STYLE_OPTIONS.forEach { option ->
                        val selected = option.value in draft.styles
                        FilterOptionChip(
                            label = bayaanString(option.labelKey),
                            selected = selected,
                            onClick = { onToggleStyle(option.value) },
                        )
                    }
                }
            }

            // Section 2: Rewayat Types strictly from Rust availableRewayatChips()
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = bayaanString("home:filters.rewayatTypes"),
                    style = type.style(15.5f, FontWeight.Medium),
                    color = colors.text,
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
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
        }

        HorizontalDivider(color = colors.hairline)

        // Pinned Reset / Apply Footer
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(top = 14.dp, bottom = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Surface(
                onClick = onReset,
                shape = RoundedCornerShape(12.dp),
                color = Color.Transparent,
                border = BorderStroke(1.dp, colors.border.copy(alpha = 0.25f)),
                modifier = Modifier.weight(1f),
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = bayaanString("common:actions.reset"),
                        style = type.style(15f, FontWeight.Medium),
                        color = colors.text,
                    )
                }
            }
            Surface(
                onClick = onApply,
                shape = RoundedCornerShape(12.dp),
                color = colors.text(0.92f),
                modifier = Modifier.weight(2f),
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = bayaanString("common:actions.apply"),
                        style = type.style(15f, FontWeight.SemiBold),
                        color = colors.background,
                    )
                }
            }
        }
    }
}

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
        color = if (selected) colors.text(0.10f) else colors.text(0.04f),
        border = BorderStroke(
            width = 1.dp,
            color = if (selected) colors.text(0.20f) else colors.text(0.06f),
        ),
    ) {
        Text(
            text = label,
            style = type.style(13.5f, if (selected) FontWeight.SemiBold else FontWeight.Normal),
            color = if (selected) colors.text else colors.textSecondary,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
        )
    }
}
