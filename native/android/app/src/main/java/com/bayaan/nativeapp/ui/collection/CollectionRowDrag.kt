package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.layout.LocalPinnableContainer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.collectLatest

/** A list after its dragged row, now at [index] and drawn [offset] px from there, passed its neighbours. */
internal data class DragReorder<T>(val items: List<T>, val index: Int, val offset: Float)

/**
 * Moves the row at [index], drawn [offset] px below its place (above when negative), past every
 * neighbour it has covered more than half of. [heightOf] is a row's measured height.
 */
internal fun <T> dragReorder(items: List<T>, index: Int, offset: Float, heightOf: (T) -> Float): DragReorder<T> {
    val list = items.toMutableList()
    var at = index
    var rest = offset
    while (at in list.indices) {
        val step = if (rest > 0f) 1 else -1
        val height = list.getOrNull(at + step)?.let(heightOf) ?: break
        if (rest * step <= height * 0.55f) break
        list.add(at + step, list.removeAt(at))
        at += step
        rest -= step * height
    }
    return DragReorder(list, at, rest)
}

/**
 * How far to scroll in one frame for a dragged row spanning [rowTop]..[rowBottom] in a list seen
 * between [visibleTop] and [visibleBottom]. Only towards the edge the finger has moved to ([travel] is
 * negative going up), faster the closer to it.
 */
internal fun edgeScrollStep(
    rowTop: Float,
    rowBottom: Float,
    visibleTop: Float,
    visibleBottom: Float,
    travel: Float,
    zone: Float,
    maxStep: Float,
): Float {
    val above = visibleTop + zone - rowTop
    val below = rowBottom - (visibleBottom - zone)
    return when {
        travel < 0f && above > 0f -> -maxStep * (above / zone).coerceAtMost(1f)
        travel > 0f && below > 0f -> maxStep * (below / zone).coerceAtMost(1f)
        else -> 0f
    }
}

/** The row being dragged to a new place in a lazy list whose items are keyed by the row's key. */
@Stable
internal class RowDragState<T>(private val listState: LazyListState, private val keyOf: (T) -> String) {
    var draggingKey by mutableStateOf<String?>(null)
        private set
    var offsetY by mutableFloatStateOf(0f)
        private set

    /** How far the finger has moved since it took the row. */
    private var travel by mutableFloatStateOf(0f)
    private val heights = HashMap<String, Int>()

    fun measured(key: String, height: Int) {
        heights[key] = height
    }

    fun start(key: String) {
        draggingKey = key
        offsetY = 0f
        travel = 0f
    }

    fun stop() {
        draggingKey = null
        offsetY = 0f
        travel = 0f
    }

    /** The finger moved by [delta]; returns the new order when the row passed another one. */
    fun drag(items: List<T>, delta: Float): List<T>? {
        travel += delta
        return move(items, delta)
    }

    private fun move(items: List<T>, delta: Float): List<T>? {
        val from = items.indexOfFirst { keyOf(it) == draggingKey }
        if (from < 0) return null
        val fallback = heights[draggingKey]?.toFloat() ?: 0f
        val moved = dragReorder(items, from, offsetY + delta) { heights[keyOf(it)]?.toFloat() ?: fallback }
        offsetY = moved.offset
        if (moved.index == from) return null
        // The list would otherwise follow the first visible row's key when a row is moved past it.
        listState.requestScrollToItem(listState.firstVisibleItemIndex, listState.firstVisibleItemScrollOffset)
        return moved.items
    }

    private fun edgeStep(items: List<T>, topInset: Float, bottomInset: Float, zone: Float, maxStep: Float): Float {
        val key = draggingKey ?: return 0f
        val info = listState.layoutInfo
        val row = info.visibleItemsInfo.firstOrNull { it.key == key } ?: return 0f
        val step = edgeScrollStep(
            rowTop = row.offset + offsetY,
            rowBottom = row.offset + offsetY + row.size,
            visibleTop = topInset,
            visibleBottom = info.viewportEndOffset - bottomInset,
            travel = travel,
            zone = zone,
            maxStep = maxStep,
        )
        // A row already at that end of the list has nowhere further to go.
        val end = if (step < 0f) items.firstOrNull() else items.lastOrNull()
        return if (end == null || keyOf(end) == key) 0f else step
    }

    /** Scrolls while the dragged row is held at an edge, taking the row along. */
    suspend fun autoScroll(
        items: () -> List<T>,
        topInset: () -> Float,
        bottomInset: () -> Float,
        zone: Float,
        maxStep: Float,
        onReorder: (List<T>) -> Unit,
    ) {
        fun step() = edgeStep(items(), topInset(), bottomInset(), zone, maxStep)
        snapshotFlow { step() != 0f }.collectLatest { atEdge ->
            while (atEdge) {
                withFrameNanos { }
                val wanted = step()
                val scrolled = if (wanted == 0f) 0f else listState.dispatchRawDelta(wanted)
                if (scrolled == 0f) break
                move(items(), scrolled)?.let(onReorder)
            }
        }
    }
}

/** Runs [RowDragState.autoScroll] for as long as a row is being dragged. */
@Composable
internal fun <T> RowDragAutoScroll(
    drag: RowDragState<T>,
    items: () -> List<T>,
    topInsetPx: Float,
    bottomInsetPx: Float,
    onReorder: (List<T>) -> Unit,
) {
    val density = LocalDensity.current
    val latestItems by rememberUpdatedState(items)
    val latestTop by rememberUpdatedState(topInsetPx)
    val latestBottom by rememberUpdatedState(bottomInsetPx)
    val latestOnReorder by rememberUpdatedState(onReorder)
    val key = drag.draggingKey
    LaunchedEffect(drag, key) {
        if (key == null) return@LaunchedEffect
        with(density) {
            drag.autoScroll(
                items = { latestItems() },
                topInset = { latestTop },
                bottomInset = { latestBottom },
                zone = 48.dp.toPx(),
                maxStep = 10.dp.toPx(),
                onReorder = { latestOnReorder(it) },
            )
        }
    }
}

/**
 * Keeps a lazy item composed while [pinned], even scrolled out of view: the drag gesture lives in the
 * row and would be cancelled with it.
 */
@Composable
internal fun PinLazyItemWhile(pinned: Boolean) {
    val container = LocalPinnableContainer.current
    DisposableEffect(pinned, container) {
        val handle = if (pinned) container?.pin() else null
        onDispose { handle?.release() }
    }
}
