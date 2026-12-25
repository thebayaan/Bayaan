package com.bayaan.nativeapp.ui.components

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.SheetState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.theme.DialogSystemBarsAsBelow
import com.bayaan.nativeapp.ui.theme.windowDp

/**
 * Tablet sheet presentation mode matching `develop-ref/components/sheets/AdaptiveActionSheet.tsx`:
 * - [CARD]: Centered elevated card capped at `560.dp x 760.dp` (default for form/action sheets,
 *   Ambient Sounds, and Reading Settings `Aa` since `useNativePopover = false` on Android).
 * - [MENU]: Compact `340.dp`-wide menu card with light scrim (`0.12f`) for short action lists
 *   (including Android tablet row/card long-press options menus).
 *
 * Phones (`min(widthDp, heightDp) < 600dp`) always present as a Material 3 [ModalBottomSheet].
 */
enum class TabletSheetPresentation {
    CARD,
    MENU,
}

/** Anchor touch point in window dp for tablet menu positioning (`AdaptiveActionSheet.tsx:placeMenu`). */
data class MenuAnchorPoint(
    val xDp: Float,
    val yDp: Float,
)

/** Where the window was touched last, as RN's `touch`: a menu opened by a long press belongs at the finger. */
object LastTouch {
    var point: MenuAnchorPoint? = null
        internal set
}

/** Keeps [LastTouch] up to date; for the root of the window. It takes no touch away from what is under it. */
fun Modifier.recordsLastTouch(): Modifier = pointerInput(Unit) {
    awaitPointerEventScope {
        while (true) {
            val down = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull { it.changedToDownIgnoreConsumed() }
            if (down != null) LastTouch.point = MenuAnchorPoint(down.position.x.toDp().value, down.position.y.toDp().value)
        }
    }
}

/** Measured menu or container area in dp (`AdaptiveActionSheet.tsx:placeMenu`). */
data class MenuSizeDp(
    val widthDp: Float,
    val heightDp: Float,
)

/**
 * Pure geometry constants and positioning helpers matching
 * `develop-ref/components/sheets/AdaptiveActionSheet.tsx` & `ANDROID_SPEC.md` §§3.1–3.2. The sizes are dp of the
 * window, as RN does not scale them.
 */
object AdaptiveSheetMetrics {
    /** Widest a centered sheet card gets on tablets & unfolded foldables (`SHEET_MAX_WIDTH`). */
    val SheetMaxWidth: Dp = 560.dp

    /** Tallest a tablet sheet card gets; taller content scrolls inside (`SHEET_MAX_HEIGHT`). */
    val SheetMaxHeight: Dp = 760.dp

    /** Compact menu-card width on tablets (`MENU_WIDTH`). */
    val MenuWidth: Dp = 340.dp

    /** Minimum inset from window edges (`EDGE_MARGIN`). */
    val EdgeMargin: Dp = 24.dp

    /** Clearance between tap point and opened menu card (`ANCHOR_CLEARANCE`). */
    val AnchorClearance: Dp = 24.dp

    /** Corner radius for phone top corners and all four tablet card corners (`DEFAULT_RADIUS`). */
    val CornerRadius: Dp = 20.dp

    /** Scrim alpha for centered cards and phone modal bottom sheets. */
    const val CardScrimAlpha: Float = 0.30f

    /** Lighter scrim alpha for tablet compact menu cards (`MENU_OVERLAY_OPACITY`). */
    const val MenuScrimAlpha: Float = 0.12f

    /** Returns `true` when the active window is a tablet or unfolded foldable (`sw >= 600dp`). */
    fun isTabletWindow(widthDp: Int, heightDp: Int): Boolean =
        TabletLayout.usesSidebar(widthDp, heightDp)

    /** Effective sheet width in dp for [windowWidthDp] (`AdaptiveActionSheet.tsx:getSheetWidth`). */
    fun sheetWidthDp(windowWidthDp: Int, isTablet: Boolean): Int =
        if (isTablet) minOf(windowWidthDp, SheetMaxWidth.value.toInt()) else windowWidthDp

    /**
     * Exact port of `AdaptiveActionSheet.tsx:placeMenu`:
     * - Outer-third horizontal taps align away from the nearest edge; middle-third taps center under
     *   the tap so wide rows do not spill over a sidebar.
     * - Opens below the tap when it fits with `24dp` clearance and `24dp` margin; otherwise above.
     * - Clamps tightly within `[EdgeMargin, area - menu - EdgeMargin]` on both axes.
     */
    fun placeTabletMenu(
        anchor: MenuAnchorPoint,
        menu: MenuSizeDp,
        area: MenuSizeDp,
    ): MenuAnchorPoint {
        val margin = EdgeMargin.value
        val clearance = AnchorClearance.value
        val third = area.widthDp / 3f
        val rawX = when {
            anchor.xDp < third -> anchor.xDp
            anchor.xDp > 2f * third -> anchor.xDp - menu.widthDp
            else -> anchor.xDp - menu.widthDp / 2f
        }
        val fitsBelow = anchor.yDp + clearance + menu.heightDp <= area.heightDp - margin
        val rawY = if (fitsBelow) {
            anchor.yDp + clearance
        } else {
            anchor.yDp - clearance - menu.heightDp
        }
        val maxX = (area.widthDp - menu.widthDp - margin).coerceAtLeast(margin)
        val maxY = (area.heightDp - menu.heightDp - margin).coerceAtLeast(margin)
        return MenuAnchorPoint(
            xDp = rawX.coerceIn(margin, maxX),
            yDp = rawY.coerceIn(margin, maxY),
        )
    }
}

/**
 * Adaptive Material 3 sheet container achieving exact `origin/develop` Android parity
 * (`ANDROID_SPEC.md` §§3.1–3.2, `AdaptiveActionSheet.tsx`):
 *
 * - **Phones (`min(w, h) < 600dp`):** Solid monochrome Material 3 [ModalBottomSheet] (NO iOS Liquid
 *   Glass blur), `20.dp` top corners, `SheetDragHandle`, `navigationBarsPadding()`, and Level-2
 *   system Back dismissal.
 * - **Tablets & Unfolded Foldables (`min(w, h) >= 600dp`):** Centered elevated card capped at
 *   `560.dp x 760.dp` (or `340.dp` compact card for [TabletSheetPresentation.MENU]) with
 *   `RoundedCornerShape(20.dp)`, hairline `text @ 10%` border, `tonalElevation = 0.dp` (never
 *   tinted by Material You dynamic wallpaper colors), TalkBack `paneTitle`, and Level-2 Back
 *   dismissal.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AdaptiveActionSheet(
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    title: String? = null,
    tabletPresentation: TabletSheetPresentation = TabletSheetPresentation.CARD,
    dismissible: Boolean = true,
    scrimAlpha: Float? = null,
    sheetState: SheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    paneLabel: String? = title,
    isTabletOverride: Boolean? = null,
    menuAnchor: MenuAnchorPoint? = null,
    /** Handles system Back instead of [onDismiss], for sheets with sub-screens. */
    onBack: (() -> Unit)? = null,
    contentHorizontalPadding: Dp = 20.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    val configuration = LocalConfiguration.current
    val strings = LocalBayaanStrings.current
    val isTablet = isTabletOverride ?: AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val colors = Bayaan.colors
    val effectiveScrimAlpha = scrimAlpha ?: when {
        isTablet && tabletPresentation == TabletSheetPresentation.MENU -> AdaptiveSheetMetrics.MenuScrimAlpha
        else -> AdaptiveSheetMetrics.CardScrimAlpha
    }
    val resolvedPaneTitle = paneLabel
        ?: title
        ?: strings.get("player:a11y.moreOptions", fallback = "More options")

    if (isTablet) {
        Dialog(
            onDismissRequest = { if (dismissible) onDismiss() },
            properties = DialogProperties(
                usePlatformDefaultWidth = false,
                decorFitsSystemWindows = false,
                dismissOnBackPress = dismissible && onBack == null,
                dismissOnClickOutside = dismissible,
            ),
        ) {
            DialogSystemBarsAsBelow()
            val dialogView = LocalView.current
            SideEffect {
                (dialogView.parent as? DialogWindowProvider)?.window?.setDimAmount(0f)
            }
            BackHandler(enabled = dismissible || onBack != null) {
                (onBack ?: onDismiss)()
            }
            val cardWidthModifier = when (tabletPresentation) {
                TabletSheetPresentation.CARD -> Modifier
                    .widthIn(max = windowDp(AdaptiveSheetMetrics.SheetMaxWidth.value))
                    .fillMaxWidth()
                TabletSheetPresentation.MENU -> Modifier
                    .width(windowDp(AdaptiveSheetMetrics.MenuWidth.value))
            }
            val cardBottomPadding = when (tabletPresentation) {
                TabletSheetPresentation.CARD -> 16.dp
                TabletSheetPresentation.MENU -> 8.dp
            }
            val resolvedMenuAnchor = if (tabletPresentation == TabletSheetPresentation.MENU) {
                remember(menuAnchor) { menuAnchor ?: LastTouch.point }
            } else {
                null
            }
            val density = LocalDensity.current
            var measuredMenuPx by remember(resolvedMenuAnchor) { mutableStateOf(IntSize.Zero) }

            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxSize()
                    .semantics { paneTitle = resolvedPaneTitle },
            ) {
                // Scrim layer explicitly honors `effectiveScrimAlpha` (`0.30f` CARD, `0.12f` MENU).
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(Color.Black.copy(alpha = effectiveScrimAlpha))
                        .testTag("adaptive_sheet_tablet_scrim")
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            enabled = dismissible,
                            onClick = onDismiss,
                        ),
                )

                val placementModifier = if (resolvedMenuAnchor != null) {
                    val menuW = if (measuredMenuPx.width > 0) {
                        with(density) { measuredMenuPx.width.toDp().value }
                    } else {
                        windowDp(AdaptiveSheetMetrics.MenuWidth.value).value
                    }
                    val menuH = if (measuredMenuPx.height > 0) {
                        with(density) { measuredMenuPx.height.toDp().value }
                    } else {
                        220f
                    }
                    val placed = AdaptiveSheetMetrics.placeTabletMenu(
                        anchor = resolvedMenuAnchor,
                        menu = MenuSizeDp(widthDp = menuW, heightDp = menuH),
                        area = MenuSizeDp(widthDp = maxWidth.value, heightDp = maxHeight.value),
                    )
                    // The tap and the placement count from the left edge in every language.
                    Modifier.absoluteOffset(x = placed.xDp.dp, y = placed.yDp.dp)
                } else {
                    Modifier.padding(AdaptiveSheetMetrics.EdgeMargin)
                }

                // A centered card keeps clear of the system bars and the keyboard. This box takes no
                // touches, so taps beside the card still reach the scrim.
                val insets = if (tabletPresentation == TabletSheetPresentation.CARD) {
                    Modifier.safeDrawingPadding()
                } else {
                    Modifier
                }
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .then(insets),
                    contentAlignment = if (resolvedMenuAnchor != null) AbsoluteAlignment.TopLeft else Alignment.Center,
                ) {
                    Surface(
                        modifier = placementModifier
                            .then(modifier)
                            .then(cardWidthModifier)
                            .heightIn(max = windowDp(AdaptiveSheetMetrics.SheetMaxHeight.value))
                            .onSizeChanged { measuredMenuPx = it }
                            .testTag(
                                if (tabletPresentation == TabletSheetPresentation.MENU) {
                                    "adaptive_sheet_tablet_menu"
                                } else {
                                    "adaptive_sheet_tablet_card"
                                },
                            )
                            .skipLayoutWithoutRoom(),
                        shape = RoundedCornerShape(AdaptiveSheetMetrics.CornerRadius),
                        color = colors.background,
                        contentColor = colors.text,
                        border = BorderStroke(1.dp, colors.text(0.10f)),
                        tonalElevation = 0.dp,
                        shadowElevation = 16.dp,
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = contentHorizontalPadding)
                                .padding(top = 16.dp, bottom = cardBottomPadding),
                        ) {
                            if (!title.isNullOrBlank()) {
                                Text(
                                    text = title,
                                    style = Bayaan.type.style(18f, FontWeight.Bold),
                                    color = colors.text,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(bottom = 12.dp),
                                )
                            }
                            content()
                        }
                    }
                }
            }
        }
    } else {
        ModalBottomSheet(
            onDismissRequest = { if (dismissible) onDismiss() },
            sheetState = sheetState,
            modifier = modifier
                .semantics { paneTitle = resolvedPaneTitle }
                .testTag("adaptive_sheet_phone_modal")
                .skipLayoutWithoutRoom(),
            containerColor = colors.background,
            contentColor = colors.text,
            shape = RoundedCornerShape(
                topStart = BayaanDimens.SheetCornerRadius,
                topEnd = BayaanDimens.SheetCornerRadius,
            ),
            scrimColor = Color.Black.copy(alpha = effectiveScrimAlpha),
            tonalElevation = 0.dp,
            dragHandle = { SheetDragHandle() },
            contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
            properties = ModalBottomSheetProperties(shouldDismissOnBackPress = dismissible && onBack == null),
        ) {
            DialogSystemBars(isDark = colors.isDark)
            BackHandler(enabled = dismissible || onBack != null) {
                (onBack ?: onDismiss)()
            }
            Column(
                modifier = Modifier
                    .clearOfStatusBar()
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(horizontal = contentHorizontalPadding)
                    .padding(bottom = 16.dp),
            ) {
                if (!title.isNullOrBlank()) {
                    Text(
                        text = title,
                        style = Bayaan.type.style(18f, FontWeight.Bold),
                        color = colors.text,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(bottom = 14.dp),
                    )
                }
                content()
            }
        }
    }
}
