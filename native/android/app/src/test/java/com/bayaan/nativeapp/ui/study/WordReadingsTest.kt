// @ai-generated
package com.bayaan.nativeapp.ui.study

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.buildAnnotatedString
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.RasmBasis
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Readings, rasm, gharib, i'rab references and root results of the word screens. */
class WordReadingsTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val strings = BayaanStrings.unmountedDefault()

    private fun withRepository(block: suspend (BayaanRepository) -> Unit) = runTest(timeout = 5.minutes) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            seedSampleTranslationsAndTafseer = false,
        ).use { block(it.repository) }
    }

    private suspend fun BayaanRepository.readings(verseKey: VerseKey) =
        RustVerseStudyGateway(this).getVerseReadings(verseKey)

    @Test
    fun aReadingBelongsToTheWordThatHasItsText() = withRepository { repo ->
        val verse = VerseKey(8, 6)
        val texts = wordTexts(repo.loadHafsWords(listOf(verse)).getValue(verse))
        for (slot in repo.readings(verse)) {
            val word = texts.getValue(slot.position)
            assertEquals(slot.texts.first(), word)
        }
        assertNotNull(readingAt(verse, 10, repo.readings(verse)).slot)
        assertNull(readingAt(verse, 11, repo.readings(verse)).slot)
        // @ai-start
        // Another rewayah's own words are counted in mushaf slots, one ahead after the joined word.
        assertEquals(listOf(11), readingAt(verse, 10, repo.readings(verse)).slotPositions)
        // @ai-end
        assertEquals(listOf(4, 5), slotPositionsOf(verse, 4))
        assertEquals(19, wbwPositionOf(VerseKey(13, 37), 20))
    }

    @Test
    fun wordsReadTogetherSaySo() = withRepository { repo ->
        val verse = VerseKey(15, 7)
        val slots = repo.readings(verse)
        val first = readingAt(verse, 1, slots)
        assertEquals(ReadingSpan.NEXT, first.span)
        assertEquals(listOf(1, 2), first.slotPositions)
        assertEquals(ReadingSpan.PREVIOUS, readingAt(verse, 2, slots).span)
        val notes = readingNotes(first.slot!!)
        assertEquals(RewayahId.entries.toSet() - RewayahId.HAFS, notes.joined.toSet())
        assertTrue(readingNoteLines(first, strings).single().startsWith("Written as one word in"))
        // Two words in one slot are not two words read together.
        assertNull(readingAt(VerseKey(37, 130), 3, repo.readings(VerseKey(37, 130))).span)
    }

    @Test
    fun verseEndsOfOtherRewayatAreNoted() = withRepository { repo ->
        val notes = readingNotes(readingAt(VerseKey(101, 1), 1, repo.readings(VerseKey(101, 1))).slot!!)
        assertTrue(notes.noVerseEnd.isNotEmpty())
        val basmala = repo.readings(VerseKey(1, 1)).first { it.unnumberedBasmalaMembers.isNotEmpty() }
        assertTrue(readingNotes(basmala).noVerseEnd.none { it in basmala.unnumberedBasmalaMembers })
    }

    @Test
    fun theCurrentRewayahsOwnSpellingGetsALine() = withRepository { repo ->
        val verse = VerseKey(101, 1)
        val reading = readingAt(verse, 1, repo.readings(verse))
        val slot = reading.slot!!
        val group = slot.groups.first { RewayahId.WARSH in it.members }
        val own = ownWordText(repo.loadRewayahWords(verse, RewayahId.WARSH), reading.slotPositions)
        assertNotNull(own)
        assertFalse(own == group.text)
        assertEquals(own, memberLines(slot, group, RewayahId.WARSH, own).single { it.rewayah == RewayahId.WARSH }.text)
        assertTrue(memberLines(slot, group, RewayahId.HAFS, null).none { it.rewayah == RewayahId.HAFS })
        // A verse number written inside the rewayah's slot is not part of the word.
        val marked = ownWordText(repo.loadRewayahWords(VerseKey(2, 255), RewayahId.WARSH), listOf(7))
        assertFalse(marked.orEmpty().contains('\u06DD'))
    }

    @Test
    fun aReadingOfOneReaderIsShownOnceInItsSilahColour() = withRepository { repo ->
        val verse = VerseKey(13, 37)
        val slot = readingAt(verse, 19, repo.readings(verse)).slot!!
        val qunbul = slot.groups.single { it.kind == ReadingGroupKind.DIFFERS }
        assertEquals(listOf(RewayahId.QUNBUL), qunbul.members)
        assertTrue(memberLines(slot, qunbul, RewayahId.HAFS, null).isEmpty())
        val silah = groupSilah(slot, qunbul)
        assertTrue(silah.isNotEmpty())
        assertEquals(silah, withSilah(qunbul.text, silah, Color.Magenta).spanStyles.map { it.start })
    }

    @Test
    fun silahAloneIsReadAlike() = withRepository { repo ->
        val readings = repo.readings(VerseKey(100, 11)).let { slots -> slots.map { readingOf(it, slots) } }
        assertTrue(readings.isNotEmpty())
        assertTrue(readings.none { it.differs })
        assertTrue(readingSummary(readings.first(), strings).contains("silah in"))
    }

    @Test
    fun narratorsAreNamedUnderTheirReader() {
        assertEquals(
            "Hafs, Shu'bah (Asim) · Warsh (Nafi')",
            narratorsLabel(listOf(RewayahId.HAFS, RewayahId.SHUBAH, RewayahId.WARSH), strings),
        )
    }

    private fun gharib(from: Int?, to: Int?) = GharibEntry(
        verseKey = VerseKey(101, 9), sourceId = 1, ord = 1, wordFrom = from, wordTo = to, tier = 1,
        headword = "book", gloss = "gloss", note = "", part = "", page = "",
    )

    @Test
    fun meaningsQuoteTheMushafsWordsOnly() {
        val words = mapOf(1 to "one\u06DA", 2 to "two")
        assertEquals("one two", gharibQuote(gharib(1, 2), includeSingleWord = false) { words[it] })
        assertNull(gharibQuote(gharib(1, 1), includeSingleWord = false) { words[it] })
        assertEquals("one", gharibQuote(gharib(1, 1), includeSingleWord = true) { words[it] })
        assertNull("a word is unknown", gharibQuote(gharib(2, 3), includeSingleWord = false) { words[it] })
        assertNull(gharibQuote(gharib(null, null), includeSingleWord = true) { words[it] })
    }

    @Test
    fun longTextIsCutAtASpace() {
        val text = "a".repeat(395) + " " + "b".repeat(50)
        assertEquals("a".repeat(395) + "…", cutText(text, 400))
        assertEquals("a".repeat(400) + "…", cutText("a".repeat(450), 400))
        assertEquals("short", cutText("short", 400))
    }

    @Test
    fun theDifferencesOfAWordAreMarkedInOneSpelling() {
        fun note(from: Int, to: Int, basis: RasmBasis = RasmBasis.SIGN) = RasmNote(
            verseKey = VerseKey(100, 1), wordFrom = 1, wordTo = 1, imlaei = "abcdefgh", kind = RasmKind.HADHF,
            standard = "x", mushaf = "", markFrom = from, markTo = to, basis = basis, reviewed = false,
        )
        val unit = rasmUnits(listOf(note(1, 2), note(4, 5), note(6, 7, RasmBasis.UNCONFIRMED))).single()
        val marked = highlightRasmImlaei(unit, Color.Red)
        assertEquals("abcdefgh", marked.text)
        assertEquals(listOf(1 to 2, 4 to 5), marked.spanStyles.map { it.start to it.end })
    }

    @Test
    fun irabNamesTheWordsItRefersTo() {
        val opened = mutableListOf<Pair<VerseKey, Int>>()
        val studied = setOf(VerseKey(1, 2) to 2, VerseKey(1, 3) to 1)
        val context = IrabRefContext(
            verseKey = VerseKey(1, 2),
            rewayah = RewayahId.WARSH,
            strings = strings,
            linkColor = Color.Red,
            wordText = { verse, position -> if (verse == VerseKey(1, 2) && position == 2) "لِلَّهِ" else null },
            canOpen = { verse, position -> verse to position in studied },
            onOpenWord = { verse, position -> opened += verse to position },
        )
        val text = buildAnnotatedString { appendIrabText("بدل من {{2}} و{{4}} و{{2:3:1}} و{{1:3:1}}.", context) }
        assertEquals("بدل من «لِلَّهِ» وword 4 و\u2068word 1 (Hafs 2:3)\u2069 و\u2068word 1 (Hafs 1:3)\u2069.", text.text)
        val links = text.getLinkAnnotations(0, text.length).map { it.item as LinkAnnotation.Clickable }
        assertEquals(listOf("word:1:2:2", "word:1:3:1"), links.map { it.tag })
        links.forEach { it.linkInteractionListener?.onClick(it) }
        assertEquals(listOf(VerseKey(1, 2) to 2, VerseKey(1, 3) to 1), opened)
        assertEquals("لا إشارة", buildAnnotatedString { appendIrabText("لا إشارة", context) }.text)
    }

    @Test
    fun rootResultsAreNamedInTheShownRewayah() = withRepository { repo ->
        fun hit(verseKey: VerseKey, position: Int) = SearchHit(
            verseKey = verseKey, verseIndex = 0, score = 0,
            matches = listOf(SearchMatchSpan(position, 1)), snippet = null,
        )
        val warsh = RewayahId.WARSH
        val quraysh = repo.rewayahVerseUnitsForSurah(warsh, 106)
        assertTrue(rootHitLabel(hit(VerseKey(106, 4), 5), quraysh, warsh, strings).endsWith("106:5 · Warsh"))
        assertTrue(rootHitLabel(hit(VerseKey(106, 4), 1), quraysh, warsh, strings).endsWith("106:4 · Warsh"))
        assertTrue(rootHitLabel(hit(VerseKey(106, 4), 5), null, warsh, strings).endsWith("106:4 · Hafs"))
        val fatiha = repo.rewayahVerseUnitsForSurah(warsh, 1)
        assertTrue(rootHitLabel(hit(VerseKey(1, 1), 3), fatiha, warsh, strings).endsWith("1:1 · Hafs"))
        assertTrue(rootHitLabel(hit(VerseKey(1, 1), 3), null, RewayahId.HAFS, strings).endsWith(" 1:1"))
    }

    @Test
    fun aLongAyahShowsTheWordsAroundItsFirstMatch() {
        assertEquals(0 until 20, verseSnippetRange(20, setOf(19)))
        assertEquals(34 until 54, verseSnippetRange(60, setOf(40, 58)))
        assertEquals(40 until 60, verseSnippetRange(60, setOf(60)))
        assertEquals(0 until 20, verseSnippetRange(60, emptySet()))
    }

    @Test
    fun bookPagesAreCitedInTheUiLanguage() {
        val passage = IrabPassage(1, 1, "book", "author", part = "1", page = "1312", text = "")
        assertEquals("Vol. 1, p. 1312", passageReference(passage, strings))
        assertNull(passageReference(passage.copy(page = null), strings))
        assertEquals("2:3-5", verseRangeLabel(listOf(VerseKey(2, 3), VerseKey(2, 4), VerseKey(2, 5))))
        assertEquals("2:4", verseRangeLabel(listOf(VerseKey(2, 4))))
    }
}
