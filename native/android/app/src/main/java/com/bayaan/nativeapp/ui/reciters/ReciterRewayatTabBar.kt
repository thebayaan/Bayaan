package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.withRnHeight
import kotlin.math.roundToInt

/**
 * Horizontal Rewayat tab bar strictly matching `develop-ref/components/reciter-profile/components/RewayatTabBar.tsx`:
 * - Forced LTR layout direction (`forceLTR`) so tab order and swipe physics stay deterministic.
 * - Tab 0 = `player:reciterProfile.myUploads`, Tabs `1..N` = localized `"<Rewayah> · <Style>"`
 *   labels from Rust-sorted Rewayat streams (`B-01`, `A5B-V04`).
 * - NO bottom hairline divider; `13sp` typography, `12dp` tab horizontal padding, `4dp` gap,
 *   and active indicator width dynamically sized to `80%` of each tab's measured width.
 */
@Composable
fun RewayatTabBar(
    rewayat: List<FfiCatalogRewayahStream>,
    selectedTabIndex: Int,
    onSelectTab: (Int) -> Unit,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val strings = LocalBayaanStrings.current
    val scrollState = rememberScrollState()
    val myUploadsLabel = bayaanString("player:reciterProfile.myUploads")

    // Left edge and width of each tab inside the padded row, in pixels.
    val tabBounds = remember { mutableStateMapOf<Int, Pair<Int, Int>>() }
    var hasCentered by remember { mutableStateOf(false) }
    val selectedBounds = tabBounds[selectedTabIndex]
    val paddingPx = with(LocalDensity.current) { horizontalPadding.roundToPx() }
    fun measured(index: Int) = Modifier.onPlaced { coordinates ->
        val bounds = coordinates.positionInParent().x.roundToInt() to coordinates.size.width
        if (tabBounds[index] != bounds) tabBounds[index] = bounds
    }

    // The selected tab is brought to the middle (`RewayatTabBar.tsx` "Auto-center active tab").
    LaunchedEffect(selectedTabIndex, selectedBounds, scrollState.viewportSize) {
        val (left, width) = selectedBounds ?: return@LaunchedEffect
        val viewport = scrollState.viewportSize
        if (viewport <= 0) return@LaunchedEffect
        val target = (paddingPx + left + width / 2 - viewport / 2).coerceIn(0, scrollState.maxValue)
        if (hasCentered) {
            scrollState.animateScrollTo(target)
        } else {
            hasCentered = true
            scrollState.scrollTo(target)
        }
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row(
            modifier = modifier
                .fillMaxWidth()
                .horizontalScroll(scrollState)
                .padding(horizontal = horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.Bottom,
        ) {
            // Tab 0: My Uploads
            RewayatTabItem(
                label = myUploadsLabel,
                selected = selectedTabIndex == 0,
                onClick = { onSelectTab(0) },
                modifier = measured(0),
            )
            // Tabs 1..N: Rewayat streams from Rust sortReciterRewayatForProfile
            rewayat.forEachIndexed { idx, stream ->
                val tabIndex = idx + 1
                val label = remember(stream.id, stream.rawName, stream.style, resolvedEngine, strings) {
                    localizedRewayahTabLabel(stream, resolvedEngine, strings)
                }
                RewayatTabItem(
                    label = label,
                    selected = selectedTabIndex == tabIndex,
                    onClick = { onSelectTab(tabIndex) },
                    modifier = measured(tabIndex),
                )
            }
        }
    }
}

@Composable
private fun RewayatTabItem(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val indicatorColor = colors.text

    // A5B-R2-V01: Draw the 80%-width underline in drawBehind so tab layout width stays strictly
    // `textWidth + 24dp` with zero measurement/recomposition feedback loop (RewayatTabBar.tsx:78-80,214-245).
    Box(
        modifier = modifier
            .selectable(selected = selected, role = Role.Tab, onClick = onClick)
            .drawBehind {
                if (selected) {
                    val indicatorWidth = size.width * 0.8f
                    val indicatorHeight = 2.5.dp.toPx()
                    val bottomInset = 2.dp.toPx()
                    val cornerRadius = 2.dp.toPx()
                    drawRoundRect(
                        color = indicatorColor,
                        topLeft = Offset(
                            x = (size.width - indicatorWidth) / 2f,
                            y = size.height - bottomInset - indicatorHeight,
                        ),
                        size = Size(indicatorWidth, indicatorHeight),
                        cornerRadius = CornerRadius(cornerRadius, cornerRadius),
                    )
                }
            }
            .padding(horizontal = 12.dp)
            .padding(top = 10.dp, bottom = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        // The bold label gives the tab its width, so that the others do not move when one is chosen.
        Text(
            text = label,
            style = type.style(13f, FontWeight.Bold).withRnHeight(),
            maxLines = 1,
            modifier = Modifier.alpha(0f).clearAndSetSemantics {},
        )
        Text(
            text = label,
            style = type.style(13f, if (selected) FontWeight.Bold else FontWeight.Medium).withRnHeight(),
            color = if (selected) colors.text else colors.textSecondary,
            maxLines = 1,
        )
    }
}
