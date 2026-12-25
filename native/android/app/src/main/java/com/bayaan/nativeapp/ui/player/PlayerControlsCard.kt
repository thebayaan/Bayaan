package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.ui.player.sheets.RepeatSeed
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerOptions
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens

/** The controls card: track info, scrubber, transport and control buttons. */
@Composable
internal fun PlayerControlsCard(
    state: PlayerUiState,
    positionMs: () -> Long,
    actions: PlayerActions,
    isLoved: Boolean,
    handleToggleLove: () -> Unit,
    canLove: Boolean,
    openReciter: (() -> Unit)?,
    numbering: NumberingSystem,
    ambientActive: Boolean,
    followAlongSupported: Boolean,
    prefs: UserPreferences,
    overlayState: MutableState<PlayerOverlayState>,
    pane: PlayerPane,
    language: LanguageCode,
    repeatStudioActive: Boolean,
    repository: BayaanRepository?,
    repeatSeedState: MutableState<RepeatSeed?>,
    handleFollowAlongPress: () -> Unit,
) {
    val colors = Bayaan.colors
    var overlay by overlayState
    var repeatSeed by repeatSeedState
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(BayaanDimens.PlayerOverlayRadius),
        color = colors.card,
        contentColor = colors.text,
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
        border = BorderStroke(Dp.Hairline, colors.text(0.10f)),
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(
                        start = BayaanDimens.PlayerControlsPaddingHorizontal,
                        end = BayaanDimens.PlayerControlsPaddingHorizontal,
                        top = BayaanDimens.PlayerControlsPaddingTop,
                    ),
            ) {
                PlayerTrackInfo(
                    state = state,
                    isLoved = isLoved,
                    onToggleLove = handleToggleLove.takeIf { canLove },
                    onReciterPress = openReciter,
                )
            }

            PlayerScrubber(
                positionMs = positionMs,
                durationMs = state.durationMs,
                onSeekTo = actions.onSeekTo,
                numbering = numbering,
            )

            Spacer(Modifier.height(16.dp))

            PlayerTransportControls(
                state = state,
                actions = actions,
                numbering = numbering,
                modifier = Modifier.padding(bottom = 16.dp),
            )

            PlayerControlButtonsRow(
                playbackRate = state.playbackRate,
                repeatMode = state.repeatMode,
                sleepTimerActive = state.sleepTimer.isActive,
                ambientActive = ambientActive,
                followAlongAvailable = followAlongSupported,
                followAlongActive = prefs.followAlongEnabled && overlay.followAlongLocked,
                showQueue = pane == PlayerPane.QUEUE,
                language = language,
                sleepTimerState = state.sleepTimer,
                repeatStudioActive = repeatStudioActive,
                onMushafLayoutPress = {
                    if (repository != null) {
                        overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.DISPLAY_OPTIONS))
                    }
                },
                onSpeedPress = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SPEED)) },
                onSelectPlaybackRate = actions.onSetPlaybackRate,
                onRepeatTap = actions.onCycleRepeatMode,
                onRepeatStudioPress = {
                    repeatSeed = null
                    overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
                },
                onSleepTimerPress = {
                    overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SLEEP_TIMER))
                },
                onSleepTimerChoice = { choice -> SleepTimerOptions.dispatch(actions, choice) },
                onAmbientPress = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.AMBIENT)) },
                onFollowAlongPress = handleFollowAlongPress,
                onQueuePress = { overlay = overlay.reduce(PlayerOverlayEvent.ToggleQueue) },
                modifier = Modifier.padding(horizontal = 6.dp),
            )
        }
    }
}
