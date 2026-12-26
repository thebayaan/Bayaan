package com.bayaan.nativeapp.media

/**
 * Decides when an ambient loop blends into its next repeat (`AmbientAudioService.ts`): the standby
 * player starts silently [PRE_BUFFER_MS] before the end and the two trade places over
 * [CROSSFADE_DURATION_MS], beginning [CROSSFADE_WINDOW_MS] before the end. Holds no player, so the
 * timing can be tested on its own.
 */
internal class AmbientLoopCrossfade {

    enum class Action { NONE, START_STANDBY, SWAP }

    private var standbyStarted = false
    private var crossfadeStartedAtMs: Long? = null

    /** `0f` while only the active player is heard, `1f` when the standby has taken over. */
    var progress: Float = 0f
        private set

    val isCrossfading: Boolean
        get() = crossfadeStartedAtMs != null

    /** @param remainingMs time left in the active player, or `null` while its duration is unknown. */
    fun tick(remainingMs: Long?, nowMs: Long): Action {
        val startedAt = crossfadeStartedAtMs
        if (startedAt != null) {
            progress = ((nowMs - startedAt).toFloat() / CROSSFADE_DURATION_MS).coerceIn(0f, 1f)
            return if (progress >= 1f) Action.SWAP else Action.NONE
        }
        if (remainingMs == null || remainingMs > PRE_BUFFER_MS) return Action.NONE
        if (remainingMs <= CROSSFADE_WINDOW_MS) crossfadeStartedAtMs = nowMs
        if (standbyStarted) return Action.NONE
        standbyStarted = true
        return Action.START_STANDBY
    }

    /** How long to wait before the next [tick]. */
    fun nextTickDelayMs(remainingMs: Long?): Long = when {
        isCrossfading -> CROSSFADE_STEP_MS
        remainingMs == null -> UNKNOWN_DURATION_POLL_MS
        remainingMs <= PRE_BUFFER_MS -> NEAR_END_POLL_MS
        else -> (remainingMs - PRE_BUFFER_MS).coerceAtLeast(NEAR_END_POLL_MS)
    }

    fun reset() {
        standbyStarted = false
        crossfadeStartedAtMs = null
        progress = 0f
    }

    companion object {
        const val PRE_BUFFER_MS: Long = 6_000L
        const val CROSSFADE_WINDOW_MS: Long = 3_000L
        const val CROSSFADE_DURATION_MS: Long = 2_500L
        const val CROSSFADE_STEP_MS: Long = 25L
        const val NEAR_END_POLL_MS: Long = 50L
        const val UNKNOWN_DURATION_POLL_MS: Long = 250L
    }
}
