// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MushafRangeNumberingTest {

    private fun unit(ayah: Int, vararg hafs: Int) =
        RangeUnit(VerseKey(2, ayah), VerseKey(2, hafs.first()), VerseKey(2, hafs.last()))

    /** Warsh-like: 2:1 joins Hafs 1 and 2, and Hafs 5 is divided into 4 and 5. */
    private val numbering = RangeNumbering(
        mapOf(2 to listOf(unit(1, 1, 2), unit(2, 3), unit(3, 4), unit(4, 5), unit(5, 5), unit(6, 6))),
        isHafsFallback = false,
    )

    @Test
    fun theGridOffersTheRewayahsOwnVerses() {
        assertEquals((1..6).map { VerseKey(2, it) }, numbering.verses(2))
    }

    @Test
    fun hafsDefaultsBecomeTheVersesThatHoldThem() {
        assertEquals(VerseKey(2, 1), numbering.startFor(VerseKey(2, 2)))
        assertEquals(VerseKey(2, 4), numbering.startFor(VerseKey(2, 5)))
        assertEquals(VerseKey(2, 5), numbering.endFor(VerseKey(2, 5)))
    }

    @Test
    fun anUnnumberedBasmalaStartsAtTheFirstVerse() {
        val fatihah = RangeNumbering(
            mapOf(1 to listOf(RangeUnit(VerseKey(1, 1), VerseKey(1, 2), VerseKey(1, 2)))),
            isHafsFallback = false,
        )
        assertEquals(VerseKey(1, 1), fatihah.startFor(VerseKey(1, 1)))
        assertNull(fatihah.endFor(VerseKey(1, 1)))
    }

    @Test
    fun playGetsTheHafsVersesTheRangeCovers() {
        assertEquals(VerseKey(2, 1) to VerseKey(2, 4), numbering.hafsRange(VerseKey(2, 1), VerseKey(2, 3)))
        assertNull(numbering.hafsRange(VerseKey(2, 1), VerseKey(2, 99)))
    }

    @Test
    fun aVerseChosenInTheRewayahOpensThePickersOnItself() {
        // Hafs 5 is 4 and 5 here; from the Hafs verse alone the first would be taken.
        assertEquals(VerseKey(2, 4), numbering.startFor(VerseKey(2, 5)))
        assertEquals(VerseKey(2, 5), numbering.ownVerse(VerseKey(2, 5)))
        assertNull(numbering.ownVerse(VerseKey(2, 99)))
        assertNull(RangeNumbering.HafsFallback.ownVerse(VerseKey(2, 5)))
    }

    @Test
    fun playAlsoGetsThePickedVersesOfTheRewayah() {
        assertEquals(listOf("2:5"), numbering.unitKeys(VerseKey(2, 5), VerseKey(2, 5)))
        assertEquals(listOf("2:4", "2:5"), numbering.unitKeys(VerseKey(2, 4), VerseKey(2, 5)))
        assertEquals(emptyList<String>(), RangeNumbering.HafsFallback.unitKeys(VerseKey(2, 4), VerseKey(2, 5)))
    }

    @Test
    fun aPickMadeInHafsNumbersIsNotReadAsTheRewayahsOwn() {
        val saved = RangeNumbering.HafsFallback.save(VerseKey(2, 5))
        assertNull(numbering.restore(saved))
        assertEquals(VerseKey(2, 5), RangeNumbering.HafsFallback.restore(saved))
        assertEquals(VerseKey(2, 3), numbering.restore(numbering.save(VerseKey(2, 3))))
        assertEquals(2, savedVerseSurah(saved))
    }

    @Test
    fun aVerseUnitKeepsItsFirstAndLastHafsVerse() {
        val ffi = FfiVerseUnit(
            rewayah = FfiRewayahId.WARSH,
            surah = 2u,
            ayah = 1u,
            key = "2:1",
            index = 0u,
            firstWordId = 1u,
            lastWordId = 9u,
            hafsKeys = listOf("2:1", "2:2"),
            anchorKey = "2:1",
        )
        assertEquals(RangeUnit(VerseKey(2, 1), VerseKey(2, 1), VerseKey(2, 2)), ffi.toRangeUnit())
    }

    // ── Reciter search ───────────────────────────────────────────────────────

    private fun option(id: String, name: String, arabic: String, rewayah: RewayahId) = MushafReciterOption(
        rewayatId = id,
        reciterName = name,
        reciterNameArabic = arabic,
        rewayahId = rewayah,
        rewayahName = rewayah.displayName,
        style = RecitationStyle.MURATTAL,
    )

    private val options = listOf(
        option("a", "Mahmoud Khalil Al-Husary", "محمود خليل الحصري", RewayahId.HAFS),
        option("b", "Mahmoud Khalil Al-Husary", "محمود خليل الحصري", RewayahId.WARSH),
        option("c", "Ahmad Al-Ajmi", "أحمد العجمي", RewayahId.HAFS),
    )

    private fun search(query: String, similar: List<String> = emptyList()) =
        searchReciterOptions(options, query, { it.rewayahId?.shortLabel }, similar).map { it.rewayatId }

    @Test
    fun recitersAreFoundByNameInEitherLanguageAndByRewayah() {
        assertEquals(listOf("a", "b", "c"), search(""))
        assertEquals(listOf("a", "b"), search("al husary"))
        assertEquals(listOf("b"), search("husary warsh"))
        assertEquals(listOf("c"), search("احمد"))
        assertEquals(emptyList<String>(), search("zzz"))
        assertEquals(emptyList<String>(), search("--"))
    }

    @Test
    fun misspelledNamesComeFromTheCatalogueSearch() {
        assertEquals(listOf("c"), search("ajmy", similar = listOf("c", "missing")))
        assertEquals(listOf("a", "b"), search("husary", similar = listOf("b")))
    }

    @Test
    fun aHafsRangeOpensOnTheVersesThatBeginAndEndWithIt() {
        fun holding(from: Int, to: Int, recited: Int? = null) =
            numbering.rangeHolding(VerseKey(2, from) to VerseKey(2, to), recited?.let { VerseKey(2, it) })
                .let { it.first.ayah to it.second.ayah }
        assertEquals(1 to 1, holding(2, 2))
        assertEquals(1 to 1, holding(1, 2))
        assertEquals(2 to 5, holding(3, 5))
        // Hafs 5 is two verses here: the one being recited, else the first.
        assertEquals(4 to 4, holding(5, 5))
        assertEquals(5 to 5, holding(5, 5, recited = 5))
        assertEquals(4 to 4, holding(5, 5, recited = 2))
        assertEquals(VerseKey(2, 5) to VerseKey(2, 6), RangeNumbering.Hafs.rangeHolding(VerseKey(2, 5) to VerseKey(2, 6)))
    }

    @Test
    fun aRunningRangeReopensOnThePartOfAHafsVerseItWasStartedWith() {
        val part = VerseKey(2, 4) to VerseKey(2, 4)
        val hafs = VerseKey(2, 5) to VerseKey(2, 5)
        assertEquals(part, numbering.ownRange(part, hafs))
        // Left over from another range, or nothing remembered.
        assertNull(numbering.ownRange(part, VerseKey(2, 3) to VerseKey(2, 5)))
        assertNull(numbering.ownRange(null, hafs))
        assertNull(RangeNumbering.Hafs.ownRange(part, hafs))
    }

    @Test
    fun aVerseBeyondTheHafsCountIsAVerseOfItsRewayah() {
        // Warsh divides 106:4; Hafs has no 106:5.
        assertEquals(VerseKey(106, 5), unitVerseKeyOrNull("106:5"))
        assertNull(unitVerseKeyOrNull("106"))
    }
}
