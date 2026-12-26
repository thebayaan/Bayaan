// @ai-generated
package com.bayaan.nativeapp.hifz

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TakeRecorderTest {
    private var now = 0L
    private val recorder = TakeRecorder { now }.apply {
        start(hidden = false)
        onPassage(passage(ayah = 1, words = 4) + passage(ayah = 2, words = 10) + passage(ayah = 3, words = 3))
    }

    private fun passage(ayah: Int, words: Int) = List(words) { HifzWordState(it, 2, ayah, it, "") }

    private fun say(ayah: Int, vararg words: Int, status: HifzWordStatus = HifzWordStatus.REVEALED) =
        recorder.onWords(words.map { HifzWordState(it, 2, ayah, it, "", status) }, hidden = false)

    @Test
    fun anAyahIsRecitedAtItsLastWordOrWhenTheReaderGoesOnFromMostOfIt() {
        say(1, 0, 1, 2)
        assertTrue(recorder.recitedAyat.isEmpty())
        // The last word went unheard, but the next ayah began.
        say(2, 0)
        assertEquals(listOf(HifzVerseRef(2, 1)), recorder.recitedAyat)
        say(2, 1)
        say(3, 0, 1, 2)
        assertEquals("two words of ten are not the ayah", listOf(1, 3), recorder.recitedAyat.map { it.ayah })
    }

    @Test
    fun anAyahLeftOutIsNotRecited() {
        say(1, 0, 1, 2, 3)
        say(2, *IntArray(10) { it }, status = HifzWordStatus.SKIPPED)
        say(3, 0, 1, 2)
        assertEquals(listOf(1, 3), recorder.recitedAyat.map { it.ayah })
        assertEquals(3, recorder.currentWord?.ayah)
    }

    @Test
    fun theEnginesOutcomeCompletesTheTake() {
        now = 1_000
        say(1, 0, 1, 2)
        now = 9_000
        // 1 was judged wrong, 2 was taken back, 3 settled without an update.
        recorder.settle(
            listOf(
                HifzWordState(0, 2, 1, 0, "", HifzWordStatus.REVEALED),
                HifzWordState(1, 2, 1, 1, "", HifzWordStatus.MISTAKE),
                HifzWordState(3, 2, 1, 3, "", HifzWordStatus.REVEALED),
                HifzWordState(4, 2, 2, 0, "", HifzWordStatus.CURRENT),
            ),
            hidden = true,
        )
        assertEquals(
            listOf(
                JudgedWord(2, 1, 0, HifzWordStatus.REVEALED, hidden = false, atMs = 1_000),
                JudgedWord(2, 1, 1, HifzWordStatus.MISTAKE, hidden = false, atMs = 1_000),
                JudgedWord(2, 1, 3, HifzWordStatus.REVEALED, hidden = true, atMs = 9_000),
            ),
            recorder.words,
        )
    }

    @Test
    fun onlyAPauseOfThreeToTwentySecondsInsideAnAyahIsAStall() {
        say(2, 0)
        now += 2_999
        say(2, 1)
        now += 3_000
        say(2, 2)
        now += 20_001
        say(2, 3)
        assertEquals(listOf(2), recorder.stalls.map { it.wordIndex.toInt() })

        say(1, 3)
        now += 5_000
        say(2, 4)
        assertEquals("between ayat a pause is no stall", 1, recorder.stalls.size)
    }

    @Test
    fun aWordGoneBackToCountsAgainAndALateCheckDoesNotMoveTheReader() {
        say(1, 0, 1, 2)
        assertEquals(2, recorder.currentWord?.word)
        say(1, 1, status = HifzWordStatus.MISTAKE)
        assertEquals("a check that ended late", 2, recorder.currentWord?.word)
        assertEquals(HifzWordStatus.MISTAKE, recorder.words.single { it.word == 1 }.status)

        now = 9_000
        say(1, 0, 1, 2, status = HifzWordStatus.PENDING)
        say(1, 0)
        assertEquals(0, recorder.currentWord?.word)
        assertEquals(9_000L, recorder.words.single { it.word == 0 }.atMs)
        // Not said again, so still as it was judged.
        assertEquals(HifzWordStatus.MISTAKE, recorder.words.single { it.word == 1 }.status)
    }
}
