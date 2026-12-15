package com.bayaan.nativeapp.ui.player

import android.os.SystemClock
import android.widget.Toast
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.delay

/** Prevents toast/snackbar spam during rapid playback retry bursts (`PlaybackFailureNotice.tsx`). */
private const val NOTICE_BURST_THROTTLE_MS = 4_000L
private const val NOTICE_AUTO_DISMISS_INFO_MS = 4_000L
private const val NOTICE_AUTO_DISMISS_ERROR_MS = 6_000L

@Immutable
private data class NoticePresentation(
    val id: String,
    val title: String,
    val message: String?,
    val preset: FfiAudioNoticePreset,
    val isFailure: Boolean,
)

/**
 * Android native toast + Material 3 snackbar/toast pill matching
 * `develop-ref/components/PlaybackFailureNotice.tsx`:
 *
 * - Observes Rust-emitted [PlayerUiState.playbackFailureNotice], [PlayerUiState.activeNotice],
 *   and fallback [PlayerUiState.errorMessage].
 * - Enforces a `4000ms` burst throttle on repeated playback failures (matching production
 *   `BURST_THROTTLE_MS`).
 * - Fires a lightweight Android system `Toast` for failure events when mounted AND renders a
 *   clean opaque Material 3 floating pill (`colors.card`, `RoundedCornerShape(24.dp)`,
 *   `6.dp` shadow elevation, `1.dp` `text @ 10%` hairline border — NO fake iOS blur!) with an
 *   optional one-tap `"Retry"` action in default Blue (`#2196F3`) and auto-dismiss.
 */
@Composable
fun PlaybackFailureNotice(
    state: PlayerUiState,
    onRetry: () -> Unit,
    onDismissFailure: () -> Unit,
    onDismissNotice: () -> Unit,
    modifier: Modifier = Modifier,
    emitNativeToastOnFailure: Boolean = true,
) {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val type = Bayaan.type

    val fallbackErrorTitle = strings.get(
        "player:playback.failedTitle",
        fallback = "Audio Playback Failed",
    )
    val retryLabel = strings.get("common:actions.retry", fallback = "Retry")
    val dismissLabel = strings.get("common:actions.close", fallback = "Close")

    val incoming: NoticePresentation? = remember(
        state.playbackFailureNotice,
        state.playbackFailureCount,
        state.activeNotice,
        state.errorMessage,
        fallbackErrorTitle,
    ) {
        val failure: AudioNotice? = state.playbackFailureNotice
        val notice: AudioNotice? = state.activeNotice
        when {
            failure != null -> NoticePresentation(
                id = "failure:${failure.dedupeKey}:${state.playbackFailureCount}:${failure.emittedAtMs}",
                title = failure.title.ifBlank { fallbackErrorTitle },
                message = failure.message?.takeIf { it.isNotBlank() },
                preset = FfiAudioNoticePreset.ERROR,
                isFailure = true,
            )
            !state.errorMessage.isNullOrBlank() -> NoticePresentation(
                id = "error:${state.errorMessage}:${state.playbackFailureCount}",
                title = fallbackErrorTitle,
                message = state.errorMessage,
                preset = FfiAudioNoticePreset.ERROR,
                isFailure = true,
            )
            notice != null -> NoticePresentation(
                id = "notice:${notice.dedupeKey}:${notice.emittedAtMs}",
                title = notice.title,
                message = notice.message?.takeIf { it.isNotBlank() },
                preset = notice.preset,
                isFailure = notice.kind == FfiAudioNoticeKind.PLAYBACK_FAILURE,
            )
            else -> null
        }
    }

    var visibleNotice by remember { mutableStateOf<NoticePresentation?>(null) }
    var lastFailureAtMs by remember { mutableLongStateOf(0L) }
    var lastPresentedId by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(incoming) {
        if (incoming == null) {
            visibleNotice = null
            return@LaunchedEffect
        }
        if (incoming.id == lastPresentedId) return@LaunchedEffect

        val nowMs = SystemClock.elapsedRealtime()
        if (incoming.isFailure && lastFailureAtMs > 0L && (nowMs - lastFailureAtMs) < NOTICE_BURST_THROTTLE_MS) {
            // Suppress duplicate rapid failure bursts while keeping any currently visible pill.
            return@LaunchedEffect
        }

        lastPresentedId = incoming.id
        if (incoming.isFailure) {
            lastFailureAtMs = nowMs
            if (emitNativeToastOnFailure) {
                val toastText = if (!incoming.message.isNullOrBlank()) {
                    "${incoming.title}: ${incoming.message}"
                } else {
                    incoming.title
                }
                runCatching {
                    Toast.makeText(context, toastText, Toast.LENGTH_SHORT).show()
                }
            }
        }

        visibleNotice = incoming
        delay(if (incoming.isFailure) NOTICE_AUTO_DISMISS_ERROR_MS else NOTICE_AUTO_DISMISS_INFO_MS)
        if (visibleNotice?.id == incoming.id) {
            visibleNotice = null
            if (incoming.isFailure) onDismissFailure() else onDismissNotice()
        }
    }

    AnimatedVisibility(
        visible = visibleNotice != null,
        enter = fadeIn() + slideInVertically { -it / 2 },
        exit = fadeOut() + slideOutVertically { -it / 2 },
        modifier = modifier,
    ) {
        val current = visibleNotice ?: return@AnimatedVisibility
        val activeAccent = colors.playerActiveAccent()
        val leadingIcon = when (current.preset) {
            FfiAudioNoticePreset.ERROR -> Icons.Rounded.ErrorOutline
            FfiAudioNoticePreset.DONE -> Icons.Rounded.CheckCircle
            FfiAudioNoticePreset.NONE -> Icons.Rounded.Info
        }
        val leadingTint = when (current.preset) {
            FfiAudioNoticePreset.ERROR -> colors.error
            FfiAudioNoticePreset.DONE, FfiAudioNoticePreset.NONE -> activeAccent
        }

        Surface(
            modifier = Modifier
                .widthIn(max = 520.dp)
                .fillMaxWidth()
                .semantics { liveRegion = LiveRegionMode.Polite },
            shape = RoundedCornerShape(24.dp),
            color = colors.card,
            contentColor = colors.text,
            tonalElevation = 0.dp,
            shadowElevation = 6.dp,
            border = BorderStroke(1.dp, colors.text(0.10f)),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Icon(
                    imageVector = leadingIcon,
                    contentDescription = null,
                    tint = leadingTint,
                    modifier = Modifier.size(20.dp),
                )

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(1.dp),
                ) {
                    Text(
                        text = current.title,
                        style = type.style(13.5f, FontWeight.SemiBold),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!current.message.isNullOrBlank()) {
                        Text(
                            text = current.message,
                            style = type.style(12f, FontWeight.Medium),
                            color = colors.textSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                if (current.isFailure) {
                    val retryRipple = remember {
                        ripple(bounded = true, color = activeAccent.copy(alpha = 0.16f))
                    }
                    Text(
                        text = retryLabel,
                        style = type.style(13f, FontWeight.Bold),
                        color = activeAccent,
                        modifier = Modifier
                            .clip(RoundedCornerShape(14.dp))
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = retryRipple,
                                role = Role.Button,
                                onClick = {
                                    visibleNotice = null
                                    onDismissFailure()
                                    onRetry()
                                },
                            )
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                    )
                }

                val closeRipple = remember { ripple(bounded = false, radius = 16.dp) }
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = closeRipple,
                            role = Role.Button,
                            onClick = {
                                visibleNotice = null
                                if (current.isFailure) onDismissFailure() else onDismissNotice()
                            },
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Close,
                        contentDescription = dismissLabel,
                        tint = colors.text(0.55f),
                        modifier = Modifier.size(15.dp),
                    )
                }
            }
        }
    }
}
