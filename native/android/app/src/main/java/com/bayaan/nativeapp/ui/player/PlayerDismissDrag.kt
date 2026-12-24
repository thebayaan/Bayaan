package com.bayaan.nativeapp.ui.player

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.unit.Velocity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** How far ahead a release is projected (`RELEASE_PROJECTION_S`). */
private const val RELEASE_PROJECTION_S = 0.2f

/** Longer than the shell's exit animation. */
private const val DISMISS_SETTLE_MS = 700L

/** Whether a player released [offset] px down, moving at [velocity] px/s, stays open (`PlayerSurface.onDragEnd`). */
internal fun playerStaysOpen(offset: Float, velocity: Float, height: Float): Boolean {
    if (height <= 0f) return true
    val progress = 1f - offset / height
    return progress - velocity * RELEASE_PROJECTION_S / height > 0.5f
}

/** Moves the player down with the finger and closes it, or springs it back, on release. */
@Stable
internal class PlayerDismissDrag(
    private val scope: CoroutineScope,
    private val onDismiss: () -> Unit,
) {
    var offset by mutableFloatStateOf(0f)
        private set
    var height: Float = 0f
    private var settling: Job? = null

    /** Moves by [delta] px and returns how much of it was used. */
    fun dragBy(delta: Float): Float {
        settling?.cancel()
        val next = (offset + delta).coerceIn(0f, height.coerceAtLeast(0f))
        val used = next - offset
        offset = next
        return used
    }

    fun release(velocity: Float) {
        settling?.cancel()
        if (offset <= 0f) return
        val staysOpen = playerStaysOpen(offset, velocity, height)
        settling = scope.launch {
            if (!staysOpen) {
                onDismiss()
                // Reached only if the player was opened again before it had gone.
                delay(DISMISS_SETTLE_MS)
            }
            Animatable(offset).animateTo(0f) { offset = value }
        }
    }

    /** Takes a downward drag that the list, already at its top, has no use for. */
    val listConnection: NestedScrollConnection = object : NestedScrollConnection {
        override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset =
            if (source == NestedScrollSource.UserInput && offset > 0f && available.y < 0f) {
                Offset(0f, dragBy(available.y))
            } else {
                Offset.Zero
            }

        override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset =
            if (source == NestedScrollSource.UserInput && available.y > 0f) {
                Offset(0f, dragBy(available.y))
            } else {
                Offset.Zero
            }

        override suspend fun onPreFling(available: Velocity): Velocity {
            if (offset <= 0f) return Velocity.Zero
            release(available.y)
            return available
        }
    }
}

@Composable
internal fun rememberPlayerDismissDrag(onDismiss: () -> Unit): PlayerDismissDrag {
    val scope = rememberCoroutineScope()
    val latestOnDismiss by rememberUpdatedState(onDismiss)
    return remember(scope) { PlayerDismissDrag(scope) { latestOnDismiss() } }
}

/** Lets a drag that starts on this card move the player. */
@Composable
internal fun Modifier.playerDismissHandle(drag: PlayerDismissDrag): Modifier = draggable(
    state = rememberDraggableState { drag.dragBy(it) },
    orientation = Orientation.Vertical,
    onDragStopped = { velocity -> drag.release(velocity) },
)
