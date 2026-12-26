package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.nativeapp.core.model.VerseKey

/**
 * What a screen outside the reader wants the reader it opens next to flash: the reader's route names
 * only the verse.
 */
object MushafSearchFlash {
    /**
     * @param wordPositions words a search matched; none means the whole verse
     * @param plays the reader also starts the recitation there, or asks for a reciter first
     * @param anchor where a saved mark was made, `"S:A"` or `"S:A:W"`: the part of the verse to flash
     */
    internal data class Offer(val verse: VerseKey, val wordPositions: Set<Int>, val anchor: String?, val plays: Boolean)

    private var pending: Offer? = null

    /** Called just before opening [verse]. */
    fun offer(verse: VerseKey, wordPositions: Collection<Int>, anchor: String? = null, plays: Boolean = false) {
        pending = Offer(verse, wordPositions.toSet(), anchor, plays)
    }

    /** What was offered for [verse]. Whatever was offered is gone after one reader has opened. */
    internal fun take(verse: VerseKey): Offer? = pending?.takeIf { it.verse == verse }.also { pending = null }
}
