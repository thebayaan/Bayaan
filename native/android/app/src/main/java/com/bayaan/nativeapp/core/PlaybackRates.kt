package com.bayaan.nativeapp.core

/** The rates the players take (`store/mushafPlayerStore.ts`, `ExpoAudioService.ts`): a quarter speed up to 2x. */
object PlaybackRates {
    const val SLOWEST: Float = 0.25f
    const val FASTEST: Float = 2.0f

    /** What verse playback offers (`MushafPlayerOptionsSheet.tsx`, `MushafRepeatOptionsSheet.tsx`). */
    val verse: List<Float> = listOf(SLOWEST, 0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, FASTEST)

    /** [rate] within what the players take. */
    fun clamp(rate: Float): Float = rate.coerceIn(SLOWEST, FASTEST)
}
