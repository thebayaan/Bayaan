package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.LocalPinnableContainer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanDropdownMenu
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.PlayingBar
import com.bayaan.nativeapp.ui.components.PlayingBars
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.sheets.PlayerModalSheet
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleColors
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale
import kotlin.math.roundToInt

/** Pure queue operations (JVM-tested) behind the drag-to-reorder / clear UI. */
object QueueLogic {
    /**
     * Target index after dragging row [from] by [offsetPx] with fixed [rowHeightPx], kept from [minIndex] to
     * the end of the queue: a track dropped above [minIndex] would leave Up Next and not be heard.
     */
    fun dragTarget(from: Int, offsetPx: Float, rowHeightPx: Float, size: Int, minIndex: Int = 0): Int {
        if (size <= 0 || rowHeightPx <= 0f) return from
        val steps = (offsetPx / rowHeightPx).roundToInt()
        return (from + steps).coerceIn(minIndex.coerceIn(0, size - 1), size - 1)
    }

    /** Indices to remove (highest first, so earlier removals never shift later ones) to clear everything upcoming. */
    fun clearUpcomingIndices(queueSize: Int, currentIndex: Int): List<Int> =
        if (queueSize <= 0) emptyList() else ((queueSize - 1) downTo (currentIndex + 1)).toList()

    fun upcomingCount(queueSize: Int, currentIndex: Int): Int =
        (queueSize - currentIndex - 1).coerceAtLeast(0)

    /** Queue indices in the order shown: the current track, those after it, then those already played. */
    fun sections(queueSize: Int, currentIndex: Int): Map<QueueSection, List<Int>> {
        val indices = 0 until queueSize
        return mapOf(
            QueueSection.NOW_PLAYING to indices.filter { it == currentIndex },
            QueueSection.UP_NEXT to indices.filter { it > currentIndex },
            QueueSection.PLAYED to indices.filter { it < currentIndex },
        )
    }

    /**
     * Which way the list scrolls (-1, 0, 1) while a dragged row at [top] is within [edge] of an end. Only
     * towards the end the finger has moved to ([travel] is negative for up): a row can be near one already
     * when it is lifted.
     */
    fun autoScrollDirection(top: Float, rowHeight: Float, viewportEnd: Float, edge: Float, travel: Float): Int = when {
        travel < 0f && top < edge -> -1
        travel > 0f && top + rowHeight > viewportEnd - edge -> 1
        else -> 0
    }

    /** Where "Play Next" moves the row at [index], or null when it is next already. */
    fun playNextTarget(index: Int, currentIndex: Int): Int? =
        (if (index > currentIndex) currentIndex + 1 else currentIndex).takeIf { it != index }
}

enum class QueueSection { NOW_PLAYING, UP_NEXT, PLAYED }

private val QueueRowHeight = 64.dp
private val CurrentQueueRowHeight = 80.dp
private val QueueTextEdge = 28.dp

/** All rows are equally high, for the drag; with large text they grow so that no line is cut off. */
internal fun rowStretch(fontScale: Float): Float = (fontScale / 1.3f).coerceAtLeast(1f)

/** How long the handle is held before a row lifts, so that a quick swipe on it still scrolls (`DRAG_HOLD_MS`). */
private const val DRAG_HOLD_MS = 150L

/** How close to an end of the list a lifted row starts scrolling it (`AUTOSCROLL_EDGE`). */
private val AutoScrollEdge = 72.dp
private val AutoScrollPerFrame = 8.dp

/** The Up Next row being dragged. */
@Stable
private class QueueDrag {
    var index by mutableIntStateOf(-1)
    var fingerOffset by mutableFloatStateOf(0f)
    var scrolled by mutableFloatStateOf(0f)
    var startTop = 0f

    /** Distance of the row from its place in the list. */
    val offset: Float get() = fingerOffset + scrolled

    fun start(index: Int, top: Float) {
        fingerOffset = 0f
        scrolled = 0f
        startTop = top
        this.index = index
    }

    fun stop() {
        index = -1
        fingerOffset = 0f
        scrolled = 0f
    }
}

/**
 * The queue, shown in place of the verses: the current track, then Up Next, then the tracks already played
 * (`QueueList.tsx`). Only Up Next can be reordered. Tablets get a menu on each row, Shuffle, and Played
 * folded behind one row (`QueuePane.tsx`).
 */
@Composable
fun PlayerQueueList(
    state: PlayerUiState,
    actions: PlayerActions,
    contentPadding: PaddingValues,
    modifier: Modifier = Modifier,
    isTablet: Boolean = false,
    onOpenReciter: ((String) -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val listState = rememberLazyListState()
    val drag = remember { QueueDrag() }
    var showPlayed by remember { mutableStateOf(false) }
    val latestActions by rememberUpdatedState(actions)
    val sections = remember(state.queue.size, state.queueIndex) {
        QueueLogic.sections(state.queue.size, state.queueIndex)
    }
    val upNext = sections.getValue(QueueSection.UP_NEXT)
    val played = sections.getValue(QueueSection.PLAYED)

    LaunchedEffect(state.queueIndex) { listState.animateScrollToItem(0) }

    val density = LocalDensity.current
    val rowHeightPx = with(density) { (QueueRowHeight * rowStretch(density.fontScale)).toPx() }
    val edgePx = with(density) { AutoScrollEdge.toPx() }
    val scrollPerFramePx = with(density) { AutoScrollPerFrame.toPx() }
    LaunchedEffect(drag.index) {
        while (drag.index >= 0) {
            withFrameNanos { }
            val layout = listState.layoutInfo
            val direction = QueueLogic.autoScrollDirection(
                top = drag.startTop + drag.fingerOffset,
                rowHeight = rowHeightPx,
                viewportEnd = (layout.viewportEndOffset - layout.afterContentPadding).toFloat(),
                edge = edgePx,
                travel = drag.fingerOffset,
            )
            if (direction != 0) {
                val moved = listState.scrollBy(direction * scrollPerFramePx)
                if (drag.index >= 0) drag.scrolled += moved
            }
        }
    }

    if (state.queue.isEmpty()) {
        Box(
            modifier = modifier
                .fillMaxSize()
                .background(colors.background)
                .padding(contentPadding),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = strings.get("player:queue.empty", fallback = "Queue is empty"),
                style = type.style(15f, FontWeight.SemiBold),
                color = colors.text(0.50f),
            )
        }
        return
    }
    val row: @Composable (Int, QueueSection) -> Unit = { index, section ->
        QueueListRow(
            state = state,
            index = index,
            section = section,
            actions = actions,
            isTablet = isTablet,
            onOpenReciter = onOpenReciter,
            drag = drag,
            dragModifier = if (section == QueueSection.UP_NEXT) {
                Modifier.queueDragHandle(index, state, drag, listState, rowHeightPx) { from, to ->
                    latestActions.onMoveQueueItem(from, to)
                }
            } else {
                null
            },
        )
    }
    LazyColumn(
        state = listState,
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
        contentPadding = contentPadding,
    ) {
        item(key = "header") {
            Column(modifier = Modifier.padding(start = QueueTextEdge, end = QueueTextEdge, top = 12.dp, bottom = 4.dp)) {
                Text(
                    text = strings.get("common:terms.queue", fallback = "Queue"),
                    style = type.style(28f, FontWeight.Bold),
                    color = colors.text,
                )
                Text(
                    text = strings.plural(
                        "common:counts.tracks",
                        state.queue.size.toLong(),
                        mapOf("count" to strings.formatNumber(state.queue.size)),
                        fallback = "${state.queue.size} tracks",
                    ),
                    style = type.style(13f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
        }
        sections.getValue(QueueSection.NOW_PLAYING).forEach { index ->
            item(key = "now-playing-title") {
                QueueSectionTitle(strings.get("player:queue.nowPlaying", fallback = "Now Playing"), count = null)
            }
            item(key = "now-playing") { row(index, QueueSection.NOW_PLAYING) }
        }
        if (upNext.isNotEmpty() || isTablet) {
            item(key = "up-next-title") {
                QueueSectionTitle(
                    strings.get("player:queue.upNext", fallback = "Up Next"),
                    count = upNext.size,
                ) {
                    if (isTablet) {
                        QueueTitleAction(
                            label = strings.get("common:actions.shuffle", fallback = "Shuffle"),
                            color = colors.text, // @ai
                            enabled = upNext.size > 1,
                            onClick = actions.onShuffleUpNext,
                        )
                    }
                    QueueTitleAction(
                        label = strings.get("common:actions.clear", fallback = "Clear"),
                        // @ai-start
                        // `QueuePane.tsx` draws the iPad's Clear in the accent.
                        color = if (isTablet) colors.playerActiveAccent() else colors.text,
                        // @ai-end
                        enabled = upNext.isNotEmpty(),
                        onClick = { actions.clearUpcoming(state) },
                    )
                }
            }
        }
        if (upNext.isEmpty() && isTablet) {
            item(key = "nothing-next") {
                Text(
                    text = strings.get("player:queue.nothingNext", fallback = "Nothing up next"),
                    style = type.style(15f, FontWeight.Medium),
                    color = colors.textSecondary,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                )
            }
        }
        items(upNext, key = { "${state.queue[it].id}#$it" }) { index -> row(index, QueueSection.UP_NEXT) }
        if (played.isNotEmpty()) {
            item(key = "played-title") {
                val label = strings.get("player:queue.played", fallback = "Played")
                if (isTablet) {
                    PlayedDisclosure(
                        label = "$label (${strings.formatNumber(played.size)})",
                        isOpen = showPlayed,
                        onToggle = { showPlayed = !showPlayed },
                    )
                } else {
                    QueueSectionTitle(label, count = played.size)
                }
            }
            if (!isTablet || showPlayed) {
                items(played, key = { "${state.queue[it].id}#$it" }) { index -> row(index, QueueSection.PLAYED) }
            }
        }
    }
}

@Composable
private fun QueueSectionTitle(
    title: String,
    count: Int?,
    actions: @Composable RowScope.() -> Unit = {},
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = QueueTextEdge, end = 16.dp, top = 12.dp, bottom = 0.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            text = if (strings.isRtl) title else title.uppercase(Locale.getDefault()),
            style = type.style(12f, FontWeight.Bold).copy(letterSpacing = if (strings.isRtl) 0.sp else 0.8.sp),
            color = colors.textSecondary,
            modifier = Modifier.heightIn(min = 36.dp).wrapContentHeight().semantics {
                heading()
                contentDescription = title
            },
        )
        if (count != null) {
            Text(
                text = strings.formatNumber(count),
                style = type.style(12f, FontWeight.Medium),
                color = colors.textSecondary,
            )
        }
        Spacer(Modifier.weight(1f))
        actions()
    }
}

@Composable
private fun QueueTitleAction(label: String, color: Color, enabled: Boolean, onClick: () -> Unit) { // @ai
    Text(
        text = label,
        style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
        color = color, // @ai
        modifier = Modifier
            .alpha(if (enabled) 1f else 0.40f)
            .clip(RoundedCornerShape(10.dp))
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 8.dp),
    )
}

@Composable
private fun PlayedDisclosure(label: String, isOpen: Boolean, onToggle: () -> Unit) {
    val colors = Bayaan.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 12.dp)
            .semantics {
                if (isOpen) {
                    collapse {
                        onToggle()
                        true
                    }
                } else {
                    expand {
                        onToggle()
                        true
                    }
                }
            }
            .clickable(role = Role.Button, onClick = onToggle)
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        val closedIcon = if (LocalLayoutDirection.current == LayoutDirection.Rtl) {
            BayaanIcon.ChevronLeft
        } else {
            BayaanIcon.ChevronRight
        }
        BayaanIconImage(
            icon = if (isOpen) BayaanIcon.ChevronDown else closedIcon,
            contentDescription = null,
            tint = colors.textSecondary,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = label,
            style = Bayaan.type.style(15f, FontWeight.SemiBold),
            color = colors.textSecondary,
        )
    }
}

/** Lifts an Up Next row after a short hold and moves it on release. */
private fun Modifier.queueDragHandle(
    index: Int,
    state: PlayerUiState,
    lifted: QueueDrag,
    listState: LazyListState,
    rowHeightPx: Float,
    onMove: (from: Int, to: Int) -> Unit,
): Modifier = pointerInput(index, state.queueIndex, state.queue.size) {
    val rowKey = "${state.queue[index].id}#$index"
    awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false)
        val letGo = withTimeoutOrNull(DRAG_HOLD_MS) {
            var change: PointerInputChange?
            do {
                change = awaitPointerEvent().changes.firstOrNull { it.id == down.id }
            } while (
                change != null && change.pressed && !change.isConsumed &&
                (change.position - down.position).getDistance() <= viewConfiguration.touchSlop
            )
            true
        } ?: false
        if (letGo) return@awaitEachGesture
        val row = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.key == rowKey } ?: return@awaitEachGesture
        lifted.start(index, row.offset.toFloat())
        var offset = 0f
        val dropped = try {
            drag(down.id) { change ->
                lifted.fingerOffset += change.positionChange().y
                change.consume()
            }
        } finally {
            offset = lifted.offset
            lifted.stop()
        }
        val target = QueueLogic.dragTarget(
            from = index,
            offsetPx = offset,
            rowHeightPx = rowHeightPx,
            size = state.queue.size,
            minIndex = state.queueIndex + 1,
        )
        if (dropped && target != index) onMove(index, target)
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun QueueListRow(
    state: PlayerUiState,
    index: Int,
    section: QueueSection,
    actions: PlayerActions,
    isTablet: Boolean,
    onOpenReciter: ((String) -> Unit)?,
    drag: QueueDrag,
    dragModifier: Modifier?,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val queued = state.queue.getOrNull(index) ?: return
    val details = rememberTrackDetails(queued)
    val track = shownTrack(queued, details)
    val text = rememberPlayerTrackText(track, details, strings)
    val shape = RoundedCornerShape(14.dp)
    val isCurrent = section == QueueSection.NOW_PLAYING
    val isDragging = drag.index == index
    var isMenuOpen by remember { mutableStateOf(false) }

    // Keeps the lifted row alive, and with it the finger's gesture, while the list scrolls past its place.
    val pinnable = LocalPinnableContainer.current
    DisposableEffect(pinnable, isDragging) {
        val pin = if (isDragging) pinnable?.pin() else null
        onDispose { pin?.release() }
    }

    val moveActions = if (section == QueueSection.UP_NEXT) {
        listOfNotNull(
            CustomAccessibilityAction(strings.get("player:queue.moveUp", fallback = "Move up")) {
                actions.onMoveQueueItem(index, index - 1)
                true
            }.takeIf { index > state.queueIndex + 1 },
            CustomAccessibilityAction(strings.get("player:queue.moveDown", fallback = "Move down")) {
                actions.onMoveQueueItem(index, index + 1)
                true
            }.takeIf { index < state.queue.lastIndex },
        )
    } else {
        emptyList()
    }
    val titleColors = remember(track.surah) { activeSurahTitleColors(track.surah ?: 1) }
    val titleStyle = type.style(15f, if (isCurrent) FontWeight.Bold else FontWeight.SemiBold).let {
        if (isCurrent) it.copy(brush = Brush.horizontalGradient(titleColors)) else it
    }
    // The playing track stays where it is: loading it again would send it back to 0:00.
    val isTappable = !isCurrent || state.status == PlaybackStatus.ENDED

    Row(
        modifier = Modifier
            .zIndex(if (isDragging) 1f else 0f)
            .graphicsLayer { translationY = if (isDragging) drag.offset else 0f }
            .fillMaxWidth()
            .height((if (isCurrent) CurrentQueueRowHeight else QueueRowHeight) * rowStretch(LocalDensity.current.fontScale))
            .padding(horizontal = 16.dp)
            .alpha(if (section == QueueSection.PLAYED) 0.55f else 1f)
            .then(if (isDragging) Modifier.shadow(8.dp, shape) else Modifier)
            .clip(shape)
            .background(
                color = when {
                    isDragging -> colors.card
                    isCurrent -> colors.text(0.06f)
                    else -> Color.Transparent
                },
                shape = shape,
            )
            .padding(end = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // The click stops before the buttons and the handle, so that holding the handle never plays the row.
        Row(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .testTag("player_queue_row_$index")
                .semantics(mergeDescendants = true) { customActions = moveActions }
                .then(
                    if (isTappable) {
                        Modifier.combinedClickable(
                            role = Role.Button,
                            onLongClick = if (isTablet && !isCurrent) ({ isMenuOpen = true }) else null,
                            onClick = { actions.onSelectQueueItem(index) },
                        )
                    } else {
                        Modifier
                    },
                )
                .padding(start = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            PlayerReciterArtwork(
                url = track.artworkUrl,
                size = if (isCurrent) 56.dp else 48.dp,
                shape = RoundedCornerShape(if (isCurrent) 12.dp else 10.dp),
                iconSize = if (isCurrent) 24.dp else 20.dp,
                reciterId = track.reciterId,
                artist = track.artist,
            )

            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = text.numberedTitle,
                    style = titleStyle,
                    color = if (isCurrent) Color.Unspecified else colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (text.artist.isNotBlank()) {
                        Text(
                            text = text.artist,
                            style = type.style(13f, FontWeight.Normal),
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false),
                        )
                    }
                    if (!isCurrent) QueueTags(text.tags)
                }
                // The playing row has room for its tags on their own line, so the reciter's name cannot cut them off.
                if (isCurrent && text.tags.isNotEmpty()) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { QueueTags(text.tags) }
                }
            }
        }

        when {
            isCurrent -> NowPlayingBars(
                animated = PlayerFormat.isActivelyPlaying(state.status),
                colors = titleColors,
                modifier = Modifier.padding(end = 4.dp),
            )
            isTablet -> Box {
                QueueIconButton(
                    icon = BayaanIcon.MoreHorizontal,
                    contentDescription = strings.format(
                        "player:queue.moreFor",
                        mapOf("title" to text.title),
                        fallback = "More options for ${text.title}",
                    ),
                    onClick = { isMenuOpen = true },
                )
                QueueRowMenu(
                    isOpen = isMenuOpen,
                    onDismiss = { isMenuOpen = false },
                    index = index,
                    state = state,
                    actions = actions,
                    onOpenReciter = onOpenReciter,
                )
            }
            else -> QueueIconButton(
                icon = BayaanIcon.Close,
                contentDescription = strings.format(
                    "player:queue.remove",
                    mapOf("title" to text.title),
                    fallback = "Remove ${text.title} from queue",
                ),
                onClick = { actions.onRemoveQueueItem(index) },
            )
        }

        if (dragModifier != null) {
            // TalkBack reorders with the row's Move up and Move down actions.
            Box(
                modifier = dragModifier.size(32.dp).testTag("player_queue_handle_$index"),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Menu,
                    contentDescription = null,
                    tint = colors.text(0.40f),
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}

@Composable
private fun QueueTags(tags: List<String>) {
    for (tag in tags.filter { it.isNotBlank() }) {
        Text(
            text = tag,
            style = Bayaan.type.style(10f, FontWeight.SemiBold),
            color = Bayaan.colors.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .widthIn(max = 120.dp)
                .background(Bayaan.colors.text(0.06f), RoundedCornerShape(6.dp))
                .padding(horizontal = 6.dp, vertical = 1.dp),
        )
    }
}

@Composable
private fun QueueIconButton(icon: BayaanIcon, contentDescription: String, onClick: () -> Unit) {
    val ripple = remember { ripple(bounded = false, radius = 18.dp) }
    Box(
        modifier = Modifier
            .size(32.dp)
            .clip(CircleShape)
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = ripple,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        BayaanIconImage(
            icon = icon,
            contentDescription = contentDescription,
            tint = Bayaan.colors.textSecondary,
            modifier = Modifier
                .background(Bayaan.colors.text(0.06f), CircleShape)
                .padding(7.dp)
                .size(14.dp),
        )
    }
}

@Composable
private fun QueueRowMenu(
    isOpen: Boolean,
    onDismiss: () -> Unit,
    index: Int,
    state: PlayerUiState,
    actions: PlayerActions,
    onOpenReciter: ((String) -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
    val nextTarget = QueueLogic.playNextTarget(index, state.queueIndex)
    val reciterId = state.queue.getOrNull(index)?.reciterId?.takeIf { it.isNotBlank() }
    BayaanDropdownMenu(
        expanded = isOpen,
        onDismissRequest = onDismiss,
        entries = listOfNotNull(
            BayaanMenuItem("play_now", strings.get("sheets:options.playNow", fallback = "Play Now")),
            BayaanMenuItem("play_next", strings.get("player:queue.playNext", fallback = "Play Next"))
                .takeIf { nextTarget != null },
            BayaanMenuItem("reciter", strings.get("sheets:options.goToReciter", fallback = "Go to Reciter"))
                .takeIf { reciterId != null && onOpenReciter != null },
            BayaanMenuItem(
                id = "remove",
                title = strings.get("common:actions.remove", fallback = "Remove"),
                destructive = true,
            ),
        ),
        onSelect = { id ->
            when (id) {
                "play_now" -> actions.onSelectQueueItem(index)
                "play_next" -> if (nextTarget != null) actions.onMoveQueueItem(index, nextTarget)
                "reciter" -> if (reciterId != null) onOpenReciter?.invoke(reciterId)
                "remove" -> actions.onRemoveQueueItem(index)
            }
        },
    )
}

/**
 * 3-bar equalizer indicator matching `develop-ref/components/player/v2/PlayerContent/QueueList/NowPlayingIndicator.tsx`.
 */
@Composable
private fun NowPlayingBars(
    animated: Boolean,
    colors: List<Color>,
    modifier: Modifier = Modifier,
) {
    PlayingBars(
        bars = QueueBarsShape,
        isMoving = animated,
        brush = Brush.verticalGradient(colors),
        barWidth = 3.dp,
        height = 14.dp,
        gap = 2.5.dp,
        modifier = modifier,
        corner = 1.5.dp,
    )
}

private val QueueBarsShape = listOf(
    PlayingBar(from = 0.35f, to = 1.0f, millis = 480, rest = 0.40f),
    PlayingBar(from = 0.95f, to = 0.30f, millis = 390, rest = 0.65f),
    PlayingBar(from = 0.45f, to = 0.90f, millis = 540, rest = 0.40f),
)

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
