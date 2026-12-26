package com.bayaan.nativeapp.ui.study

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafLineType
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.share.RewayahVerse
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.share.RewayahWordSlot
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Production [VerseStudyGateway] delegating 100% through [BayaanRepository] (backed strictly by
 * the live Rust UniFFI `BayaanEngine`), executing off-main on [ioDispatcher] with cooperative
 * [FfiCancellationToken] checks.
 */
class RustVerseStudyGateway(
    private val repository: BayaanRepository,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) : VerseStudyGateway {

    private fun checkNotCancelled(cancel: FfiCancellationToken?) {
        if (cancel != null && runCatching { cancel.isCancelled() }.getOrDefault(false)) {
            throw CancellationException("Study query cancelled via FfiCancellationToken")
        }
    }

    private inline fun <T> safeSuspend(block: () -> T): T? = try {
        block()
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Throwable) {
        null
    }

    override suspend fun getVerseArabicText(
        verseKey: VerseKey,
        script: MushafScript,
        rewayah: RewayahId,
        cancel: FfiCancellationToken?,
    ): String = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val direct = safeSuspend { repository.getVerseArabicText(rewayah, verseKey) }.orEmpty()
        if (direct.isNotBlank()) return@withContext direct
        checkNotCancelled(cancel)
        val page = repository.getPageForVerse(verseKey, script)
        checkNotCancelled(cancel)
        val layout = repository.getMushafPage(page, script, rewayah)
        val pageWords = layout.lines
            .filter { it.lineType == MushafLineType.AYAH }
            .flatMap { it.words }
            .filter { it.verseKey == verseKey && !it.isAyahEnd }
            .map { it.text }
        if (pageWords.isNotEmpty()) {
            return@withContext pageWords.joinToString(" ")
        }
        // Word-by-word text is Hafs: never shown under another rewayah's name.
        if (rewayah != RewayahId.HAFS) return@withContext ""
        checkNotCancelled(cancel)
        repository.wbwForVerse(verseKey, LanguageCode.EN)
            .mapNotNull { it.textUthmani ?: it.textIndoPak }
            .joinToString(" ")
    }

    /** Word slots of a Hafs verse in [rewayah] (a verse never crosses a page of this layout). */
    private suspend fun verseSlots(verseKey: VerseKey, rewayah: RewayahId): List<RewayahWordSlot> = safeSuspend {
        val page = repository.getPageForVerse(verseKey, MushafScript.MADANI_1421)
        repository.getMushafPage(page, MushafScript.MADANI_1421, rewayah).lines
            .filter { it.lineType == MushafLineType.AYAH }
            .flatMap { it.words }
            .filter { it.verseKey == verseKey }
            .map { RewayahWordSlot(it.id, it.position, it.text) }
    }.orEmpty()

    override suspend fun getMarkedVerseText(
        verseKey: VerseKey,
        rewayah: RewayahId,
        cancel: FfiCancellationToken?,
    ): String = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        verseSlots(verseKey, rewayah)
            .filter { it.text.isNotBlank() }
            .joinToString(" ") { it.text }
            .ifBlank { getVerseArabicText(verseKey, MushafScript.MADANI_1421, rewayah, cancel) }
    }

    override suspend fun getRewayahVerses(
        rewayah: RewayahId,
        unitKeys: List<String>,
        hafsKeys: List<VerseKey>,
        cancel: FfiCancellationToken?,
    ): List<RewayahVerse>? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        if (rewayah == RewayahId.HAFS) return@withContext emptyList()
        val surahs = if (unitKeys.isNotEmpty()) {
            unitKeys.mapNotNull { it.substringBefore(':').toIntOrNull() }
        } else {
            hafsKeys.map { it.surah }
        }
        val unitsBySurah = surahs.distinct().associateWith { surah ->
            safeSuspend { repository.rewayahVerseUnitsForSurah(rewayah, surah) }
                ?.takeIf { it.isNotEmpty() }
                ?: return@withContext null
        }
        val units = RewayahVerseText.selectUnits(unitsBySurah, unitKeys, hafsKeys.map { it.asKeyString() })
        checkNotCancelled(cancel)
        val slots = units.flatMap { it.hafsKeys }.distinct().associateWith { key ->
            verseSlots(hafsVerseKey(key), rewayah)
        }
        val verses = units.map { unit ->
            RewayahVerseText.toVerse(unit, unitsBySurah.getValue(unit.surah.toInt())) { slots.getValue(it) }
        }
        verses.takeIf { list -> list.none { it.text.isBlank() } }
    }

    override suspend fun getAdjacentRewayahVerse(
        rewayah: RewayahId,
        verse: RewayahVerse,
        delta: Int,
        cancel: FfiCancellationToken?,
    ): RewayahVerse? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val target = when {
            delta > 0 && verse.ayah < verse.surahVerseCount -> "${verse.surah}:${verse.ayah + 1}"
            delta > 0 && verse.surah < LAST_SURAH -> "${verse.surah + 1}:1"
            delta < 0 && verse.ayah > 1 -> "${verse.surah}:${verse.ayah - 1}"
            delta < 0 && verse.surah > 1 -> safeSuspend {
                repository.rewayahVerseUnitsForSurah(rewayah, verse.surah - 1).lastOrNull()?.key
            }
            else -> null
        } ?: return@withContext null
        getRewayahVerses(rewayah, listOf(target), emptyList(), cancel)?.singleOrNull()
    }

    override suspend fun getPhraseText(
        sourceVerseKey: VerseKey,
        from: Int,
        to: Int,
        rewayah: RewayahId,
        cancel: FfiCancellationToken?,
    ): String = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        RewayahVerseText.phraseText(
            slots = verseSlots(sourceVerseKey, rewayah),
            // The phrases count words as the word-by-word data does, which joins two slots in some verses.
            from = slotPositionsOf(sourceVerseKey, from).first(),
            to = slotPositionsOf(sourceVerseKey, to).last(),
            isHafs = rewayah == RewayahId.HAFS,
        )
    }

    override suspend fun getAvailableTranslations(
        cancel: FfiCancellationToken?,
    ): List<TranslationEdition> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val catalog = repository.getAvailableTranslations()
        val ids = catalog.map { it.identifier }
        // An edition is on the device when it has text: ids of others return no row.
        val onDevice = PROBE_VERSES.flatMapTo(mutableSetOf()) { verse ->
            repository.verseTranslations(verse, ids).map { it.editionId }
        }
        val prefs = repository.observePreferences().value
        onDevice += prefs.activeTranslationIds.ifEmpty { listOf(prefs.translationEditionId) }
        catalog.filter { it.identifier in onDevice }
    }

    override suspend fun getAvailableTafaseer(
        cancel: FfiCancellationToken?,
    ): List<TafseerEdition> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val catalog = repository.getAvailableTafaseer()
        val ids = catalog.map { it.identifier }
        val onDevice = PROBE_VERSES.flatMapTo(mutableSetOf()) { verse ->
            repository.verseTafseers(verse, ids).map { it.editionId }
        }
        catalog.filter { it.identifier in onDevice }
    }

    override suspend fun getParallelTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
        cancel: FfiCancellationToken?,
    ): List<RichVerseTranslation> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val ids = editionIds.ifEmpty {
            repository.observePreferences().value.activeTranslationIds
                .ifEmpty { listOf(repository.observePreferences().value.translationEditionId) }
        }
        val fromFfi = safeSuspend {
            repository.verseTranslations(verseKey, ids).map { it.toRichModel() }
        }
        if (!fromFfi.isNullOrEmpty()) return@withContext fromFfi
        checkNotCancelled(cancel)
        ids.map { id ->
            checkNotCancelled(cancel)
            val tr = repository.getVerseTranslation(verseKey, id)
            RichVerseTranslation(
                verseKey = tr.verseKey,
                editionId = tr.editionId,
                editionName = tr.editionName,
                language = "",
                text = tr.text,
                direction = tr.direction,
                footnotes = tr.footnotes,
            ).let { TranslationFootnotes.number(it, tr.rawText) }
        }.filter { it.text.isNotBlank() }
    }

    override suspend fun getVerseTafseer(
        verseKey: VerseKey,
        editionId: String,
        cancel: FfiCancellationToken?,
    ): RichVerseTafseer? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val fromFfi = safeSuspend {
            repository.verseTafseers(verseKey, listOf(editionId)).firstOrNull()?.toRichModel()
        }
        if (fromFfi != null) return@withContext fromFfi
        checkNotCancelled(cancel)
        val fallback = repository.getVerseTafseer(verseKey, editionId)
        if (fallback.text.isBlank() && fallback.rawHtml.isBlank()) return@withContext null
        val raw = fallback.rawHtml.ifBlank { fallback.text }
        RichVerseTafseer(
            editionId = fallback.editionId,
            editionName = fallback.editionName,
            authorName = fallback.authorName,
            language = "",
            direction = fallback.direction,
            surahNumber = verseKey.surah,
            fromAyah = fallback.fromAyah,
            toAyah = fallback.toAyah,
            groupVerseKey = fallback.groupVerseKey,
            rawHtml = raw,
            plainText = VerseClipboardFormatter.stripHtmlTags(fallback.text.ifBlank { raw }),
            sections = emptyList(),
        )
    }

    override suspend fun getWbwWords(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken?,
    ): List<WbwWord> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        // Never expose raw DB audio_url (includes stop marks); resolve strictly via Rust wordAudioUrl.
        withMushafSpelling(repository.wbwForVerse(verseKey, language).map { it.copy(audioUrl = null) })
    }

    /** Word-by-word entries with the mushaf's Hafs words: the glossary's own spelling is damaged in places. */
    private suspend fun withMushafSpelling(words: List<WbwWord>): List<WbwWord> {
        val slots = words.map { it.verseKey }.distinct().associateWith { verse ->
            verseSlots(verse, RewayahId.HAFS).associate { it.position to it.text }
        }
        return words.map { word ->
            val text = mushafWordAt(word.verseKey, word.position, slots.getValue(word.verseKey))
            if (text == null) word else word.copy(textUthmani = text)
        }
    }

    override suspend fun getWordPositions(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken?,
    ): List<Int> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.wbwForVerse(verseKey, language).map { it.position }
    }

    override suspend fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken?,
    ): WordStudyWordsTabData = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val tab = safeSuspend {
            repository.getWordStudyWordsTab(verseKey, language)?.toStudyModel()
        }
        if (tab != null) {
            return@withContext tab.copy(wbwWords = withMushafSpelling(tab.wbwWords))
        }
        checkNotCancelled(cancel)
        val wbw = repository.wbwForVerse(verseKey, language).map { it.copy(audioUrl = null) }
        checkNotCancelled(cancel)
        val bundle = repository.getWordStudy(verseKey)
        checkNotCancelled(cancel)
        val readings = safeSuspend {
            repository.mushafVerseReadings(verseKey).map { it.toStudyModel() }
        }.orEmpty()
        checkNotCancelled(cancel)
        val translit = safeSuspend { repository.getVerseTransliteration(verseKey) }.orEmpty()
        WordStudyWordsTabData(
            verseKey = verseKey,
            wbwWords = withMushafSpelling(wbw),
            irabWords = bundle.irabWords,
            gharibEntries = bundle.gharibEntries,
            rasmNotes = bundle.rasmNotes,
            rewayahReadings = readings,
            transliteration = translit,
        )
    }

    override suspend fun getWordStudyBooksTab(
        verseKeys: List<VerseKey>,
        cancel: FfiCancellationToken?,
    ): WordStudyBooksTabData = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val keys = verseKeys.distinct()
        val parts = keys.map { key -> key to booksForVerse(key, cancel) }
        WordStudyBooksTabData(verseKeys = keys, groups = mergeBookPassages(parts))
    }

    private suspend fun booksForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<IrabBookPassagesGroup> {
        checkNotCancelled(cancel)
        val keys = listOf(verseKey)
        val fromTab = safeSuspend { repository.getWordStudyBooksTab(keys)?.books?.map { it.toStudyModel() } }
        if (fromTab != null) return fromTab
        checkNotCancelled(cancel)
        val bookGroups = safeSuspend {
            repository.irabBookPassagesForVerses(keys).map { it.toStudyModel() }
        }
        if (!bookGroups.isNullOrEmpty()) return bookGroups
        checkNotCancelled(cancel)
        val passages = repository.irabPassagesForVerse(verseKey)
        // The books database did not answer: not the same as a verse the books do not discuss.
        check(passages.isNotEmpty()) { "I'rab books cannot be read" }
        return passages.groupBy { it.bookId }.map { (bookId, list) ->
            val first = list.first()
            IrabBookPassagesGroup(
                bookId = bookId,
                bookNameAr = first.bookNameAr,
                authorAr = first.authorAr,
                passages = list.distinctBy { it.id },
            )
        }
    }

    override suspend fun getIrabForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<IrabWord> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.irabForVerse(verseKey)
    }

    override suspend fun getGharibForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<GharibEntry> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.gharibForVerse(verseKey)
    }

    override suspend fun getGharibSources(
        cancel: FfiCancellationToken?,
    ): List<WordStudySource> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.gharibSources()
    }

    override suspend fun getRasmForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<RasmNote> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.rasmForVerse(verseKey)
    }

    override suspend fun getRasmSources(
        cancel: FfiCancellationToken?,
    ): List<WordStudySource> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.rasmSources()
    }

    override suspend fun getVerseReadings(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<WordReadingSlot> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.mushafVerseReadings(verseKey).map { it.toStudyModel() }
    }

    override suspend fun hasSimilarVerses(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): Boolean = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.studyHasSimilarVerses(verseKey)
    }

    override suspend fun getSimilarVerseMatches(
        verseKey: VerseKey,
        minScore: Int,
        cancel: FfiCancellationToken?,
    ): List<SimilarVerseMatch> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.similarVerses(verseKey, minScore.coerceAtLeast(0))
            .filter { it.matchedVerseKey != verseKey }
    }

    override suspend fun hasSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): Boolean = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.studyHasSharedPhrases(verseKey)
    }

    override suspend fun getSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<SharedPhraseGroup> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.studySharedPhrases(verseKey).map { it.toStudyModel() }
    }

    override suspend fun getThemesForVerse(
        verseKey: VerseKey,
        rewayah: RewayahId,
        cancel: FfiCancellationToken?,
    ): List<AyahThemePassage> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val themes = repository.themesForVerse(verseKey).map { it.toStudyModel() }
        if (rewayah == RewayahId.HAFS) return@withContext themes
        themes.map { theme ->
            val units = safeSuspend { repository.rewayahVerseUnitsForSurah(rewayah, theme.surahId) }.orEmpty()
            val passageUnits = RewayahVerseText.selectUnits(
                unitsBySurah = mapOf(theme.surahId to units),
                unitKeys = emptyList(),
                hafsKeys = (theme.ayahFrom..theme.ayahTo).map { "${theme.surahId}:$it" },
            )
            theme.copy(rewayahVerseKeys = passageUnits.map { it.key })
        }
    }

    override suspend fun searchRoot(
        rootText: String,
        cancel: FfiCancellationToken?,
    ): RootSearchResult? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchRoot(rootText)?.toStudyModel()
    }

    override suspend fun searchRootById(
        rootId: Long,
        lemmaId: Long?,
        cancel: FfiCancellationToken?,
    ): RootSearchResult? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchRootById(rootId.toInt(), lemmaId?.toInt())?.toStudyModel()
    }

    override suspend fun searchRootLemmas(
        rootId: Long,
        cancel: FfiCancellationToken?,
    ): List<QuranRootLemmaSummary> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchRootById(rootId.toInt(), null)
            ?.lemmas
            .orEmpty()
            .map { it.toStudyModel() }
    }

    override suspend fun searchAllRoots(
        cancel: FfiCancellationToken?,
    ): List<QuranRootSummary> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchAllRoots().map { it.toStudyModel() }
    }

    override suspend fun getHighlightPalette(
        cancel: FfiCancellationToken?,
    ): List<HighlightSwatchOption> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val specs = safeSuspend { repository.getVerseHighlightPalette() }
        if (specs.isNullOrEmpty()) StudyHighlightPalette.defaults else StudyHighlightPalette.fromFfi(specs)
    }

    override suspend fun getVerseTajweed(
        verses: List<Pair<VerseKey, String>>,
        cancel: FfiCancellationToken?,
    ): TajweedSpanSet = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val shown = verses.filter { (_, text) -> text.isNotBlank() }
        TajweedSpanSet(
            light = joinTajweedSpans(shown.map { (key, text) -> text to verseSpans(key, text, isDarkMode = false) }),
            dark = joinTajweedSpans(shown.map { (key, text) -> text to verseSpans(key, text, isDarkMode = true) }),
        )
    }

    override suspend fun getWordTajweed(
        words: List<WbwWord>,
        cancel: FfiCancellationToken?,
    ): Map<Int, TajweedSpanSet> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val verseKey = words.firstOrNull()?.verseKey ?: return@withContext emptyMap()
        val texts = words.map { it.textUthmani ?: it.textIndoPak.orEmpty() }
        val verseText = texts.joinToString(" ")
        val light = splitTajweedSpans(texts, verseSpans(verseKey, verseText, isDarkMode = false))
        val dark = splitTajweedSpans(texts, verseSpans(verseKey, verseText, isDarkMode = true))
        words.indices.associate { i -> words[i].position to TajweedSpanSet(light[i], dark[i]) }
    }

    private suspend fun verseSpans(verseKey: VerseKey, text: String, isDarkMode: Boolean): List<TajweedColorSpan> =
        safeSuspend { repository.getVerseTajweedSpans(verseKey, text, isDarkMode).map { it.toStudySpan() } }
            .orEmpty()

    override fun resolveWordAudioUrl(
        verseKey: VerseKey,
        wordPosition: Int,
        rewayah: RewayahId,
        wordText: String?,
        isAyahEnd: Boolean,
    ): String? = WbwAudioResolver.resolveHafsWordAudioUrl(
        verseKey = verseKey,
        wordPosition = wordPosition,
        rewayah = rewayah,
        wordText = wordText,
        isAyahEnd = isAyahEnd,
        urlResolver = { surah, ayah, pos -> repository.wordAudioUrl(surah, ayah, pos) },
    )

    override fun rewayahShortLabel(rewayah: RewayahId, isArabicUi: Boolean): String =
        when {
            !isArabicUi -> rewayah.shortLabel
            // Al-Kisa'i has an al-Duri too (`content:rewayah.short.al-duri-abi-amr`).
            rewayah == RewayahId.DURI -> "الدوري (أبو عمرو)"
            else -> rewayah.arabicName.substringBefore(" عن ").trim()
        }

    private companion object {
        const val LAST_SURAH = 114

        /** Verses that show whether an edition is on the device; one may lack text for the first. */
        val PROBE_VERSES = listOf(VerseKey(1, 1), VerseKey(2, 255), VerseKey(112, 1))
    }
}

/** The verse of a Hafs key Rust returned (`"S:A"`), without validating it again. */
internal fun hafsVerseKey(key: String): VerseKey =
    VerseKey(key.substringBefore(':').toInt(), key.substringAfter(':').substringBefore(':').toInt())
