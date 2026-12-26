package com.bayaan.nativeapp.ui.study

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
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

// ── Pure Rust Study Gateway (Zero Hardcoded Catalogs / Zero Duplicated Logic) ───

/**
 * Coroutine-friendly, cancellable ([FfiCancellationToken]) study gateway mapping 1:1 to Rust
 * `BayaanEngine` study APIs (`getVerseTranslations`, `getVerseTafaseer`, `getWordStudyWordsTab`,
 * `getWordStudyBooksTab`, `irabForVerse`, `gharibForVerse`, `rasmForVerse`, `mushafVerseReadings`,
 * `studySimilarVerses`, `studySharedPhrases`, `themesForVerse`, `searchRoot`/`searchRootById`,
 * `wordAudioUrl`, `analyzeTextTajweedSpans`).
 */
interface VerseStudyGateway {
    suspend fun getVerseArabicText(
        verseKey: VerseKey,
        script: MushafScript,
        rewayah: RewayahId,
        cancel: FfiCancellationToken? = null,
    ): String

    /** The text of a Hafs verse in [rewayah] as the mushaf shows it, verse markers included. */
    suspend fun getMarkedVerseText(
        verseKey: VerseKey,
        rewayah: RewayahId,
        cancel: FfiCancellationToken? = null,
    ): String

    /**
     * The verses of a non-Hafs [rewayah], in its own numbering, that [unitKeys] name or, without
     * them, that hold words of [hafsKeys]. Empty when none does (the unnumbered Fatiha basmala),
     * null when they cannot be read.
     */
    suspend fun getRewayahVerses(
        rewayah: RewayahId,
        unitKeys: List<String>,
        hafsKeys: List<VerseKey>,
        cancel: FfiCancellationToken? = null,
    ): List<RewayahVerse>?

    /** The verse of [rewayah] before ([delta] < 0) or after [verse], or null at the ends. */
    suspend fun getAdjacentRewayahVerse(
        rewayah: RewayahId,
        verse: RewayahVerse,
        delta: Int,
        cancel: FfiCancellationToken? = null,
    ): RewayahVerse?

    /** Words [from]..[to] of the Hafs verse [sourceVerseKey], in [rewayah]. */
    suspend fun getPhraseText(
        sourceVerseKey: VerseKey,
        from: Int,
        to: Int,
        rewayah: RewayahId,
        cancel: FfiCancellationToken? = null,
    ): String

    /** The translations with text on this device, and the active ones, whether or not they have. */
    suspend fun getAvailableTranslations(cancel: FfiCancellationToken? = null): List<TranslationEdition>

    /** The tafaseer with text on this device. */
    suspend fun getAvailableTafaseer(cancel: FfiCancellationToken? = null): List<TafseerEdition>

    suspend fun getParallelTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
        cancel: FfiCancellationToken? = null,
    ): List<RichVerseTranslation>

    suspend fun getVerseTafseer(
        verseKey: VerseKey,
        editionId: String,
        cancel: FfiCancellationToken? = null,
    ): RichVerseTafseer?

    suspend fun getWbwWords(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken? = null,
    ): List<WbwWord>

    /** Positions of the word-by-word words of a Hafs verse. */
    suspend fun getWordPositions(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken? = null,
    ): List<Int>

    /** The i'rab texts name words by `{{position}}` placeholders ([splitIrabRefs]). */
    suspend fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken? = null,
    ): WordStudyWordsTabData

    suspend fun getWordStudyBooksTab(
        verseKeys: List<VerseKey>,
        cancel: FfiCancellationToken? = null,
    ): WordStudyBooksTabData

    suspend fun getIrabForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<IrabWord>

    suspend fun getGharibForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<GharibEntry>

    suspend fun getGharibSources(cancel: FfiCancellationToken? = null): List<WordStudySource>

    suspend fun getRasmForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<RasmNote>

    suspend fun getRasmSources(cancel: FfiCancellationToken? = null): List<WordStudySource>

    suspend fun getVerseReadings(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<WordReadingSlot>

    suspend fun hasSimilarVerses(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): Boolean

    suspend fun getSimilarVerseMatches(
        verseKey: VerseKey,
        minScore: Int = 0,
        cancel: FfiCancellationToken? = null,
    ): List<SimilarVerseMatch>

    suspend fun hasSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): Boolean

    suspend fun getSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<SharedPhraseGroup>

    suspend fun getThemesForVerse(
        verseKey: VerseKey,
        rewayah: RewayahId,
        cancel: FfiCancellationToken? = null,
    ): List<AyahThemePassage>

    suspend fun searchRoot(
        rootText: String,
        cancel: FfiCancellationToken? = null,
    ): RootSearchResult?

    suspend fun searchRootById(
        rootId: Long,
        lemmaId: Long? = null,
        cancel: FfiCancellationToken? = null,
    ): RootSearchResult?

    suspend fun searchRootLemmas(
        rootId: Long,
        cancel: FfiCancellationToken? = null,
    ): List<QuranRootLemmaSummary>

    suspend fun searchAllRoots(cancel: FfiCancellationToken? = null): List<QuranRootSummary>

    suspend fun getHighlightPalette(cancel: FfiCancellationToken? = null): List<HighlightSwatchOption>

    /** Hafs tajweed of the given verses' texts joined with one space, from the verse-aligned data. */
    suspend fun getVerseTajweed(
        verses: List<Pair<VerseKey, String>>,
        cancel: FfiCancellationToken? = null,
    ): TajweedSpanSet

    /** Hafs tajweed of every word of one verse, by word position; words are read in their verse. */
    suspend fun getWordTajweed(
        words: List<WbwWord>,
        cancel: FfiCancellationToken? = null,
    ): Map<Int, TajweedSpanSet>

    fun resolveWordAudioUrl(
        verseKey: VerseKey,
        wordPosition: Int,
        rewayah: RewayahId,
        wordText: String? = null,
        isAyahEnd: Boolean = false,
    ): String?

    fun rewayahShortLabel(rewayah: RewayahId, isArabicUi: Boolean): String
}
