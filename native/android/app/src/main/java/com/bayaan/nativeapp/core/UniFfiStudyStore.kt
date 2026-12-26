package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.BayaanEngine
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
import com.bayaan.core.ffi.analyzeTextTajweedSpans as ffiAnalyzeTextTajweedSpans
import com.bayaan.core.ffi.findTextAllahNameSpans as ffiFindTextAllahNameSpans
import com.bayaan.core.ffi.wordAudioUrl as ffiWordAudioUrl
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SimilarVerseGroup
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource

/** [NativeStudyStore] over the Rust engine. */
internal class UniFfiStudyStore(
    private val engine: BayaanEngine,
) : NativeStudyStore {

    // ── Search & 11 Study APIs ────────────────────────────────────────────────

    override fun searchQuran(
        query: String,
        limit: Int,
        offset: Int,
        cancel: FfiCancellationToken?,
    ): List<SearchHit>? = optionalDbCall {
        engine.searchQuranText(
            text = query,
            limit = limit.coerceAtLeast(1).toUInt(),
            offset = offset.coerceAtLeast(0).toUInt(),
            cancel = cancel,
        ).map { it.toAppModel() }
    }

    override fun getSearchHistory(scope: String): List<String> =
        runCatching { engine.searchHistoryList(scope) }.getOrDefault(emptyList())

    override fun pushSearchHistory(scope: String, query: String): List<String> =
        runCatching { engine.searchHistoryPush(scope, query) }.getOrDefault(emptyList())

    override fun clearSearchHistory(scope: String) {
        runCatching { engine.searchHistoryClear(scope) }
    }

    override fun getWbwWords(verseKey: VerseKey, language: LanguageCode?): List<WbwWord>? =
        optionalDbCall {
            engine.wbwForVerse(verseKey.toFfi(), language?.toFfi()).map { it.toAppModel() }
        }

    override fun wordAudioUrl(surah: Int, ayah: Int, wordPosition: Int): String =
        ffiWordAudioUrl(
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            ayah = ayah.coerceAtLeast(1).toUShort(),
            wordPosition = wordPosition.coerceAtLeast(1).toUShort(),
        )

    override fun getWordStudy(verseKey: VerseKey): WordStudyBundle? {
        val ffiKey = verseKey.toFfi()
        val irabWords = optionalDbCall { engine.irabForVerse(ffiKey).map { it.toAppModel() } }
        val irabPassages = optionalDbCall { engine.irabPassagesForVerse(ffiKey).map { it.toAppModel() } }
        val gharibEntries = optionalDbCall { engine.gharibForVerse(ffiKey).map { it.toAppModel() } }
        val rasmNotes = optionalDbCall { engine.rasmForVerse(ffiKey).map { it.toAppModel() } }

        if (irabWords == null && irabPassages == null && gharibEntries == null && rasmNotes == null) {
            return null
        }
        val combinedSources = (gharibSources() + rasmSources()).distinctBy { it.id }
        return WordStudyBundle(
            verseKey = verseKey,
            irabWords = irabWords.orEmpty(),
            irabPassages = irabPassages.orEmpty(),
            gharibEntries = gharibEntries.orEmpty(),
            rasmNotes = rasmNotes.orEmpty(),
            sources = combinedSources,
        )
    }

    override fun irabForVerse(verseKey: VerseKey): List<IrabWord> =
        optionalDbCall { engine.irabForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun irabPassagesForVerse(verseKey: VerseKey): List<IrabPassage> =
        optionalDbCall { engine.irabPassagesForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun irabBookPassagesForVerses(verseKeys: List<VerseKey>): List<FfiIrabBookPassages> =
        optionalDbCall { engine.irabBookPassagesForVerses(verseKeys.map { it.toFfi() }) }.orEmpty()

    override fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode?,
    ): FfiWordStudyWordsTab? = optionalDbCall {
        engine.getWordStudyWordsTab(verseKey.toFfi(), language?.toFfi())
    }

    override fun getWordStudyBooksTab(verseKeys: List<VerseKey>): FfiWordStudyBooksTab? =
        optionalDbCall {
            engine.getWordStudyBooksTab(verseKeys.map { it.toFfi() })
        }

    override fun gharibForVerse(verseKey: VerseKey): List<GharibEntry> =
        optionalDbCall { engine.gharibForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun gharibSources(): List<WordStudySource> =
        optionalDbCall { engine.gharibSources().map { it.toAppModel() } }.orEmpty()

    override fun rasmForVerse(verseKey: VerseKey): List<RasmNote> =
        optionalDbCall { engine.rasmForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun rasmSources(): List<WordStudySource> =
        optionalDbCall { engine.rasmSources().map { it.toAppModel() } }.orEmpty()

    override fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup>? =
        optionalDbCall {
            engine.similarVerses(verseKey.toFfi()).map { it.toAppModel() }
        }

    override fun studySimilarVerses(verseKey: VerseKey, minScore: Int): List<SimilarVerseMatch> =
        optionalDbCall {
            engine.studySimilarVerses(
                verseKey = verseKey.toFfi(),
                minScore = minScore.coerceIn(0, 100).toUShort(),
            ).map { it.toAppModel() }
        }.orEmpty()

    override fun studyHasSimilarVerses(verseKey: VerseKey): Boolean =
        optionalDbCall { engine.studyHasSimilarVerses(verseKey.toFfi()) } ?: false

    override fun studySharedPhrases(verseKey: VerseKey): List<FfiSharedPhraseGroup> =
        optionalDbCall { engine.studySharedPhrases(verseKey.toFfi()) }.orEmpty()

    override fun studyHasSharedPhrases(verseKey: VerseKey): Boolean =
        optionalDbCall { engine.studyHasSharedPhrases(verseKey.toFfi()) } ?: false

    override fun getThemesForVerse(verseKey: VerseKey): List<String>? =
        optionalDbCall {
            engine.themesForVerse(verseKey.toFfi()).map { it.theme }
        }

    override fun themesForVerse(verseKey: VerseKey): List<FfiAyahTheme> =
        optionalDbCall { engine.themesForVerse(verseKey.toFfi()) }.orEmpty()

    override fun themesForSurah(surah: Int): List<FfiAyahTheme> =
        optionalDbCall {
            engine.themesForSurah(surah.coerceIn(1, TOTAL_SURAHS).toUShort())
        }.orEmpty()

    override fun mushafVerseReadings(verseKey: VerseKey): List<FfiWordReadingSlot> =
        optionalDbCall { engine.mushafVerseReadings(verseKey.toFfi()) }.orEmpty()

    override fun mushafWordReadings(
        verseKey: VerseKey,
        wordPosition: Int,
    ): FfiWordReadingSlot? = optionalDbCall {
        engine.mushafWordReadings(
            verseKey = verseKey.toFfi(),
            position = wordPosition.coerceAtLeast(1).toUShort(),
        )
    }

    override fun searchRootById(rootId: Int, lemmaId: Int?): FfiRootSearchHits? = optionalDbCall {
        engine.searchRootById(
            rootId = rootId.coerceAtLeast(0).toUInt(),
            lemmaId = lemmaId?.coerceAtLeast(0)?.toUInt(),
        )
    }

    override fun searchRoot(rootText: String): FfiRootSearchHits? = optionalDbCall {
        engine.searchRoot(rootText)
    }

    override fun searchAllRoots(): List<FfiQuranRoot> =
        optionalDbCall { engine.searchAllRoots() }.orEmpty()

    override fun analyzeTextTajweedSpans(text: String, darkMode: Boolean): List<FfiTajweedSpan> =
        ffiAnalyzeTextTajweedSpans(text, darkMode)

    override fun getVerseTajweedSpans(
        verseKey: VerseKey,
        text: String,
        darkMode: Boolean,
    ): List<FfiTajweedSpan> = optionalDbCall {
        engine.getVerseTajweedSpans(verseKey.toFfi(), text, darkMode)
    } ?: ffiAnalyzeTextTajweedSpans(text, darkMode)

    override fun findTextAllahNameSpans(text: String): List<FfiAllahNameSpan> =
        ffiFindTextAllahNameSpans(text)
}
