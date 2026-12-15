package com.bayaan.nativeapp.ui.player

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode as AnimRepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.sheets.PlayerModalSheet
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.roundToInt

/** Pure queue operations (JVM-tested) behind the drag-to-reorder / clear UI. */
object QueueLogic {
    /** Target index after dragging row [from] by [offsetPx] with fixed [rowHeightPx], clamped to the queue. */
    fun dragTarget(from: Int, offsetPx: Float, rowHeightPx: Float, size: Int): Int {
        if (size <= 0 || rowHeightPx <= 0f) return from
        val steps = (offsetPx / rowHeightPx).roundToInt()
        return (from + steps).coerceIn(0, size - 1)
    }

    /** Indices to remove (highest first, so earlier removals never shift later ones) to clear everything upcoming. */
    fun clearUpcomingIndices(queueSize: Int, currentIndex: Int): List<Int> =
        if (queueSize <= 0) emptyList() else ((queueSize - 1) downTo (currentIndex + 1)).toList()

    fun upcomingCount(queueSize: Int, currentIndex: Int): Int =
        (queueSize - currentIndex - 1).coerceAtLeast(0)
}

private val QueueRowHeight = 68.dp
private val CurrentQueueRowHeight = 76.dp

/**
 * Production `QueueList` matching `develop-ref/components/player/v2/PlayerContent/QueueList/` &
 * `VISUAL_SPEC_M2_M3_M4.json`:
 *
 * - Shown **in place of** `PlayerQuranView` when Queue is toggled.
 * - Current row: `colors.text(0.06f)` card, `56.dp` squircle artwork (`12.dp` radius), title in
 *   default Blue (`colors.playerActiveAccent()`), and animated 3-bar `NowPlayingIndicator`.
 * - Played rows (`index < queueIndex`): `0.55f` alpha.
 * - Upcoming rows (`index > queueIndex`): `"Up Next"` header with default Blue `"Clear"` action,
 *   `48.dp` squircle artwork (`10.dp` radius), `28.dp` remove button, and drag-to-reorder handle.
 */
@Composable
fun PlayerQueueList(
    state: PlayerUiState,
    actions: PlayerActions,
    contentPadding: PaddingValues,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val activeAccent = colors.playerActiveAccent()
    val listState = rememberLazyListState()
    val density = LocalDensity.current
    val rowHeightPx = with(density) { QueueRowHeight.toPx() }
    var draggingIndex by remember { mutableIntStateOf(-1) }
    var dragOffset by remember { mutableFloatStateOf(0f) }
    val latestActions by rememberUpdatedState(actions)

    val upcomingCount = QueueLogic.upcomingCount(state.queue.size, state.queueIndex)
    val isPlaying = PlayerFormat.isActivelyPlaying(state.status)

    LaunchedEffect(state.queueIndex) {
        if (state.queue.isNotEmpty()) {
            listState.animateScrollToItem(state.queueIndex.coerceIn(0, state.queue.lastIndex))
        }
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        if (state.queue.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(contentPadding),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = strings.get("player:queue.empty", fallback = "Queue is empty"),
                    style = type.style(15f, FontWeight.SemiBold),
                    color = colors.text(0.50f),
                )
            }
        } else {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize(),
                contentPadding = contentPadding,
            ) {
                itemsIndexed(state.queue, key = { index, track -> "${track.id}#$index" }) { index, track ->
                    val isCurrent = index == state.queueIndex
                    val isPlayed = index < state.queueIndex
                    val isFirstUpcoming = index == state.queueIndex + 1
                    val dragging = draggingIndex == index

                    if (isFirstUpcoming && upcomingCount > 0) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 20.dp, end = 20.dp, top = 14.dp, bottom = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Text(
                                text = strings.get("player:queue.upNext", fallback = "Up Next"),
                                style = type.style(13f, FontWeight.SemiBold),
                                color = colors.textSecondary,
                            )
                            Text(
                                text = strings.get("common:actions.clear", fallback = "Clear"),
                                style = type.style(13.5f, FontWeight.SemiBold),
                                color = activeAccent,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .clickable(role = Role.Button) { actions.clearUpcoming(state) }
                                    .padding(horizontal = 8.dp, vertical = 4.dp),
                            )
                        }
                    }

                    QueueRow(
                        track = track,
                        index = index,
                        isCurrent = isCurrent,
                        isPlayed = isPlayed,
                        isPlaying = isPlaying && isCurrent,
                        activeAccent = activeAccent,
                        modifier = Modifier
                            .zIndex(if (dragging) 1f else 0f)
                            .graphicsLayer { translationY = if (dragging) dragOffset else 0f }
                            .then(
                                if (dragging) {
                                    Modifier.shadow(8.dp, RoundedCornerShape(14.dp))
                                } else {
                                    Modifier
                                },
                            ),
                        onClick = { actions.onSelectQueueItem(index) },
                        onRemove = { actions.onRemoveQueueItem(index) },
                        dragModifier = Modifier.pointerInput(index, state.queue.size) {
                            detectDragGestures(
                                onDragStart = {
                                    draggingIndex = index
                                    dragOffset = 0f
                                },
                                onDragEnd = {
                                    val target = QueueLogic.dragTarget(index, dragOffset, rowHeightPx, state.queue.size)
                                    if (target != index) latestActions.onMoveQueueItem(index, target)
                                    draggingIndex = -1
                                    dragOffset = 0f
                                },
                                onDragCancel = {
                                    draggingIndex = -1
                                    dragOffset = 0f
                                },
                                onDrag = { change, amount ->
                                    change.consume()
                                    dragOffset += amount.y
                                },
                            )
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun QueueRow(
    track: AudioTrack,
    index: Int,
    isCurrent: Boolean,
    isPlayed: Boolean,
    isPlaying: Boolean,
    activeAccent: Color,
    modifier: Modifier,
    dragModifier: Modifier,
    onClick: () -> Unit,
    onRemove: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val shape = RoundedCornerShape(14.dp)
    val rowRipple = remember { ripple(bounded = true) }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(if (isCurrent) CurrentQueueRowHeight else QueueRowHeight)
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .alpha(if (isPlayed) 0.55f else 1f)
            .clip(shape)
            .background(if (isCurrent) colors.text(0.06f) else Color.Transparent, shape)
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rowRipple,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        PlayerReciterArtwork(
            url = track.artworkUrl,
            size = if (isCurrent) 56.dp else 48.dp,
            shape = RoundedCornerShape(if (isCurrent) 12.dp else 10.dp),
            iconSize = if (isCurrent) 24.dp else 20.dp,
        )

        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = track.title,
                style = type.style(14f, if (isCurrent) FontWeight.Bold else FontWeight.SemiBold),
                color = if (isCurrent) activeAccent else colors.text(0.92f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            val metaLine = listOf(track.artist, track.subtitle)
                .filter { it.isNotBlank() }
                .joinToString(" \u00B7 ")
            if (metaLine.isNotBlank()) {
                Text(
                    text = metaLine,
                    style = type.style(12f, FontWeight.Medium),
                    color = colors.textSecondary(0.75f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        if (isCurrent) {
            NowPlayingBars(
                animated = isPlaying,
                color = activeAccent,
                modifier = Modifier.padding(end = 4.dp),
            )
        } else {
            val closeRipple = remember { ripple(bounded = false, radius = 16.dp) }
            Box(
                modifier = Modifier
                    .size(28.dp)
                    .clip(CircleShape)
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = closeRipple,
                        role = Role.Button,
                        onClick = onRemove,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Close,
                    contentDescription = strings.format(
                        "player:queue.remove",
                        mapOf("title" to track.title),
                        fallback = "Remove ${track.title} from queue",
                    ),
                    tint = colors.text(0.45f),
                    modifier = Modifier.size(15.dp),
                )
            }
        }

        Box(
            modifier = dragModifier.size(32.dp),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Menu,
                contentDescription = strings.format(
                    "player:queue.reorder",
                    mapOf("title" to track.title),
                    fallback = "Reorder ${track.title}",
                ),
                tint = colors.text(0.40f),
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

/**
 * 3-bar equalizer indicator matching `develop-ref/components/player/v2/PlayerContent/QueueList/NowPlayingIndicator.tsx`.
 */
@Composable
private fun NowPlayingBars(
    animated: Boolean,
    color: Color,
    modifier: Modifier = Modifier,
) {
    val barHeights = if (animated) {
        val transition = rememberInfiniteTransition(label = "queueNowPlaying")
        val h1 by transition.animateFloat(
            initialValue = 0.35f,
            targetValue = 1.0f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 480, easing = FastOutSlowInEasing),
                repeatMode = AnimRepeatMode.Reverse,
            ),
            label = "bar1",
        )
        val h2 by transition.animateFloat(
            initialValue = 0.95f,
            targetValue = 0.30f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 390, easing = FastOutSlowInEasing),
                repeatMode = AnimRepeatMode.Reverse,
            ),
            label = "bar2",
        )
        val h3 by transition.animateFloat(
            initialValue = 0.45f,
            targetValue = 0.90f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 540, easing = FastOutSlowInEasing),
                repeatMode = AnimRepeatMode.Reverse,
            ),
            label = "bar3",
        )
        listOf(h1, h2, h3)
    } else {
        listOf(0.40f, 0.65f, 0.40f)
    }

    Row(
        modifier = modifier.height(14.dp),
        horizontalArrangement = Arrangement.spacedBy(2.5.dp),
        verticalAlignment = Alignment.Bottom,
    ) {
        barHeights.forEach { fraction ->
            Box(
                modifier = Modifier
                    .width(3.dp)
                    .height((14f * fraction).dp)
                    .clip(RoundedCornerShape(1.5.dp))
                    .background(color),
            )
        }
    }
}

/**
 * Clears all upcoming queue tracks: delegates to Rust `AudioCommand.ClearUpNext` when wired,
 * falling back to per-index removal (highest index first) for standalone test doubles.
 */
fun PlayerActions.clearUpcoming(state: PlayerUiState) {
    if (QueueLogic.upcomingCount(state.queue.size, state.queueIndex) <= 0) return
    onClearUpNext()
}

/**
 * Standalone queue bottom sheet (`QueueSheet`) hosting [PlayerQueueList] with `32.dp` Android
 * Material 3 top corners.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QueueSheet(
    state: PlayerUiState,
    actions: PlayerActions,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val activeAccent = colors.playerActiveAccent()

    PlayerModalSheet(
        onDismiss = onDismiss,
        modifier = modifier,
        title = strings.get("player:panes.queue", fallback = "Queue"),
        horizontalPadding = 0.dp,
        bottomPadding = 16.dp,
    ) {
        if (QueueLogic.upcomingCount(state.queue.size, state.queueIndex) > 0) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = strings.get("common:actions.clear", fallback = "Clear"),
                    style = type.style(14f, FontWeight.SemiBold),
                    color = activeAccent,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(role = Role.Button) { actions.clearUpcoming(state) }
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                )
            }
        }
        Box(modifier = Modifier.height(420.dp)) {
            PlayerQueueList(
                state = state,
                actions = actions,
                contentPadding = PaddingValues(bottom = 8.dp),
            )
        }
    }
}
