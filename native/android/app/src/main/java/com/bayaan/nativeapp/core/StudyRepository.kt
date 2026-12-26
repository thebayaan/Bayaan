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

/** Quran search and the verse study sources. */
interface StudyRepository {

    // ── Search & Instant Command Jumps ────────────────────────────────────────

    /** Surahs matching [query], best first, other spellings and half-typed names included. */
    suspend fun searchSurahs(query: String): List<SurahMeta> = emptyList()

    /** Ids of the reciters matching [query], best first. */
    suspend fun rankReciterIds(query: String): List<String> = emptyList()

    /** The place [rawQuery] names; a typed verse number is read in the numbering of [rewayah]. */
    suspend fun parseSearchJump(
        rawQuery: String,
        script: MushafScript = MushafScript.MADANI_1421,
        rewayah: RewayahId = RewayahId.HAFS,
    ): SearchJumpTarget?

    suspend fun searchQuran(
        query: String,
        limit: Int = 30,
        offset: Int = 0,
    ): List<SearchHit>

    suspend fun searchQuranCancellable(
        query: String,
        limit: Int = 30,
        offset: Int = 0,
        cancel: FfiCancellationToken? = null,
    ): List<SearchHit>

    suspend fun getSearchHistory(scope: String): List<String>

    suspend fun pushSearchHistory(scope: String, query: String): List<String>

    suspend fun clearSearchHistory(scope: String)

    // ── All 11 Verse Study APIs (Zero Kotlin Catalogs / Fallbacks) ────────────

    suspend fun getWbwWords(verseKey: VerseKey, language: LanguageCode): List<WbwWord>
    suspend fun getWordStudy(verseKey: VerseKey): WordStudyBundle
    suspend fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup>

    /** 3. Word-by-Word entries for [verseKey] in [language] (or active engine language when null). */
    suspend fun wbwForVerse(
        verseKey: VerseKey,
        language: LanguageCode? = null,
    ): List<WbwWord>

    /** 4. Canonical 1-based word-only Hafs WBW audio URL skipping stop marks. */
    fun wordAudioUrl(surah: Int, ayah: Int, wordPosition: Int): String

    /** 5. Per-word I'rab & morphology analysis from `irab-v2.db`. */
    suspend fun irabForVerse(verseKey: VerseKey): List<IrabWord>

    /** Classical I'rab book passages for a single verse or verse selection (`'books'` tab). */
    suspend fun irabPassagesForVerse(verseKey: VerseKey): List<IrabPassage>
    suspend fun irabBookPassagesForVerses(verseKeys: List<VerseKey>): List<FfiIrabBookPassages>
    suspend fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode? = null,
    ): FfiWordStudyWordsTab?
    suspend fun getWordStudyBooksTab(verseKeys: List<VerseKey>): FfiWordStudyBooksTab?

    /** 6. Gharib al-Quran vocabulary glosses & sources from `gharib-v1.db`. */
    suspend fun gharibForVerse(verseKey: VerseKey): List<GharibEntry>
    suspend fun gharibSources(): List<WordStudySource>

    /** 7. Orthographic Rasm al-Uthmani notes & sources from `rasm-v1.db`. */
    suspend fun rasmForVerse(verseKey: VerseKey): List<RasmNote>
    suspend fun rasmSources(): List<WordStudySource>

    /** 8. Similar Verses (`'similar'` tab from `matching-ayah.db`, distinct from Shared Phrases). */
    suspend fun similarVerses(verseKey: VerseKey, minScore: Int = 0): List<SimilarVerseMatch>
    suspend fun studyHasSimilarVerses(verseKey: VerseKey): Boolean

    /** 9. Shared Phrases (`'phrases'` tab from `mutashabihat.db`, distinct from Similar Verses). */
    suspend fun studySharedPhrases(verseKey: VerseKey): List<FfiSharedPhraseGroup>
    suspend fun studyHasSharedPhrases(verseKey: VerseKey): Boolean

    /** 10. Thematic passage ranges covering [verseKey] or [surah] from `ayah-themes.db`. */
    suspend fun themesForVerse(verseKey: VerseKey): List<FfiAyahTheme>
    suspend fun themesForSurah(surah: Int): List<FfiAyahTheme>

    /** 11. Cross-rewayah Qira'at word readings from `dk_readings.db`. */
    suspend fun mushafVerseReadings(verseKey: VerseKey): List<FfiWordReadingSlot>
    suspend fun mushafWordReadings(verseKey: VerseKey, wordPosition: Int): FfiWordReadingSlot?

    /** Morphological Root & Lemma Explorer over `quran-search-v1.db`. */
    suspend fun searchRootById(rootId: Int, lemmaId: Int? = null): FfiRootSearchHits?
    suspend fun searchRoot(rootText: String): FfiRootSearchHits?
    suspend fun searchAllRoots(): List<FfiQuranRoot>

    /** Pure-Rust Hafs Tajweed & Allah/Rabb span analyzers (zero Kotlin rule regexes). */
    fun analyzeTextTajweedSpans(text: String, darkMode: Boolean): List<FfiTajweedSpan>
    suspend fun getVerseTajweedSpans(
        verseKey: VerseKey,
        text: String,
        darkMode: Boolean,
    ): List<FfiTajweedSpan>
    fun findTextAllahNameSpans(text: String): List<FfiAllahNameSpan>
}
