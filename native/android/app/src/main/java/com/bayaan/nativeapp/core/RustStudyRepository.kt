package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAllahNameSpan
import com.bayaan.core.ffi.FfiAyahTheme
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiIrabBookPassages
import com.bayaan.core.ffi.FfiQuranRoot
import com.bayaan.core.ffi.FfiRootSearchHits
import com.bayaan.core.ffi.FfiSharedPhraseGroup
import com.bayaan.core.ffi.FfiTajweedSpan
import com.bayaan.core.ffi.FfiWordReadingSlot
import com.bayaan.core.ffi.FfiWordStudyBooksTab
import com.bayaan.core.ffi.FfiWordStudyWordsTab
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.SimilarVerseGroup
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.ui.search.withCancellableFfi
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** [StudyRepository] over [BayaanNativeEngine]. */
internal class RustStudyRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val ioDispatcher: CoroutineDispatcher,
) : StudyRepository {

    // ── Search & Instant Command Jumps ────────────────────────────────────────

    override suspend fun parseSearchJump(
        rawQuery: String,
        script: MushafScript,
        rewayah: RewayahId,
    ): SearchJumpTarget? = withContext(ioDispatcher) {
        nativeEngine.parseSearchJump(rawQuery, script, rewayah)
    }

    override suspend fun searchSurahs(query: String): List<SurahMeta> = withContext(ioDispatcher) {
        if (query.isBlank()) emptyList() else nativeEngine.searchSurahs(query)
    }

    override suspend fun rankReciterIds(query: String): List<String> = withContext(ioDispatcher) {
        if (query.isBlank()) emptyList() else nativeEngine.rankReciterIds(query)
    }

    override suspend fun searchQuran(query: String, limit: Int, offset: Int): List<SearchHit> =
        searchQuranCancellable(query, limit, offset, null)

    override suspend fun searchQuranCancellable(
        query: String,
        limit: Int,
        offset: Int,
        cancel: FfiCancellationToken?,
    ): List<SearchHit> = withCancellableFfi(ioDispatcher, cancel) { token ->
        nativeEngine.searchQuran(query, limit, offset, token).orEmpty()
    }

    override suspend fun getSearchHistory(scope: String): List<String> = withContext(ioDispatcher) {
        nativeEngine.getSearchHistory(scope)
    }

    override suspend fun pushSearchHistory(scope: String, query: String): List<String> =
        withContext(ioDispatcher) {
            nativeEngine.pushSearchHistory(scope, query)
        }

    override suspend fun clearSearchHistory(scope: String) = withContext(ioDispatcher) {
        nativeEngine.clearSearchHistory(scope)
    }

    // ── All 11 Verse Study APIs ───────────────────────────────────────────────

    override suspend fun getWbwWords(verseKey: VerseKey, language: LanguageCode): List<WbwWord> =
        withContext(ioDispatcher) {
            nativeEngine.getWbwWords(verseKey, language).orEmpty()
        }

    override suspend fun getWordStudy(verseKey: VerseKey): WordStudyBundle =
        withContext(ioDispatcher) {
            nativeEngine.getWordStudy(verseKey) ?: WordStudyBundle(
                verseKey = verseKey,
                irabWords = emptyList(),
                irabPassages = emptyList(),
                gharibEntries = emptyList(),
                rasmNotes = emptyList(),
                sources = emptyList(),
            )
        }

    override suspend fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup> =
        withContext(ioDispatcher) {
            nativeEngine.getSimilarVerses(verseKey).orEmpty()
        }

    override suspend fun wbwForVerse(
        verseKey: VerseKey,
        language: LanguageCode?,
    ): List<WbwWord> = withContext(ioDispatcher) {
        nativeEngine.getWbwWords(verseKey, language).orEmpty()
    }

    override fun wordAudioUrl(surah: Int, ayah: Int, wordPosition: Int): String =
        nativeEngine.wordAudioUrl(surah, ayah, wordPosition)

    override suspend fun irabForVerse(verseKey: VerseKey): List<IrabWord> =
        withContext(ioDispatcher) {
            nativeEngine.irabForVerse(verseKey)
        }

    override suspend fun irabPassagesForVerse(verseKey: VerseKey): List<IrabPassage> =
        withContext(ioDispatcher) {
            nativeEngine.irabPassagesForVerse(verseKey)
        }

    override suspend fun irabBookPassagesForVerses(verseKeys: List<VerseKey>): List<FfiIrabBookPassages> =
        withContext(ioDispatcher) {
            nativeEngine.irabBookPassagesForVerses(verseKeys)
        }

    override suspend fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode?,
    ): FfiWordStudyWordsTab? = withContext(ioDispatcher) {
        nativeEngine.getWordStudyWordsTab(verseKey, language)
    }

    override suspend fun getWordStudyBooksTab(verseKeys: List<VerseKey>): FfiWordStudyBooksTab? =
        withContext(ioDispatcher) {
            nativeEngine.getWordStudyBooksTab(verseKeys)
        }

    override suspend fun gharibForVerse(verseKey: VerseKey): List<GharibEntry> =
        withContext(ioDispatcher) {
            nativeEngine.gharibForVerse(verseKey)
        }

    override suspend fun gharibSources(): List<WordStudySource> = withContext(ioDispatcher) {
        nativeEngine.gharibSources()
    }

    override suspend fun rasmForVerse(verseKey: VerseKey): List<RasmNote> =
        withContext(ioDispatcher) {
            nativeEngine.rasmForVerse(verseKey)
        }

    override suspend fun rasmSources(): List<WordStudySource> = withContext(ioDispatcher) {
        nativeEngine.rasmSources()
    }

    override suspend fun similarVerses(verseKey: VerseKey, minScore: Int): List<SimilarVerseMatch> =
        withContext(ioDispatcher) {
            nativeEngine.studySimilarVerses(verseKey, minScore)
        }

    override suspend fun studyHasSimilarVerses(verseKey: VerseKey): Boolean =
        withContext(ioDispatcher) {
            nativeEngine.studyHasSimilarVerses(verseKey)
        }

    override suspend fun studySharedPhrases(verseKey: VerseKey): List<FfiSharedPhraseGroup> =
        withContext(ioDispatcher) {
            nativeEngine.studySharedPhrases(verseKey)
        }

    override suspend fun studyHasSharedPhrases(verseKey: VerseKey): Boolean =
        withContext(ioDispatcher) {
            nativeEngine.studyHasSharedPhrases(verseKey)
        }

    override suspend fun themesForVerse(verseKey: VerseKey): List<FfiAyahTheme> =
        withContext(ioDispatcher) {
            nativeEngine.themesForVerse(verseKey)
        }

    override suspend fun themesForSurah(surah: Int): List<FfiAyahTheme> =
        withContext(ioDispatcher) {
            nativeEngine.themesForSurah(surah)
        }

    override suspend fun mushafVerseReadings(verseKey: VerseKey): List<FfiWordReadingSlot> =
        withContext(ioDispatcher) {
            nativeEngine.mushafVerseReadings(verseKey)
        }

    override suspend fun mushafWordReadings(
        verseKey: VerseKey,
        wordPosition: Int,
    ): FfiWordReadingSlot? = withContext(ioDispatcher) {
        nativeEngine.mushafWordReadings(verseKey, wordPosition)
    }

    override suspend fun searchRootById(rootId: Int, lemmaId: Int?): FfiRootSearchHits? =
        withContext(ioDispatcher) {
            nativeEngine.searchRootById(rootId, lemmaId)
        }

    override suspend fun searchRoot(rootText: String): FfiRootSearchHits? =
        withContext(ioDispatcher) {
            nativeEngine.searchRoot(rootText)
        }

    override suspend fun searchAllRoots(): List<FfiQuranRoot> = withContext(ioDispatcher) {
        nativeEngine.searchAllRoots()
    }

    override fun analyzeTextTajweedSpans(text: String, darkMode: Boolean): List<FfiTajweedSpan> =
        nativeEngine.analyzeTextTajweedSpans(text, darkMode)

    override suspend fun getVerseTajweedSpans(
        verseKey: VerseKey,
        text: String,
        darkMode: Boolean,
    ): List<FfiTajweedSpan> = withContext(ioDispatcher) {
        nativeEngine.getVerseTajweedSpans(verseKey, text, darkMode)
    }

    override fun findTextAllahNameSpans(text: String): List<FfiAllahNameSpan> =
        nativeEngine.findTextAllahNameSpans(text)
}
