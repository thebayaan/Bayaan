package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.ui.components.LocalPageCovered
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.map

/*
 * The position moves on twenty times a second while a surah plays, and the word and the verse with it. A
 * screen that reads the whole player state is composed again each time, so screens take the state without
 * them, and what shows the position asks for it itself.
 */

/** Steps of a progress line: finer than the pixels of a phone's width. */
internal const val PROGRESS_STEPS = 2_000

/** For the full player, which lights the recited verse, and gets the position beside this state. */
internal fun PlayerUiState.withoutPosition(): PlayerUiState = copy(
    positionMs = 0L,
    activeWordPosition = null,
    miniPlayer = miniPlayer.withoutPosition(),
)

/** For every other screen: what plays and how, but not where it is. */
internal fun PlayerUiState.withoutPlace(): PlayerUiState = withoutPosition().copy(
    activeVerseKey = null,
    activeMappedAyah = null,
    recitedAyah = null,
    isInBasmalaIntro = false,
)

/** Without the verse as well: no small player names it. */
internal fun MiniPlayerState.withoutPosition(): MiniPlayerState = copy(positionMs = 0L, activeVerseKey = null)

/** The player state for screens that do not show where the recitation is; see [withoutPlace]. */
@Composable
internal fun PlayerBridge.collectStateWithoutPlace(): State<PlayerUiState> {
    val states = remember(this) { uiState.map { it.withoutPlace() }.distinctUntilChanged() }
    return states.collectAsStateWithLifecycle(initialValue = remember(this) { uiState.value.withoutPlace() })
}

/** The player state for the full player; see [withoutPosition]. */
@Composable
internal fun PlayerBridge.collectStateWithoutPosition(): State<PlayerUiState> {
    val states = remember(this) { uiState.map { it.withoutPosition() }.distinctUntilChanged() }
    return states.collectAsStateWithLifecycle(initialValue = remember(this) { uiState.value.withoutPosition() })
}

@Composable
internal fun PlayerBridge.collectMiniPlayerWithoutPosition(): State<MiniPlayerState> {
    val states = remember(this) { miniPlayerState.map { it.withoutPosition() }.distinctUntilChanged() }
    return states.collectAsStateWithLifecycle(
        initialValue = remember(this) { miniPlayerState.value.withoutPosition() },
    )
}

/** The part of [durationMs] that has played, in [PROGRESS_STEPS] steps, so that a tick nobody could see changes nothing. */
internal fun steppedProgress(positionMs: Long, durationMs: Long): Float {
    val step = (PlayerFormat.progress(positionMs, durationMs) * PROGRESS_STEPS).toInt()
    return step.toFloat() / PROGRESS_STEPS
}

/**
 * The position of the main track in steps a small progress line can show, four a second at most. Its
 * `durationMs` comes with it.
 */
@Composable
internal fun PlayerBridge.collectSteppedTiming(): State<Pair<Long, Long>> {
    val isCovered = LocalPageCovered.current
    val timings = remember(this, isCovered) {
        // Behind the full player nobody sees the line: it stands until the page is in front again.
        if (isCovered) emptyFlow() else uiState.map { it.steppedTiming() }.distinctUntilChanged()
    }
    return timings.collectAsStateWithLifecycle(initialValue = remember(this) { uiState.value.steppedTiming() })
}

internal fun PlayerUiState.steppedTiming(): Pair<Long, Long> {
    val step = (durationMs / 1_000L).coerceIn(50L, 250L)
    return (positionMs - positionMs % step) to durationMs
}
