// @ai-generated
package com.bayaan.nativeapp.ui.study

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafLineType
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.ui.mushaf.VerseByVerseDisplayEntry
import com.bayaan.nativeapp.ui.mushaf.buildMushafVerse
import com.bayaan.nativeapp.ui.mushaf.hafsVerseKeys
import com.bayaan.nativeapp.ui.mushaf.markedRanges
import com.bayaan.nativeapp.ui.mushaf.rowIndexOf
import com.bayaan.nativeapp.ui.mushaf.wordAt
import com.bayaan.nativeapp.ui.player.buildPlayerRows
import com.bayaan.nativeapp.ui.player.loadPlayerRows
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Every Quran word on the verse lists and word grids, checked against the staged databases. */
class MushafWordsTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun withRepository(block: suspend (BayaanRepository) -> Unit) = runTest(timeout = 10.minutes) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            seedSampleTranslationsAndTafseer = false,
        ).use { block(it.repository) }
    }

    private suspend fun BayaanRepository.versesOf(rewayah: RewayahId, pages: Iterable<Int>): List<FfiReadingVerse> =
        pages.flatMap { page ->
            val projection = getVerseByVersePage(
                script = MushafScript.MADANI_1421,
                rewayah = rewayah,
                pageNumber = page,
                darkMode = false,
                tajweedEnabled = false,
                numbering = NumberingSystem.ARAB,
            )
            requireNotNull(projection) { "$rewayah page $page" }
                .entries.mapNotNull { (it as? FfiReadingEntry.Verse)?.verse }
        }

    private fun FfiReadingWord.slot() = verseKey.toAppModel() to dkPosition.toInt()

    /** Letters without the hamza and weak-letter seats, which the two databases spell differently. */
    private fun letters(text: String?): String =
        text.orEmpty().filter { it in '\u0628'..'\u063A' || it in '\u0641'..'\u0647' }

    @Test
    fun everyHafsWordIsDrawnOnceInTheMushafsTextWithItsOwnGloss() = withRepository { repo ->
        val verses = repo.versesOf(RewayahId.HAFS, 1..TOTAL_MUSHAF_PAGES)
        assertEquals(6_236, verses.size)
        var slots = 0
        for (verse in verses) {
            val key = verse.verseKey.toAppModel()
            val glosses = repo.getWbwWords(key, LanguageCode.EN)
            val content = verse.words.filter { !it.isAyahEnd }
            val pairs = pairWithGlosses(verse.words, glosses)
            assertEquals("$key", content, pairs.map { it.word })
            assertTrue("$key has a word without a gloss", pairs.all { it.gloss != null })
            assertEquals("$key", glosses.map { it.position }, pairs.mapNotNull { it.gloss?.position }.distinct())
            slots += pairs.size

            val shown = withMushafText(glosses, mapOf(key to verse.words))
            assertEquals("$key", content.joinToString(" ") { it.text }, shown.joinToString(" ") { it.textUthmani.orEmpty() })
            shown.zip(glosses).forEach { (word, gloss) ->
                assertEquals("$key:${word.position}", letters(gloss.textUthmani), letters(word.textUthmani))
            }
        }
        assertEquals(77_432, slots)
    }

    @Test
    fun everyRewayahRowsHoldEachWordOnceAndCoverEachHafsWordOnce() = withRepository { repo ->
        val hafs = repo.versesOf(RewayahId.HAFS, 1..TOTAL_MUSHAF_PAGES).associate { it.verseKey.toAppModel() to it.words }
        val hafsSlots = hafs.values.flatten().filter { !it.isAyahEnd }.map { it.slot() }
        for (rewayah in RewayahId.entries.filter { it != RewayahId.HAFS }) {
            val verses = repo.versesOf(rewayah, 1..TOTAL_MUSHAF_PAGES)
            val rows = verses.groupBy { it.verseKey.surah }.values.flatMap { buildPlayerRows(it) }
            // @ai-start
            // Against the page layout, which has each word once also when its verse crosses a page.
            val layout = (1..TOTAL_MUSHAF_PAGES).flatMap { page ->
                repo.getMushafPage(page, MushafScript.MADANI_1421, rewayah).lines
                    .filter { it.lineType == MushafLineType.AYAH }
                    .flatMap { it.words }
                    .filter { it.text.isNotBlank() }
                    .map { it.id }
            }
            val shown = rows.flatMap { it.words }.filter { !it.isAyahEnd }.map { it.wordId.toLong() }
            assertEquals("$rewayah repeats a word", shown.distinct(), shown)
            assertEquals("$rewayah", layout.toSet(), rows.flatMap { it.words }.mapTo(HashSet()) { it.wordId.toLong() })
            for (row in rows.filter { it.label != null }) {
                assertEquals("$rewayah ${row.key} repeats its end marker", 1, row.words.count { it.isAyahEnd })
            }
            // @ai-end

            val covered = rows.flatMap { row ->
                requireNotNull(hafsPartsOf(row.words, hafs)) { "$rewayah ${row.key}" }
                    .flatMap { it.words }
                    .filter { !it.isAyahEnd }
                    .map { it.slot() }
            }
            assertEquals("$rewayah", hafsSlots, covered)
            val translated = rows.flatMap { it.translationKeys }
            assertEquals("$rewayah repeats a translation", translated.distinct(), translated)
            assertEquals("$rewayah", hafs.keys, translated.toSet())
        }
    }

    @Test
    fun warshRowsKeepTheirOwnWordsAndGlosses() = withRepository { repo ->
        val hafs = repo.loadHafsWords(listOf(VerseKey(1, 7), VerseKey(2, 1), VerseKey(2, 2)))
        val fatiha = repo.loadPlayerRows(RustQuranMetadata.surahById(1)!!, RewayahId.WARSH, false, false)
        assertEquals(listOf(null, "1:1", "1:2", "1:3", "1:4", "1:5", "1:6", "1:7"), fatiha.map { it.label })

        val first = fatiha.single { it.label == "1:6" }
        val second = fatiha.single { it.label == "1:7" }
        fun positions(words: List<FfiReadingWord>) =
            hafsPartsOf(words, hafs)!!.single().words.filter { !it.isAyahEnd }.map { it.qulPosition.toInt() }
        assertEquals((1..4).toList(), positions(first.words))
        assertEquals((5..9).toList(), positions(second.words))
        assertEquals(listOf(VerseKey(1, 7)), first.translationKeys)
        assertEquals(emptyList<VerseKey>(), second.translationKeys)
        assertEquals(listOf("1:6", "1:7"), second.dividedParts.single().dividedBetween)

        val merged = repo.loadPlayerRows(RustQuranMetadata.surahById(2)!!, RewayahId.WARSH, false, false).first()
        assertEquals("2:1", merged.label)
        assertEquals(listOf(VerseKey(2, 1), VerseKey(2, 2)), merged.hafsKeys)
        assertTrue(hafsPartsOf(merged.words, hafs)!!.all { it.isWholeVerse })
        val glosses = merged.hafsKeys.flatMap { repo.getWbwWords(it, LanguageCode.EN) }
        val pairs = pairWithGlosses(merged.words, glosses)
        assertEquals(glosses, pairs.map { it.gloss })
    }

    @Test
    fun aRowAnswersForEveryHafsVerseItHolds() = withRepository { repo ->
        val entries = repo.versesOf(RewayahId.WARSH, 2..2).map {
            VerseByVerseDisplayEntry.VerseRow(it, it.verseKey.toAppModel(), emptyList(), emptyList())
        }
        assertEquals(setOf(VerseKey(2, 1), VerseKey(2, 2)), entries.first().hafsVerseKeys())
        assertEquals(0, entries.rowIndexOf(VerseKey(2, 2)))
        assertEquals(1, entries.rowIndexOf(VerseKey(2, 3)))
        assertNull(entries.rowIndexOf(VerseKey(3, 1)))
        assertNull(entries.rowIndexOf(null))
    }

    @Test
    fun aTapNamesTheTappedWordsOwnHafsVerse() = withRepository { repo ->
        val row = repo.versesOf(RewayahId.WARSH, 2..2).first()
        val (text, ranges) = buildMushafVerse(row.words, Color.Black, tajweedEnabled = false, allahNameColor = null)
        assertEquals(row.words.joinToString(" ") { it.text }, text.text)
        assertTrue("the end marker keeps its ornament", text.text.contains('\u06DD'))

        val second = ranges[1]
        for (offset in second.start..second.end) {
            val hit = wordAt(ranges, offset)
            assertNotNull(hit)
            assertEquals(VerseKey(2, 2) to 1, hit!!.verseKey to hit.wordPosition)
        }
        assertNull("the end marker is no word", wordAt(ranges, ranges.last().start))
    }

    @Test
    fun aDivineNameTakesTheHighlightOverItsTajweed() = withRepository { repo ->
        val gold = Color(0xFFA86A00)
        val words = repo.loadHafsWords(listOf(VerseKey(1, 1)), tajweedEnabled = true).getValue(VerseKey(1, 1))
        val (text, ranges) = buildMushafVerse(words, Color.Black, tajweedEnabled = true, allahNameColor = gold)
        val name = ranges[1]
        val colours = text.spanStyles.filter { it.start >= name.start && it.end <= name.end }.map { it.item.color }
        // @ai-start
        assertEquals("the name is painted last", gold, colours.last())
        // @ai-end
        val formatted = withAllahNameColor(AnnotatedString(words[1].text), gold)
        assertEquals(gold, formatted.spanStyles.single().item.color)
        val other = AnnotatedString(words[0].text)
        assertEquals(other, withAllahNameColor(other, gold))
    }

    // @ai-start
    @Test
    fun onlyTheNameItselfIsHighlightedInAVerse() = withRepository { repo ->
        val gold = Color(0xFFA86A00)
        val words = repo.loadHafsWords(listOf(VerseKey(114, 1))).getValue(VerseKey(114, 1))
        val (text, ranges) = buildMushafVerse(words, Color.Black, tajweedEnabled = false, allahNameColor = gold)
        // The preposition of "in the Lord" and its vowel keep the colour of the text.
        val name = ranges[2]
        val golden = text.spanStyles.single { it.item.color == gold }
        assertEquals(name.start + 2 to name.end, golden.start to golden.end)
    }

    @Test
    fun differencesFromHafsAreMarkedByWord() = withRepository { repo ->
        val red = Color(0xFFCC0000)
        val row = repo.versesOf(RewayahId.WARSH, 2..2).first()
        val word = row.words[1]
        val marker = row.words.last { it.isAyahEnd }
        val (text, ranges) = buildMushafVerse(
            words = row.words,
            textColor = Color.Black,
            tajweedEnabled = false,
            allahNameColor = null,
            silahSpans = mapOf(word.wordId.toLong() to listOf(1..1)),
            silahColor = red,
        )
        val silah = text.spanStyles.single { it.item.color == red }
        assertEquals(ranges[1].start + 1 to ranges[1].start + 2, silah.start to silah.end)
        assertEquals(listOf(ranges[1]), markedRanges(ranges, setOf(word.wordId, marker.wordId)))
    }
    // @ai-end

    @Test
    fun wordAidsStartAsInTheMushafSettings() {
        assertEquals(WordReadingAids(showTranslation = true, showTransliteration = false), WordReadingAids.defaultsFor(LanguageCode.EN))
        assertEquals(WordReadingAids(showTranslation = false, showTransliteration = false), WordReadingAids.defaultsFor(LanguageCode.AR))
    }
}
