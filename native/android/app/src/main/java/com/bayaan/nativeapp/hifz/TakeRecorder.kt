package com.bayaan.nativeapp.hifz

import com.bayaan.core.models.RecitationTakePeek
import com.bayaan.core.models.RecitationTakeStall

/** The word the reader said last. */
data class HifzCurrentWord(
    val surah: Int,
    val ayah: Int,
    /** 0-based Tilawa word index inside `(surah, ayah)`. */
    val word: Int,
    val totalWords: Int,
)

/** How one word of a take stands, with the text's visibility and the time when it was settled. */
internal data class JudgedWord(
    val surah: Int,
    val ayah: Int,
    val word: Int,
    val status: HifzWordStatus,
    val hidden: Boolean,
    val atMs: Long,
)

/**
 * One take as events, never audio (`take.ts`): the words heard, the ayat recited, the pauses and the
 * peeks. Words are kept by their place in the Quran, because the engine's word indexes start again
 * whenever the reader goes elsewhere.
 */
internal class TakeRecorder(private val nowMs: () -> Long) {

    private data class Place(val surah: Int, val ayah: Int, val word: Int)

    private val lock = Any()
    private val judged = LinkedHashMap<Place, JudgedWord>()

    /** Words settled before that the reader went back to: they count again when repeated. */
    private val reopened = HashSet<Place>()
    private val ayahLengths = HashMap<HifzVerseRef, Int>()
    private val recited = LinkedHashSet<HifzVerseRef>()
    private val stallList = ArrayList<RecitationTakeStall>()
    private val peekList = ArrayList<RecitationTakePeek>()
    private var cursor: HifzCurrentWord? = null
    private var cursorAtMs = 0L
    private var startedHidden = false

    /** The text was hidden when the take started. */
    val isHiddenAtStart: Boolean get() = synchronized(lock) { startedHidden }
    val currentWord: HifzCurrentWord? get() = synchronized(lock) { cursor }
    val words: List<JudgedWord> get() = synchronized(lock) { judged.values.toList() }
    val recitedAyat: List<HifzVerseRef> get() = synchronized(lock) { recited.toList() }
    val stalls: List<RecitationTakeStall> get() = synchronized(lock) { stallList.toList() }
    val peeks: List<RecitationTakePeek> get() = synchronized(lock) { peekList.toList() }

    fun start(hidden: Boolean) = synchronized(lock) {
        judged.clear()
        reopened.clear()
        ayahLengths.clear()
        recited.clear()
        stallList.clear()
        peekList.clear()
        cursor = null
        cursorAtMs = 0L
        startedHidden = hidden
    }

    /** Learns the ayah lengths of a passage, which always holds whole ayat. */
    fun onPassage(words: List<HifzWordState>) = synchronized(lock) {
        for (w in words) {
            val ayah = HifzVerseRef(w.surah, w.ayah)
            ayahLengths[ayah] = maxOf(ayahLengths[ayah] ?: 0, w.wordInAyah + 1)
        }
    }

    fun onWords(updates: List<HifzWordState>, hidden: Boolean) = synchronized(lock) {
        for (w in updates) {
            val place = Place(w.surah, w.ayah, w.wordInAyah)
            when (w.status) {
                HifzWordStatus.PENDING, HifzWordStatus.CURRENT ->
                    if (place in judged) reopened.add(place)
                HifzWordStatus.REVEALED, HifzWordStatus.MISTAKE, HifzWordStatus.SKIPPED -> {
                    val isRepeated = reopened.remove(place)
                    val before = judged[place]
                    if (before?.status == w.status && !isRepeated) continue
                    judged[place] = JudgedWord(w.surah, w.ayah, w.wordInAyah, w.status, hidden, nowMs())
                    // A check that ends later changes a word's status, not the reader's place.
                    val wasHeard = before != null && before.status != HifzWordStatus.SKIPPED && !isRepeated
                    if (w.status != HifzWordStatus.SKIPPED && !wasHeard) moveTo(w)
                }
            }
        }
    }

    /**
     * Takes the engine's outcome of the whole take, at its end. It knows words that no update brought, and
     * leaves out those it had taken for heard and took back. A word known here keeps its time and whether the
     * text was hidden, which the engine does not say.
     */
    fun settle(outcome: List<HifzWordState>, hidden: Boolean) = synchronized(lock) {
        val settled = outcome.filter { it.status != HifzWordStatus.PENDING && it.status != HifzWordStatus.CURRENT }
        judged.keys.retainAll(settled.mapTo(HashSet()) { Place(it.surah, it.ayah, it.wordInAyah) })
        for (w in settled) {
            val place = Place(w.surah, w.ayah, w.wordInAyah)
            judged[place] = judged[place]?.copy(status = w.status)
                ?: JudgedWord(w.surah, w.ayah, w.wordInAyah, w.status, hidden, nowMs())
        }
        reopened.clear()
    }

    fun onPeek(at: HifzRevealedThrough, kind: String) = synchronized(lock) {
        peekList.add(
            RecitationTakePeek(
                surah = at.surah.toUShort(),
                ayah = at.ayah.toUShort(),
                kind = kind,
                atMs = nowMs(),
            ),
        )
    }

    private fun moveTo(w: HifzWordState) {
        val previous = cursor
        val now = nowMs()
        val total = ayahLengths[HifzVerseRef(w.surah, w.ayah)] ?: (w.wordInAyah + 1)
        if (previous != null && previous.surah == w.surah && previous.ayah == w.ayah) {
            val gap = now - cursorAtMs
            if (w.wordInAyah > previous.word &&
                previous.word < previous.totalWords - 1 &&
                gap in STALL_MS..STALL_MAX_MS
            ) {
                stallList.add(
                    RecitationTakeStall(
                        surah = w.surah.toUShort(),
                        ayah = w.ayah.toUShort(),
                        wordIndex = (previous.word + 1).toUShort(),
                        durationMs = gap.toULong(),
                        atMs = now,
                    ),
                )
            }
        } else if (previous != null && previous.isFollowedBy(w)) {
            // The ayah's last words may go unheard; going on to the next one still ends it.
            val length = previous.totalWords
            val heard = (0 until length).count { index ->
                judged[Place(previous.surah, previous.ayah, index)]
                    ?.let { it.status != HifzWordStatus.SKIPPED } == true
            }
            if (heard * 2 >= length) recited.add(HifzVerseRef(previous.surah, previous.ayah))
        }
        cursor = HifzCurrentWord(w.surah, w.ayah, w.wordInAyah, total)
        cursorAtMs = now
        if (w.wordInAyah == total - 1) recited.add(HifzVerseRef(w.surah, w.ayah))
    }

    private fun HifzCurrentWord.isFollowedBy(w: HifzWordState): Boolean =
        if (surah == w.surah) w.ayah == ayah + 1 else w.surah == surah + 1 && w.ayah == 1

    private companion object {
        /** A pause this long before the next word of the same ayah is a stall. */
        const val STALL_MS = 3_000L

        /** Longer pauses are breaks (the phone was put down), not stalls. */
        const val STALL_MAX_MS = 20_000L
    }
}
