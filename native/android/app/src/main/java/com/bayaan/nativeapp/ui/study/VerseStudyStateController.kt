package com.bayaan.nativeapp.ui.study

import android.util.Log
import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiUnitAnnotationMarks
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.share.HafsVersePart
import com.bayaan.nativeapp.share.RewayahVerse
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.ui.mushaf.MushafUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.highlightOf
import com.bayaan.nativeapp.ui.mushaf.shownIn
import java.io.Closeable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.updateAndGet
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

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
    val selectedTranslationIds: List<String> = listOf("saheeh"),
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

/**
 * Lazily-loaded, [FfiCancellationToken]-cancellable state controller driving `VerseActionsSheet`
 * and all 11 Rust-backed Study sub-screens.
 *
 * Every study query flows strictly through Rust via [BayaanRepository] with flat 1-tap bookmarks.
 */
class VerseStudyStateController(
    private val initialVerseKey: VerseKey,
    initialWordPosition: Int? = null,
    initialSelectedTranslationIds: List<String> = emptyList(),
    initialSelectionVerseKeys: List<VerseKey> = listOf(initialVerseKey),
    private val initialUnitKeys: List<String> = emptyList(),
    initialRewayah: RewayahId? = null,
    initialScreen: VerseSheetScreen? = null,
    wordStudyOnly: Boolean = false,
    private val repository: BayaanRepository,
    private val gateway: VerseStudyGateway = RustVerseStudyGateway(repository = repository),
    private val analytics: () -> BayaanAnalyticsEvents? = { null },
    private val unitMarksSource: MushafUnitMarksSource? = null,
) : Closeable {

    private val initialPrefs = repository.observePreferences().value
    private val resolvedRewayah = initialRewayah ?: initialPrefs.rewayah
    private val resolvedTranslations = initialSelectedTranslationIds
        .filter { it.isNotBlank() }
        .ifEmpty {
            initialPrefs.activeTranslationIds
                .filter { it.isNotBlank() }
                .ifEmpty { listOf(initialPrefs.translationEditionId.ifBlank { "saheeh" }) }
        }
    private val resolvedInitialScreen = when {
        wordStudyOnly -> VerseSheetScreen.WORD_STUDY
        initialScreen != null -> initialScreen
        initialWordPosition != null -> VerseSheetScreen.WORD_STUDY
        else -> VerseSheetScreen.MENU
    }

    private val initialSelection = initialSelectionVerseKeys.distinct().ifEmpty { listOf(initialVerseKey) }

    private val _state = MutableStateFlow(
        VerseStudyUiState(
            verseKey = initialVerseKey,
            selectionVerseKeys = initialSelection,
            unitKeys = initialUnitKeys,
            rewayah = resolvedRewayah,
            wordStudyOnly = wordStudyOnly,
            activeScreen = resolvedInitialScreen,
            selectedWordPosition = initialWordPosition,
            selectedTranslationIds = resolvedTranslations,
            selectedTafseerId = initialPrefs.tafseerEditionId.ifBlank { "169" },
        ),
    )
    val state: StateFlow<VerseStudyUiState> = _state.asStateFlow()

    /** Active per-slot Rust [FfiCancellationToken] handles so superseded loads abort cooperatively. */
    private val activeTokens = ConcurrentHashMap<String, CancellationHandle>()

    private var activeScript: MushafScript = initialPrefs.mushafScript
    private var activeLanguage: LanguageCode = initialPrefs.language

    /**
     * The sheet before Prev / Next of Translation or Tafseer turned a page. Paging is local to those
     * screens: the menu always acts on the verses the reader selected.
     */
    private var pagerOrigin: VerseStudyUiState? = null

    private val noteSave = Mutex()
    private var addedNote: VerseNote? = null

    // ── Cooperative FfiCancellationToken Slot Management ──────────────────────

    private class CancellationHandle(
        val ffiToken: FfiCancellationToken?,
        private val job: Job?,
    ) : Closeable {
        private val cancelled = AtomicBoolean(false)

        fun cancel() {
            if (cancelled.compareAndSet(false, true)) {
                runCatching { ffiToken?.cancel() }
            }
        }

        val isCancelled: Boolean
            get() = cancelled.get() || runCatching { ffiToken?.isCancelled() == true }.getOrDefault(false)

        /** False as soon as the coroutine is cancelled, though its native call may still run. */
        val isRunning: Boolean get() = !isCancelled && job?.isActive != false

        override fun close() {
            cancel()
            runCatching { ffiToken?.close() }
        }
    }

    private suspend fun acquireToken(slot: String): CancellationHandle {
        val fresh = CancellationHandle(
            ffiToken = runCatching { FfiCancellationToken() }.getOrNull(),
            job = currentCoroutineContext()[Job],
        )
        activeTokens.put(slot, fresh)?.close()
        return fresh
    }

    /** True when [handle] still owned [slot]: only the owner may clear the slot's loading flag. */
    private fun releaseToken(slot: String, handle: CancellationHandle): Boolean {
        val owned = activeTokens.remove(slot, handle)
        if (owned) runCatching { handle.ffiToken?.close() }
        return owned
    }

    private fun isLoading(slot: String): Boolean = activeTokens[slot]?.isRunning == true

    /** A study screen that cannot read its data must not close the app. */
    private fun logLoadFailure(slot: String, error: Exception) {
        Log.w(TAG, "Loading $slot failed", error)
    }

    /** Cancels and releases every in-flight Rust [FfiCancellationToken] (call on sheet dismiss). */
    fun cancelAll() {
        val snapshot = activeTokens.keys.toList()
        for (key in snapshot) {
            activeTokens.remove(key)?.close()
        }
    }

    override fun close() {
        cancelAll()
    }

    // ── Lightweight Hub Hydration (NO eager loading of unopened study tabs!) ──

    /**
     * Loads ONLY the lightweight hub context (verse Arabic text, flat bookmark/highlight/note state,
     * highlight swatches, and single-verse `similar`/`phrases` availability gates) — plus the active
     * sub-screen if the sheet opened directly on a sub-screen (e.g. `WORD_STUDY`).
     */
    suspend fun loadForVerse(
        verseKey: VerseKey = _state.value.verseKey,
        script: MushafScript = repository.observePreferences().value.mushafScript,
        rewayah: RewayahId = _state.value.rewayah,
        language: LanguageCode = repository.observePreferences().value.language,
    ) {
        pagerOrigin = null
        loadVerse(verseKey, script, rewayah, language)
    }

    private suspend fun loadVerse(
        verseKey: VerseKey,
        script: MushafScript,
        rewayah: RewayahId,
        language: LanguageCode,
    ) {
        activeScript = script
        activeLanguage = language
        cancelAll()

        val handle = acquireToken(SLOT_HUB)
        val previous = _state.value
        val selectionKeys: List<VerseKey>
        val unitKeys: List<String>
        when (verseKey) {
            in previous.effectiveSelectionKeys -> {
                selectionKeys = previous.effectiveSelectionKeys
                unitKeys = previous.unitKeys
            }
            initialVerseKey -> {
                selectionKeys = initialSelection
                unitKeys = initialUnitKeys
            }
            else -> {
                selectionKeys = listOf(verseKey)
                unitKeys = emptyList()
            }
        }
        val sameVerses = previous.rewayah == rewayah &&
            previous.effectiveSelectionKeys == selectionKeys &&
            previous.unitKeys == unitKeys
        val wordStudyOnly = previous.wordStudyOnly

        _state.update { current ->
            current.withoutLoads().copy(
                verseKey = verseKey,
                selectionVerseKeys = selectionKeys,
                unitKeys = unitKeys,
                rewayah = rewayah,
                rewayahVerses = if (sameVerses) current.rewayahVerses else emptyList(),
                isLoadingHub = true,
                translationsLoaded = false,
                tafseerLoaded = false,
                wbwLoaded = false,
                wordStudyWordsLoaded = false,
                wordStudyBooksLoaded = false,
                gharibLoaded = false,
                rasmLoaded = false,
                readingsLoaded = false,
                similarLoaded = false,
                sharedPhrasesLoaded = false,
                ayahThemesLoaded = false,
                wordStudyWordsTab = null,
                wordStudyBooksTab = null,
                wordStudy = null,
                wbwWords = emptyList(),
                wordTajweed = emptyMap(),
                wordVerseKey = null,
                wordPositions = emptyMap(),
                wordsLoadFailed = false,
                booksLoadFailed = false,
                rewayahReadings = emptyList(),
                similarMatches = emptyList(),
                sharedPhraseGroups = emptyList(),
                sharedPhraseTexts = emptyMap(),
                similarArabicPreviews = emptyMap(),
                previewTajweed = emptyMap(),
                rewayahTextFailed = false,
                ayahThemes = emptyList(),
                translations = emptyList(),
                otherTranslations = emptyList(),
                tafseer = null,
                tafseerPassages = emptyList(),
                arabicText = if (sameVerses) current.arabicText else "",
                copyArabicText = if (sameVerses) current.copyArabicText else "",
                arabicTajweed = TajweedSpanSet(),
            )
        }

        try {
            val selection = resolveSelection()
            if (handle.isCancelled) return
            // Another rewayah's verses are their units' own words. Words no verse holds (the
            // unnumbered basmala, studied in Word Study only) are read as the Hafs verse's slots.
            val readsHafsKeys = rewayah == RewayahId.HAFS || wordStudyOnly
            val qulVerse = selection.qulVerseKey.takeUnless { wordStudyOnly }
            coroutineScope {
                val arabicDeferred = selectionKeys.filter { readsHafsKeys }.map { vk ->
                    async { vk to gateway.getMarkedVerseText(vk, rewayah, handle.ffiToken) }
                }
                val paletteDef = async { gateway.getHighlightPalette(handle.ffiToken) }
                val bookmarksDef = async { repository.observeBookmarks().first() }
                val highlightsDef = async { repository.observeHighlights().first() }
                val similarGateDef = async {
                    qulVerse != null && gateway.hasSimilarVerses(qulVerse, handle.ffiToken)
                }
                val phrasesGateDef = async {
                    qulVerse != null && gateway.hasSharedPhrases(qulVerse, handle.ffiToken)
                }

                val arabicByKey = arabicDeferred.awaitAll().toMap()
                val texts = if (readsHafsKeys) {
                    selectionKeys.mapNotNull { arabicByKey[it]?.takeIf { t -> t.isNotBlank() } }
                } else {
                    selection.rewayahVerses.map { it.text }
                }
                val swatches = paletteDef.await()
                val allBookmarks = bookmarksDef.await()
                val allHighlights = highlightsDef.await()
                val hasSimilar = similarGateDef.await()
                val hasPhrases = phrasesGateDef.await()

                if (handle.isCancelled) return@coroutineScope

                val marks = marksOf(rewayah, selection.rewayahVerses)
                val bookmarkedKeys = allBookmarks.shownIn(rewayah) { it.anchor }.map { it.verseKey.asKeyString() }.toSet()
                // As RN: the row says Remove only when every selected verse has a mark.
                val isBookmarkedNow = if (marks != null) {
                    selection.rewayahVerses.all { marks[it.key]?.bookmarkRowKeys.orEmpty().isNotEmpty() }
                } else {
                    selection.rewayahVerses.map { it.hafsKeys }
                        .ifEmpty { selectionKeys.map { listOf(it.asKeyString()) } }
                        .all { keys -> keys.any(bookmarkedKeys::contains) }
                }
                val activeHl = if (marks != null) {
                    marks[selection.rewayahVerses.first().key]?.let { highlightOf(it, allHighlights, rewayah) }
                } else {
                    allHighlights.shownIn(rewayah) { it.anchor }
                        .firstOrNull { it.verseKey == verseKey && it.colorHex.isNotBlank() }
                }

                _state.update { current ->
                    current.copy(
                        verseKey = verseKey,
                        selectionVerseKeys = selectionKeys,
                        rewayah = rewayah,
                        arabicText = texts.joinToString(" "),
                        // The basmala of Word Study only is no verse to copy.
                        copyArabicText = if (rewayah != RewayahId.HAFS && readsHafsKeys) {
                            ""
                        } else {
                            RewayahVerseText.joinVerseTexts(texts)
                        },
                        highlightSwatches = swatches,
                        isBookmarked = isBookmarkedNow,
                        activeHighlight = activeHl,
                        annotationsHydrated = true,
                        hasSimilarVerses = hasSimilar,
                        hasSharedPhrases = hasPhrases,
                        // A verse that starts inside a Hafs verse opens Word Study on its own first word.
                        selectedWordPosition = current.selectedWordPosition
                            ?: selection.rewayahVerses.firstOrNull()?.firstWordPosition?.takeIf { it > 1 },
                        isLoadingHub = false,
                    )
                }

                if (rewayah == RewayahId.HAFS) {
                    val tajweed = gateway.getVerseTajweed(
                        selectionKeys.map { it to arabicByKey[it].orEmpty() },
                        handle.ffiToken,
                    )
                    if (!handle.isCancelled) _state.update { it.copy(arabicTajweed = tajweed) }
                }
            }

            // If opened directly on a sub-screen (e.g. Word Study from Reading List/Player), load it lazily now.
            val currentScreen = _state.value.activeScreen
            if (currentScreen != VerseSheetScreen.MENU) {
                loadActiveScreenIfNeeded(currentScreen)
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_HUB, error)
        } finally {
            if (releaseToken(SLOT_HUB, handle)) _state.update { it.copy(isLoadingHub = false) }
        }
    }

    /**
     * Names the selected verses in a non-Hafs rewayah's own numbering, once per selection. Screens
     * call it too, so that none loads for the bare Hafs keys while the hub is still loading.
     */
    private suspend fun resolveSelection(): VerseStudyUiState {
        val snapshot = _state.value
        if (snapshot.rewayah == RewayahId.HAFS || snapshot.rewayahVerses.isNotEmpty() || snapshot.wordStudyOnly) {
            return snapshot
        }
        val verses = gateway.getRewayahVerses(
            rewayah = snapshot.rewayah,
            unitKeys = snapshot.unitKeys,
            hafsKeys = snapshot.effectiveSelectionKeys,
        )
        return _state.updateAndGet { current ->
            val sameSelection = current.rewayah == snapshot.rewayah &&
                current.unitKeys == snapshot.unitKeys &&
                current.effectiveSelectionKeys == snapshot.effectiveSelectionKeys
            if (sameSelection) {
                current.copy(rewayahVerses = verses.orEmpty(), rewayahVersesFailed = verses == null)
            } else {
                current
            }
        }
    }

    private suspend fun copyTextOf(selection: VerseStudyUiState, cancel: FfiCancellationToken?): String =
        RewayahVerseText.joinVerseTexts(
            if (selection.rewayah == RewayahId.HAFS) {
                selection.effectiveSelectionKeys.map {
                    gateway.getMarkedVerseText(it, selection.rewayah, cancel)
                }
            } else {
                selection.rewayahVerses.map { it.text }
            },
        )

    /** Makes sure copy and share have the selected verses' text, also right after the sheet opens. */
    suspend fun ensureCopyTextLoaded() {
        if (_state.value.copyArabicText.isNotBlank()) return
        val selection = resolveSelection()
        val text = copyTextOf(selection, null)
        _state.update { current ->
            if (current.effectiveSelectionKeys == selection.effectiveSelectionKeys &&
                current.unitKeys == selection.unitKeys &&
                current.rewayah == selection.rewayah
            ) {
                current.copy(copyArabicText = text)
            } else {
                current
            }
        }
    }

    // ── Per-Sub-Screen Lazy & Cancellable Loaders (All 11 Study Sub-Screens) ──

    suspend fun loadActiveScreenIfNeeded(screen: VerseSheetScreen = _state.value.activeScreen) {
        when (screen) {
            VerseSheetScreen.TRANSLATION -> ensureTranslationsLoaded()
            VerseSheetScreen.TAFSEER -> ensureTafseerLoaded()
            VerseSheetScreen.WORD_BY_WORD -> ensureWbwLoaded()
            VerseSheetScreen.WORD_STUDY -> {
                if (_state.value.wordStudyTab == WordStudyInternalTab.BOOKS) {
                    ensureWordStudyBooksLoaded()
                } else {
                    ensureWordStudyWordsLoaded()
                }
            }
            VerseSheetScreen.GHARIB -> ensureGharibLoaded()
            VerseSheetScreen.RASM -> ensureRasmLoaded()
            VerseSheetScreen.READINGS -> ensureReadingsLoaded()
            VerseSheetScreen.SIMILAR_VERSES -> ensureSimilarVersesLoaded()
            VerseSheetScreen.SHARED_PHRASES -> ensureSharedPhrasesLoaded()
            VerseSheetScreen.AYAH_THEMES -> ensureAyahThemesLoaded()
            VerseSheetScreen.ROOT_SEARCH -> {
                val target = _state.value.rootTarget
                if (target != null && _state.value.rootSearchResult == null && !isLoading(SLOT_ROOT)) {
                    if (target.rootId != null) {
                        loadRootSearchById(target.rootId, _state.value.selectedRootLemmaId)
                    } else {
                        loadRootSearch(target.rootText, target.initialLemma)
                    }
                }
            }
            // Coming back from a page before the hub was loaded once.
            VerseSheetScreen.MENU -> if (!_state.value.annotationsHydrated && !_state.value.isLoadingHub) {
                loadForVerse(script = activeScript, language = activeLanguage)
            }
            VerseSheetScreen.HIGHLIGHT,
            VerseSheetScreen.NOTE,
            -> Unit
        }
    }

    /** Sub-screen 1: Multi-edition Translations (lazily & cancellably loaded). */
    suspend fun ensureTranslationsLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.translationsLoaded || isLoading(SLOT_TRANSLATION))) return
        val handle = acquireToken(SLOT_TRANSLATION)
        _state.update { it.copy(isLoadingTranslations = true) }
        try {
            val keys = snapshot.studyVerseKeys
            val divided = RewayahVerseText.hafsParts(snapshot.rewayahVerses).associateBy(HafsVersePart::hafsKey)
            val noteFor = { vk: VerseKey ->
                divided[vk.asKeyString()]?.let {
                    RewayahVerseText.dividedVerseNote(it, gateway.rewayahShortLabel(snapshot.rewayah, false))
                }
            }
            val editionIds = snapshot.selectedTranslationIds
            val catalog = snapshot.availableTranslations.ifEmpty {
                gateway.getAvailableTranslations(handle.ffiToken)
            }
            val allIds = editionIds + catalog.map { it.identifier }.filter { it !in editionIds }
            val loaded = VerseTranslationAggregator.aggregate(keys, allIds, noteFor) { vk, ids ->
                gateway.getParallelTranslations(vk, ids, handle.ffiToken)
            }
            if (handle.isCancelled) return
            val (selected, others) = loaded.partition { it.editionId in editionIds }
            _state.update { current ->
                current.copy(
                    availableTranslations = catalog,
                    translations = selected,
                    otherTranslations = others.filter { it.text.isNotBlank() },
                    translationsLoaded = true,
                    isLoadingTranslations = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_TRANSLATION, error)
        } finally {
            if (releaseToken(SLOT_TRANSLATION, handle)) _state.update { it.copy(isLoadingTranslations = false) }
        }
    }

    /** Sub-screen 2: Tafseer (114-chapter / verse editions with AST sections). */
    suspend fun ensureTafseerLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.tafseerLoaded || isLoading(SLOT_TAFSEER))) return
        val handle = acquireToken(SLOT_TAFSEER)
        _state.update { it.copy(isLoadingTafseer = true) }
        try {
            val keys = if (snapshot.isRange) listOf(snapshot.verseKey) else snapshot.studyVerseKeys
            val tafseerId = snapshot.selectedTafseerId
            coroutineScope {
                val catalogDef = async {
                    snapshot.availableTafaseer.ifEmpty { gateway.getAvailableTafaseer(handle.ffiToken) }
                }
                val tafDef = keys.map { key ->
                    async { gateway.getVerseTafseer(key, tafseerId, handle.ffiToken) }
                }
                val catalog = catalogDef.await()
                val loaded = tafDef.awaitAll().filterNotNull()
                    .distinctBy { Triple(it.surahNumber, it.fromAyah, it.toAyah) }
                if (handle.isCancelled) return@coroutineScope
                _state.update { current ->
                    current.copy(
                        availableTafaseer = catalog,
                        tafseer = loaded.firstOrNull(),
                        tafseerPassages = loaded,
                        tafseerLoaded = true,
                        isLoadingTafseer = false,
                    )
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_TAFSEER, error)
        } finally {
            if (releaseToken(SLOT_TAFSEER, handle)) _state.update { it.copy(isLoadingTafseer = false) }
        }
    }

    /** Sub-screen 3a: Word by Word (Hafs tokens + transliteration + gloss). */
    suspend fun ensureWbwLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.wbwLoaded || isLoading(SLOT_WBW))) return
        if (!force && snapshot.wordStudyWordsLoaded && snapshot.wbwWords.isNotEmpty()) {
            _state.update { it.copy(wbwLoaded = true) }
            return
        }
        val handle = acquireToken(SLOT_WBW)
        _state.update { it.copy(isLoadingWbw = true, wordsLoadFailed = false) }
        try {
            val key = snapshot.activeWordVerse
            coroutineScope {
                val wbwDef = async { gateway.getWbwWords(key, activeLanguage, handle.ffiToken) }
                val irabDef = async { gateway.getIrabForVerse(key, handle.ffiToken) }
                val loadedWbw = wbwDef.await()
                val loadedIrab = irabDef.await()
                // Every verse has words.
                check(loadedWbw.isNotEmpty()) { "No words for ${key.asKeyString()}" }
                val loadedTajweed = if (snapshot.rewayah == RewayahId.HAFS) {
                    gateway.getWordTajweed(loadedWbw, handle.ffiToken)
                } else {
                    emptyMap()
                }
                if (handle.isCancelled) return@coroutineScope
                _state.update { current ->
                    val existingBundle = current.wordStudy
                    val updatedBundle = existingBundle?.copy(irabWords = loadedIrab) ?: WordStudyBundle(
                        verseKey = key,
                        irabWords = loadedIrab,
                        irabPassages = emptyList(),
                        gharibEntries = emptyList(),
                        rasmNotes = emptyList(),
                        sources = emptyList(),
                    )
                    current.copy(
                        wbwWords = loadedWbw,
                        wordTajweed = loadedTajweed,
                        wordStudy = updatedBundle,
                        selectedWordPosition = current.selectedWordPosition ?: loadedWbw.first().position,
                        wbwLoaded = true,
                        isLoadingWbw = false,
                    )
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_WBW, error)
            if (!handle.isCancelled) _state.update { it.copy(wordsLoadFailed = true) }
        } finally {
            if (releaseToken(SLOT_WBW, handle)) _state.update { it.copy(isLoadingWbw = false) }
        }
    }

    /** Sub-screen 3b: Word Study `'words'` tab (WBW + I'rab + Gharib + Rasm + Readings in one Rust call). */
    suspend fun ensureWordStudyWordsLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.wordStudyWordsLoaded || isLoading(SLOT_WORDS_TAB))) return
        val handle = acquireToken(SLOT_WORDS_TAB)
        _state.update { it.copy(isLoadingWordStudyWords = true, wordsLoadFailed = false) }
        try {
            val key = snapshot.activeWordVerse
            coroutineScope {
                val wordsTabDef = async {
                    gateway.getWordStudyWordsTab(key, activeLanguage, handle.ffiToken)
                }
                val positionsDef = async {
                    snapshot.wordPositions.ifEmpty {
                        snapshot.studyVerseKeys.filter { it != key }.associateWith {
                            gateway.getWordPositions(it, activeLanguage, handle.ffiToken)
                        }
                    }
                }
                val gharibSourcesDef = async {
                    if (snapshot.gharibSources.isNotEmpty() && !force) {
                        snapshot.gharibSources
                    } else {
                        gateway.getGharibSources(handle.ffiToken)
                    }
                }
                val rasmSourcesDef = async {
                    if (snapshot.rasmSources.isNotEmpty() && !force) {
                        snapshot.rasmSources
                    } else {
                        gateway.getRasmSources(handle.ffiToken)
                    }
                }
                val tab = wordsTabDef.await()
                val gSources = gharibSourcesDef.await()
                val rSources = rasmSourcesDef.await()
                if (handle.isCancelled) return@coroutineScope

                val resolvedWbw = tab.wbwWords.ifEmpty {
                    gateway.getWbwWords(key, activeLanguage, handle.ffiToken)
                }
                check(resolvedWbw.isNotEmpty() || tab.irabWords.isNotEmpty()) { "No words for ${key.asKeyString()}" }
                val otherPositions = positionsDef.await()
                val readings = tab.rewayahReadings.ifEmpty {
                    gateway.getVerseReadings(key, handle.ffiToken)
                }
                val tajweed = if (snapshot.rewayah == RewayahId.HAFS) {
                    gateway.getWordTajweed(resolvedWbw, handle.ffiToken)
                } else {
                    emptyMap()
                }
                if (handle.isCancelled) return@coroutineScope

                _state.update { current ->
                    val versePositions = resolvedWbw.map { it.position }
                        .ifEmpty { tab.irabWords.map { it.position }.distinct().sorted() }
                    val ownWords = current.ownWordRange(key)
                    val allPositions = versePositions.filter { it in ownWords }
                    val validSelected = current.selectedWordPosition?.takeIf { it in allPositions }
                        ?: allPositions.firstOrNull()
                    val bundle = WordStudyBundle(
                        verseKey = key,
                        irabWords = tab.irabWords,
                        irabPassages = current.wordStudyBooksTab?.books?.flatMap { it.passages }.orEmpty(),
                        gharibEntries = tab.gharibEntries,
                        rasmNotes = tab.rasmNotes,
                        sources = (gSources + rSources).distinctBy { it.id },
                    )
                    current.copy(
                        wbwWords = resolvedWbw,
                        wordTajweed = tajweed,
                        wordStudyWordsTab = tab.copy(wbwWords = resolvedWbw, rewayahReadings = readings),
                        wordStudy = bundle,
                        rewayahReadings = readings,
                        gharibSources = gSources,
                        rasmSources = rSources,
                        wordPositions = otherPositions + (key to versePositions),
                        selectedWordPosition = validSelected,
                        wbwLoaded = true,
                        wordStudyWordsLoaded = true,
                        gharibLoaded = true,
                        rasmLoaded = true,
                        readingsLoaded = true,
                        isLoadingWordStudyWords = false,
                    )
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_WORDS_TAB, error)
            if (!handle.isCancelled) _state.update { it.copy(wordsLoadFailed = true) }
        } finally {
            if (releaseToken(SLOT_WORDS_TAB, handle)) _state.update { it.copy(isLoadingWordStudyWords = false) }
        }
    }

    /** Sub-screen 4: Word Study `'books'` tab (Classical I'rab Books — loaded lazily on tab switch!). */
    suspend fun ensureWordStudyBooksLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.wordStudyBooksLoaded || isLoading(SLOT_BOOKS_TAB))) return
        val handle = acquireToken(SLOT_BOOKS_TAB)
        _state.update { it.copy(isLoadingWordStudyBooks = true, booksLoadFailed = false) }
        try {
            val keys = snapshot.studyVerseKeys
            val booksTab = gateway.getWordStudyBooksTab(keys, handle.ffiToken)
            if (handle.isCancelled) return
            _state.update { current ->
                val allPassages = booksTab.books.flatMap { it.passages }
                val updatedBundle = current.wordStudy?.copy(irabPassages = allPassages)
                    ?: WordStudyBundle(
                        verseKey = current.verseKey,
                        irabWords = current.wordStudyWordsTab?.irabWords.orEmpty(),
                        irabPassages = allPassages,
                        gharibEntries = current.gharibEntries,
                        rasmNotes = current.wordStudyWordsTab?.rasmNotes.orEmpty(),
                        sources = (current.gharibSources + current.rasmSources).distinctBy { it.id },
                    )
                current.copy(
                    wordStudyBooksTab = booksTab,
                    wordStudy = updatedBundle,
                    wordStudyBooksLoaded = true,
                    isLoadingWordStudyBooks = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_BOOKS_TAB, error)
            if (!handle.isCancelled) _state.update { it.copy(booksLoadFailed = true) }
        } finally {
            if (releaseToken(SLOT_BOOKS_TAB, handle)) _state.update { it.copy(isLoadingWordStudyBooks = false) }
        }
    }

    /** Sub-screen 5: Gharib al-Quran (rare vocabulary via Rust `gharibForVerse`). */
    suspend fun ensureGharibLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.gharibLoaded || isLoading(SLOT_GHARIB))) return
        val handle = acquireToken(SLOT_GHARIB)
        _state.update { it.copy(isLoadingGharib = true) }
        try {
            val key = snapshot.activeWordVerse
            coroutineScope {
                val entriesDef = async { gateway.getGharibForVerse(key, handle.ffiToken) }
                val sourcesDef = async {
                    if (snapshot.gharibSources.isNotEmpty() && !force) {
                        snapshot.gharibSources
                    } else {
                        gateway.getGharibSources(handle.ffiToken)
                    }
                }
                val entries = entriesDef.await()
                val sources = sourcesDef.await()
                if (handle.isCancelled) return@coroutineScope
                _state.update { current ->
                    val existing = current.wordStudy
                    val updatedBundle = existing?.copy(
                        gharibEntries = entries,
                        sources = (sources + current.rasmSources).distinctBy { it.id },
                    ) ?: WordStudyBundle(
                        verseKey = key,
                        irabWords = emptyList(),
                        irabPassages = emptyList(),
                        gharibEntries = entries,
                        rasmNotes = emptyList(),
                        sources = sources,
                    )
                    current.copy(
                        wordStudy = updatedBundle,
                        gharibSources = sources,
                        gharibLoaded = true,
                        isLoadingGharib = false,
                    )
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_GHARIB, error)
        } finally {
            if (releaseToken(SLOT_GHARIB, handle)) _state.update { it.copy(isLoadingGharib = false) }
        }
    }

    /** Sub-screen 6: Rasm al-Uthmani (orthography via Rust `rasmForVerse` with UTF-16 marks). */
    suspend fun ensureRasmLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.rasmLoaded || isLoading(SLOT_RASM))) return
        val handle = acquireToken(SLOT_RASM)
        _state.update { it.copy(isLoadingRasm = true) }
        try {
            val key = snapshot.activeWordVerse
            coroutineScope {
                val notesDef = async { gateway.getRasmForVerse(key, handle.ffiToken) }
                val sourcesDef = async {
                    if (snapshot.rasmSources.isNotEmpty() && !force) {
                        snapshot.rasmSources
                    } else {
                        gateway.getRasmSources(handle.ffiToken)
                    }
                }
                val notes = notesDef.await()
                val sources = sourcesDef.await()
                if (handle.isCancelled) return@coroutineScope
                _state.update { current ->
                    val existing = current.wordStudy
                    val updatedBundle = existing?.copy(
                        rasmNotes = notes,
                        sources = (current.gharibSources + sources).distinctBy { it.id },
                    ) ?: WordStudyBundle(
                        verseKey = key,
                        irabWords = emptyList(),
                        irabPassages = emptyList(),
                        gharibEntries = emptyList(),
                        rasmNotes = notes,
                        sources = sources,
                    )
                    current.copy(
                        wordStudy = updatedBundle,
                        rasmSources = sources,
                        rasmLoaded = true,
                        isLoadingRasm = false,
                    )
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_RASM, error)
        } finally {
            if (releaseToken(SLOT_RASM, handle)) _state.update { it.copy(isLoadingRasm = false) }
        }
    }

    /** Sub-screen 7a: DISTINCT Similar Verses (`'similar'` via Rust `studySimilarVerses` / `similarVerses`). */
    suspend fun ensureSimilarVersesLoaded(
        minScore: Int = 0,
        force: Boolean = false,
    ) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.similarLoaded || isLoading(SLOT_SIMILAR))) return
        val handle = acquireToken(SLOT_SIMILAR)
        _state.update { it.copy(isLoadingSimilar = true) }
        try {
            val key = snapshot.qulVerseKey ?: snapshot.verseKey
            val rewayah = snapshot.rewayah
            val matches = gateway.getSimilarVerseMatches(key, minScore, handle.ffiToken)
                .filter { it.matchedVerseKey != key }
            if (handle.isCancelled) return

            val previews = loadArabicPreviewsCancellably(
                keys = matches.map { it.matchedVerseKey },
                existing = _state.value.similarArabicPreviews,
                rewayah = rewayah,
                handle = handle,
                withMarkers = true,
            )
            if (handle.isCancelled) return

            _state.update { current ->
                val shown = current.similarArabicPreviews + previews
                current.copy(
                    similarMatches = matches,
                    hasSimilarVerses = matches.isNotEmpty(),
                    similarArabicPreviews = shown,
                    rewayahTextFailed = rewayah != RewayahId.HAFS &&
                        matches.isNotEmpty() && matches.none { it.matchedVerseKey in shown },
                    similarLoaded = true,
                    isLoadingSimilar = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_SIMILAR, error)
        } finally {
            if (releaseToken(SLOT_SIMILAR, handle)) _state.update { it.copy(isLoadingSimilar = false) }
        }
    }

    /** Sub-screen 7b: DISTINCT Shared Phrases (`'phrases'` via Rust `studySharedPhrases` Mutashabihat). */
    suspend fun ensureSharedPhrasesLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.sharedPhrasesLoaded || isLoading(SLOT_PHRASES))) return
        val handle = acquireToken(SLOT_PHRASES)
        _state.update { it.copy(isLoadingSharedPhrases = true) }
        try {
            val key = snapshot.qulVerseKey ?: snapshot.verseKey
            val rewayah = snapshot.rewayah
            val groups = gateway.getSharedPhrases(key, handle.ffiToken)
            // A phrase's word range counts in its own source verse, which is rarely the open one.
            val phraseTexts = groups.associate { group ->
                group.phraseId to gateway.getPhraseText(
                    sourceVerseKey = group.sourceVerseKey,
                    from = group.sourceFrom,
                    to = group.sourceTo,
                    rewayah = rewayah,
                    cancel = handle.ffiToken,
                )
            }
            if (handle.isCancelled) return

            val previewKeys = groups
                .flatMap { it.matches }
                .map { it.matchedVerseKey }
                .filter { it != key }
                .distinct()
                .take(INITIAL_PHRASE_PREVIEWS)
            val previews = loadArabicPreviewsCancellably(
                keys = previewKeys,
                existing = _state.value.similarArabicPreviews,
                rewayah = rewayah,
                handle = handle,
                withMarkers = true,
            )
            val tajweed = previewTajweedOf(previews, rewayah, handle)
            if (handle.isCancelled) return

            _state.update { current ->
                val shown = current.similarArabicPreviews + previews
                current.copy(
                    sharedPhraseGroups = groups,
                    sharedPhraseTexts = phraseTexts,
                    hasSharedPhrases = groups.any { g -> g.matches.any { it.matchedVerseKey != key } },
                    similarArabicPreviews = shown,
                    previewTajweed = current.previewTajweed + tajweed,
                    rewayahTextFailed = rewayah != RewayahId.HAFS &&
                        previewKeys.isNotEmpty() && previewKeys.none { it in shown },
                    sharedPhrasesLoaded = true,
                    isLoadingSharedPhrases = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_PHRASES, error)
        } finally {
            if (releaseToken(SLOT_PHRASES, handle)) _state.update { it.copy(isLoadingSharedPhrases = false) }
        }
    }

    private suspend fun previewTajweedOf(
        previews: Map<VerseKey, String>,
        rewayah: RewayahId,
        handle: CancellationHandle,
    ): Map<VerseKey, TajweedSpanSet> = if (rewayah == RewayahId.HAFS) {
        previews.mapValues { (key, text) -> gateway.getVerseTajweed(listOf(key to text), handle.ffiToken) }
    } else {
        emptyMap()
    }

    /** Loads the text of matches beyond the first loaded ones, when their rows are opened. */
    suspend fun ensureSimilarPreviews(keys: List<VerseKey>) {
        val snapshot = _state.value
        val missing = keys.distinct().filter { it !in snapshot.similarArabicPreviews }
        if (missing.isEmpty()) return
        // One slot per row, so that opening a second row does not cancel the first.
        val slot = "$SLOT_SIMILAR_PREVIEW:${missing.first().asKeyString()}"
        val handle = acquireToken(slot)
        try {
            val loaded = loadArabicPreviewsCancellably(
                keys = missing,
                existing = snapshot.similarArabicPreviews,
                rewayah = snapshot.rewayah,
                handle = handle,
                withMarkers = true,
            )
            val tajweed = previewTajweedOf(loaded, snapshot.rewayah, handle)
            if (!handle.isCancelled && loaded.isNotEmpty()) {
                _state.update {
                    it.copy(
                        similarArabicPreviews = it.similarArabicPreviews + loaded,
                        previewTajweed = it.previewTajweed + tajweed,
                    )
                }
            }
        } finally {
            releaseToken(slot, handle)
        }
    }

    /** Sub-screen 8: Ayah Themes (strictly from Rust `themesForVerse` — ZERO hardcoded catalog). */
    suspend fun ensureAyahThemesLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.ayahThemesLoaded || isLoading(SLOT_THEMES))) return
        val handle = acquireToken(SLOT_THEMES)
        _state.update { it.copy(isLoadingAyahThemes = true) }
        try {
            val themeVerse = if (snapshot.rewayah == RewayahId.HAFS) {
                snapshot.verseKey
            } else {
                snapshot.studyVerseKeys.first()
            }
            val themes = gateway.getThemesForVerse(themeVerse, snapshot.rewayah, handle.ffiToken)
                .filter { it.themeTitle.isNotBlank() }
            if (handle.isCancelled) return
            _state.update { current ->
                current.copy(
                    ayahThemes = themes,
                    ayahThemesLoaded = true,
                    isLoadingAyahThemes = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_THEMES, error)
        } finally {
            if (releaseToken(SLOT_THEMES, handle)) _state.update { it.copy(isLoadingAyahThemes = false) }
        }
    }

    /** Sub-screen 9: Qira'at / 8 Rewayat Differences (strictly from Rust `mushafVerseReadings`). */
    suspend fun ensureReadingsLoaded(force: Boolean = false) {
        val snapshot = resolveSelection()
        if (!force && (snapshot.readingsLoaded || isLoading(SLOT_READINGS))) return
        val handle = acquireToken(SLOT_READINGS)
        _state.update { it.copy(isLoadingReadings = true) }
        try {
            val readings = gateway.getVerseReadings(snapshot.activeWordVerse, handle.ffiToken)
            if (handle.isCancelled) return
            _state.update { current ->
                current.copy(
                    rewayahReadings = readings,
                    readingsLoaded = true,
                    isLoadingReadings = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_READINGS, error)
        } finally {
            if (releaseToken(SLOT_READINGS, handle)) _state.update { it.copy(isLoadingReadings = false) }
        }
    }

    /** Sub-screen 10: Root Explorer — opened from tappable root chip in WordCard Morphology. */
    suspend fun openRootSearch(
        rootText: String,
        initialLemma: String? = null,
    ) {
        val cleaned = rootText.trim()
        if (cleaned.isEmpty()) return
        _state.update { current ->
            current.copy(
                rootTarget = RootSearchTarget(
                    rootText = cleaned,
                    rootId = null,
                    initialLemma = initialLemma?.trim()?.takeIf { it.isNotEmpty() },
                    returnVerseKey = current.verseKey,
                    returnWordPosition = current.selectedWordPosition,
                    returnScreen = current.rootOrigin,
                ),
                rootSearchResult = null,
                selectedRootLemmaId = null,
                rootArabicPreviews = emptyMap(),
                activeScreen = VerseSheetScreen.ROOT_SEARCH,
            )
        }
        loadRootSearch(cleaned, initialLemma)
    }

    /** Direct Root Explorer entry by Rust root ID (`searchRootById`). */
    suspend fun openRootSearchById(
        rootId: Long,
        lemmaId: Long? = null,
        rootLabel: String = "",
    ) {
        _state.update { current ->
            current.copy(
                rootTarget = RootSearchTarget(
                    rootText = rootLabel,
                    rootId = rootId,
                    initialLemma = null,
                    returnVerseKey = current.verseKey,
                    returnWordPosition = current.selectedWordPosition,
                    returnScreen = current.rootOrigin,
                ),
                rootSearchResult = null,
                selectedRootLemmaId = lemmaId,
                rootArabicPreviews = emptyMap(),
                activeScreen = VerseSheetScreen.ROOT_SEARCH,
            )
        }
        loadRootSearchById(rootId, lemmaId)
    }

    private val VerseStudyUiState.rootOrigin: VerseSheetScreen
        get() = if (activeScreen == VerseSheetScreen.WORD_BY_WORD) activeScreen else VerseSheetScreen.WORD_STUDY

    private suspend fun loadRootSearch(rootText: String, initialLemma: String?) {
        val handle = acquireToken(SLOT_ROOT)
        _state.update { it.copy(isLoadingRootSearch = true) }
        try {
            var resolved = gateway.searchRoot(rootText, handle.ffiToken)
            if (resolved == null) {
                val compact = rootText.replace(" ", "")
                val allRoots = gateway.searchAllRoots(handle.ffiToken)
                val matched = allRoots.firstOrNull {
                    it.root == rootText || it.root.replace(" ", "") == compact
                }
                if (matched != null) {
                    resolved = gateway.searchRootById(matched.id, null, handle.ffiToken)
                }
            }
            if (handle.isCancelled) return

            if (resolved == null) {
                _state.update { it.copy(rootSearchResult = null, isLoadingRootSearch = false) }
                return
            }

            val lemmas = resolved.lemmas.ifEmpty {
                gateway.searchRootLemmas(resolved.root.id, handle.ffiToken)
            }
            val matchedLemma = initialLemma?.trim()?.takeIf { it.isNotEmpty() }?.let { wanted ->
                lemmas.firstOrNull { it.lemma?.trim() == wanted }
            }
            val finalResult = if (matchedLemma != null) {
                gateway.searchRootById(resolved.root.id, matchedLemma.id, handle.ffiToken) ?: resolved
            } else {
                resolved
            }
            if (handle.isCancelled) return

            val previews = loadArabicPreviewsCancellably(
                keys = finalResult.hits.take(30).map { it.verseKey },
                existing = _state.value.rootArabicPreviews,
                rewayah = RewayahId.HAFS,
                handle = handle,
            )
            if (handle.isCancelled) return

            _state.update { current ->
                current.copy(
                    rootSearchResult = finalResult.copy(lemmas = lemmas),
                    selectedRootLemmaId = matchedLemma?.id,
                    rootArabicPreviews = current.rootArabicPreviews + previews,
                    isLoadingRootSearch = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_ROOT, error)
        } finally {
            if (releaseToken(SLOT_ROOT, handle)) _state.update { it.copy(isLoadingRootSearch = false) }
        }
    }

    private suspend fun loadRootSearchById(rootId: Long, lemmaId: Long?) {
        val handle = acquireToken(SLOT_ROOT)
        _state.update { it.copy(isLoadingRootSearch = true, selectedRootLemmaId = lemmaId) }
        try {
            val result = gateway.searchRootById(rootId, lemmaId, handle.ffiToken)
            if (handle.isCancelled) return
            if (result == null) {
                _state.update { it.copy(isLoadingRootSearch = false) }
                return
            }
            val lemmas = result.lemmas.ifEmpty {
                _state.value.rootSearchResult?.lemmas.orEmpty()
                    .ifEmpty { gateway.searchRootLemmas(rootId, handle.ffiToken) }
            }
            val previews = loadArabicPreviewsCancellably(
                keys = result.hits.take(30).map { it.verseKey },
                existing = _state.value.rootArabicPreviews,
                rewayah = RewayahId.HAFS,
                handle = handle,
            )
            if (handle.isCancelled) return

            _state.update { current ->
                current.copy(
                    rootTarget = current.rootTarget?.copy(
                        rootText = result.root.root,
                        rootId = result.root.id,
                    ),
                    rootSearchResult = result.copy(lemmas = lemmas),
                    selectedRootLemmaId = lemmaId,
                    rootArabicPreviews = current.rootArabicPreviews + previews,
                    isLoadingRootSearch = false,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            logLoadFailure(SLOT_ROOT, error)
        } finally {
            if (releaseToken(SLOT_ROOT, handle)) _state.update { it.copy(isLoadingRootSearch = false) }
        }
    }

    /** Filters the open Root Explorer occurrences by lemma via Rust `searchRootById(rootId, lemmaId)`. */
    suspend fun filterRootByLemmaId(lemmaId: Long?) {
        val rootId = _state.value.rootSearchResult?.root?.id
            ?: _state.value.rootTarget?.rootId
            ?: return
        loadRootSearchById(rootId = rootId, lemmaId = lemmaId)
    }

    /** Loads additional Arabic verse previews when paging Root Explorer results. */
    suspend fun ensureRootPreviewsFor(keys: List<VerseKey>) {
        val missing = keys.distinct().filter { it !in _state.value.rootArabicPreviews }
        if (missing.isEmpty()) return
        val handle = acquireToken(SLOT_ROOT_PREVIEW)
        try {
            val loaded = loadArabicPreviewsCancellably(
                keys = missing,
                existing = _state.value.rootArabicPreviews,
                rewayah = RewayahId.HAFS,
                handle = handle,
            )
            if (!handle.isCancelled && loaded.isNotEmpty()) {
                _state.update { it.copy(rootArabicPreviews = it.rootArabicPreviews + loaded) }
            }
        } finally {
            releaseToken(SLOT_ROOT_PREVIEW, handle)
        }
    }

    /** Waits for everything copy and share need: the verses' text and the selected translation. */
    suspend fun ensureCopyContextLoaded() {
        ensureCopyTextLoaded()
        ensureTranslationsLoaded()
        if (!_state.value.translationsLoaded) {
            // Another screen's load was running, and may have been cancelled.
            _state.first { !it.isLoadingTranslations }
            ensureTranslationsLoaded()
        }
    }

    private suspend fun loadArabicPreviewsCancellably(
        keys: List<VerseKey>,
        existing: Map<VerseKey, String>,
        rewayah: RewayahId,
        handle: CancellationHandle,
        withMarkers: Boolean = false,
    ): Map<VerseKey, String> {
        val out = linkedMapOf<VerseKey, String>()
        for (vk in keys.distinct()) {
            if (handle.isCancelled) break
            if (vk in existing) continue
            val text = if (withMarkers) {
                gateway.getMarkedVerseText(vk, rewayah, handle.ffiToken)
            } else {
                gateway.getVerseArabicText(vk, activeScript, rewayah, handle.ffiToken)
            }
            if (text.isNotBlank()) {
                out[vk] = text
            }
        }
        return out
    }

    // ── Drill-In Navigation & Exact Android Back-Button Stepping ──────────────

    fun openScreen(
        screen: VerseSheetScreen,
        wordPosition: Int? = null,
        fromWbw: Boolean = false,
        returnTo: VerseSheetScreen? = null,
    ) {
        if (_state.value.wordStudyOnly &&
            screen != VerseSheetScreen.WORD_STUDY &&
            screen != VerseSheetScreen.ROOT_SEARCH
        ) {
            return
        }
        // From the menu, Word Study starts on the first word; a word can also be opened by itself.
        val fromMenu = screen == VerseSheetScreen.WORD_STUDY && wordPosition == null &&
            _state.value.activeScreen == VerseSheetScreen.MENU
        if (fromMenu) {
            val first = _state.value.studyVerseKeys.first()
            if (first != _state.value.activeWordVerse) showWordVerse(first)
        }
        _state.update { current ->
            val nextReturn = when (screen) {
                VerseSheetScreen.READINGS,
                VerseSheetScreen.GHARIB,
                VerseSheetScreen.RASM -> returnTo
                else -> null
            }
            current.copy(
                activeScreen = screen,
                selectedWordPosition = when {
                    fromMenu -> current.ownWordRange(current.activeWordVerse).first
                    else -> wordPosition ?: current.selectedWordPosition
                },
                wordStudyTab = if (screen == VerseSheetScreen.WORD_STUDY) {
                    WordStudyInternalTab.WORDS
                } else {
                    current.wordStudyTab
                },
                wordStudyShowAll = screen != VerseSheetScreen.WORD_STUDY && current.wordStudyShowAll,
                wordStudyFromWbw = when (screen) {
                    VerseSheetScreen.WORD_STUDY -> fromWbw
                    VerseSheetScreen.ROOT_SEARCH -> current.wordStudyFromWbw
                    VerseSheetScreen.READINGS,
                    VerseSheetScreen.GHARIB,
                    VerseSheetScreen.RASM -> if (returnTo == VerseSheetScreen.WORD_STUDY) current.wordStudyFromWbw else false
                    else -> false
                },
                returnScreenAfterDetail = nextReturn,
            )
        }
    }

    fun selectWordStudyTab(tab: WordStudyInternalTab) {
        _state.update { it.copy(wordStudyTab = tab) }
    }

    fun setWordStudyShowAll(showAll: Boolean) {
        _state.update { it.copy(wordStudyShowAll = showAll) }
    }

    /**
     * Exact `origin/develop` Back-button stepping (`VerseActionsSheet.tsx:868-905`):
     * 1. `ROOT_SEARCH` -> the screen the root was tapped in (restoring the word) -> returns `true`
     * 2. `READINGS`/`GHARIB`/`RASM` drilled in from `WORD_STUDY` -> `WORD_STUDY` -> returns `true`
     * 3. `WORD_STUDY` opened from `WORD_BY_WORD` -> `WORD_BY_WORD` -> returns `true`
     * 4. `wordStudyOnly` (e.g. unnumbered Fatiha Basmala) -> returns `false` (dismisses sheet)
     * 5. Any other sub-screen -> `MENU` (Actions Hub) -> returns `true`
     * 6. `MENU` (Actions Hub) -> returns `false` (dismisses sheet)
     */
    fun navigateBack(): Boolean {
        val current = _state.value
        return when {
            current.activeScreen == VerseSheetScreen.ROOT_SEARCH -> {
                _state.update {
                    it.copy(
                        activeScreen = it.rootTarget?.returnScreen ?: VerseSheetScreen.WORD_STUDY,
                        selectedWordPosition = it.rootTarget?.returnWordPosition ?: it.selectedWordPosition,
                        wordStudyTab = WordStudyInternalTab.WORDS,
                        wordStudyShowAll = false,
                    )
                }
                true
            }
            current.returnScreenAfterDetail != null -> {
                _state.update {
                    it.copy(
                        activeScreen = current.returnScreenAfterDetail,
                        returnScreenAfterDetail = null,
                    )
                }
                true
            }
            current.activeScreen == VerseSheetScreen.WORD_STUDY && current.wordStudyFromWbw -> {
                _state.update {
                    it.copy(
                        activeScreen = VerseSheetScreen.WORD_BY_WORD,
                        wordStudyFromWbw = false,
                    )
                }
                true
            }
            current.wordStudyOnly -> false
            current.activeScreen != VerseSheetScreen.MENU -> {
                val origin = pagerOrigin
                pagerOrigin = null
                if (origin == null) {
                    _state.update { it.copy(activeScreen = VerseSheetScreen.MENU) }
                } else {
                    cancelAll()
                    _state.update { origin.backInMenu(it) }
                }
                true
            }
            else -> false
        }
    }

    /** The sheet as it was before paging, with the options the reader changed while paging. */
    private fun VerseStudyUiState.backInMenu(now: VerseStudyUiState): VerseStudyUiState =
        withoutLoads().copy(
            activeScreen = VerseSheetScreen.MENU,
            // Paged before the hub was ready: it loads again.
            annotationsHydrated = annotationsHydrated && !isLoadingHub,
            fontScale = now.fontScale,
            availableTranslations = now.availableTranslations,
            selectedTranslationIds = now.selectedTranslationIds,
            translationsLoaded = translationsLoaded && selectedTranslationIds == now.selectedTranslationIds,
            availableTafaseer = now.availableTafaseer,
            selectedTafseerId = now.selectedTafseerId,
            tafseerLoaded = tafseerLoaded && selectedTafseerId == now.selectedTafseerId,
        )

    fun setFontScale(scale: Float) {
        _state.update { it.copy(fontScale = scale.coerceIn(0.8f, 1.6f)) }
    }

    fun selectWord(position: Int) {
        _state.update { it.copy(selectedWordPosition = position, wordStudyShowAll = false) }
    }

    /** Shows the words of another Hafs verse of the selection in the word screens, from [position]. */
    suspend fun selectWordVerse(verseKey: VerseKey, position: Int? = null) {
        val current = _state.value
        if (verseKey == current.activeWordVerse || verseKey !in current.studyVerseKeys) return
        showWordVerse(verseKey, position)
        loadActiveScreenIfNeeded()
    }

    private fun showWordVerse(verseKey: VerseKey, position: Int? = null) {
        for (slot in listOf(SLOT_WBW, SLOT_WORDS_TAB, SLOT_GHARIB, SLOT_RASM, SLOT_READINGS)) {
            activeTokens.remove(slot)?.close()
        }
        _state.update {
            it.copy(
                wordVerseKey = verseKey,
                selectedWordPosition = position,
                wordStudyShowAll = it.wordStudyShowAll && position == null,
                wordsLoadFailed = false,
                wbwWords = emptyList(),
                wordTajweed = emptyMap(),
                wordStudy = null,
                wordStudyWordsTab = null,
                rewayahReadings = emptyList(),
                wbwLoaded = false,
                wordStudyWordsLoaded = false,
                gharibLoaded = false,
                rasmLoaded = false,
                readingsLoaded = false,
                isLoadingWbw = false,
                isLoadingWordStudyWords = false,
                isLoadingGharib = false,
                isLoadingRasm = false,
                isLoadingReadings = false,
            )
        }
    }

    /**
     * Steps through every word of the selection in reading order, also into its next Hafs verse
     * (+1 = Next Word / physical Left; -1 = Prev Word / physical Right).
     */
    suspend fun stepWord(delta: Int) {
        val current = _state.value
        val (verseKey, position) = current.wordSequence.getOrNull(current.wordIndex + delta) ?: return
        if (verseKey == current.activeWordVerse) selectWord(position) else selectWordVerse(verseKey, position)
    }

    // ── Multi-Edition Translations & Tafseer Persistence (Rust UserDb) ────────

    suspend fun toggleTranslationEdition(editionId: String) {
        val currentIds = _state.value.selectedTranslationIds
        val updated = if (editionId in currentIds) {
            if (currentIds.size > 1) currentIds.filterNot { it == editionId } else currentIds
        } else {
            currentIds + editionId
        }
        if (updated == currentIds) return
        _state.update { it.copy(selectedTranslationIds = updated) }
        repository.updateAppSettings(appSettingsPatch(activeTranslationIds = updated))
        ensureTranslationsLoaded(force = true)
    }

    suspend fun reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
        val updated = _state.value.selectedTranslationIds.toMutableList()
        if (fromIndex !in updated.indices || toIndex !in updated.indices || fromIndex == toIndex) return
        val moved = updated.removeAt(fromIndex)
        updated.add(toIndex, moved)
        _state.update { it.copy(selectedTranslationIds = updated) }
        repository.updateAppSettings(appSettingsPatch(activeTranslationIds = updated))
        ensureTranslationsLoaded(force = true)
    }

    /** Switch on another translation's card: it takes the place of the first selected one, as in RN. */
    suspend fun switchTranslationEdition(editionId: String) {
        val current = _state.value.selectedTranslationIds
        val updated = (listOf(editionId) + current.drop(1)).distinct()
        if (updated == current) return
        _state.update { it.copy(selectedTranslationIds = updated) }
        repository.updateAppSettings(appSettingsPatch(activeTranslationIds = updated))
        ensureTranslationsLoaded(force = true)
    }

    suspend fun selectTafseerEdition(editionId: String) {
        _state.update { it.copy(selectedTafseerId = editionId) }
        repository.updateAppSettings(
            appSettingsPatch(
                setActiveTafseer = true,
                activeTafseerId = editionId,
            ),
        )
        ensureTafseerLoaded(force = true)
    }

    suspend fun stepToAdjacentVerse(delta: Int): VerseKey? {
        val screen = _state.value.activeScreen
        val snapshot = resolveSelection()
        if (snapshot.rewayahVerses.isNotEmpty()) return stepToAdjacentRewayahVerse(snapshot, delta, screen)
        val next = adjacentVerseKey(snapshot.verseKey, delta) ?: return null
        if (!startPaging(screen)) return null
        _state.update {
            it.copy(
                verseKey = next,
                selectionVerseKeys = listOf(next),
                unitKeys = emptyList(),
                arabicText = "",
                copyArabicText = "",
                selectedWordPosition = null,
            )
        }
        loadVerse(
            verseKey = next,
            script = activeScript,
            rewayah = _state.value.rewayah,
            language = activeLanguage,
        )
        return next
    }

    /** Remembers the selection before the first page turn; false when the reader left [screen] meanwhile. */
    private fun startPaging(screen: VerseSheetScreen): Boolean {
        val current = _state.value
        if (current.activeScreen != screen) return false
        if (pagerOrigin == null &&
            (screen == VerseSheetScreen.TRANSLATION || screen == VerseSheetScreen.TAFSEER)
        ) {
            pagerOrigin = current
        }
        return true
    }

    /** Steps by the rewayah's own verses, from the end of the selection the reader moves towards. */
    private suspend fun stepToAdjacentRewayahVerse(
        snapshot: VerseStudyUiState,
        delta: Int,
        screen: VerseSheetScreen,
    ): VerseKey? {
        val from = if (delta > 0) snapshot.rewayahVerses.last() else snapshot.rewayahVerses.first()
        val next = gateway.getAdjacentRewayahVerse(snapshot.rewayah, from, delta) ?: return null
        val hafsKeys = next.hafsKeys.map(::hafsVerseKey)
        val verseKey = hafsKeys.first()
        if (!startPaging(screen)) return null
        _state.update {
            it.copy(
                verseKey = verseKey,
                selectionVerseKeys = hafsKeys,
                unitKeys = listOf(next.key),
                rewayahVerses = listOf(next),
                arabicText = "",
                copyArabicText = "",
                selectedWordPosition = null,
            )
        }
        loadVerse(
            verseKey = verseKey,
            script = activeScript,
            rewayah = snapshot.rewayah,
            language = activeLanguage,
        )
        return verseKey
    }

    // ── Annotations (Flat 1-Tap Bookmarks, 5 Pastel Highlights, Multi-Verse Notes) ─

    /**
     * Flat 1-tap bookmark toggle persisted directly through Rust `UserDb` (`BayaanRepository`).
     * Zero bookmark folders (`origin/develop@e7495f2e` parity).
     */
    suspend fun toggleBookmark(pageNumber: Int): Boolean {
        val snapshot = _state.value
        val marks = marksOf(snapshot.rewayah, snapshot.rewayahVerses)
        val bookmarks = repository.observeBookmarks().first().shownIn(snapshot.rewayah) { it.anchor }
        // Every row that marks a selected verse, each whole: a verse it also marks loses the mark too.
        fun rowsMarking(target: Int, verseKey: VerseKey): List<Bookmark> = if (marks != null) {
            val rowKeys = marks[snapshot.rewayahVerses[target].key]?.bookmarkRowKeys.orEmpty()
            bookmarks.filter { it.anchor in rowKeys }
        } else {
            bookmarks.filter { it.verseKey == verseKey }
        }

        val isBookmarked = !snapshot.isBookmarked
        val targets = snapshot.annotationTargets
        if (isBookmarked) {
            targets.forEachIndexed { index, (verseKey, anchor) ->
                if (rowsMarking(index, verseKey).isEmpty()) {
                    repository.toggleBookmark(
                        verseKey = verseKey,
                        pageNumber = pageNumber,
                        rewayah = snapshot.rewayah,
                        anchor = anchor,
                    )
                }
            }
        } else {
            targets.flatMapIndexed { index, (verseKey, _) -> rowsMarking(index, verseKey) }
                .distinctBy { it.anchor }
                .forEach { repository.toggleBookmark(it.verseKey, pageNumber, anchor = it.anchor) }
        }
        _state.update { it.copy(isBookmarked = isBookmarked, annotationsHydrated = true) }
        return isBookmarked
    }

    /**
     * The rows that mark [verses] of a rewayah other than Hafs, by the verse's own number; null in Hafs and
     * when they cannot be read, where the rows of its Hafs verses count.
     */
    private suspend fun marksOf(
        rewayah: RewayahId,
        verses: List<RewayahVerse>,
    ): Map<String, FfiUnitAnnotationMarks>? {
        val source = unitMarksSource ?: return null
        if (rewayah == RewayahId.HAFS || verses.isEmpty()) return null
        return verses.map { it.surah }.distinct()
            .flatMap { source.marksOf(rewayah, it) ?: return null }
            .associateBy { it.unitKey }
    }

    /** False when a selected verse could not be highlighted. */
    suspend fun setHighlightColor(hexOrKey: String): Boolean {
        val snapshot = _state.value
        val resolvedHex = StudyHighlightPalette.resolveHex(hexOrKey, snapshot.highlightSwatches)
        var primaryHighlight: VerseHighlight? = null
        var allSaved = true
        for ((verseKey, anchor) in snapshot.annotationTargets) {
            val saved = repository.setHighlight(
                verseKey = verseKey,
                colorHex = resolvedHex,
                rewayah = snapshot.rewayah,
                anchor = anchor,
            )
            if (saved == null) {
                allSaved = false
            } else if (verseKey == snapshot.verseKey || primaryHighlight == null) {
                primaryHighlight = saved
            }
        }
        _state.update {
            it.copy(activeHighlight = primaryHighlight ?: it.activeHighlight, annotationsHydrated = true)
        }
        return allSaved
    }

    suspend fun clearHighlight(highlightId: String? = _state.value.activeHighlight?.id) {
        val snapshot = _state.value
        val marks = marksOf(snapshot.rewayah, snapshot.rewayahVerses)
        val highlights = repository.observeHighlights().first().shownIn(snapshot.rewayah) { it.anchor }
        val marking = if (marks != null) {
            val rowKeys = snapshot.rewayahVerses.flatMapTo(HashSet()) { marks[it.key]?.highlightRowKeys.orEmpty() }
            highlights.filter { it.anchor in rowKeys }
        } else {
            val keys = snapshot.effectiveSelectionKeys.toSet()
            highlights.filter { it.verseKey in keys }
        }
        val ids = marking.mapTo(LinkedHashSet()) { it.id }
        if (!highlightId.isNullOrBlank()) ids += highlightId
        for (id in ids) repository.removeHighlight(id)
        _state.update { it.copy(activeHighlight = null, annotationsHydrated = true) }
    }

    fun updateNoteDraft(draft: String) {
        _state.update { it.copy(noteDraft = draft) }
    }

    /**
     * Adds the draft as a new note on the selected verses; the notes they already have are edited in
     * Collection. Returns null, and keeps the draft, when it could not be stored.
     */
    suspend fun saveNote(tags: List<String> = emptyList()): VerseNote? {
        return noteSave.withLock {
            val snapshot = _state.value
            val body = snapshot.noteDraft.trim()
            if (body.isEmpty()) return@withLock null
            // Save stays tappable while the sheet closes.
            addedNote?.takeIf { it.body == body }?.let { return@withLock it }
            try {
                val targets = snapshot.annotationTargets
                repository.addNote(
                    verseKeys = targets.map { it.first },
                    body = body,
                    tags = tags,
                    rewayah = snapshot.rewayah,
                    anchors = targets.map { it.second },
                ).also { addedNote = it }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                logLoadFailure("note", error)
                null
            }
        }
    }

    /** `translation_viewed` for the translation the sheet shows first, named as RN names it. */
    fun trackTranslationViewed() {
        val id = _state.value.selectedTranslationIds.firstOrNull() ?: return
        val language = if (id in BUNDLED_ENGLISH_TRANSLATIONS) {
            "English"
        } else {
            id.substringBefore('.').ifEmpty { "unknown" }
        }
        analytics()?.translationViewed(id, language)
    }

    // ── Clipboard, ShareCardPresenter Seam, Word Audio & Tajweed Helpers ──────

    /**
     * The copied text: the verses with their markers, the selected translation and the reference in
     * the shown rewayah's numbering. Blank when [VerseStudyUiState.selectionProblem] says why.
     */
    fun formatForClipboard(isArabicUi: Boolean = false): String {
        val current = _state.value
        if (current.selectionProblem != null) return ""
        return VerseClipboardFormatter.format(
            arabicText = current.copyArabicText,
            translationText = current.primaryTranslationText,
            reference = current.rangeLabel.replace('\u2013', '-'),
            rewayahLabel = gateway.rewayahShortLabel(current.rewayah, isArabicUi)
                .takeIf { current.rewayah != RewayahId.HAFS },
        )
    }

    /**
     * The share request names its verses by Hafs keys; [ShareCardPresentationRequest.arabicText]
     * holds exactly the selected verses with their own markers, which tell the share card which
     * verses of another rewayah they are.
     */
    fun makeShareCardRequest(readingThemeId: String, isArabicUi: Boolean = false): ShareCardPresentationRequest {
        val current = _state.value
        val start = current.selectionStartVerse
        val end = current.effectiveSelectionKeys
            .lastOrNull { it.surah == start.surah }
            ?.ayah ?: start.ayah
        val surah = RustQuranMetadata.surahById(start.surah)
        val surahName = if (isArabicUi) {
            surah?.nameArabic ?: "سورة ${start.surah}"
        } else {
            surah?.name ?: "Surah ${start.surah}"
        }
        val cleanTranslation = current.primaryTranslationText
            ?.let { VerseClipboardFormatter.stripHtmlTags(it) }
            ?.takeIf { it.isNotBlank() }
        return ShareCardPresentationRequest(
            surahNumber = start.surah,
            surahName = surahName,
            ayahStart = start.ayah,
            ayahEnd = end,
            arabicText = current.copyArabicText.ifBlank { current.arabicText },
            translationText = cleanTranslation,
            rewayah = current.rewayah,
            readingThemeId = readingThemeId,
        )
    }

    /**
     * Resolves 1-based word-only Hafs WBW audio URL via Rust `wordAudioUrl`.
     * Strictly returns `null` for non-Hafs rewayat or verse-end / stop markers.
     */
    fun resolveWordAudioUrl(word: WbwWord, isAyahEnd: Boolean = false): String? =
        gateway.resolveWordAudioUrl(
            verseKey = word.verseKey,
            wordPosition = word.position,
            rewayah = _state.value.rewayah,
            wordText = word.textUthmani ?: word.textIndoPak,
            isAyahEnd = isAyahEnd,
        )

    fun rewayahShortLabel(rewayah: RewayahId, isArabicUi: Boolean): String =
        gateway.rewayahShortLabel(rewayah, isArabicUi)

    companion object {
        private const val TAG = "VerseStudy"
        private const val SLOT_HUB = "hub"
        private const val SLOT_TRANSLATION = "translation"
        private const val SLOT_TAFSEER = "tafseer"
        private const val SLOT_WBW = "wbw"
        private const val SLOT_WORDS_TAB = "words_tab"
        private const val SLOT_BOOKS_TAB = "books_tab"
        private const val SLOT_GHARIB = "gharib"
        private const val SLOT_RASM = "rasm"
        private const val SLOT_READINGS = "readings"
        private const val SLOT_SIMILAR = "similar"
        private const val SLOT_PHRASES = "phrases"
        private const val SLOT_SIMILAR_PREVIEW = "similar_preview"
        private const val SLOT_THEMES = "themes"
        private const val SLOT_ROOT = "root"
        private const val SLOT_ROOT_PREVIEW = "root_preview"
        private const val INITIAL_PHRASE_PREVIEWS = 30
        private val BUNDLED_ENGLISH_TRANSLATIONS = setOf("saheeh", "clear-quran")

        fun adjacentVerseKey(current: VerseKey, delta: Int): VerseKey? {
            if (delta == 0) return current
            return if (delta > 0) {
                val maxAyah = RustQuranMetadata.maxAyahForSurah(current.surah) ?: return null
                when {
                    current.ayah < maxAyah -> VerseKey(current.surah, current.ayah + 1)
                    current.surah < 114 -> VerseKey(current.surah + 1, 1)
                    else -> null
                }
            } else {
                when {
                    current.ayah > 1 -> VerseKey(current.surah, current.ayah - 1)
                    current.surah > 1 -> {
                        val prevSurah = current.surah - 1
                        val lastAyah = RustQuranMetadata.maxAyahForSurah(prevSurah) ?: 1
                        VerseKey(prevSurah, lastAyah)
                    }
                    else -> null
                }
            }
        }
    }
}
