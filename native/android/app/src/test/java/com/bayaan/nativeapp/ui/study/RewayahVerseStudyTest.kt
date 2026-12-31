// @ai-generated
package com.bayaan.nativeapp.ui.study

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.StringResolver
import com.bayaan.nativeapp.share.RewayahVerse
import com.bayaan.nativeapp.share.StudioShareCardInput
import com.bayaan.nativeapp.share.toShareCardContent
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The verse sheet acts on the verses of the shown rewayah, in that rewayah's numbering. */
class RewayahVerseStudyTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun withRepository(name: String, block: suspend (StagedRustSession) -> Unit) =
        runTest(timeout = 120.seconds) {
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempFolder.newFolder(name),
                seedSampleTranslationsAndTafseer = false,
            ).use { block(it) }
        }

    private fun controller(
        repository: BayaanRepository,
        rewayah: RewayahId,
        keys: List<VerseKey>,
        unitKeys: List<String> = emptyList(),
    ) = VerseStudyStateController(
        initialVerseKey = keys.first(),
        initialSelectionVerseKeys = keys,
        initialUnitKeys = unitKeys,
        initialRewayah = rewayah,
        repository = repository,
    )

    @Test
    fun aVerseJoiningTwoHafsVersesIsOneVerse() = withRepository("joined") { session ->
        val sheet = controller(
            session.repository,
            RewayahId.WARSH,
            listOf(VerseKey(2, 1), VerseKey(2, 2)),
            listOf("2:1"),
        )
        sheet.loadForVerse()
        val state = sheet.state.value
        assertFalse(state.isRange)
        assertEquals("2:1", state.rangeLabel)
        assertEquals(listOf(VerseKey(2, 1), VerseKey(2, 2)), state.studyVerseKeys)
        assertFalse("Similar verses are for whole Hafs verses", state.hasSimilarVerses || state.hasSharedPhrases)

        sheet.ensureAyahThemesLoaded()
        val theme = sheet.state.value.ayahThemes.first()
        assertEquals("2:1 – 2:4", theme.passageRangeLabel)
        assertEquals(4, theme.verseCount)

        // The words of its second Hafs verse can be opened.
        sheet.openScreen(VerseSheetScreen.WORD_BY_WORD)
        sheet.ensureWbwLoaded()
        assertTrue(sheet.state.value.wbwWords.all { it.verseKey == VerseKey(2, 1) })
        sheet.selectWordVerse(VerseKey(2, 2))
        assertTrue(sheet.state.value.wbwWords.isNotEmpty())
        assertTrue(sheet.state.value.wbwWords.all { it.verseKey == VerseKey(2, 2) })
        sheet.close()
    }

    @Test
    fun sharedPhrasesAreColouredAlsoWhenSimilarVersesLoadedTheirText() = withRepository("phrase_colours") { session ->
        val candidates = (2..80).map { VerseKey(2, it) }
        var checked = 0
        for (key in candidates) {
            val sheet = controller(session.repository, RewayahId.HAFS, listOf(key))
            sheet.ensureSimilarVersesLoaded()
            val fromSimilar = sheet.state.value.similarArabicPreviews.keys
            sheet.ensureSharedPhrasesLoaded()
            val state = sheet.state.value
            val shared = state.sharedPhraseGroups.flatMap { it.matches }.map { it.matchedVerseKey }.filter { it in fromSimilar }
            checked += shared.size
            assertTrue("$key", state.previewTajweed.keys.containsAll(shared))
            sheet.close()
            if (checked > 0) break
        }
        assertTrue("no verse has both", checked > 0)
    }

    @Test
    fun aVerseInsideAHafsVerseIsCopiedSharedAndSteppedAlone() = withRepository("divided") { session ->
        val sheet = controller(session.repository, RewayahId.WARSH, listOf(VerseKey(2, 255)), listOf("2:253"))
        sheet.loadForVerse()
        assertEquals("2:253", sheet.state.value.rangeLabel)
        assertNull(sheet.state.value.qulVerseKey)

        val copied = sheet.formatForClipboard()
        assertTrue(copied, copied.endsWith("Quran 2:253 · Warsh"))
        assertTrue(copied.contains("\u06DD٢٥٣"))
        assertFalse(copied.contains("٢٥٤") || copied.contains("2:255"))

        val request = sheet.makeShareCardRequest(readingThemeId = "default")
        val shared = StudioShareCardInput.hydrateOffMain(
            content = request.toShareCardContent(),
            rewayah = request.rewayah,
            rewayahShortLabel = "Warsh",
            includeBasmallah = false,
            engine = session.nativeEngine.engine,
        ).second
        assertEquals(listOf("2:253"), shared.verses.map { it.verseKey })

        sheet.stepToAdjacentVerse(1)
        assertEquals("2:254", sheet.state.value.rangeLabel)
        assertEquals("Opens on its own first word", 8, sheet.state.value.selectedWordPosition)
        sheet.stepToAdjacentVerse(1)
        assertEquals("2:255", sheet.state.value.rangeLabel)
        assertEquals(VerseKey(2, 256), sheet.state.value.verseKey)
        sheet.close()
    }

    @Test
    fun hafsKeysAloneSelectEveryVerseHoldingTheirWords() = withRepository("hafs_keys") { session ->
        val sheet = controller(session.repository, RewayahId.WARSH, listOf(VerseKey(2, 255)))
        sheet.loadForVerse()
        assertTrue(sheet.state.value.isRange)
        assertEquals("2:253–254", sheet.state.value.rangeLabel)
        sheet.close()

        // The basmala has no Warsh number: nothing is labelled or copied with a Hafs one.
        val basmala = controller(session.repository, RewayahId.WARSH, listOf(VerseKey(1, 1)))
        basmala.loadForVerse()
        assertEquals("", basmala.state.value.rangeLabel)
        assertEquals("", basmala.formatForClipboard())
        assertEquals(SelectionProblem.UNNUMBERED, basmala.state.value.selectionProblem)
        basmala.close()
    }

    @Test
    fun hafsCopyKeepsVerseNumbersAndLineBreaks() = withRepository("hafs_copy") { session ->
        val sheet = controller(session.repository, RewayahId.HAFS, (1..4).map { VerseKey(112, it) })
        sheet.loadForVerse()
        val lines = sheet.state.value.copyArabicText.lines()
        assertEquals(4, lines.size)
        assertTrue(lines.last().endsWith("\u06DD٤"))
        sheet.close()
    }

    @Test
    fun sharedPhrasesQuoteTheirOwnSourceVerse() = withRepository("phrases") { session ->
        val hafs = controller(session.repository, RewayahId.HAFS, listOf(VerseKey(2, 107)))
        hafs.loadForVerse()
        hafs.ensureSharedPhrasesLoaded()
        // Phrase 50 is words 15 to 17 of 2:23, not of the open verse.
        val gateway = RustVerseStudyGateway(session.repository)
        suspend fun wordsOf(verse: VerseKey) =
            gateway.getMarkedVerseText(verse, RewayahId.HAFS).split(' ').slice(14..16).joinToString(" ")
        assertEquals(wordsOf(VerseKey(2, 23)), hafs.state.value.sharedPhraseTexts[50L])
        assertFalse(wordsOf(VerseKey(2, 107)) == hafs.state.value.sharedPhraseTexts[50L])
        val matches = hafs.state.value.sharedPhraseGroups.flatMap { it.matches }.map { it.matchedVerseKey }
        hafs.ensureSimilarPreviews(matches)
        assertTrue(matches.filter { it != VerseKey(2, 107) }.all { it in hafs.state.value.similarArabicPreviews })
        assertTrue(hafs.state.value.similarArabicPreviews.values.all { '\u06DD' in it })
        hafs.close()

        // Hafs 2:107 is exactly one Warsh verse, 2:106.
        val warsh = controller(session.repository, RewayahId.WARSH, listOf(VerseKey(2, 107)))
        warsh.loadForVerse()
        warsh.ensureSharedPhrasesLoaded()
        val phrase = warsh.state.value.sharedPhraseTexts[50L].orEmpty()
        assertTrue(phrase.isNotBlank())
        assertFalse('\u06DD' in phrase)
        warsh.close()
    }

    // @ai-start
    @Test
    fun aSharedPhraseAfterJoinedWordsQuotesItsOwnWords() = withRepository("joined-phrase") { session ->
        val gateway = RustVerseStudyGateway(session.repository)
        // Phrase 15774 is words 10 to 13 of 2:181, whose third word fills two slots of the mushaf.
        val source = VerseKey(2, 181)
        val group = gateway.getSharedPhrases(source).single { it.phraseId == 15774L }
        assertEquals(source, group.sourceVerseKey)
        assertEquals(10 to 13, group.sourceFrom to group.sourceTo)
        val lastWords = session.repository.loadHafsWords(listOf(source)).getValue(source)
            .filter { !it.isAyahEnd }.takeLast(4).joinToString(" ") { it.text }
        assertEquals(lastWords, gateway.getPhraseText(source, group.sourceFrom, group.sourceTo, RewayahId.HAFS))
    }
    // @ai-end

    @Test
    fun everySimilarVerseHasItsText() = withRepository("similar") { session ->
        val sheet = controller(session.repository, RewayahId.HAFS, listOf(VerseKey(55, 13)))
        sheet.loadForVerse()
        sheet.ensureSimilarVersesLoaded()
        val state = sheet.state.value
        assertTrue(state.similarMatches.size > 25)
        assertTrue(state.similarMatches.all { it.matchedVerseKey in state.similarArabicPreviews })
        sheet.close()
    }

    @Test
    fun wordTajweedComesFromTheVerseAndIrabNamesItsWords() = withRepository("words") { session ->
        val sheet = controller(session.repository, RewayahId.HAFS, listOf(VerseKey(2, 8)))
        sheet.loadForVerse()
        sheet.ensureWbwLoaded()
        // مَن before يَقُولُ: a rule across two words, which one word alone cannot show.
        assertTrue(sheet.state.value.wordTajweed.getValue(3).light.isNotEmpty())
        sheet.close()

        val other = controller(session.repository, RewayahId.HAFS, listOf(VerseKey(2, 4)))
        other.loadForVerse()
        other.ensureWbwLoaded()
        assertTrue("No rule inside يُؤْمِنُونَ", other.state.value.wordTajweed.getValue(2).light.isEmpty())
        other.close()

        val basmala = controller(session.repository, RewayahId.HAFS, listOf(VerseKey(1, 1)))
        basmala.loadForVerse()
        basmala.ensureWordStudyWordsLoaded()
        val words = basmala.state.value.wordStudy?.irabWords.orEmpty()
        // The screen names the words: the texts keep their placeholders, each a word of the verse.
        val positions = basmala.state.value.wbwWords.map { it.position }
        val refs = words.flatMap { word -> word.entries.map { it.text } }
            .flatMap { splitIrabRefs(it, VerseKey(1, 1)) }
            .filterIsInstance<IrabTextPart.WordRef>()
        assertTrue(refs.isNotEmpty())
        assertTrue(refs.filter { it.verseKey == VerseKey(1, 1) }.all { it.position in positions })
        basmala.close()
    }

    @Test
    fun hafsTextNeverStandsInForAnotherRewayah() = withRepository("no_substitute") { session ->
        val unreadable = object : BayaanRepository by session.repository {
            override suspend fun getVerseArabicText(rewayah: RewayahId, verseKey: VerseKey): String = ""
            override suspend fun getMushafPage(
                pageNumber: Int,
                script: MushafScript,
                rewayah: RewayahId,
            ): PageLayout = PageLayout(pageNumber, script, rewayah, null, null, emptyList())
        }
        val gateway = RustVerseStudyGateway(unreadable)
        assertEquals(
            "",
            gateway.getVerseArabicText(VerseKey(2, 255), MushafScript.MADANI_1421, RewayahId.WARSH),
        )
        val sheet = controller(unreadable, RewayahId.WARSH, listOf(VerseKey(2, 256)))
        sheet.ensureSimilarVersesLoaded()
        val state = sheet.state.value
        assertEquals(state.similarMatches.isNotEmpty(), state.rewayahTextFailed)
        sheet.close()
    }

    @Test
    fun joinedWordsTakeTwoMushafWords() {
        val slots = mapOf(1 to "a", 2 to "b", 3 to "c", 4 to "d", 5 to "e")
        assertEquals("b", mushafWordAt(VerseKey(1, 1), 2, slots))
        // The third word-by-word word of 2:181 is two mushaf words, and later positions shift.
        assertEquals("c d", mushafWordAt(VerseKey(2, 181), 3, slots))
        assertEquals("e", mushafWordAt(VerseKey(2, 181), 4, slots))
        assertNull(mushafWordAt(VerseKey(1, 1), 9, slots))
    }

    @Test
    fun bookPassagesAreGroupedByTheVersesTheyDiscuss() {
        fun passage(id: Long) = IrabPassage(id, 1L, "book", "author", null, null, "text $id")
        fun book(vararg ids: Long) = IrabBookPassagesGroup(1L, "book", "author", ids.map(::passage))
        val a = VerseKey(2, 1)
        val b = VerseKey(2, 2)
        val groups = mergeBookPassages(listOf(a to listOf(book(1, 2)), b to listOf(book(1, 3))))
        assertEquals(listOf(listOf(a, b), listOf(a), listOf(b)), groups.map { it.verseKeys })
        assertEquals(
            listOf(listOf(1L), listOf(2L), listOf(3L)),
            groups.map { group -> group.books.flatMap { it.passages }.map { it.id } },
        )
    }

    @Test
    fun tajweedSpansSurviveJoiningAndSplitting() {
        fun span(start: Int, end: Int) = TajweedColorSpan(0, 0, start, end)
        val joined = joinTajweedSpans(listOf("abc" to listOf(span(1, 2)), "de" to listOf(span(0, 2))))
        assertEquals(listOf(span(1, 2), span(4, 6)), joined)
        assertEquals(
            listOf(listOf(span(1, 2)), listOf(span(0, 2))),
            splitTajweedSpans(listOf("abc", "de"), joined),
        )
    }

    @Test
    fun tafsirOfAJoinedVerseShowsEveryPassageUnderItsHafsReference() {
        fun tafsir(from: Int, to: Int) = RichVerseTafseer(
            editionId = "169",
            editionName = "Tafsir",
            authorName = "",
            language = "en",
            direction = TextDirection.LTR,
            surahNumber = 2,
            fromAyah = from,
            toAyah = to,
            groupVerseKey = "2:$from",
            rawHtml = "<p>text $from</p>",
            plainText = "text $from",
        )
        val verse = RewayahVerse(
            surah = 2,
            ayah = 1,
            text = "",
            hafsKeys = listOf("2:1", "2:2"),
            anchorKey = "2:1",
            holders = mapOf("2:1" to listOf("2:1"), "2:2" to listOf("2:1")),
        )
        val card = combineTafseerPassages(listOf(tafsir(1, 1), tafsir(2, 5)), verse, "Warsh") { "Hafs $it" }
        assertNotNull(card)
        assertFalse(requireNotNull(card).isGroupedRange)
        assertEquals(
            listOf("Hafs 2:1", "Hafs 2:2–5"),
            card.sections.filterIsInstance<TafseerSectionNode.Heading>().map { it.text },
        )
    }

    @Test
    fun arabicUiLabelsHoldNoLatinTextOrDigits() {
        val arabic = BayaanStrings(
            language = LanguageCode.AR,
            resolver = object : StringResolver {
                override fun translate(key: String): String = when (key) {
                    "home:tafseerNames.169" -> "تفسير ابن كثير (مختصر)"
                    "sheets:translationContent.names.saheeh" -> "صحيح إنترناشونال (بالإنجليزية)"
                    else -> key
                }

                override fun translateWith(key: String, params: Map<String, String>): String =
                    if (key == "sheets:irab.hafsVerse") "حفص ${params["verse"]}" else key

                override fun translatePlural(key: String, count: Long, params: Map<String, String>): String = key

                override fun formatNumber(value: Long): String =
                    value.toString().map { '\u0660' + (it - '0') }.joinToString("")
            },
        )
        assertEquals("تفسير ابن كثير (مختصر)", tafseerDisplayName(arabic, "169", "Ibn Kathir (Abridged)", ""))
        assertEquals("صحيح إنترناشونال (بالإنجليزية)", translationDisplayName(arabic, "saheeh", "Saheeh International"))
        assertEquals("Pickthall", translationDisplayName(arabic, "en.pickthall", "Pickthall"))
        assertEquals("٢:٣٠ – ٢:٣٩", arabic.localizeDigits("2:30 – 2:39"))
        assertEquals("حفص ٢:٢٥٥", hafsVerseRef(arabic.localizeDigits("2:255"), RewayahId.WARSH, arabic))
        assertEquals("2:255", hafsVerseRef("2:255", RewayahId.HAFS, arabic))
    }

    // @ai-start
    @Test
    fun tafaseerInTheAppLanguageComeFirstUnderTheirTitlesAndLanguageNames() {
        val arabic = BayaanStrings(
            language = LanguageCode.AR,
            resolver = object : StringResolver {
                override fun translate(key: String): String = when (key) {
                    "home:tafseerNames.169" -> "تفسير ابن كثير (مختصر)"
                    "home:tafseerNames.16" -> "التفسير الميسر"
                    "home:languages.ar" -> "العربية"
                    "home:languages.en" -> "الإنجليزية"
                    "home:languages.ku" -> "الكردية"
                    else -> key
                }

                override fun translateWith(key: String, params: Map<String, String>): String = key
                override fun translatePlural(key: String, count: Long, params: Map<String, String>): String = key
                override fun formatNumber(value: Long): String = value.toString()
            },
        )
        fun edition(id: String, language: String) =
            TafseerEdition(id, language, "name $id", "English $id", "", "text", TextDirection.LTR)

        val sorted = sortedTafaseer(
            arabic,
            listOf(edition("169", "english"), edition("16", "arabic"), edition("999", "Arabic")),
        )

        assertEquals(listOf("999", "16"), sorted.take(2).map { it.identifier }.sortedDescending())
        assertEquals("169", sorted.last().identifier)
        assertEquals("العربية", tafseerLanguageName(arabic, "Arabic"))
        assertEquals("الإنجليزية", tafseerLanguageName(arabic, "en"))
        assertEquals("الكردية", tafseerLanguageName(arabic, "kurdish"))
        assertEquals("Tajik", tafseerLanguageName(arabic, "Tajik"))
    }
    // @ai-end

    @Test
    fun theSourceLineNamesTheEditionWhoseTextShows() {
        val onDevice = setOf("saheeh", "clear-quran", "19")
        assertEquals("19", shownTranslationId(listOf("19"), onDevice))
        // Chosen in the RN app and not on the phone: the verses show The Clear Quran, or the next chosen edition.
        assertEquals("clear-quran", shownTranslationId(listOf("ur.jalandhry"), onDevice))
        assertEquals("clear-quran", shownTranslationId(listOf("ur.jalandhry", "clear-quran"), onDevice))
        assertEquals("clear-quran", shownTranslationId(emptyList(), onDevice))
        assertEquals("saheeh", shownTranslationId(listOf("saheeh"), onDevice))
        // Until the phone's editions are known the choice stands.
        assertEquals("ur.jalandhry", shownTranslationId(listOf("ur.jalandhry"), emptySet()))
    }

    @Test
    fun resultTextFollowsTheMushafFontAndTheAllahNameColour() {
        assertEquals(MushafScript.MADANI_1405, studyArabicScript(MushafScript.MADANI_1405, RewayahId.HAFS))
        assertEquals(MushafScript.MADANI_1421, studyArabicScript(MushafScript.INDO_PAK, RewayahId.WARSH))
        val coloured = withAllahNames(AnnotatedString("abc de"), Color.Red) { listOf(4 until 6) }
        assertEquals(listOf(4 to 6), coloured.spanStyles.map { it.start to it.end })
        assertTrue(withAllahNames(AnnotatedString("abc"), null) { listOf(0 until 1) }.spanStyles.isEmpty())
    }
}
