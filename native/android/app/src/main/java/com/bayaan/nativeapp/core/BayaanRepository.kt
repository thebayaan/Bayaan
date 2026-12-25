package com.bayaan.nativeapp.core

import androidx.compose.runtime.Stable
import com.bayaan.core.ffi.FfiAdhkarAudioRef
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.core.ffi.FfiAllahNameSpan
import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiAudioQueueSnapshot
import com.bayaan.core.ffi.FfiAyahTheme
import com.bayaan.core.ffi.FfiAyahTiming
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiEntryAyahRange
import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiIrabBookPassages
import com.bayaan.core.ffi.FfiLineAllahNameSpans
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimestampsStatus
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiMushafTapHit
import com.bayaan.core.ffi.FfiPageBounds
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.core.ffi.FfiPageRewayahDiffs
import com.bayaan.core.ffi.FfiPageSpread
import com.bayaan.core.ffi.FfiPageThemeZebraEntry
import com.bayaan.core.ffi.FfiPlaybackSpeedPresets
import com.bayaan.core.ffi.FfiQcfLegacyCleanupReport
import com.bayaan.core.ffi.FfiQcfPage
import com.bayaan.core.ffi.FfiQcfPlacedLine
import com.bayaan.core.ffi.FfiQcfTypefaceInsertResult
import com.bayaan.core.ffi.FfiQcfWordHit
import com.bayaan.core.ffi.FfiQuranRoot
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.core.ffi.FfiReadingPageProjection
import com.bayaan.core.ffi.FfiRendererResolution
import com.bayaan.core.ffi.FfiRendererShapedPageBundle
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiRepeatStudioSnapshot
import com.bayaan.core.ffi.FfiResolvedTrackRewayah
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiRootSearchHits
import com.bayaan.core.ffi.FfiSharedPhraseGroup
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.core.ffi.FfiSleepTimerPresets
import com.bayaan.core.ffi.FfiSurahTimingMapping
import com.bayaan.core.ffi.FfiTajweedRuleMeta
import com.bayaan.core.ffi.FfiTajweedSpan
import com.bayaan.core.ffi.FfiTimingSetClass
import com.bayaan.core.ffi.FfiTrackedPositionResult
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.ffi.FfiVerseUnitSelection
import com.bayaan.core.ffi.FfiWordReadingSlot
import com.bayaan.core.ffi.FfiWordStudyBooksTab
import com.bayaan.core.ffi.FfiWordStudyWordsTab
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.core.models.DownloadPlan
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.AdhkarCategory
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.DhikrItem
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafHitResult
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.SimilarVerseGroup
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTimestampHit
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Ergonomic sparse patch builder over Rust [FfiAppSettingsPatch] so Android UI layers
 * mutate individual persisted settings in Rust `UserDb` without passing all 24 fields.
 */
fun appSettingsPatch(
    language: FfiLanguageCode? = null,
    readingThemeId: String? = null,
    darkReadingThemeId: String? = null,
    mushafScript: FfiMushafScript? = null,
    rewayah: FfiRewayahId? = null,
    tajweedEnabled: Boolean? = null,
    rewayahHighlightsEnabled: Boolean? = null,
    setAllahNameHighlight: Boolean = false,
    allahNameHighlightColor: AllahNameHighlightColor? = null,
    keepScreenAwake: Boolean? = null,
    arabicFontScale: Float? = null,
    translationFontScale: Float? = null,
    activeTranslationIds: List<String>? = null,
    setActiveTafseer: Boolean = false,
    activeTafseerId: String? = null,
    setDefaultReciter: Boolean = false,
    defaultReciterId: String? = null,
    defaultRewayatId: String? = null,
    playbackSpeed: Float? = null,
    recitationHideText: Boolean? = null,
    hapticsEnabled: Boolean? = null,
    analyticsConsent: Boolean? = null,
    recitationCheckMistakes: Boolean? = null,
    recitationMistakeHaptics: Boolean? = null,
): FfiAppSettingsPatch = FfiAppSettingsPatch(
    language = language,
    readingThemeId = readingThemeId,
    darkReadingThemeId = darkReadingThemeId,
    mushafScript = mushafScript,
    rewayah = rewayah,
    tajweedEnabled = tajweedEnabled,
    rewayahHighlightsEnabled = rewayahHighlightsEnabled,
    setAllahNameHighlight = setAllahNameHighlight,
    allahNameHighlightColor = allahNameHighlightColor,
    keepScreenAwake = keepScreenAwake,
    arabicFontScale = arabicFontScale,
    translationFontScale = translationFontScale,
    activeTranslationIds = activeTranslationIds,
    setActiveTafseer = setActiveTafseer,
    activeTafseerId = activeTafseerId,
    setDefaultReciter = setDefaultReciter,
    defaultReciterId = defaultReciterId,
    defaultRewayatId = defaultRewayatId,
    playbackSpeed = playbackSpeed,
    recitationHideText = recitationHideText,
    hapticsEnabled = hapticsEnabled,
    analyticsConsent = analyticsConsent,
    recitationCheckMistakes = recitationCheckMistakes,
    recitationMistakeHaptics = recitationMistakeHaptics,
)

/**
 * Coroutine-friendly repository facade wrapping all Rust `BayaanEngine` operations
 * (`bayaan-quran`, `bayaan-mushaf`, `bayaan-db`, `bayaan-i18n`, `bayaan-content`, and `bayaan-audio`).
 *
 * Every suspending call executes off the main thread (`Dispatchers.IO`) in
 * [RustBayaanRepository], backed strictly by the live Rust engine (zero Kotlin fallback catalogs).
 */
@Stable
interface BayaanRepository {

    // ── Engine Lifecycle, Events & Reading Themes ─────────────────────────────

    /** Push event stream emitted by Rust via `BayaanEngineObserver`. */
    val engineEvents: SharedFlow<FfiEngineEvent>

    /** True once Phase 2 `hydrateBackground` (or `reloadAssetsDir`) has completed. */
    val isHydrated: StateFlow<Boolean>

    /** Returns all 14 canonical Reading Themes (7 light + 7 dark) directly from Rust. */
    fun getReadingThemes(): List<ReadingThemeDef>

    /** Returns the Compose-ready [ReadingThemeCatalog] hydrated from Rust `getReadingThemes()`. */
    fun getReadingThemeCatalog(): ReadingThemeCatalog

    /** Live canonical settings persisted inside Rust `UserDb` (`getAppSettings`/`updateAppSettings`). */
    fun observeAppSettings(): StateFlow<FfiAppSettingsSnapshot>

    /** Atomically applies a sparse settings patch into Rust `UserDb` and returns the new snapshot. */
    suspend fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot

    suspend fun whatsNewShouldShow(currentVersion: String): Boolean
    suspend fun whatsNewMarkSeen(version: String)

    // ── Surahs & Navigation Metadata ──────────────────────────────────────────

    suspend fun getSurahs(): List<SurahMeta>
    suspend fun getSurah(surahId: Int): SurahMeta?
    suspend fun getPageForVerse(
        verseKey: VerseKey,
        script: MushafScript = MushafScript.MADANI_1421,
    ): Int
    suspend fun getPageForJuz(
        juzNumber: Int,
        script: MushafScript = MushafScript.MADANI_1421,
    ): Int
    suspend fun getSupportedRewayat(): List<RewayahId>

    // ── Mushaf Layout, Rust Shaping, QCF V4, Overlays & Hit-Testing ───────────

    suspend fun getMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
    ): PageLayout

    /**
     * Shapes a 604-page Mushaf layout via Rust `rustybuzz` for one of the 4 canonical
     * `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`), honoring
     * Hafs-only IndoPak/Tajweed gating and cooperative [FfiCancellationToken] cancellation.
     */
    suspend fun shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        fontSizePx: Float? = null,
        cancel: FfiCancellationToken? = null,
    ): FfiRendererShapedPageBundle?

    suspend fun resolveMushafRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
    ): FfiRendererResolution

    /** Strictly validates `pageNumber` against Rust `validateMushafPage` (1..604 across all scripts). */
    fun validateMushafPage(script: MushafScript, pageNumber: Int): Boolean

    suspend fun qcfGetPage(pageNumber: Int): FfiQcfPage?

    suspend fun layoutQcfPageByNumber(
        pageNumber: Int,
        fontTtfBytes: ByteArray?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine>

    suspend fun layoutQcfPageFromFontFile(
        pageNumber: Int,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine>

    /** Pure-Rust OpenType `COLR`/`CPAL` binary patcher (`"v4"`, `"v4-dark"`, `"v4-mono"`). */
    suspend fun patchQcfFontVariant(ttfBytes: ByteArray, variant: String): ByteArray

    suspend fun hitTestQcfPage(pageNumber: Int, x: Float, y: Float): FfiQcfWordHit?

    /** Records a QCF typeface load into Rust's 24-typeface LRU across `v4`/`v4-dark`/`v4-mono`. */
    fun qcfRecordTypefaceLoaded(
        pageNumber: Int,
        variant: String,
        byteSize: Long,
    ): FfiQcfTypefaceInsertResult

    fun qcfFontPathForPage(documentsDir: String, pageNumber: Int): String

    suspend fun qcfSweepLegacyFonts(documentsDir: String): FfiQcfLegacyCleanupReport

    suspend fun planQcfPageDownload(documentsDir: String, pageNumber: Int): DownloadPlan

    suspend fun qcfCommitStagedFont(documentsDir: String, pageNumber: Int): String?

    /**
     * Resolves a normalized page coordinate `(normalizedX, normalizedY)` in `0f..1f`
     * to the tapped verse/word in Rust's Mushaf page layout engine.
     */
    suspend fun hitTestMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
        normalizedX: Float,
        normalizedY: Float,
    ): MushafHitResult?

    suspend fun hitTestDetailed(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float,
    ): FfiMushafTapHit?

    suspend fun selectVerseUnitsInRange(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        startWordId: Long,
        currentWordId: Long? = null,
    ): FfiVerseUnitSelection?

    suspend fun rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: Int): List<FfiVerseUnit>

    suspend fun getPageRewayahDiffs(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): FfiPageRewayahDiffs?

    suspend fun getPageAllahNameSpansColored(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        colorKey: String,
        darkMode: Boolean,
    ): List<FfiLineAllahNameSpans>

    suspend fun getPageAllahNameWordKeys(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): Set<String>

    suspend fun getPageThemeZebraEntries(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): List<FfiPageThemeZebraEntry>

    suspend fun getPageDecorations(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        numbering: NumberingSystem = NumberingSystem.ARAB,
    ): FfiPageDecorations?

    suspend fun getPageSpread(script: MushafScript, pageNumber: Int): FfiPageSpread

    suspend fun getPageBounds(script: MushafScript, pageNumber: Int): FfiPageBounds?

    suspend fun getRewayahBasmalaText(rewayah: RewayahId, surah: Int? = null): String

    suspend fun getRewayahMeta(rewayah: RewayahId): FfiRewayahMeta

    suspend fun getAllRewayahMeta(): List<FfiRewayahMeta>

    fun getVerseHighlightPalette(): List<FfiVerseHighlightColorSpec>

    fun getAllahNameHighlightOptions(): List<FfiAllahNameHighlightOption>

    fun getTajweedRuleDefinitions(): List<FfiTajweedRuleMeta>

    suspend fun getVerseByVersePage(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        numbering: NumberingSystem = NumberingSystem.ARAB,
    ): FfiReadingPageProjection?

    suspend fun getVerseArabicText(rewayah: RewayahId, verseKey: VerseKey): String

    suspend fun getVerseTransliteration(verseKey: VerseKey): String

    /** The transliteration with its underline and bold tags. */
    suspend fun getVerseTransliterationMarkup(verseKey: VerseKey): String =
        getVerseTransliteration(verseKey)

    suspend fun prefetchMushafNeighbors(
        script: MushafScript,
        rewayah: RewayahId,
        currentPage: Int,
    ): Int

    /** Evicts Rust's bounded Mushaf LRU cache under Android `ComponentCallbacks2.onTrimMemory`. */
    fun onMemoryPressure(trimLevel: Int = 0)

    // ── Search & Instant Command Jumps ────────────────────────────────────────

    /** Surahs matching [query], best first, other spellings and half-typed names included. */
    suspend fun searchSurahs(query: String): List<SurahMeta> = emptyList()

    /** Ids of the reciters matching [query], best first. */
    suspend fun rankReciterIds(query: String): List<String> = emptyList()

    suspend fun parseSearchJump(
        rawQuery: String,
        script: MushafScript = MushafScript.MADANI_1421,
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

    /** Bundled and downloaded translations only: an edition without text on the device cannot be shown. */
    suspend fun getAvailableTranslations(): List<TranslationEdition>

    /** Bundled and downloaded tafaseer only: an edition without text on the device cannot be shown. */
    suspend fun getAvailableTafaseer(): List<TafseerEdition>
    suspend fun getVerseTranslation(verseKey: VerseKey, editionId: String): VerseTranslation
    suspend fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer
    suspend fun getWbwWords(verseKey: VerseKey, language: LanguageCode): List<WbwWord>
    suspend fun getWordStudy(verseKey: VerseKey): WordStudyBundle
    suspend fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup>

    /** 1. Rich multi-edition translations (with footnotes map) for [verseKey]. */
    suspend fun verseTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTranslation>

    /** 2. Rich multi-edition tafaseer (with AST `sections` & ayah range) for [verseKey]. */
    suspend fun verseTafseers(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTafseer>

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

    /** Dispatches single-word pronunciation playback through Rust `UnifiedAudioState`. */
    suspend fun audioPlayWord(
        verseKey: VerseKey,
        wordPosition: Int,
        urlOverride: String? = null,
    ): FfiUnifiedAudioTransition

    // ── User Collection (Bookmarks, Notes, Highlights, Reading Progress) ──────

    // New rows are saved with [rewayah], the one being read; null means the saved Mushaf rewayah.

    fun observeBookmarks(): Flow<List<Bookmark>>
    /**
     * [anchor] is `S:A`, or `S:A:W` for a verse unit that starts inside a Hafs verse; it defaults to
     * [verseKey]. Each anchor has its own bookmark and highlight. Returns whether it is bookmarked now.
     */
    suspend fun toggleBookmark(
        verseKey: VerseKey,
        pageNumber: Int?,
        label: String? = null,
        rewayah: RewayahId? = null,
        anchor: String? = null,
    ): Boolean

    fun observeNotes(): Flow<List<VerseNote>>
    suspend fun getNoteForVerse(verseKey: VerseKey): VerseNote?

    /** Every note that covers [verseKey], newest first. */
    suspend fun getNotesForVerse(verseKey: VerseKey): List<VerseNote> =
        listOfNotNull(getNoteForVerse(verseKey))
    suspend fun saveNote(
        verseKey: VerseKey,
        body: String,
        tags: List<String> = emptyList(),
        rewayah: RewayahId? = null,
    ): VerseNote

    /**
     * Adds a note that covers [verseKeys], next to any notes already there. Returns null when it
     * was not saved. [anchors] replaces the stored keys when verse units start inside a Hafs verse.
     */
    suspend fun addNote(
        verseKeys: List<VerseKey>,
        body: String,
        tags: List<String> = emptyList(),
        rewayah: RewayahId? = null,
        anchors: List<String>? = null,
    ): VerseNote? = null

    /** Changes a note's text only. Returns null when it was not saved. */
    suspend fun updateNote(noteId: String, body: String): VerseNote? = null
    suspend fun deleteNote(noteId: String)

    fun observeHighlights(): Flow<List<VerseHighlight>>

    /** Returns null when the highlight was not saved. */
    suspend fun setHighlight(
        verseKey: VerseKey,
        colorHex: String,
        wordFrom: Int? = null,
        wordTo: Int? = null,
        rewayah: RewayahId? = null,
        anchor: String? = null,
    ): VerseHighlight?
    suspend fun removeHighlight(highlightId: String)

    suspend fun getLastReadPage(): Int

    /**
     * [surahId] is the surah the reader opened; a page can start several. Null keeps the surah
     * already saved for this page, and forgets one saved for another page.
     */
    suspend fun setLastReadPage(pageNumber: Int, surahId: Int? = null)

    // ── Hisnul Muslim Adhkar ──────────────────────────────────────────────────

    suspend fun getAdhkarCategories(): List<AdhkarCategory>
    suspend fun getDhikrItems(categoryId: String): List<DhikrItem>

    // ── Localization & Preferences ────────────────────────────────────────────

    fun observePreferences(): StateFlow<UserPreferences>
    suspend fun updatePreferences(transform: (UserPreferences) -> UserPreferences)
    fun getPreferenceSync(key: String): String? = null
    suspend fun getPreference(key: String): String? = getPreferenceSync(key)
    suspend fun setPreference(key: String, value: String) {}

    /** Translation and transliteration switches of the current interface language. */
    fun observeReadingAids(): StateFlow<FfiReadingAidsSettings> = defaultReadingAids

    /** Changes the switches of the current interface language only. */
    suspend fun updateReadingAids(patch: FfiReadingAidsPatch) {}

    suspend fun getSupportedLanguages(): List<LanguageCode>
    fun localizedString(namespace: String, key: String, fallback: String): String
    fun formatNumber(value: Long): String

    // ── Reciters, Downloads, Timestamps & Audio Coordinator (Media3) ──────────

    suspend fun getReciters(): List<Reciter>
    suspend fun getReciter(reciterId: String): Reciter?
    suspend fun getDownloadedTracks(): List<AudioTrack>

    /**
     * Builds the track that plays [surahId] by [reciterId], in the recitation [streamForSurah] picks.
     * A blank [reciterId] means the default reciter. The track's url is blank when the reciter has no
     * recording of the surah.
     */
    suspend fun buildSurahTrack(
        surahId: Int,
        reciterId: String,
        rewayahId: String? = null,
    ): AudioTrack

    /**
     * Queries Rust `TimestampsDb` for the verse/word active at [positionMs] during
     * follow-along recitation (polled by `BayaanPlaybackController`).
     */
    suspend fun verseAtPositionMs(
        surahId: Int,
        reciterId: String,
        positionMs: Long,
    ): VerseTimestampHit?

    /** Path of the downloaded surah to play for this recitation, see [findDownloadedSurahFile]. */
    suspend fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
    ): String? = null

    /**
     * Runs a command through Rust's deterministic `AudioCoordinator` state machine
     * and returns the backward-compatible transition projection.
     */
    suspend fun applyAudioCommand(command: AudioCommand): AudioTransition

    // ── M4 Unified Rust Audio State Machine (`UnifiedAudioState`) ─────────────

    /** Read-only unified snapshot across all channels, ambient mixer, sleep timer, and mic state. */
    suspend fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition

    /** Dispatches a core [AudioCommand] atomically into Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition

    /** Loads a track queue onto [source] atomically in Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int = 0,
        autoPlay: Boolean = true,
    ): FfiUnifiedAudioTransition

    /** Starts a structured Hisnul Muslim Adhkar playback session atomically in Rust. */
    suspend fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int = 0,
        autoPlay: Boolean = true,
    ): FfiUnifiedAudioTransition

    /** Reports native track readiness & observed duration (ms) to Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: Long,
    ): FfiUnifiedAudioTransition

    /** Reports native buffering transitions (`Playing <-> Buffering`) to Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Boolean,
    ): FfiUnifiedAudioTransition

    /** Records an external OS pause (headphones unplugged, focus loss, call) without echo loop. */
    suspend fun audioUnifiedOnExternalPause(source: AudioSourceKind): FfiUnifiedAudioTransition

    /** Reports natural end-of-track completion to Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedOnTrackEnded(source: AudioSourceKind): FfiUnifiedAudioTransition

    /** Reports a native media load/playback error to Rust (`#503` handover + `PlaybackFailureNotice`). */
    suspend fun audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String,
    ): FfiUnifiedAudioTransition

    /** Syncs playback position (ms) into Rust (zero observer spam; evaluates Repeat Studio). */
    suspend fun audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: Long,
    ): FfiUnifiedAudioTransition

    /** Enters or exits exclusive Tilawa microphone capture atomically in Rust. */
    suspend fun setMicActive(active: Boolean): FfiUnifiedAudioTransition

    /** Marks the active Word Study pronunciation clip as finished in Rust. */
    suspend fun audioOnWordEnded(): FfiUnifiedAudioTransition

    /** Explicitly stops any active Word Study pronunciation clip in Rust. */
    suspend fun audioStopWord(): FfiUnifiedAudioTransition

    // ── Queue & Repeat Operations (Rust `UnifiedAudioState`) ──────────────────

    suspend fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot
    suspend fun audioQueueAdd(source: AudioSourceKind, tracks: List<AudioTrack>): FfiUnifiedAudioTransition
    suspend fun audioQueuePlayNext(source: AudioSourceKind, track: AudioTrack): FfiUnifiedAudioTransition
    suspend fun audioQueueJumpTo(
        source: AudioSourceKind,
        index: Int,
        autoPlay: Boolean = true,
    ): FfiUnifiedAudioTransition
    suspend fun audioQueueRemove(source: AudioSourceKind, index: Int): FfiUnifiedAudioTransition
    suspend fun audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: Int,
        toIndex: Int,
    ): FfiUnifiedAudioTransition
    suspend fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition
    suspend fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition
    suspend fun audioQueueShuffle(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    suspend fun audioQueueShuffleUpNext(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    suspend fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition
    suspend fun audioCycleRepeatMode(): FfiUnifiedAudioTransition
    suspend fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition

    // ── Ambient, Sleep Timer, Playback Speed, Car Mode & Rewayah Notices ──────

    suspend fun audioSetAmbient(
        soundId: FfiAmbientSoundId,
        volume: Float,
        enabled: Boolean,
    ): FfiUnifiedAudioTransition
    suspend fun audioStopAllAmbient(): FfiUnifiedAudioTransition
    suspend fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition
    suspend fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition
    fun audioSleepTimerPresets(): FfiSleepTimerPresets
    fun audioSelectedSleepTimerOption(): String?
    fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets
    suspend fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition
    suspend fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition
    suspend fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition?
    fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah
    suspend fun audioReportSavedRewayahFallback(fromRewayah: RewayahId): FfiUnifiedAudioTransition

    // ── Rust-Owned Repeat Studio Controller (incl. Deferred `fromAyah > 1`) ───

    suspend fun audioRepeatStudioStart(req: FfiRepeatStudioRequest): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioStop(): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long? = null,
        enforceSeekSettle: Boolean = true,
    ): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot
    suspend fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot

    // ── Mushaf Ayah-by-Ayah Player (`MushafPlaybackController`) ───────────────

    suspend fun mushafPlayerStart(req: FfiMushafPlaybackRequest): FfiUnifiedAudioTransition
    suspend fun mushafPlayerPause(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerResume(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerStop(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition
    suspend fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetRepeatCounts(
        verseRepeat: Int,
        rangeRepeat: Int,
    ): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition
    suspend fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition

    /**
     * Plays with the timings stored on the device, outdated ones included, and does not store them again
     * as current. `null` when there are none or the Mushaf player is not waiting for them.
     */
    suspend fun mushafPlayerProvideCachedTimestamps(rewayatId: String, surah: Int): FfiUnifiedAudioTransition?

    suspend fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition

    // ── TimingNumberingService & Offline Cross-Surah `timestamps_v5.db` ───────

    suspend fun configureTimestampsCacheDb(dbPath: String)
    fun buildTimestampsCdnUrl(rewayahId: String, surah: Int): String
    suspend fun parseCdnTimestampsJson(surah: Int, json: String): List<FfiAyahTiming>
    suspend fun timestampsCacheSurahJson(
        rewayatId: String,
        surah: Int,
        json: String,
        source: String = "r2",
    ): Int
    suspend fun timestampsForSurah(reciterId: String, surah: Int): List<FfiAyahTiming>
    suspend fun timestampsRawForSurah(rewayatId: String, surah: Int): List<FfiRawAyahTiming>
    fun timestampsIsSurahCachedLocally(rewayatId: String, surah: Int): Boolean
    fun timestampsIsSurahFreshLocally(rewayatId: String, surah: Int): Boolean
    fun timestampsLocalSurahStatus(rewayatId: String, surah: Int): FfiLocalTimestampsStatus
    suspend fun positionForVerse(reciterId: String, verseKey: VerseKey): FfiAyahTiming?
    suspend fun timingResolveSurahNumbering(
        rewayatId: String,
        surah: Int,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping
    suspend fun timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping?
    fun timingTrackPositionCached(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiTrackedPositionResult
    fun timingLookupAyahAtPosition(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiMappedAyahTiming?
    fun timingLookupWordAtPosition(
        segments: List<FfiWordTimingSegment>,
        positionMs: Long,
    ): FfiWordTimingSegment?
    fun timingIsInBasmalaIntro(
        surah: Int,
        timings: List<FfiRawAyahTiming>,
        positionMs: Long,
    ): Boolean
    suspend fun timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiRawAyahTiming?
    suspend fun timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiEntryAyahRange?
    fun timingDiscriminatingSampleSurahs(rewayah: RewayahId): List<Int>
    fun timingDiscriminatingSampleSurahsForRewayat(rewayatId: String, rewayah: RewayahId): List<Int>
    fun timingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?): List<Int>
    fun timingKnownSetClass(rewayatId: String, reciterRewayahName: String?): FfiTimingSetClass?
    suspend fun timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ): FfiTimingSetClass
    suspend fun timingRememberRewayah(rewayatId: String, rewayahName: String): String?
    fun timingGetRememberedRewayah(rewayatId: String): String?
    suspend fun timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: Int,
        timings: List<FfiAyahTiming>,
    ): FfiSurahTimingMapping

    /** Resolves bundled vs CDN audio ref for a Hisnul Muslim dhikr (`425` bundled MP3s). */
    suspend fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef?

    // ── Listening History & Loved Tracks (Rust WAL `UserDb`) ──────────────────

    suspend fun recordListeningHistory(
        entry: FfiListeningHistoryEntry,
        incrementPlays: Boolean = true,
    )
    suspend fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    )

    /**
     * Saves the place in an uploaded recitation on its existing history entry, without moving the
     * entry in the list. Writes nothing when the upload has no entry.
     */
    suspend fun updateUploadListeningPosition(
        uploadId: String,
        positionMs: Long,
        durationMs: Long,
    ) {}
    suspend fun listFavoriteSurahs(): List<FfiFavoriteSurah>
    suspend fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean
}

private val defaultReadingAids: StateFlow<FfiReadingAidsSettings> = MutableStateFlow(
    FfiReadingAidsSettings(
        showTranslation = true,
        showTransliteration = false,
        wbwShowTranslation = true,
        wbwShowTransliteration = false,
    ),
)
