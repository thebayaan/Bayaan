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
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SimilarVerseGroup
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource

/** Quran search and the verse study sources of the Rust engine. */
interface NativeStudyStore {
    fun searchQuran(query: String, limit: Int, offset: Int, cancel: FfiCancellationToken? = null): List<SearchHit>?
    fun getSearchHistory(scope: String): List<String>
    fun pushSearchHistory(scope: String, query: String): List<String>
    fun clearSearchHistory(scope: String)

    fun getWbwWords(verseKey: VerseKey, language: LanguageCode?): List<WbwWord>?
    fun wordAudioUrl(surah: Int, ayah: Int, wordPosition: Int): String
    fun getWordStudy(verseKey: VerseKey): WordStudyBundle?
    fun irabForVerse(verseKey: VerseKey): List<IrabWord>
    fun irabPassagesForVerse(verseKey: VerseKey): List<IrabPassage>
    fun irabBookPassagesForVerses(verseKeys: List<VerseKey>): List<FfiIrabBookPassages>
    fun getWordStudyWordsTab(verseKey: VerseKey, language: LanguageCode?): FfiWordStudyWordsTab?
    fun getWordStudyBooksTab(verseKeys: List<VerseKey>): FfiWordStudyBooksTab?
    fun gharibForVerse(verseKey: VerseKey): List<GharibEntry>
    fun gharibSources(): List<WordStudySource>
    fun rasmForVerse(verseKey: VerseKey): List<RasmNote>
    fun rasmSources(): List<WordStudySource>
    fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup>?
    fun studySimilarVerses(verseKey: VerseKey, minScore: Int): List<SimilarVerseMatch>
    fun studyHasSimilarVerses(verseKey: VerseKey): Boolean
    fun studySharedPhrases(verseKey: VerseKey): List<FfiSharedPhraseGroup>
    fun studyHasSharedPhrases(verseKey: VerseKey): Boolean
    fun getThemesForVerse(verseKey: VerseKey): List<String>?
    fun themesForVerse(verseKey: VerseKey): List<FfiAyahTheme>
    fun themesForSurah(surah: Int): List<FfiAyahTheme>
    fun mushafVerseReadings(verseKey: VerseKey): List<FfiWordReadingSlot>
    fun mushafWordReadings(verseKey: VerseKey, wordPosition: Int): FfiWordReadingSlot?
    fun searchRootById(rootId: Int, lemmaId: Int?): FfiRootSearchHits?
    fun searchRoot(rootText: String): FfiRootSearchHits?
    fun searchAllRoots(): List<FfiQuranRoot>
    fun analyzeTextTajweedSpans(text: String, darkMode: Boolean): List<FfiTajweedSpan>
    fun getVerseTajweedSpans(verseKey: VerseKey, text: String, darkMode: Boolean): List<FfiTajweedSpan>
    fun findTextAllahNameSpans(text: String): List<FfiAllahNameSpan>
}
