// @ai-generated
package com.bayaan.nativeapp.share

import android.app.Application
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.RewayahId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Share names and quotes the verses of a non-Hafs rewayah in its own units. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class RewayahVerseShareTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun unit(ayah: Int, words: IntRange, hafsKeys: List<String>, surah: Int = 2) = FfiVerseUnit(
        rewayah = FfiRewayahId.WARSH,
        surah = surah.toUShort(),
        ayah = ayah.toUShort(),
        key = "$surah:$ayah",
        index = 0u,
        firstWordId = words.first.toUInt(),
        lastWordId = words.last.toUInt(),
        hafsKeys = hafsKeys,
        anchorKey = hafsKeys.first(),
    )

    @Test
    fun joinedAndDividedVersesUseExactlyTheirOwnWords() {
        // Verse 1 joins Hafs 2:1 and 2:2; verses 2 and 3 divide Hafs 2:3.
        val units = listOf(
            unit(1, 1..4, listOf("2:1", "2:2")),
            unit(2, 5..6, listOf("2:3")),
            unit(3, 7..8, listOf("2:3")),
        )
        val slots = mapOf(
            "2:1" to listOf(RewayahWordSlot(1, 1, "a"), RewayahWordSlot(2, 2, "")),
            "2:2" to listOf(RewayahWordSlot(3, 1, "b"), RewayahWordSlot(4, 2, "\u06DD١")),
            "2:3" to listOf(
                RewayahWordSlot(5, 1, "c"),
                RewayahWordSlot(6, 2, "d \u06DD٢"),
                RewayahWordSlot(7, 3, "e"),
                RewayahWordSlot(8, 4, "\u06DD٣"),
            ),
        )
        val bySurah = mapOf(2 to units)
        fun select(unitKeys: List<String>, hafsKeys: List<String>) =
            RewayahVerseText.selectUnits(bySurah, unitKeys, hafsKeys)
                .map { RewayahVerseText.toVerse(it, units) { key -> slots.getValue(key) } }

        assertEquals(listOf("a b \u06DD١"), select(emptyList(), listOf("2:1")).map { it.text })
        assertEquals(listOf("c d \u06DD٢", "e \u06DD٣"), select(emptyList(), listOf("2:3")).map { it.text })

        val second = select(listOf("2:3"), listOf("2:3"))
        assertEquals(listOf("e \u06DD٣"), second.map { it.text })
        assertNull("Half a Hafs verse is not that Hafs verse", second.single().wholeHafsKey)
        assertEquals(
            "Translation of all of Hafs 2:3, which Warsh divides between verses 2:2 and 2:3.",
            RewayahVerseText.dividedVerseNote(RewayahVerseText.hafsParts(second).single(), "Warsh"),
        )
        val both = select(emptyList(), listOf("2:3"))
        assertTrue(RewayahVerseText.hafsParts(both).single().dividedBetween.isEmpty())
        assertEquals("2:2\u20133", RewayahVerseText.rangeLabel(both))

        assertTrue("Unknown verse", select(listOf("2:9"), emptyList()).isEmpty())
        assertTrue("Not consecutive", select(listOf("2:1", "2:3"), emptyList()).isEmpty())
    }

    @Test
    fun aVerseKnowsWhereItEndsInsideAHafsVerse() {
        val units = listOf(unit(2, 5..6, listOf("2:3")), unit(3, 7..8, listOf("2:3")))
        val slots = (5L..8L).mapIndexed { index, id -> RewayahWordSlot(id, index + 1, "w$id") }
        val (first, second) = units.map { RewayahVerseText.toVerse(it, units) { slots } }
        assertEquals(2, first.lastWordPosition)
        assertNull("It reaches the end of the Hafs verse", second.lastWordPosition)
    }

    @Test
    fun fixedFormatCardsNameTheRewayah() {
        assertEquals("Al-Baqarah 2:253 · Warsh", ShareCardRenderer.aspectCitation("Al-Baqarah 2:253", "Warsh"))
        assertEquals("Al-Baqarah 2:255", ShareCardRenderer.aspectCitation("Al-Baqarah 2:255", null))
    }

    @Test
    fun verseTextsBreakLinesOnlyAfterAVerseNumber() {
        assertEquals("a \u06DD١\nb \u06DD٢", RewayahVerseText.joinVerseTexts(listOf("a \u06DD١", "", "b \u06DD٢")))
        assertEquals("a b \u06DD١", RewayahVerseText.joinVerseTexts(listOf("a", "b \u06DD١")))
        assertEquals(setOf(253, 254), RewayahVerseText.markedAyahs("a \u06DD٢٥٣ b \u06DD٢٥٤"))
    }

    @Test
    fun phraseTextDropsBlankSlotsAndMarkersOutsideHafs() {
        val slots = listOf(
            RewayahWordSlot(1, 1, "a"),
            RewayahWordSlot(2, 2, ""),
            RewayahWordSlot(3, 3, "c \u06DD٧"),
            RewayahWordSlot(4, 4, "\u06DD٨"),
        )
        assertEquals("a c", RewayahVerseText.phraseText(slots, 1, 4, isHafs = false))
        assertEquals("c \u06DD٧ \u06DD٨", RewayahVerseText.phraseText(slots, 3, 4, isHafs = true))
    }

    @Test
    fun shareCardsAndLinksUseTheWarshVerses() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("rewayah_share"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            // Hafs 2:200 + 2:201 is one Warsh verse, 2:199.
            val joined = hydrate(engine, surah = 2, ayahs = 200..201)
            assertEquals(listOf("2:199"), joined.verses.map { it.verseKey })
            assertTrue(joined.verses.single().text.endsWith("\u06DD١٩٩"))
            assertFalse(joined.verses.single().text.contains("٢٠٠"))
            assertEquals("Al-Baqarah 2:199", joined.verseRefText)
            assertEquals("2:200", joined.anchorKey)

            // One of its Hafs keys still shares the whole verse.
            val first = hydrate(engine, surah = 2, ayahs = 1..1)
            assertEquals(listOf("2:1"), first.verses.map { it.verseKey })
            assertEquals(setOf(1), RewayahVerseText.markedAyahs(first.verses.single().text))
            assertTrue(first.verses.single().text.split(' ').size > 5)

            // Warsh 1:7 is the second part of Hafs 1:7.
            val whole = hydrate(engine, surah = 1, ayahs = 7..7)
            assertEquals(listOf("1:6", "1:7"), whole.verses.map { it.verseKey })
            val part = hydrate(engine, surah = 1, ayahs = 7..7, text = whole.verses.last().text)
            assertEquals(listOf("1:7"), part.verses.map { it.verseKey })
            assertEquals("1:7:5", part.anchorKey)
            assertEquals(
                "https://app.thebayaan.com/quran/1/7?rewayah=warsh&word=5",
                RustShareCardBridge.anchorUrl(requireNotNull(part.anchorKey), false, "warsh"),
            )

            // The basmala is no Warsh verse: nothing is cited under a Hafs number.
            val basmala = hydrate(engine, surah = 1, ayahs = 1..1)
            assertTrue(basmala.verses.isEmpty())
            assertFalse(basmala.verseRefText.any { it.isDigit() })
        }
    }

    @Test
    fun hafsShareAsTextKeepsTheVerseNumber() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("hafs_share_text"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val presenter = StudioShareCardPresenter(
                context = ApplicationProvider.getApplicationContext<Context>(),
                engineProvider = { session.nativeEngine.engine },
            )
            val message = presenter.formattedShareText(
                ShareCardPresentationRequest(
                    surahNumber = 2,
                    surahName = "Al-Baqarah",
                    ayahStart = 255,
                    arabicText = "ٱللَّهُ لَآ إِلَٰهَ إِلَّا هُوَ",
                ),
            )
            assertEquals(2, message.split("\u06DD٢٥٥").size)
        }
    }

    /** Every verse of every rewayah: its own marker once, at its end, and no word lost or repeated. */
    @Test
    fun everyVerseOfEveryRewayahHoldsItsOwnWordsAndNumber() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("rewayah_all"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val counts = RewayahId.entries.filter { it != RewayahId.HAFS }.associateWith { rewayah ->
                (1..114).sumOf { surah -> checkSurah(engine, rewayah, surah) }
            }
            assertEquals(6214, counts[RewayahId.WARSH])
            assertEquals(6214, counts[RewayahId.QALUN])
            assertEquals(6217, counts[RewayahId.DURI])
            assertEquals(6217, counts[RewayahId.SUSI])
            assertEquals(6236, counts[RewayahId.SHUBAH])
            assertEquals(6220, counts[RewayahId.BAZZI])
            assertEquals(6220, counts[RewayahId.QUNBUL])
        }
    }

    private fun checkSurah(engine: BayaanEngine, rewayah: RewayahId, surah: Int): Int {
        val units = engine.rewayahVerseUnitsForSurah(rewayah.toFfiRewayah(), surah.toUShort())
        val hafsCount = engine.surah(surah.toUShort()).versesCount.toInt()
        val slots = (1..hafsCount).associate { ayah ->
            "$surah:$ayah" to engine.mushafVerseWords(
                FfiMushafScript.MADANI1421,
                rewayah.toFfiRewayah(),
                FfiVerseKey(surah.toUShort(), ayah.toUShort()),
            ).map { RewayahWordSlot(it.id.toLong(), it.position.toInt(), it.text) }
        }
        val verses = units.map { RewayahVerseText.toVerse(it, units) { key -> slots.getValue(key) } }
        for (verse in verses) {
            assertEquals("$rewayah ${verse.key}", setOf(verse.ayah), RewayahVerseText.markedAyahs(verse.text))
            assertTrue("$rewayah ${verse.key}", verse.text.last() in '\u0660'..'\u0669')
        }
        val unitsStart = units.first().firstWordId.toLong()
        assertEquals(
            "$rewayah $surah",
            slots.values.flatten().filter { it.id >= unitsStart && it.text.isNotBlank() }.joinToString(" ") { it.text },
            verses.joinToString(" ") { it.text },
        )
        return verses.size
    }

    private fun hydrate(
        engine: BayaanEngine,
        surah: Int,
        ayahs: IntRange,
        text: String = "",
    ): StudioShareCardInput = StudioShareCardInput.hydrateOffMain(
        content = ShareCardContent(
            surahNumber = surah,
            surahName = if (surah == 1) "Al-Fatihah" else "Al-Baqarah",
            ayahStart = ayahs.first,
            ayahEnd = ayahs.last,
            arabicText = text,
        ),
        rewayah = RewayahId.WARSH,
        rewayahShortLabel = "Warsh",
        includeBasmallah = false,
        engine = engine,
    ).second
}
