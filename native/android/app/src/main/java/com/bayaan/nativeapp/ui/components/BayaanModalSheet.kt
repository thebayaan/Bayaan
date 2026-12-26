package com.bayaan.nativeapp.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.SheetState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/** Sheet drag handle: `40.dp x 2.5.dp`, `text @ 30%`. */
@Composable
fun SheetDragHandle(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .padding(vertical = 10.dp)
            .size(width = BayaanDimens.SheetHandleWidth, height = BayaanDimens.SheetHandleHeight)
            .clip(RoundedCornerShape(50))
            .background(Bayaan.colors.text(0.30f)),
    )
}

/**
 * Keeps the top of a tall sheet below the status bar, whose clock would cover the sheet's buttons and take
 * their taps. A sheet gets that tall when the keyboard is open. For the content, not the sheet itself:
 * Material places a sheet by the height that it may have. [dimmed] more stays free above the sheet, where a
 * tap closes it.
 */
@Composable
internal fun Modifier.clearOfStatusBar(
    statusBar: WindowInsets = WindowInsets.statusBars,
    dimmed: Dp = 0.dp,
): Modifier =
    layout { content, constraints ->
        val limit = if (constraints.hasBoundedHeight) {
            (constraints.maxHeight - statusBar.getTop(this) - dimmed.roundToPx()).coerceAtLeast(constraints.minHeight)
        } else {
            constraints.maxHeight
        }
        val placed = content.measure(constraints.copy(maxHeight = limit))
        layout(placed.width, placed.height) { placed.place(0, 0) }
    }

/**
 * Production adaptive modal sheet wrapper delegating to [AdaptiveActionSheet]:
 * - **Phones (`min(w, h) < 600dp`):** Material 3 `ModalBottomSheet` (`theme.background`, `20.dp`
 *   top corners, `SheetDragHandle`, `navigationBarsPadding()`, `20.dp` horizontal padding).
 * - **Tablets & Unfolded Foldables (`min(w, h) >= 600dp`):** Centered elevated card capped at
 *   `560.dp x 760.dp` (or compact `340.dp` card when [tabletPresentation] is
 *   [TabletSheetPresentation.MENU]).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BayaanModalSheet(
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    sheetState: SheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    title: String? = null,
    tabletPresentation: TabletSheetPresentation = TabletSheetPresentation.CARD,
    content: @Composable ColumnScope.() -> Unit,
) {
    AdaptiveActionSheet(
        onDismiss = onDismiss,
        modifier = modifier,
        title = title,
        tabletPresentation = tabletPresentation,
        sheetState = sheetState,
        content = content,
    )
}

/** Row of equal-width pill chips (`text @ 8%` fill, active = `text` fill) used by the sheets. */
@Composable
fun SheetChipRow(
    modifier: Modifier = Modifier,
    content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit,
) {
    Row(
        modifier = modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )
}
