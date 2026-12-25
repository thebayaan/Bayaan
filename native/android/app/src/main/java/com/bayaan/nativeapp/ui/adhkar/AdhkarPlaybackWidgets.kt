package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.Bookmark
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File

// ── 3. Active Adhkar Session Player Pill (`AdhkarSessionPlayer.tsx`) ──────────

@Composable
fun AdhkarSessionPlayer(
    session: FfiAdhkarPlaybackSession,
    illustration: FfiAdhkarIllustrationSet?,
    assetsRootDir: File?,
    onOpenPlaying: () -> Unit,
    onTogglePlayPause: () -> Unit,
    onStop: () -> Unit,
    modifier: Modifier = Modifier,
    categories: Collection<FfiAdhkarSuperCategory> = emptyList(),
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isPlaying = session.status == FfiAdhkarPlaybackStatus.PLAYING ||
        session.status == FfiAdhkarPlaybackStatus.LOADING
    val savedLabel = bayaanString("home:adhkar.saved")
    val displayTitle = remember(session.listId, session.listTitle, categories, strings.isRtl, savedLabel) {
        localizedAdhkarListTitle(
            listId = session.listId,
            fallbackTitle = session.listTitle,
            categories = categories,
            isRtl = strings.isRtl,
            savedLabel = savedLabel,
        )
    }
    val currentNum = bayaanNumber(session.index.toInt() + 1)
    val totalNum = bayaanNumber(session.items.size.coerceAtLeast(1))
    val positionLabel = bayaanString(
        "home:adhkar.dhikrPosition",
        mapOf("current" to currentNum, "total" to totalNum),
    )
    val openA11y = bayaanString("home:adhkar.openPlaying")
    val playPauseA11y = bayaanString(if (isPlaying) "home:adhkar.pause" else "home:adhkar.play")
    val stopA11y = bayaanString("home:adhkar.stopSession")

    val imageKey = remember(illustration, session.listId, colors.isDark) {
        if (session.listId == SAVED_ADHKAR_LIST_ID) {
            null
        } else if (colors.isDark) {
            illustration?.darkKey ?: "${session.listId}-dark"
        } else {
            illustration?.lightKey ?: "${session.listId}-light"
        }
    }
    val bitmap = rememberAdhkarIllustration(key = imageKey, assetsRootDir = assetsRootDir)

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .shadow(elevation = 6.dp, shape = RoundedCornerShape(100.dp), clip = false)
            .testTag("adhkar_session_player"),
        shape = RoundedCornerShape(100.dp),
        color = colors.pillSurface,
        border = BorderStroke(1.dp, colors.text(0.10f)),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .clickable(onClickLabel = openA11y, onClick = onOpenPlaying)
                    .semantics {
                        role = Role.Button
                        contentDescription = "$displayTitle, $positionLabel"
                    },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(colors.text(0.06f)),
                    contentAlignment = Alignment.Center,
                ) {
                    if (bitmap != null) {
                        Image(
                            bitmap = bitmap,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize(),
                        )
                    } else {
                        Icon(
                            imageVector = Icons.Rounded.Bookmark,
                            contentDescription = null,
                            tint = colors.text(0.75f),
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                ) {
                    Text(
                        text = displayTitle,
                        style = Bayaan.type.style(size = 13f, weight = FontWeight.SemiBold),
                        color = colors.text(0.85f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = positionLabel,
                        style = Bayaan.type.style(size = 11f, weight = FontWeight.Medium),
                        color = colors.textSecondary(0.45f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }

            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(onClickLabel = playPauseA11y, onClick = onTogglePlayPause),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                    contentDescription = playPauseA11y,
                    tint = colors.text,
                    modifier = Modifier.size(20.dp),
                )
            }

            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(onClickLabel = stopA11y, onClick = onStop),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Close,
                    contentDescription = stopA11y,
                    tint = colors.text(0.60f),
                    modifier = Modifier.size(20.dp),
                )
            }
        }
    }
}

// ── 4. Play-All Header Action (`PlayAllButton.tsx`) ───────────────────────────

@Composable
fun AdhkarPlayAllButton(
    state: FfiPlayAllButtonState,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val label = when (state) {
        FfiPlayAllButtonState.IDLE -> bayaanString("player:adhkar.playAll")
        FfiPlayAllButtonState.PLAYING -> bayaanString("common:actions.pause")
        FfiPlayAllButtonState.PAUSED -> bayaanString("player:adhkar.resume")
    }
    val a11y = when (state) {
        FfiPlayAllButtonState.IDLE -> bayaanString("player:adhkar.a11y.playAll")
        FfiPlayAllButtonState.PLAYING -> bayaanString("player:adhkar.a11y.pauseAll")
        FfiPlayAllButtonState.PAUSED -> bayaanString("player:adhkar.a11y.resumeAll")
    }

    Row(
        modifier = modifier
            .clip(RoundedCornerShape(8.dp))
            .testTag("adhkar_play_all_button")
            .semantics {
                role = Role.Button
                contentDescription = a11y
            }
            .clickable(onClickLabel = a11y, onClick = onClick)
            .padding(horizontal = 6.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        BayaanIconImage(
            icon = if (state == FfiPlayAllButtonState.PLAYING) BayaanIcon.Pause else BayaanIcon.Play,
            contentDescription = null,
            tint = colors.text,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = label,
            style = Bayaan.type.style(size = 14f, weight = FontWeight.Medium),
            color = colors.text,
            maxLines = 1,
        )
    }
}

// ── 5. 3-Bar Playing Indicator (`PlayingBars.tsx`) ────────────────────────────

@Composable
fun AdhkarPlayingBars(
    animating: Boolean,
    color: Color,
    size: Dp = 12.dp,
    modifier: Modifier = Modifier,
) {
    val fractions = if (animating) {
        val transition = rememberInfiniteTransition(label = "adhkar_playing_bars")
        val f1 by transition.animateFloat(
            initialValue = 0.35f,
            targetValue = 0.95f,
            animationSpec = infiniteRepeatable(tween(420), RepeatMode.Reverse),
            label = "bar1",
        )
        val f2 by transition.animateFloat(
            initialValue = 0.90f,
            targetValue = 0.30f,
            animationSpec = infiniteRepeatable(tween(340), RepeatMode.Reverse),
            label = "bar2",
        )
        val f3 by transition.animateFloat(
            initialValue = 0.45f,
            targetValue = 0.85f,
            animationSpec = infiniteRepeatable(tween(500), RepeatMode.Reverse),
            label = "bar3",
        )
        listOf(f1, f2, f3)
    } else {
        listOf(0.45f, 0.85f, 0.60f)
    }

    Row(
        modifier = modifier.size(size),
        horizontalArrangement = Arrangement.spacedBy(1.5.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.Bottom,
    ) {
        fractions.forEach { frac ->
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight(frac.coerceIn(0.2f, 1f))
                    .clip(RoundedCornerShape(1.dp))
                    .background(color),
            )
        }
    }
}

// ── 6. Floating "Now Playing" Jump Pill (`AdhkarJumpPill.tsx`) ────────────────

enum class JumpDirection { UP, DOWN }

@Composable
fun AdhkarJumpPill(
    direction: JumpDirection?,
    playing: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (direction == null) return
    val colors = Bayaan.colors
    val label = bayaanString("home:adhkar.jumpToPlaying")

    Surface(
        modifier = modifier
            .height(34.dp)
            .shadow(elevation = 4.dp, shape = RoundedCornerShape(17.dp), clip = false)
            .testTag("adhkar_jump_pill"),
        shape = RoundedCornerShape(17.dp),
        color = colors.background,
        border = BorderStroke(1.dp, colors.text(0.12f)),
    ) {
        Row(
            modifier = Modifier
                .clickable(onClickLabel = label, onClick = onClick)
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AdhkarPlayingBars(
                animating = playing,
                color = colors.textSecondary,
                size = 11.dp,
            )
            Text(
                text = label,
                style = Bayaan.type.style(size = 13f, weight = FontWeight.SemiBold),
                color = colors.text,
            )
            Icon(
                imageVector = if (direction == JumpDirection.UP) {
                    Icons.Rounded.ArrowUpward
                } else {
                    Icons.Rounded.ArrowDownward
                },
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(14.dp),
            )
        }
    }
}
