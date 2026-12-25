package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.rounded.Bookmark
import androidx.compose.material.icons.rounded.BookmarkBorder
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.MenuAnchorPoint
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.steppedProgress
import com.bayaan.nativeapp.ui.theme.Bayaan

// ── 1. Inline Audio Controls (`AdhkarAudioControls.tsx`) ──────────────────────

@Composable
fun AdhkarAudioControls(
    dhikr: FfiDhikrEntry,
    listId: String,
    session: FfiAdhkarPlaybackSession?,
    playerState: PlayerUiState,
    repeatSingle: Boolean,
    isBookmarked: Boolean,
    onPlayPause: () -> Unit,
    onToggleRepeat: () -> Unit,
    onSeekMs: (Long) -> Unit,
    /** Gets the Copy button's place in window dp, where a tablet opens its menu. */
    onCopy: (MenuAnchorPoint?) -> Unit,
    onToggleBookmark: () -> Unit,
    onShare: () -> Unit,
    onOpenLayout: () -> Unit,
    modifier: Modifier = Modifier,
    /** The clip's position, for a [playerState] that comes without it: only the progress line follows it. */
    positionMs: () -> Long = { playerState.positionMs },
) {
    val colors = Bayaan.colors
    val hasAudio = !dhikr.audioFile.isNullOrBlank() || !dhikr.audioUrl.isNullOrBlank()
    val isCurrentCard = session != null &&
        session.listId == listId &&
        session.items.getOrNull(session.index.toInt())?.dhikrId == dhikr.id
    val isPlayAllSession = session != null &&
        session.listId == listId &&
        session.mode == FfiAdhkarPlaybackMode.ALL
    val isPlaying = isCurrentCard &&
        session?.status == FfiAdhkarPlaybackStatus.PLAYING &&
        (playerState.activeSource == null || playerState.activeSource == AudioSourceKind.ADHKAR)
    val isLoading = isCurrentCard &&
        session?.status == FfiAdhkarPlaybackStatus.LOADING &&
        (playerState.activeSource == null || playerState.activeSource == AudioSourceKind.ADHKAR)
    val isLiveTrack = isCurrentCard &&
        playerState.activeSource == AudioSourceKind.ADHKAR &&
        playerState.currentTrack?.id == "adhkar:${dhikr.id}"

    // Fallback to persisted session position/duration when the clip is restored or paused behind
    // another audio source (`adhkarPlaybackEngine.ts:144-162`).
    val savedDurationMs = if (isCurrentCard) {
        ((session?.durationSec ?: 0.0) * 1_000.0).toLong().coerceAtLeast(0L)
    } else {
        0L
    }
    val savedPositionMs = if (isCurrentCard) {
        ((session?.positionSec ?: 0.0) * 1_000.0).toLong().coerceAtLeast(0L)
    } else {
        0L
    }
    val durationMs = when {
        isLiveTrack && playerState.durationMs > 0L -> playerState.durationMs
        isCurrentCard && savedDurationMs > 0L -> savedDurationMs
        else -> 0L
    }
    val livePositionMs by rememberUpdatedState(positionMs)
    val hasLiveDuration = playerState.durationMs > 0L
    val liveProgress = remember(isLiveTrack, hasLiveDuration, isCurrentCard, durationMs, savedPositionMs) {
        derivedStateOf {
            val playedMs = when {
                isLiveTrack && (hasLiveDuration || livePositionMs() > 0L) -> livePositionMs()
                isCurrentCard -> savedPositionMs
                else -> 0L
            }
            steppedProgress(playedMs, durationMs)
        }
    }

    var dragging by remember(dhikr.id) { mutableStateOf(false) }
    var dragFraction by remember(dhikr.id) { mutableFloatStateOf(0f) }

    val playA11y = bayaanString("player:adhkar.a11y.playAudio")
    val pauseA11y = bayaanString("player:adhkar.a11y.pauseAudio")
    val repeatA11y = bayaanString(
        if (repeatSingle) "player:adhkar.a11y.disableRepeat" else "player:adhkar.a11y.enableRepeat",
    )
    val copyA11y = bayaanString("player:adhkar.a11y.copyArabic")
    val bookmarkA11y = bayaanString(
        if (isBookmarked) "player:adhkar.a11y.removeBookmark" else "player:adhkar.a11y.addBookmark",
    )
    val shareA11y = bayaanString("player:adhkar.a11y.shareDhikr")
    val layoutA11y = bayaanString("player:adhkar.a11y.layoutSettings")
    val density = LocalDensity.current
    var copyButton by remember { mutableStateOf<LayoutCoordinates?>(null) }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag("adhkar_audio_controls_${dhikr.id}"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // Fixed-height forced-LTR 40dp scrubber row whenever the dhikr has audio so cards never jump vertically (`AdhkarAudioControls.tsx:215-235`)
        if (hasAudio) {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(40.dp)
                        .padding(horizontal = 16.dp)
                        .testTag("adhkar_progress_row_${dhikr.id}"),
                    contentAlignment = Alignment.Center,
                ) {
                    Slider(
                        value = if (isCurrentCard) {
                            if (dragging) dragFraction else liveProgress.value
                        } else {
                            0f
                        },
                        onValueChange = { value ->
                            dragging = true
                            dragFraction = value
                        },
                        onValueChangeFinished = {
                            dragging = false
                            if (isCurrentCard && durationMs > 0L) {
                                onSeekMs((dragFraction * durationMs).toLong())
                            }
                        },
                        enabled = isCurrentCard && durationMs > 0L,
                        colors = SliderDefaults.colors(
                            thumbColor = colors.text,
                            activeTrackColor = colors.text,
                            inactiveTrackColor = colors.text(0.30f),
                            disabledThumbColor = colors.text(0.25f),
                            disabledActiveTrackColor = colors.text(0.25f),
                            disabledInactiveTrackColor = colors.text(0.22f),
                        ),
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("adhkar_progress_slider_${dhikr.id}"),
                    )
                }
            }
            Spacer(modifier = Modifier.height(8.dp))
        }

        // Centered action row
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // Play / Pause button (36x36, 10dp radius) or disabled VolumeOff placeholder
            if (hasAudio) {
                val activePlay = isPlaying || isLoading
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (activePlay) colors.text else colors.text(0.08f))
                        .testTag("adhkar_card_play_button")
                        .semantics {
                            role = Role.Button
                            contentDescription = if (activePlay) pauseA11y else playA11y
                        }
                        .clickable(onClick = onPlayPause),
                    contentAlignment = Alignment.Center,
                ) {
                    if (isLoading) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(16.dp),
                            strokeWidth = 2.dp,
                            color = colors.background,
                        )
                    } else {
                        BayaanIconImage(
                            icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                            contentDescription = null,
                            tint = if (activePlay) colors.background else colors.text,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            } else {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(colors.text(0.04f))
                        .alpha(0.40f)
                        .testTag("adhkar_card_no_audio"),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.VolumeOff,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            // Single-card repeat toggle (STRICTLY hidden during Play-All mode!)
            if (hasAudio && !isPlayAllSession) {
                ActionIconPill(
                    active = repeatSingle,
                    contentDescription = repeatA11y,
                    testTag = "adhkar_repeat_button",
                    onClick = onToggleRepeat,
                ) { tint ->
                    BayaanIconImage(
                        icon = if (repeatSingle) BayaanIcon.RepeatOne else BayaanIcon.Repeat,
                        contentDescription = null,
                        tint = tint,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            // Copy (crisp 100%-alpha Feather copy vector matching `AdhkarAudioControls.tsx:299`)
            ActionIconPill(
                active = false,
                contentDescription = copyA11y,
                testTag = "adhkar_copy_button",
                onClick = {
                    val center = copyButton?.takeIf { it.isAttached }?.boundsInWindow()?.center
                    onCopy(center?.let { with(density) { MenuAnchorPoint(it.x.toDp().value, it.y.toDp().value) } })
                },
                modifier = Modifier.onGloballyPositioned { copyButton = it },
            ) { tint ->
                Icon(
                    imageVector = FeatherCopyVector,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }

            // Bookmark (Saved Adhkar)
            ActionIconPill(
                active = isBookmarked,
                contentDescription = bookmarkA11y,
                testTag = "adhkar_bookmark_button",
                onClick = onToggleBookmark,
            ) { tint ->
                Icon(
                    imageVector = if (isBookmarked) Icons.Rounded.Bookmark else Icons.Rounded.BookmarkBorder,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }

            // Share text
            ActionIconPill(
                active = false,
                contentDescription = shareA11y,
                testTag = "adhkar_share_button",
                onClick = onShare,
            ) { tint ->
                BayaanIconImage(
                    icon = BayaanIcon.Share,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }

            // Layout settings
            ActionIconPill(
                active = false,
                contentDescription = layoutA11y,
                testTag = "adhkar_layout_button",
                onClick = onOpenLayout,
            ) { tint ->
                Icon(
                    imageVector = Icons.Rounded.Tune,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}

@Composable
private fun ActionIconPill(
    active: Boolean,
    contentDescription: String,
    testTag: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: @Composable (tint: androidx.compose.ui.graphics.Color) -> Unit,
) {
    val colors = Bayaan.colors
    val bg = if (active) colors.text else colors.text(0.06f)
    val fg = if (active) colors.background else colors.textSecondary
    Box(
        modifier = modifier
            .size(36.dp)
            .clip(RoundedCornerShape(10.dp))
            .background(bg)
            .testTag(testTag)
            .semantics {
                role = Role.Button
                this.contentDescription = contentDescription
            }
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        icon(fg)
    }
}
