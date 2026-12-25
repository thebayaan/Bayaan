package com.bayaan.nativeapp.ui.player

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraintsScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/** The cards in a leading column beside the pane. */
@Composable
internal fun BoxWithConstraintsScope.PlayerTwoColumnLayout(
    dismissDrag: PlayerDismissDrag,
    isTablet: Boolean,
    headerCard: @Composable (Modifier) -> Unit,
    noticePill: @Composable (Modifier) -> Unit,
    controlsCardContent: @Composable () -> Unit,
    paneSwitcher: @Composable (Modifier) -> Unit,
    movablePane: @Composable (PaddingValues, Boolean) -> Unit,
) {
    val leadingWidth = (maxWidth * 0.4f).coerceIn(380.dp, 520.dp)
    val paneWidth = maxWidth - leadingWidth - 60.dp
    val paneMargin = ((paneWidth - ReadingColumnMaxWidth) / 2).coerceAtLeast(0.dp)
    Row(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(horizontal = 20.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        Column(
            modifier = Modifier
                .width(leadingWidth)
                .fillMaxHeight(),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            headerCard(Modifier)
            noticePill(Modifier.fillMaxWidth())
            Box(modifier = Modifier.playerDismissHandle(dismissDrag)) { controlsCardContent() }
        }
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight(),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            if (isTablet) paneSwitcher(Modifier.playerDismissHandle(dismissDrag))
            Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                movablePane(PaddingValues(horizontal = 12.dp + paneMargin, vertical = 12.dp), false)
            }
        }
    }
}

/** The pane edge to edge, with the cards floating over it. */
@Composable
internal fun BoxWithConstraintsScope.PlayerStackedLayout(
    isTablet: Boolean,
    movablePane: @Composable (PaddingValues, Boolean) -> Unit,
    topScrimTotalHeight: Dp,
    bottomSolidHeight: Dp,
    allowImmersive: Boolean,
    effectiveImmersive: Boolean,
    bottomFadeHeight: Dp,
    bottomScrimTotalHeight: Dp,
    headerCard: @Composable (Modifier) -> Unit,
    paneSwitcher: @Composable (Modifier) -> Unit,
    dismissDrag: PlayerDismissDrag,
    noticePill: @Composable (Modifier) -> Unit,
    density: Density,
    controlsCardHeightState: MutableState<Dp>,
    controlsCardContent: @Composable () -> Unit,
) {
    val colors = Bayaan.colors
    var controlsCardHeightDp by controlsCardHeightState
    val cardMargin = if (isTablet) {
        ((maxWidth - ReadingColumnMaxWidth) / 2).coerceAtLeast(BayaanDimens.PlayerOverlayMargin)
    } else {
        BayaanDimens.PlayerOverlayMargin
    }
    val paneMargin = if (isTablet) ((maxWidth - ReadingColumnMaxWidth) / 2).coerceAtLeast(0.dp) else 0.dp
    val switcherSpace = if (isTablet) PaneSwitcherHeight + 10.dp else 0.dp

    // 1. Edge-to-edge pane under the cards
    movablePane(
        PaddingValues(
            top = topScrimTotalHeight + switcherSpace,
            bottom = bottomSolidHeight + 24.dp,
            start = 12.dp + paneMargin,
            end = 12.dp + paneMargin,
        ),
        allowImmersive,
    )

    // 1b. Top & bottom background fade scrims (`PlayerContent/index.tsx:218-228`, A4-V02):
    //     100% opaque across top/bottom gutters and ALL rounded overlay card corners, fading
    //     smoothly into transparent outside the cards so scrolled verses NEVER bleed sliced
    //     lines above Header or behind/below Controls card corners.
    AnimatedVisibility(
        visible = !effectiveImmersive,
        enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
        exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
        modifier = Modifier
            .align(Alignment.TopCenter)
            .fillMaxWidth(),
    ) {
        val topSolidStop = (
            (topScrimTotalHeight + switcherSpace - 20.dp).value /
                (topScrimTotalHeight + switcherSpace).value.coerceAtLeast(1f)
            ).coerceIn(0.45f, 0.90f)
        val topScrimBrush = remember(colors.background, topSolidStop) {
            Brush.verticalGradient(
                0.0f to colors.background,
                topSolidStop to colors.background,
                1.0f to colors.background.copy(alpha = 0f),
            )
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(topScrimTotalHeight + switcherSpace)
                .background(topScrimBrush),
        )
    }
    AnimatedVisibility(
        visible = !effectiveImmersive,
        enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
        exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
        modifier = Modifier
            .align(Alignment.BottomCenter)
            .fillMaxWidth(),
    ) {
        val bottomFadeStop = (
            bottomFadeHeight.value / bottomScrimTotalHeight.value.coerceAtLeast(1f)
            ).coerceIn(0.05f, 0.35f)
        val bottomScrimBrush = remember(colors.background, bottomFadeStop) {
            Brush.verticalGradient(
                0.0f to colors.background.copy(alpha = 0f),
                bottomFadeStop to colors.background,
                1.0f to colors.background,
            )
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(bottomScrimTotalHeight)
                .background(bottomScrimBrush),
        )
    }

    // 2. Top Floating Material 3 Header Card (`38dp` corners, `colors.card`, 300ms fade)
    AnimatedVisibility(
        visible = !effectiveImmersive,
        enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
        exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
        modifier = Modifier
            .align(Alignment.TopCenter)
            .statusBarsPadding()
            .padding(
                top = BayaanDimens.PlayerHeaderTopInset,
                start = cardMargin,
                end = cardMargin,
            ),
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            headerCard(Modifier)
            if (isTablet) paneSwitcher(Modifier.padding(top = 10.dp).playerDismissHandle(dismissDrag))
        }
    }

    // 3. Playback failure and rewayah notices (below the header)
    noticePill(
        Modifier
            .align(Alignment.TopCenter)
            .statusBarsPadding()
            .padding(
                top = BayaanDimens.PlayerHeaderTopInset + BayaanDimens.PlayerHeaderMinHeight +
                    switcherSpace + 10.dp,
                start = 16.dp,
                end = 16.dp,
            ),
    )

    // 4. Bottom Floating Material 3 Controls Card (`38dp` corners, `colors.card`, NO fake blur)
    AnimatedVisibility(
        visible = !effectiveImmersive,
        enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
        exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
        modifier = Modifier
            .align(Alignment.BottomCenter)
            .navigationBarsPadding()
            .padding(
                start = cardMargin,
                end = cardMargin,
                bottom = BayaanDimens.PlayerControlsBottom,
            ),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .playerDismissHandle(dismissDrag)
                .onSizeChanged { measured ->
                    if (measured.height > 0) {
                        controlsCardHeightDp = with(density) { measured.height.toDp() }
                    }
                },
        ) {
            controlsCardContent()
        }
    }
}
