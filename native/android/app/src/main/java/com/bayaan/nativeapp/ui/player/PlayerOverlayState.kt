package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Immutable

/** Control sheets the Full Player can host. */
enum class PlayerSheet { SPEED, SLEEP_TIMER, REPEAT_STUDIO, AMBIENT, OPTIONS }

/** The exact 7 control buttons of the Full Player card, in production order. */
enum class PlayerControlButton {
    MUSHAF_LAYOUT,
    SPEED,
    REPEAT,
    SLEEP_TIMER,
    AMBIENT,
    FOLLOW_ALONG,
    QUEUE;

    companion object {
        val inOrder: List<PlayerControlButton> = entries.toList()
    }
}

/** Opacity-fade duration (ms) of the immersive tap toggle that hides header + controls. */
const val IMMERSIVE_FADE_MS = 300

/** Pure UI state of the Full Player overlay (immersive mode, queue toggle, open control sheet). */
@Immutable
data class PlayerOverlayState(
    val immersive: Boolean = false,
    val showQueue: Boolean = false,
    val sheet: PlayerSheet? = null,
    val followAlongLocked: Boolean = true,
) {
    /** Header and control card are visible unless immersive. */
    val chromeVisible: Boolean get() = !immersive

    fun reduce(event: PlayerOverlayEvent): PlayerOverlayState = when (event) {
        // Tapping a verse toggles immersive; the queue list always keeps its chrome.
        PlayerOverlayEvent.ToggleImmersive ->
            if (showQueue || sheet != null) this else copy(immersive = !immersive)
        PlayerOverlayEvent.ToggleQueue -> copy(showQueue = !showQueue, immersive = false, sheet = null)
        is PlayerOverlayEvent.OpenSheet -> copy(sheet = event.sheet, immersive = false)
        PlayerOverlayEvent.CloseSheet -> copy(sheet = null)
        PlayerOverlayEvent.UserScrolled -> copy(followAlongLocked = false)
        PlayerOverlayEvent.ToggleFollowAlong -> copy(followAlongLocked = !followAlongLocked)
        PlayerOverlayEvent.LockFollowAlong -> copy(followAlongLocked = true)
    }

    /** What the system back button should do next; `null` means dismiss the player. */
    fun backTarget(): PlayerOverlayState? = when {
        sheet != null -> copy(sheet = null)
        showQueue -> copy(showQueue = false)
        immersive -> copy(immersive = false)
        else -> null
    }
}

@Immutable
sealed interface PlayerOverlayEvent {
    @Immutable data object ToggleImmersive : PlayerOverlayEvent
    @Immutable data object ToggleQueue : PlayerOverlayEvent
    @Immutable data class OpenSheet(val sheet: PlayerSheet) : PlayerOverlayEvent
    @Immutable data object CloseSheet : PlayerOverlayEvent
    /** The user manually scrolled the QuranView → follow-along unlocks. */
    @Immutable data object UserScrolled : PlayerOverlayEvent
    @Immutable data object ToggleFollowAlong : PlayerOverlayEvent
    @Immutable data object LockFollowAlong : PlayerOverlayEvent
}

/** Seek helpers for the `±15s` transport buttons. */
object SeekMath {
    const val SKIP_MS = 15_000L

    fun skipForward(positionMs: Long, durationMs: Long): Long =
        (positionMs + SKIP_MS).coerceIn(0L, durationMs.coerceAtLeast(0L))

    fun skipBackward(positionMs: Long, durationMs: Long): Long =
        (positionMs - SKIP_MS).coerceIn(0L, durationMs.coerceAtLeast(0L))
}

/** Which verse list the QuranView should show and where to scroll it. */
object QuranViewLogic {
    /** Index (0-based) of [activeAyah] in a surah list, header item offset included. */
    fun scrollIndexFor(activeAyah: Int?, versesCount: Int, headerItems: Int): Int? {
        val ayah = activeAyah ?: return null
        if (ayah !in 1..versesCount) return null
        return headerItems + ayah - 1
    }

    /** Basmala is shown above verse 1 except for Al-Fatihah (own ayah) and At-Tawbah. */
    fun showsBasmalaHeader(surah: Int): Boolean = surah != 1 && surah != 9
}
