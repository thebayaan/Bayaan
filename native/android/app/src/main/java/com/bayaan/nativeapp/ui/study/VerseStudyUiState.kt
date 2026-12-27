package com.bayaan.nativeapp.ui.study

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.share.RewayahVerse
import com.bayaan.nativeapp.share.RewayahVerseText

/**
 * All drill-in screens inside Bayaan's `origin/develop@e7495f2e` `VerseActionsSheet`:
 * - `MENU` displays the 4 grouped vertical cards (`LISTEN`, `STUDY`, `EXPLORE`, `SHARE`).
 * - Bookmarks are strictly flat 1-tap (matching `origin/develop@e7495f2e`).
 * - `SIMILAR_VERSES` (`'similar'` / `similarVerses`) and `SHARED_PHRASES` (`'phrases'` /
 *   `studySharedPhrases` Mutashabihat) are strictly TWO DISTINCT screens.
 * - `WORD_STUDY` hosts BOTH internal tabs (`WORDS` and lazy `BOOKS` classical I'rab), plus
 *   dedicated drill-ins for `GHARIB`, `RASM`, `READINGS` (Qira'at / 8 Rewayat), and `ROOT_SEARCH`.
 */
enum class VerseSheetScreen(
    val titleKey: String,
    val fallbackTitle: String,
) {
    MENU("", ""),
    HIGHLIGHT("sheets:verseActions.highlight", "Highlight"),
    NOTE("sheets:verseActions.addNote", "Add Note"),
    TRANSLATION("sheets:verseActions.translation", "Translation"),
    TAFSEER("sheets:verseActions.tafseer", "Tafseer"),
    WORD_BY_WORD("sheets:verseActions.wordByWord", "Word by Word"),
    WORD_STUDY("sheets:verseActions.wordStudy", "Word Study"),
    GHARIB("sheets:wordStudy.gharib.title", "Arabic meaning"),
    RASM("sheets:wordStudy.rasm.title", "Rasm"),
    READINGS("sheets:wordReadings.title", "Readings"),
    SIMILAR_VERSES("sheets:verseActions.similarVerses", "Similar Verses"),
    SHARED_PHRASES("sheets:verseActions.sharedPhrases", "Shared Phrases"),
    AYAH_THEMES("sheets:verseActions.theme", "Theme"),
    ROOT_SEARCH("sheets:verseActions.rootSearch", "Root search");

    val title: String get() = fallbackTitle

    /** True for full-height (85% screen fraction) exploration sub-screens (`VerseActionsSheet.tsx`). */
    val isFullHeight: Boolean
        get() = when (this) {
            TRANSLATION,
            TAFSEER,
            WORD_BY_WORD,
            WORD_STUDY,
            GHARIB,
            RASM,
            READINGS,
            AYAH_THEMES,
            ROOT_SEARCH,
            -> true
            MENU,
            HIGHLIGHT,
            NOTE,
            SIMILAR_VERSES,
            SHARED_PHRASES,
            -> false
        }
}

/** Why nothing can be copied or shared. */
enum class SelectionProblem {
    /** No verse of the shown rewayah holds the words: the unnumbered Fatiha basmala. */
    UNNUMBERED,
    LOAD_FAILED,
}

@Immutable
data class VerseStudyUiState(
    val verseKey: VerseKey,
    /** The selected verses as Hafs keys: stored rows, playback and lookups. */
    val selectionVerseKeys: List<VerseKey> = listOf(verseKey),
    val rewayah: RewayahId = RewayahId.HAFS,
    /** The selected verses in [rewayah]'s own numbering, when the caller knows them. */
    val unitKeys: List<String> = emptyList(),
    /** The selected verses of a non-Hafs [rewayah]; empty until resolved, or when they cannot be. */
    val rewayahVerses: List<RewayahVerse> = emptyList(),
    val rewayahVersesFailed: Boolean = false,
    val wordStudyOnly: Boolean = false,
    val activeScreen: VerseSheetScreen = VerseSheetScreen.MENU,
    val wordStudyTab: WordStudyInternalTab = WordStudyInternalTab.WORDS,
    val wordStudyShowAll: Boolean = false,
    val wordStudyFromWbw: Boolean = false,
    val returnScreenAfterDetail: VerseSheetScreen? = null,
    val arabicText: String = "",
    /** The selected verses for copy and share, each with its own marker. */
    val copyArabicText: String = "",
    val arabicTajweed: TajweedSpanSet = TajweedSpanSet(),
    val highlightSwatches: List<HighlightSwatchOption> = StudyHighlightPalette.defaults,
    // 1. Translations
    val translations: List<RichVerseTranslation> = emptyList(),
    /** The other translations on the device, shown below the selected ones. */
    val otherTranslations: List<RichVerseTranslation> = emptyList(),
    val availableTranslations: List<TranslationEdition> = emptyList(),
    val selectedTranslationIds: List<String> = listOf(DEFAULT_TRANSLATION_ID),
    val translationsLoaded: Boolean = false,
    val isLoadingTranslations: Boolean = false,
    // 2. Tafseer
    val tafseer: RichVerseTafseer? = null,
    /** Every distinct passage of the selected verse's Hafs parts. */
    val tafseerPassages: List<RichVerseTafseer> = emptyList(),
    val availableTafaseer: List<TafseerEdition> = emptyList(),
    val selectedTafseerId: String = "169",
    val tafseerLoaded: Boolean = false,
    val isLoadingTafseer: Boolean = false,
    // 3 & 4. Word Study ('words' & lazy 'books'), WBW, Gharib, Rasm, Readings (Qira'at)
    val wbwWords: List<WbwWord> = emptyList(),
    val wordTajweed: Map<Int, TajweedSpanSet> = emptyMap(),
    /** The Hafs verse the word screens show, when the reader picked one of several. */
    val wordVerseKey: VerseKey? = null,
    /** Word positions of every verse of [studyVerseKeys], for stepping through all their words. */
    val wordPositions: Map<VerseKey, List<Int>> = emptyMap(),
    val wordsLoadFailed: Boolean = false,
    val booksLoadFailed: Boolean = false,
    val wordStudy: WordStudyBundle? = null,
    val wordStudyWordsTab: WordStudyWordsTabData? = null,
    val wordStudyBooksTab: WordStudyBooksTabData? = null,
    val rewayahReadings: List<WordReadingSlot> = emptyList(),
    val gharibSources: List<WordStudySource> = emptyList(),
    val rasmSources: List<WordStudySource> = emptyList(),
    val selectedWordPosition: Int? = null,
    val wbwLoaded: Boolean = false,
    val isLoadingWbw: Boolean = false,
    val wordStudyWordsLoaded: Boolean = false,
    val isLoadingWordStudyWords: Boolean = false,
    val wordStudyBooksLoaded: Boolean = false,
    val isLoadingWordStudyBooks: Boolean = false,
    val gharibLoaded: Boolean = false,
    val isLoadingGharib: Boolean = false,
    val rasmLoaded: Boolean = false,
    val isLoadingRasm: Boolean = false,
    val readingsLoaded: Boolean = false,
    val isLoadingReadings: Boolean = false,
    // 7. Two DISTINCT similarity screens ('similar' vs 'phrases')
    val hasSimilarVerses: Boolean = false,
    val similarMatches: List<SimilarVerseMatch> = emptyList(),
    val similarLoaded: Boolean = false,
    val isLoadingSimilar: Boolean = false,
    val hasSharedPhrases: Boolean = false,
    val sharedPhraseGroups: List<SharedPhraseGroup> = emptyList(),
    val sharedPhrasesLoaded: Boolean = false,
    val isLoadingSharedPhrases: Boolean = false,
    val similarArabicPreviews: Map<VerseKey, String> = emptyMap(),
    val previewTajweed: Map<VerseKey, TajweedSpanSet> = emptyMap(),
    /** Phrase text by phrase id, read from each phrase's own source verse. */
    val sharedPhraseTexts: Map<Long, String> = emptyMap(),
    /** Another rewayah's text of the results could not be read. */
    val rewayahTextFailed: Boolean = false,
    // 8. Ayah Themes (strictly from Rust themesForVerse)
    val ayahThemes: List<AyahThemePassage> = emptyList(),
    val ayahThemesLoaded: Boolean = false,
    val isLoadingAyahThemes: Boolean = false,
    // 10. Root Explorer (searchRoot / searchRootById)
    val rootTarget: RootSearchTarget? = null,
    val rootSearchResult: RootSearchResult? = null,
    val selectedRootLemmaId: Long? = null,
    val rootArabicPreviews: Map<VerseKey, String> = emptyMap(),
    val isLoadingRootSearch: Boolean = false,
    // 11. Flat Bookmarks, 5-swatch Highlights, Multi-verse Notes
    val isBookmarked: Boolean = false,
    val activeHighlight: VerseHighlight? = null,
    val annotationsHydrated: Boolean = false,
    val noteDraft: String = "",
    val fontScale: Float = 1.0f,
    val isLoadingHub: Boolean = true,
) {
    val effectiveSelectionKeys: List<VerseKey>
        get() = selectionVerseKeys.distinct().ifEmpty { listOf(verseKey) }

    /**
     * More than one verse is selected, counted in the shown rewayah: one verse that joins several
     * Hafs verses is not a range.
     */
    val isRange: Boolean
        get() = when {
            rewayah == RewayahId.HAFS -> effectiveSelectionKeys.size > 1
            rewayahVerses.isNotEmpty() -> rewayahVerses.size > 1
            unitKeys.isNotEmpty() -> unitKeys.size > 1
            else -> effectiveSelectionKeys.size > 1
        }

    val selectionStartVerse: VerseKey
        get() = effectiveSelectionKeys.first()

    val selectionEndVerse: VerseKey
        get() = effectiveSelectionKeys.last()

    /**
     * What bookmarks, highlights and notes are saved on (`selectionAnnotations.ts`): one row per selected
     * verse. In another rewayah that is the verse's anchor, the Hafs verse of its first word and `S:A:W`
     * when it starts inside that verse; a Hafs verse is its own anchor.
     */
    val annotationTargets: List<Pair<VerseKey, String>>
        get() = if (rewayahVerses.isEmpty()) {
            effectiveSelectionKeys.map { it to it.asKeyString() }
        } else {
            rewayahVerses.map { hafsVerseKey(it.anchorKey.split(':').take(2).joinToString(":")) to it.anchorKey }
        }

    /** Every Hafs verse holding words of the selection: translations, tafsir and word data use them. */
    val studyVerseKeys: List<VerseKey>
        get() = if (rewayahVerses.isEmpty()) {
            effectiveSelectionKeys
        } else {
            rewayahVerses.flatMap { it.hafsKeys }.distinct().map(::hafsVerseKey)
        }

    /** The Hafs verse whose words the word screens show. */
    val activeWordVerse: VerseKey
        get() = studyVerseKeys.let { keys ->
            wordVerseKey?.takeIf { it in keys } ?: verseKey.takeIf { it in keys } ?: keys.first()
        }

    /**
     * The Hafs verse similar verses and shared phrases are looked up for: they apply only to one
     * verse that is exactly one whole Hafs verse.
     */
    val qulVerseKey: VerseKey?
        get() = when {
            isRange -> null
            rewayah == RewayahId.HAFS -> verseKey
            else -> rewayahVerses.singleOrNull()?.wholeHafsKey?.let(::hafsVerseKey)
        }

    /** The selection in the shown rewayah's numbering; blank while its verses cannot be named. */
    val rangeLabel: String
        get() {
            if (rewayah != RewayahId.HAFS) return RewayahVerseText.rangeLabel(rewayahVerses)
            val keys = effectiveSelectionKeys
            if (keys.size <= 1) return verseKey.asKeyString()
            val first = keys.first()
            val last = keys.last()
            return if (first.surah == last.surah) {
                "${first.surah}:${first.ayah}–${last.ayah}"
            } else {
                "${first.asKeyString()} – ${last.asKeyString()}"
            }
        }

    val hasPreviousVerse: Boolean
        get() = if (rewayahVerses.isEmpty()) {
            VerseStudyStateController.adjacentVerseKey(verseKey, -1) != null
        } else {
            rewayahVerses.first().let { it.surah > 1 || it.ayah > 1 }
        }

    val hasNextVerse: Boolean
        get() = if (rewayahVerses.isEmpty()) {
            VerseStudyStateController.adjacentVerseKey(verseKey, 1) != null
        } else {
            rewayahVerses.last().let { it.surah < 114 || it.ayah < it.surahVerseCount }
        }

    val confirmedRasmNotes: List<RasmNote>
        get() = (wordStudyWordsTab?.rasmNotes ?: wordStudy?.rasmNotes)
            .orEmpty()
            .filter { it.basis.isShown }

    val gharibEntries: List<GharibEntry>
        get() = (wordStudyWordsTab?.gharibEntries ?: wordStudy?.gharibEntries).orEmpty()

    val primaryTranslationText: String?
        get() = translations.firstOrNull()?.text

    /** Positions of the words of [verseKey] the selection holds: a rewayah's verse can start or end inside it. */
    fun ownWordRange(verseKey: VerseKey): IntRange {
        val first = rewayahVerses.firstOrNull() ?: return 1..Int.MAX_VALUE
        val last = rewayahVerses.last()
        val key = verseKey.asKeyString()
        val from = first.firstWordPosition?.takeIf { first.hafsKeys.first() == key } ?: 1
        val to = last.lastWordPosition?.takeIf { last.hafsKeys.last() == key }
        return wbwPositionOf(verseKey, from)..
            (to?.let { wbwPositionOf(verseKey, it) } ?: Int.MAX_VALUE)
    }

    val orderedWordPositions: List<Int>
        get() {
            val own = ownWordRange(activeWordVerse)
            val fromWbw = wbwWords.map { it.position }.filter { it in own }
            if (fromWbw.isNotEmpty()) return fromWbw
            return (wordStudyWordsTab?.irabWords ?: wordStudy?.irabWords)
                .orEmpty()
                .map { it.position }
                .filter { it in own }
                .distinct()
                .sorted()
        }

    /** Every word Word Study steps through, over all the Hafs verses of the selection. */
    val wordSequence: List<Pair<VerseKey, Int>>
        get() {
            val active = activeWordVerse
            return studyVerseKeys.flatMap { key ->
                // The active verse has no loaded words while the next verse's load.
                val loaded = if (key == active) orderedWordPositions else emptyList()
                val own = ownWordRange(key)
                loaded.ifEmpty { wordPositions[key].orEmpty().filter { it in own } }.map { key to it }
            }
        }

    /** Where the open word is in [wordSequence]. */
    val wordIndex: Int
        get() {
            val active = activeWordVerse
            val sequence = wordSequence
            return sequence.indexOf(active to selectedWordPosition)
                .takeIf { it >= 0 }
                ?: sequence.indexOfFirst { it.first == active }.coerceAtLeast(0)
        }

    /** Set when the selection cannot be copied or shared once its text was asked for. */
    val selectionProblem: SelectionProblem?
        get() = when {
            rangeLabel.isBlank() && !rewayahVersesFailed -> SelectionProblem.UNNUMBERED
            rangeLabel.isBlank() || copyArabicText.isBlank() -> SelectionProblem.LOAD_FAILED
            else -> null
        }

    /** No load runs for this state any more. */
    internal fun withoutLoads(): VerseStudyUiState = copy(
        isLoadingHub = false,
        isLoadingTranslations = false,
        isLoadingTafseer = false,
        isLoadingWbw = false,
        isLoadingWordStudyWords = false,
        isLoadingWordStudyBooks = false,
        isLoadingGharib = false,
        isLoadingRasm = false,
        isLoadingReadings = false,
        isLoadingSimilar = false,
        isLoadingSharedPhrases = false,
        isLoadingAyahThemes = false,
        isLoadingRootSearch = false,
    )

    /** True when Android hardware/gesture Back should dismiss the sheet rather than step back. */
    val backClosesSheet: Boolean
        get() = activeScreen == VerseSheetScreen.MENU ||
            (wordStudyOnly && activeScreen == VerseSheetScreen.WORD_STUDY)
}
