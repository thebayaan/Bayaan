package com.bayaan.nativeapp.ui.study

import android.util.Log
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.ui.mushaf.MushafUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.shownIn
import java.io.Closeable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Lazily-loaded, [FfiCancellationToken]-cancellable state controller driving `VerseActionsSheet`
 * and all 11 Rust-backed Study sub-screens.
 *
 * Every study query flows strictly through Rust via [BayaanRepository] with flat 1-tap bookmarks.
 */
class VerseStudyStateController(
    internal val initialVerseKey: VerseKey,
    initialWordPosition: Int? = null,
    initialSelectedTranslationIds: List<String> = emptyList(),
    initialSelectionVerseKeys: List<VerseKey> = listOf(initialVerseKey),
    internal val initialUnitKeys: List<String> = emptyList(),
    initialRewayah: RewayahId? = null,
    initialScreen: VerseSheetScreen? = null,
    wordStudyOnly: Boolean = false,
    internal val repository: BayaanRepository,
    internal val gateway: VerseStudyGateway = RustVerseStudyGateway(repository = repository),
    private val analytics: () -> BayaanAnalyticsEvents? = { null },
    internal val unitMarksSource: MushafUnitMarksSource? = null,
) : Closeable {

    private val initialPrefs = repository.observePreferences().value
    private val resolvedRewayah = initialRewayah ?: initialPrefs.rewayah
    private val resolvedTranslations = initialSelectedTranslationIds
        .filter { it.isNotBlank() }
        .ifEmpty {
            initialPrefs.activeTranslationIds
                .filter { it.isNotBlank() }
                .ifEmpty { listOf(initialPrefs.translationEditionId.ifBlank { DEFAULT_TRANSLATION_ID }) }
        }
    private val resolvedInitialScreen = when {
        wordStudyOnly -> VerseSheetScreen.WORD_STUDY
        initialScreen != null -> initialScreen
        initialWordPosition != null -> VerseSheetScreen.WORD_STUDY
        else -> VerseSheetScreen.MENU
    }

    internal val initialSelection = initialSelectionVerseKeys.distinct().ifEmpty { listOf(initialVerseKey) }

    internal val _state = MutableStateFlow(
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
    internal val activeTokens = ConcurrentHashMap<String, CancellationHandle>()

    /** Pages whose list of editions may lack one that arrived later; the old list stays until it is read again. */
    internal val staleEditionLists: MutableSet<String> = ConcurrentHashMap.newKeySet()

    internal var activeScript: MushafScript = initialPrefs.mushafScript
    internal var activeLanguage: LanguageCode = initialPrefs.language

    /**
     * The sheet before Prev / Next of Translation or Tafseer turned a page. Paging is local to those
     * screens: the menu always acts on the verses the reader selected.
     */
    internal var pagerOrigin: VerseStudyUiState? = null

    private val noteSave = Mutex()
    private var addedNote: VerseNote? = null

    // ── Cooperative FfiCancellationToken Slot Management ──────────────────────

    internal class CancellationHandle(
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

    internal suspend fun acquireToken(slot: String): CancellationHandle {
        val fresh = CancellationHandle(
            ffiToken = runCatching { FfiCancellationToken() }.getOrNull(),
            job = currentCoroutineContext()[Job],
        )
        activeTokens.put(slot, fresh)?.close()
        return fresh
    }

    /** True when [handle] still owned [slot]: only the owner may clear the slot's loading flag. */
    internal fun releaseToken(slot: String, handle: CancellationHandle): Boolean {
        val owned = activeTokens.remove(slot, handle)
        if (owned) runCatching { handle.ffiToken?.close() }
        return owned
    }

    internal fun isLoading(slot: String): Boolean = activeTokens[slot]?.isRunning == true

    /** A study screen that cannot read its data must not close the app. */
    internal fun logLoadFailure(slot: String, error: Exception) {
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

    /** On the first start some files come after the others: every page is read again, the open one at once. */
    suspend fun reloadForNewFiles() {
        staleEditionLists += listOf(SLOT_TRANSLATION, SLOT_TAFSEER)
        // What is being read now may miss the new files.
        for (slot in FILE_SLOTS) activeTokens.remove(slot)?.close()
        _state.update {
            it.copy(
                translationsLoaded = false,
                tafseerLoaded = false,
                wbwLoaded = false,
                wordStudyWordsLoaded = false,
                wordStudyBooksLoaded = false,
                gharibLoaded = false,
                rasmLoaded = false,
                readingsLoaded = false,
            )
        }
        loadActiveScreenIfNeeded()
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
                        selectedWordPosition = current.selectedWordPosition,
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
            // Similar Verses shares these texts and loads them without their colours.
            val known = _state.value
            val matched = groups.flatMap { it.matches }.mapTo(HashSet()) { it.matchedVerseKey }
            val uncoloured = (known.similarArabicPreviews + previews)
                .filterKeys { it in matched && it !in known.previewTajweed }
            val tajweed = previewTajweedOf(uncoloured, rewayah, handle)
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

    /** Loads the text of matches beyond the first loaded ones, when their rows are opened. */
    suspend fun ensureSimilarPreviews(keys: List<VerseKey>) {
        val snapshot = _state.value
        val missing = keys.distinct().filter {
            it !in snapshot.similarArabicPreviews ||
                snapshot.rewayah == RewayahId.HAFS && it !in snapshot.previewTajweed
        }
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
            val shown = snapshot.similarArabicPreviews.filterKeys { it in missing } + loaded
            val tajweed = previewTajweedOf(shown, snapshot.rewayah, handle)
            if (!handle.isCancelled && shown.isNotEmpty()) {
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
                    // Word by Word starts with no word chosen.
                    screen == VerseSheetScreen.WORD_BY_WORD && current.activeScreen == VerseSheetScreen.MENU -> wordPosition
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

    // ── Annotations (Flat 1-Tap Bookmarks, 5 Pastel Highlights, Multi-Verse Notes) ─

    /**
     * Flat 1-tap bookmark toggle persisted directly through Rust `UserDb` (`BayaanRepository`).
     * Zero bookmark folders (`origin/develop@e7495f2e` parity).
     * Returns whether the selection is bookmarked now: as before when the change could not be stored.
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

        val wanted = !snapshot.isBookmarked
        val targets = snapshot.annotationTargets
        val results = if (wanted) {
            targets.filterIndexed { index, (verseKey, _) -> rowsMarking(index, verseKey).isEmpty() }
                .map { (verseKey, anchor) ->
                    repository.toggleBookmark(
                        verseKey = verseKey,
                        pageNumber = pageNumber,
                        rewayah = snapshot.rewayah,
                        anchor = anchor,
                    )
                }
        } else {
            targets.flatMapIndexed { index, (verseKey, _) -> rowsMarking(index, verseKey) }
                .distinctBy { it.anchor }
                .map { repository.toggleBookmark(it.verseKey, pageNumber, anchor = it.anchor) }
        }
        val isBookmarked = if (results.all { it == wanted }) wanted else snapshot.isBookmarked
        _state.update { it.copy(isBookmarked = isBookmarked, annotationsHydrated = true) }
        return isBookmarked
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
        internal const val SLOT_HUB = "hub"
        internal const val SLOT_TRANSLATION = "translation"
        internal const val SLOT_TAFSEER = "tafseer"
        internal const val SLOT_WBW = "wbw"
        internal const val SLOT_WORDS_TAB = "words_tab"
        private const val SLOT_BOOKS_TAB = "books_tab"
        internal const val SLOT_GHARIB = "gharib"
        internal const val SLOT_RASM = "rasm"
        internal const val SLOT_READINGS = "readings"
        private const val SLOT_SIMILAR = "similar"
        private const val SLOT_PHRASES = "phrases"
        private const val SLOT_SIMILAR_PREVIEW = "similar_preview"
        internal const val SLOT_THEMES = "themes"
        internal const val SLOT_ROOT = "root"
        private val FILE_SLOTS = listOf(
            SLOT_TRANSLATION, SLOT_TAFSEER, SLOT_WBW, SLOT_WORDS_TAB, SLOT_BOOKS_TAB, SLOT_GHARIB, SLOT_RASM, SLOT_READINGS,
        )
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
