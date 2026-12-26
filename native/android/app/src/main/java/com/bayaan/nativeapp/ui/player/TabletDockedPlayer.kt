package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/**
 * Android Tablet Sidebar Docked Player (`components/tablet/TabletDockedPlayer.tsx` +
 * `VISUAL_SPEC_M2_M3_M4.json:1262-1280`):
 *
 * - **STRICTLY NO progress bar**.
 * - Material 3 [Surface] (`14.dp` radius, `text @ 4%` fill, hairline `text @ 8%` border).
 * - Squircle `40.dp` artwork (`8.dp` radius) in both compact rail (`56.dp` width) and expanded
 *   sidebar layouts.
 * - `Manrope` / `IBMPlexSansArabic` typography (`13.sp` SemiBold / `11.sp` Medium) + single custom
 *   Play/Pause button matching `origin/develop` (`TabletDockedPlayer.tsx`).
 */
@Composable
fun TabletDockedPlayer(
    state: MiniPlayerState,
    actions: PlayerActions,
    labelled: Boolean,
    modifier: Modifier = Modifier,
) {
    if (!state.isVisible) return
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val dockShape = RoundedCornerShape(14.dp)
    val title = state.title.ifBlank { state.subtitle }
    val subtitle = state.artist.ifBlank { state.subtitle.takeIf { it != title }.orEmpty() }
    val openPlayerLabel = strings.get("player:a11y.openPlayer", fallback = "Opens the full player")
    val rippleIndication = remember { ripple(bounded = true, color = Color.Black.copy(alpha = 0.10f)) }

    if (labelled) {
        Surface(
            modifier = modifier.fillMaxWidth(),
            shape = dockShape,
            color = colors.text(0.04f),
            contentColor = colors.text,
            tonalElevation = 0.dp,
            shadowElevation = 0.dp,
            border = BorderStroke(BayaanDimens.HairlineThickness, colors.text(0.08f)),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(8.dp))
                        .semantics {
                            contentDescription = if (subtitle.isNotBlank()) "$title, $subtitle" else title
                        }
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = rippleIndication,
                            role = Role.Button,
                            onClickLabel = openPlayerLabel,
                            onClick = actions.onOpenFullPlayer,
                        ),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    PlayerReciterArtwork(
                        url = state.artworkUrl,
                        size = 40.dp,
                        shape = RoundedCornerShape(8.dp),
                        iconSize = 20.dp,
                        artist = state.artist,
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = title,
                            style = type.style(13f, FontWeight.SemiBold),
                            color = colors.text(0.95f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (subtitle.isNotBlank()) {
                            Text(
                                text = subtitle,
                                style = type.style(11f, FontWeight.Medium),
                                color = colors.textSecondary(0.55f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }

                DockedPlayButton(
                    state = state,
                    buttonSize = 32.dp,
                    iconSize = 20.dp,
                    playLabel = strings.actionPlay,
                    pauseLabel = strings.actionPause,
                    onClick = actions.onTogglePlayPause,
                )
            }
        }
    } else {
        Surface(
            modifier = modifier.width(56.dp),
            shape = dockShape,
            color = colors.text(0.04f),
            contentColor = colors.text,
            tonalElevation = 0.dp,
            shadowElevation = 0.dp,
            border = BorderStroke(BayaanDimens.HairlineThickness, colors.text(0.08f)),
        ) {
            Column(
                modifier = Modifier.padding(6.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .semantics {
                            contentDescription = if (subtitle.isNotBlank()) "$title, $subtitle" else title
                        }
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = rippleIndication,
                            role = Role.Button,
                            onClickLabel = openPlayerLabel,
                            onClick = actions.onOpenFullPlayer,
                        ),
                ) {
                    PlayerReciterArtwork(
                        url = state.artworkUrl,
                        size = 40.dp,
                        shape = RoundedCornerShape(8.dp),
                        iconSize = 20.dp,
                        artist = state.artist,
                    )
                }
                DockedPlayButton(
                    state = state,
                    buttonSize = 28.dp,
                    iconSize = 16.dp,
                    playLabel = strings.actionPlay,
                    pauseLabel = strings.actionPause,
                    onClick = actions.onTogglePlayPause,
                )
            }
        }
    }
}

@Composable
private fun DockedPlayButton(
    state: MiniPlayerState,
    buttonSize: Dp,
    iconSize: Dp,
    playLabel: String,
    pauseLabel: String,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val showSpinner = state.isLoading || state.isBuffering
    val showPause = state.isPlaying || (state.isBuffering && !state.isLoading)
    val rippleIndication = remember { ripple(bounded = false, radius = buttonSize / 2, color = Color.Black.copy(alpha = 0.12f)) }
    Box(
        modifier = Modifier
            .size(buttonSize)
            .clip(CircleShape)
            .semantics {
                contentDescription = if (showPause) pauseLabel else playLabel
                if (showSpinner) progressBarRangeInfo = ProgressBarRangeInfo.Indeterminate
            }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rippleIndication,
                // A stalled stream shows the spinner too, but a tap still pauses it.
                enabled = !state.isLoading,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        if (showSpinner) {
            CircularProgressIndicator(
                modifier = Modifier.size(iconSize).clearAndSetSemantics {},
                strokeWidth = 2.dp,
                color = colors.text,
            )
        } else {
            BayaanIconImage(
                icon = if (showPause) BayaanIcon.Pause else BayaanIcon.Play,
                contentDescription = null,
                tint = colors.text,
                modifier = Modifier.size(iconSize),
            )
        }
    }
}
