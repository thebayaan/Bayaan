package com.bayaan.nativeapp.core

import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabEntry
import com.bayaan.nativeapp.core.model.IrabEntryKind
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MorphFact
import com.bayaan.nativeapp.core.model.MushafHitResult
import com.bayaan.nativeapp.core.model.MushafLine
import com.bayaan.nativeapp.core.model.MushafLineType
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.MushafWord
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RasmBasis
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SimilarVerseGroup
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordRange
import com.bayaan.nativeapp.core.model.WordStudyBundle
import java.io.Closeable
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers

/**
 * Test-only [BayaanRepository] delegating all portable engine operations (`UserDb` bookmarks,
 * notes, highlights, reading progress, app settings, 14 reading themes, 114 surahs, page/juz
 * mapping, navigation parsing, audio coordinator) directly to a live in-memory Rust
 * [UniFfiBayaanNativeEngine].
 *
 * Supplies lightweight fixture payloads strictly for SQLite-DB-backed study/mushaf queries
 * when running unit tests without disk assets mounted. Never ships in production builds.
 */
class TestBayaanRepository private constructor(
    val nativeEngine: UniFfiBayaanNativeEngine,
    private val delegate: RustBayaanRepository,
) : BayaanRepository by delegate, Closeable {

    var memoryPressureCount: Int = 0
        private set

    constructor(
        ioDispatcher: CoroutineDispatcher = Dispatchers.Unconfined,
        scope: CoroutineScope? = null,
    ) : this(
        nativeEngine = UniFfiBayaanNativeEngine.inMemory(),
        ioDispatcher = ioDispatcher,
        scope = scope,
    )

    private constructor(
        nativeEngine: UniFfiBayaanNativeEngine,
        ioDispatcher: CoroutineDispatcher,
        scope: CoroutineScope?,
    ) : this(
        nativeEngine = nativeEngine,
        delegate = RustBayaanRepository(
            nativeEngine = nativeEngine,
            ioDispatcher = ioDispatcher,
            scope = scope,
        ),
    )

    override fun onMemoryPressure(trimLevel: Int) {
        memoryPressureCount += 1
        delegate.onMemoryPressure(trimLevel)
    }

    override suspend fun getMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
    ): PageLayout {
        val fromRust = delegate.getMushafPage(pageNumber, script, rewayah)
        if (fromRust.lines.isNotEmpty()) return fromRust
        val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        val surah = RustQuranMetadata.surahs.lastOrNull { it.startPage <= clamped }
            ?: RustQuranMetadata.surahs.first()
        val juz = RustQuranMetadata.juzForPage(clamped, script)
        val verseKey = VerseKey(surah.id, 1)
        val words = fixtureWordsFor(verseKey, clamped, lineNumber = 3)
        val lines = buildList {
            if (clamped == surah.startPage) {
                add(
                    MushafLine(
                        pageNumber = clamped,
                        lineNumber = 1,
                        lineType = MushafLineType.SURAH_NAME,
                        isCentered = true,
                        surahNumber = surah.id,
                        firstWordId = null,
                        lastWordId = null,
                        words = emptyList(),
                    ),
                )
                if (surah.bismillahPre) {
                    add(
                        MushafLine(
                            pageNumber = clamped,
                            lineNumber = 2,
                            lineType = MushafLineType.BASMALLAH,
                            isCentered = true,
                            surahNumber = surah.id,
                            firstWordId = null,
                            lastWordId = null,
                            words = emptyList(),
                        ),
                    )
                }
            }
            add(
                MushafLine(
                    pageNumber = clamped,
                    lineNumber = 3,
                    lineType = MushafLineType.AYAH,
                    isCentered = clamped <= 2,
                    surahNumber = surah.id,
                    firstWordId = words.first().id,
                    lastWordId = words.last().id,
                    words = words,
                ),
            )
        }
        return PageLayout(
            pageNumber = clamped,
            script = script,
            rewayah = rewayah,
            juzNumber = juz,
            hizbNumber = ((juz - 1) * 2 + 1).coerceIn(1, 60),
            lines = lines,
        )
    }

    override suspend fun hitTestMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
        normalizedX: Float,
        normalizedY: Float,
    ): MushafHitResult? {
        delegate.hitTestMushafPage(pageNumber, script, rewayah, normalizedX, normalizedY)?.let {
            return it
        }
        val page = getMushafPage(pageNumber, script, rewayah)
        val ayahLine = page.lines.firstOrNull { it.lineType == MushafLineType.AYAH && it.words.isNotEmpty() }
            ?: return null
        val word = ayahLine.words.first()
        return MushafHitResult(
            verseKey = word.verseKey,
            wordPosition = word.position,
            wordId = word.id,
            lineNumber = ayahLine.lineNumber,
        )
    }

    override suspend fun getAvailableTranslations(): List<TranslationEdition> {
        val fromRust = delegate.getAvailableTranslations()
        return fromRust.ifEmpty { FIXTURE_TRANSLATIONS }
    }

    override suspend fun getAvailableTafaseer(): List<TafseerEdition> {
        val fromRust = delegate.getAvailableTafaseer()
        return fromRust.ifEmpty { FIXTURE_TAFASEER }
    }

    override suspend fun getVerseTranslation(
        verseKey: VerseKey,
        editionId: String,
    ): VerseTranslation {
        val fromRust = delegate.getVerseTranslation(verseKey, editionId)
        if (fromRust.text.isNotBlank()) return fromRust
        val edition = FIXTURE_TRANSLATIONS.firstOrNull { it.identifier == editionId }
        val text = when (verseKey) {
            VerseKey(1, 1) -> "In the name of Allah, the Entirely Merciful, the Especially Merciful."
            VerseKey(2, 255) -> "Allah - there is no deity except Him, the Ever-Living, the Self-Sustaining."
            else -> "Translation (${edition?.englishName ?: editionId}) for ${verseKey.asKeyString()}"
        }
        return VerseTranslation(
            verseKey = verseKey,
            editionId = editionId,
            editionName = edition?.englishName ?: editionId,
            text = text,
            direction = edition?.direction ?: TextDirection.LTR,
        )
    }

    override suspend fun getVerseTafseer(
        verseKey: VerseKey,
        editionId: String,
    ): VerseTafseer {
        val fromRust = delegate.getVerseTafseer(verseKey, editionId)
        if (fromRust.text.isNotBlank()) return fromRust
        val edition = FIXTURE_TAFASEER.firstOrNull { it.identifier == editionId }
        return VerseTafseer(
            verseKey = verseKey,
            editionId = editionId,
            editionName = edition?.englishName ?: editionId,
            authorName = edition?.authorName.orEmpty(),
            text = "Tafseer commentary (${edition?.englishName ?: editionId}) for ${verseKey.asKeyString()}.",
            direction = edition?.direction ?: TextDirection.LTR,
        )
    }

    override suspend fun getWbwWords(
        verseKey: VerseKey,
        language: LanguageCode,
    ): List<WbwWord> {
        val fromRust = delegate.getWbwWords(verseKey, language)
        if (fromRust.isNotEmpty()) return fromRust
        val tokens = listOf(
            Triple("بِسْمِ", "In (the) name", "bismi"),
            Triple("ٱللَّهِ", "(of) Allah", "allahi"),
            Triple("ٱلرَّحْمَـٰنِ", "the Most Gracious", "ar-rahmani"),
            Triple("ٱلرَّحِيمِ", "the Most Merciful", "ar-rahimi"),
        )
        return tokens.mapIndexed { idx, (ar, tr, translit) ->
            val pos = idx + 1
            WbwWord(
                id = verseKey.surah * 10_000L + verseKey.ayah * 100L + pos,
                verseKey = verseKey,
                position = pos,
                textUthmani = ar,
                textIndoPak = ar,
                translation = tr,
                transliteration = translit,
                audioUrl = null,
            )
        }
    }

    override suspend fun getWordStudy(verseKey: VerseKey): WordStudyBundle {
        val fromRust = delegate.getWordStudy(verseKey)
        if (fromRust.irabWords.isNotEmpty() || fromRust.gharibEntries.isNotEmpty() || fromRust.rasmNotes.isNotEmpty()) {
            return fromRust
        }
        return WordStudyBundle(
            verseKey = verseKey,
            irabWords = listOf(
                IrabWord(
                    verseKey = verseKey,
                    position = 1,
                    entries = listOf(
                        IrabEntry(IrabEntryKind.PREFIX, "حرف جر", "الباء حرف جر"),
                        IrabEntry(IrabEntryKind.STEM, "اسم مجرور", "اسم مجرور وعلامة جره الكسرة"),
                    ),
                    agreed = true,
                    morph = listOf(MorphFact("Root", "س م و")),
                ),
            ),
            irabPassages = listOf(
                IrabPassage(
                    id = 1L,
                    bookId = 1L,
                    bookNameAr = "إعراب القرآن",
                    authorAr = "الدعاس",
                    part = "1",
                    page = "1",
                    text = "بِسْمِ: جار ومجرور متعلقان بمحذوف.",
                ),
            ),
            gharibEntries = listOf(
                GharibEntry(
                    verseKey = verseKey,
                    sourceId = 1L,
                    ord = 1,
                    wordFrom = 3,
                    wordTo = 3,
                    tier = 1,
                    headword = "الرحمن",
                    gloss = "ذو الرحمة الواسعة",
                    note = "",
                    part = "1",
                    page = "1",
                ),
            ),
            rasmNotes = listOf(
                RasmNote(
                    verseKey = verseKey,
                    wordFrom = 1,
                    wordTo = 1,
                    imlaei = "باسم",
                    kind = RasmKind.HADHF,
                    standard = "باسم",
                    mushaf = "بِسْمِ",
                    markFrom = 1,
                    markTo = 2,
                    basis = RasmBasis.RULE,
                    reviewed = true,
                ),
            ),
            sources = emptyList(),
        )
    }

    override suspend fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup> {
        val fromRust = delegate.getSimilarVerses(verseKey)
        if (fromRust.isNotEmpty()) return fromRust
        return listOf(
            SimilarVerseGroup(
                sourceVerseKey = verseKey,
                phraseId = 1L,
                sourceFrom = 1,
                sourceTo = 4,
                surahsCount = 2,
                ayahsCount = 2,
                matches = listOf(
                    SimilarVerseMatch(
                        matchedVerseKey = VerseKey(27, 30),
                        matchedWordsCount = 4,
                        coverage = 100,
                        score = 100,
                        wordRanges = listOf(WordRange(from = 1, to = 4)),
                    ),
                ),
            ),
        )
    }

    override fun close() {
        delegate.close()
        nativeEngine.close()
    }

    private fun fixtureWordsFor(
        verseKey: VerseKey,
        pageNumber: Int,
        lineNumber: Int,
    ): List<MushafWord> {
        val words = listOf("بِسْمِ", "ٱللَّهِ", "ٱلرَّحْمَـٰنِ", "ٱلرَّحِيمِ")
        return words.mapIndexed { idx, text ->
            val pos = idx + 1
            MushafWord(
                id = pageNumber * 1000L + pos,
                location = "${verseKey.surah}:${verseKey.ayah}:$pos",
                verseKey = verseKey,
                position = pos,
                text = text,
                isAyahEnd = idx == words.lastIndex,
                pageNumber = pageNumber,
                lineNumber = lineNumber,
            )
        }
    }

    companion object {
        val FIXTURE_TRANSLATIONS: List<TranslationEdition> = listOf(
            TranslationEdition(
                identifier = "saheeh",
                language = "en",
                name = "Saheeh International",
                englishName = "Saheeh International",
                format = "text",
                direction = TextDirection.LTR,
            ),
            TranslationEdition(
                identifier = "en.clearquran",
                language = "en",
                name = "The Clear Quran",
                englishName = "The Clear Quran",
                format = "text",
                direction = TextDirection.LTR,
            ),
        )

        val FIXTURE_TAFASEER: List<TafseerEdition> = listOf(
            TafseerEdition(
                identifier = "169",
                language = "en",
                name = "Tafsir Ibn Kathir",
                englishName = "Tafsir Ibn Kathir",
                authorName = "Ibn Kathir",
                format = "text",
                direction = TextDirection.LTR,
            ),
            TafseerEdition(
                identifier = "16",
                language = "ar",
                name = "التفسير الميسر",
                englishName = "Al-Muyassar",
                authorName = "King Fahd Complex",
                format = "text",
                direction = TextDirection.RTL,
            ),
        )
    }
}
