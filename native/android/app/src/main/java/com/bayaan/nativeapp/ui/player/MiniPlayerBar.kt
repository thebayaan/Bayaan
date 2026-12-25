package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/**
 * Android Material 3 Floating Capsule Mini-Player (`components/player/v2/FloatingPlayer/index.tsx`
 * + `VISUAL_SPEC_M8_M9_ANDROID.json`):
 *
 * - **STRICTLY NO progress bar** (`VISUAL_SPEC_M2_M3_M4.json:1234`).
 * - Exact `50.dp` (`ms(50)`) full-capsule Material 3 [Surface] with `8.dp` shadow elevation,
 *   `0.dp` tonal elevation (no Material You wallpaper bleed), and `1.dp` `text @ 10%` hairline border.
 * - Squircle `36.dp` artwork (`8.dp` corner radius) + `Manrope` / `IBMPlexSansArabic` typography
 *   (`13.sp` SemiBold title, `11.sp` Medium subtitle).
 * - Individually TalkBack-focusable body (with Android Material ripple + swipe-up expand gesture)
 *   and single custom Play/Pause button matching `origin/develop`.
 */
@Composable
fun MiniPlayerBar(
    state: MiniPlayerState,
    actions: PlayerActions,
    modifier: Modifier = Modifier,
) {
    if (!state.isVisible) return
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val density = LocalDensity.current
    val swipeThresholdPx = with(density) { 24.dp.toPx() }
    var dragOffset by remember { mutableFloatStateOf(0f) }
    val latestActions by rememberUpdatedState(actions)
    val bodyInteraction = remember { MutableInteractionSource() }
    val rippleIndication = remember { ripple(bounded = true, color = Color.Black.copy(alpha = 0.10f)) }

    val title = state.title.ifBlank { state.subtitle }
    val subtitle = state.artist.ifBlank { state.subtitle.takeIf { it != title }.orEmpty() }
    val capsuleShape = RoundedCornerShape(BayaanDimens.PillCornerRadius)

    Surface(
        modifier = modifier
            .fillMaxWidth()
            // Taller at large font sizes, as in the React Native app.
            .heightIn(min = BayaanDimens.MiniPlayerHeight)
            .pointerInput(state.isVisible) {
                detectVerticalDragGestures(
                    onDragStart = { dragOffset = 0f },
                    onDragEnd = {
                        if (dragOffset <= -swipeThresholdPx) latestActions.onOpenFullPlayer()
                        dragOffset = 0f
                    },
                    onDragCancel = { dragOffset = 0f },
                    onVerticalDrag = { _, delta -> dragOffset += delta },
                )
            },
        shape = capsuleShape,
        color = colors.card,
        contentColor = colors.text,
        tonalElevation = 0.dp,
        shadowElevation = 8.dp,
        border = BorderStroke(width = 1.dp, color = colors.text(0.10f)),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // TalkBack: expand body is separate from play/pause button so both controls are focusable.
            // No oversized 24dp inner clip so the 36x36dp 8dp-rounded artwork retains symmetric corners (A4-V03).
            Row(
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = BayaanDimens.MiniPlayerAvatar)
                    .clip(RoundedCornerShape(8.dp))
                    .semantics {
                        contentDescription = if (subtitle.isNotBlank()) "$title, $subtitle" else title
                    }
                    .clickable(
                        interactionSource = bodyInteraction,
                        indication = rippleIndication,
                        role = Role.Button,
                        onClickLabel = strings.get("player:a11y.openPlayer", fallback = "Opens the full player"),
                        onClick = actions.onOpenFullPlayer,
                    ),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                PlayerReciterArtwork(
                    url = state.artworkUrl,
                    size = BayaanDimens.MiniPlayerAvatar,
                    shape = RoundedCornerShape(8.dp),
                    iconSize = 18.dp,
                    artist = state.artist,
                )
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                ) {
                    Text(
                        text = title,
                        style = type.style(13f, FontWeight.SemiBold).copy(
                            platformStyle = PlatformTextStyle(includeFontPadding = false),
                        ),
                        color = colors.text(0.85f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (subtitle.isNotBlank()) {
                        Text(
                            text = subtitle,
                            style = type.style(11f, FontWeight.Medium).copy(
                                platformStyle = PlatformTextStyle(includeFontPadding = false),
                            ),
                            color = colors.textSecondary(0.45f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }

            MiniPlayerPlayButton(
                isPlaying = state.isPlaying || (state.isBuffering && !state.isLoading),
                isLoading = state.isLoading,
                isWaiting = state.isLoading || state.isBuffering,
                playLabel = strings.actionPlay,
                pauseLabel = strings.actionPause,
                onClick = actions.onTogglePlayPause,
            )
        }
    }
}

@Composable
private fun MiniPlayerPlayButton(
    isPlaying: Boolean,
    isLoading: Boolean,
    /** No sound yet, or none for now. While a stream only stalls, a tap still pauses. */
    isWaiting: Boolean,
    playLabel: String,
    pauseLabel: String,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val interaction = remember { MutableInteractionSource() }
    val rippleIndication = remember { ripple(bounded = false, radius = 18.dp, color = Color.Black.copy(alpha = 0.12f)) }
    Box(
        modifier = Modifier
            .size(BayaanDimens.MiniPlayerPlayButton)
            .clip(CircleShape)
            .semantics {
                contentDescription = if (isPlaying) pauseLabel else playLabel
                if (isWaiting) progressBarRangeInfo = ProgressBarRangeInfo.Indeterminate
            }
            .clickable(
                interactionSource = interaction,
                indication = rippleIndication,
                enabled = !isLoading,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        if (isWaiting) {
            CircularProgressIndicator(
                modifier = Modifier.size(18.dp).clearAndSetSemantics {},
                strokeWidth = 2.dp,
                color = colors.text,
            )
        } else {
            BayaanIconImage(
                icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                contentDescription = null,
                tint = colors.text,
                modifier = Modifier.size(BayaanDimens.MiniPlayerPlayIcon),
            )
        }
    }
}
