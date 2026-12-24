package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiBasmalaMarker
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.FfiTajweedRuleMeta
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.MushafThemeMode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** The 3 production Mushaf reader modes. */
enum class MushafReadingMode(val id: String) {
    CLASSIC_PAGE("mushaf"),
    DUAL_SPREAD("spread"),
    VERSE_BY_VERSE("list"),
}

/** Page turn scroll axis for Classic Mushaf mode (`origin/develop` `MushafSettingsSheet`). */
enum class MushafScrollMode(val id: String) {
    HORIZONTAL("horizontal"),
    VERTICAL("vertical"),
}

/** Reader screen orientation preference. */
enum class MushafOrientationLock(val id: String) {
    AUTO("auto"),
    PORTRAIT("portrait"),
    LANDSCAPE("landscape"),
}

/** Transient Mushaf toast/snackbar notification backed by Rust i18n keys. */
@Immutable
data class MushafToastMessage(
    val i18nKey: String,
    val fallback: String,
    val params: Map<String, String> = emptyMap(),
    val subtitle: String? = null,
    val nonce: Long = System.nanoTime(),
)

/** Projected display entry for Verse-by-Verse Reading List mode (powered by Rust `getVerseByVersePage`). */
@Immutable
sealed interface VerseByVerseDisplayEntry {
    @Immutable
    data class SurahHeader(
        val banner: FfiSurahBannerDescriptor,
        val basmala: FfiBasmalaMarker?,
    ) : VerseByVerseDisplayEntry

    @Immutable
    data class VerseRow(
        val readingVerse: FfiReadingVerse,
        val verseKey: VerseKey,
        val translations: List<VerseTranslation>,
        val wbwWords: List<WbwWord>,
    ) : VerseByVerseDisplayEntry
}

@Immutable
data class MushafUiState(
    val currentPage: Int = 1,
    val renderer: MushafRenderer = MushafRenderer.DK_V2,
    val rewayah: RewayahId = RewayahId.HAFS,
    val pageDataMap: Map<Int, MushafPageRenderData> = emptyMap(),
    val selectedVerse: VerseKey? = null,
    val selectedVerseKeys: Set<VerseKey> = emptySet(),
    val selectedWordIds: Set<Long> = emptySet(),
    val selectedWordPosition: Int? = null,
    val wordStudyOnly: Boolean = false,
    val searchHighlightedVerse: VerseKey? = null,
    val searchHighlightedWordPosition: Int? = null,
    /** Every Hafs verse in the reciter's current verse; it can span several. */
    val activePlayingVerses: Set<VerseKey> = emptySet(),
    val highlightsByVerse: Map<VerseKey, VerseHighlight> = emptyMap(),
    val bookmarkedVerses: Set<VerseKey> = emptySet(),
    val bookmarks: List<Bookmark> = emptyList(),
    val notedVerses: Set<VerseKey> = emptySet(),
    val isLoading: Boolean = false,
    // Reader modes & visual settings (hydrated from Rust ReadingThemeCatalog & UserDb)
    val readingMode: MushafReadingMode = MushafReadingMode.CLASSIC_PAGE,
    val scrollMode: MushafScrollMode = MushafScrollMode.HORIZONTAL,
    val pageDesign: MushafPageDesign = MushafPageDesign.BOOK,
    val themeCatalog: ReadingThemeCatalog = ReadingThemeCatalog.Empty,
    val appearanceMode: AppearanceMode = AppearanceMode.SYSTEM,
    val activeReadingThemeId: String = ReadingThemeSpec.DEFAULT_LIGHT_ID,
    val tajweedEnabled: Boolean = true,
    val showRewayahDiffs: Boolean = true,
    val showThemes: Boolean = false,
    val allahNameHighlightColorKey: String? = null,
    val allahNameHighlightOptions: List<FfiAllahNameHighlightOption> = emptyList(),
    val rewayahMetaList: List<FfiRewayahMeta> = emptyList(),
    val tajweedRuleDefinitions: List<FfiTajweedRuleMeta> = emptyList(),
    val wbwInlineEnabled: Boolean = false,
    val wbwShowTranslation: Boolean = true,
    val wbwShowTransliteration: Boolean = true,
    val showTranslationsInVerseMode: Boolean = true,
    val fontScale: Float = 1.0f,
    val translationFontScale: Float = 1.0f,
    val arabicTextWeight: MushafTextWeight = MushafTextWeight.NORMAL,
    val keepScreenOn: Boolean = true,
    val orientationLock: MushafOrientationLock = MushafOrientationLock.AUTO,
    val isChromeVisible: Boolean = true,
    val language: LanguageCode = LanguageCode.EN,
    // Multi-translation & catalog state
    val selectedTranslationIds: List<String> = listOf("en.sahih"),
    val availableTranslations: List<TranslationEdition> = emptyList(),
    val availableTafaseer: List<TafseerEdition> = emptyList(),
    // Audio strip & A-B repeat state (projected from Rust's Mushaf player session)
    val availableReciters: List<Reciter> = emptyList(),
    val mushafReciters: List<MushafReciterOption> = emptyList(),
    val mushafRewayatId: String? = null,
    val isAudioActive: Boolean = false,
    val isAudioPlaying: Boolean = false,
    val isAudioLoading: Boolean = false,
    val playingSurah: Int? = null,
    val playingVerseLabel: String? = null,
    val isVerseTrackingUnavailable: Boolean = false,
    val hasVerseTimings: Boolean = false,
    val canStepVerses: Boolean = false,
    val playbackRate: Float = 1.0f,
    val repeatRangeStart: VerseKey? = null,
    val repeatRangeEnd: VerseKey? = null,
    val verseRepeatCount: Int = 1,
    val rangeRepeatCount: Int = 1,
    /** Counts last chosen in the options sheet; a verse's one-off Repeat does not change them. */
    val savedVerseRepeatCount: Int = 1,
    val savedRangeRepeatCount: Int = 1,
    val autoPageTurnEnabled: Boolean = true,
    // Verse-by-Verse Reading List entries (powered by Rust getVerseByVersePage)
    val verseByVerseEntries: List<VerseByVerseDisplayEntry> = emptyList(),
    val isVerseByVerseLoading: Boolean = false,
    // Transient toast (e.g. reader:verseUnits.preparing, rewayahFallbackNotice)
    val toast: MushafToastMessage? = null,
    /** Verse whose playback waits for a recording to be chosen in the playback options. */
    val pendingPlaybackStart: VerseKey? = null,
) {
    /** Strictly 604 pages across ALL 4 canonical renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`). */
    val totalPages: Int get() = TOTAL_MUSHAF_PAGES

    /** Effective renderer after Hafs-only `dk_indopak` & non-Hafs `qcf_v2` gating. */
    val effectiveRenderer: MushafRenderer get() = renderer.effectiveFor(rewayah)

    /** Effective [MushafScript] backing layout & decorations. */
    val script: MushafScript get() = effectiveRenderer.toMushafScript()

    /** Active Rust-hydrated [ReadingThemeSpec]. */
    val themeSpec: ReadingThemeSpec
        get() = themeCatalog.byId(activeReadingThemeId)
            ?: if (isDarkReadingThemeId(activeReadingThemeId)) {
                themeCatalog.defaultDark
            } else {
                themeCatalog.defaultLight
            }

    /** Resolved Compose [Color] for Allah/Rabb divine-name highlighting, or null when off. */
    val allahNameColor: Color?
        get() {
            val key = allahNameHighlightColorKey ?: return null
            val opt = allahNameHighlightOptions.firstOrNull { it.key.equals(key, ignoreCase = true) }
            if (opt != null) {
                return Color(if (themeSpec.isDark) opt.darkArgb.toInt() else opt.lightArgb.toInt())
            }
            return com.bayaan.nativeapp.ui.theme.BayaanSemantic.AllahHighlight
                .fromId(key)
                .color(themeSpec.isDark)
        }

    val allahNameHighlightEnabled: Boolean get() = allahNameHighlightColorKey != null

    /** First verse of [activePlayingVerses], used to turn pages and to restart. */
    val activePlayingVerse: VerseKey? get() = activePlayingVerses.firstOrNull()

    val hasActiveAbRepeat: Boolean
        get() = isAudioActive && (verseRepeatCount != 1 || rangeRepeatCount != 1)
}

/**
 * Authoritative ViewModel for the 3-mode Android Mushaf Reader (Classic Page Horizontal/Vertical,
 * Dual-Page Tablet Spread, and Verse-by-Verse Reading List).
 *
 * Architecture:
 * - Strictly 604 pages across all 4 renderers (`dk_v1`, `dk_v2`, `dk_indopak` Hafs-only, `qcf_v2`).
 * - Off-main Rust page shaping (`shapeMushafPageForRenderer`), decorations (`getPageDecorations`),
 *   Rewayah diffs (`getPageRewayahDiffs`), Allah/Rabb spans (`getPageAllahNameSpansColored` /
 *   `getPageAllahNameWordKeys`), and theme zebra (`getPageThemeZebraEntries`) with cooperative
 *   per-page cancellation (`FfiCancellationToken`).
 * - Sliding window eviction: max 3 pages in single-page mode, max 6 pages (3 spreads) in dual spread.
 * - Exact Android `origin/develop` gestures: single tap -> `toggleImmersive()`; 400ms long-press ->
 *   Rust `selectVerseUnitsInRange` single-unit selection (Fatiha unnumbered Basmala no-op;
 *   `reader:verseUnits.preparing` toast while page/units load).
 * - ZERO Auto-Scroll WPM, ZERO Sajdah markers, ZERO Bookmark Folders, ZERO Recitation UI on Android.
 */
class MushafViewModel(
    initialPage: Int,
    initialHighlightedVerse: VerseKey?,
    private val repository: BayaanRepository,
    private val playerBridge: PlayerBridge,
    initialSystemDark: Boolean = false,
    initialAppearanceMode: AppearanceMode? = null,
) : ViewModel() {

    private val initialPrefs = repository.observePreferences().value
    private val initialSettings = repository.observeAppSettings().value
    private val persistedAppearanceMode: AppearanceMode = initialAppearanceMode
        ?: parseAppearanceModePref(repository.getPreferenceSync(RustSettingsBridge.KEY_APPEARANCE_MODE))
        ?: if (initialPrefs.mushafTheme == MushafThemeMode.DARK) AppearanceMode.DARK else AppearanceMode.SYSTEM

    private val initialPlayback = readSavedMushafPlayback(repository)
    private var savedRewayatId: String? = initialPlayback.rewayatId
    private var savedPlaybackRate: Float = initialPlayback.rate
    private var playbackStartJob: Job? = null

    /** The recording was changed while paused: the next Play starts the new one instead of resuming. */
    private var restartOnResume = false

    /** A Mushaf start or surah change is waiting for verse timings. */
    private var awaitingTimings = false
    private var lastPlayerError: String? = null

    @Volatile
    private var currentSystemIsDark: Boolean = initialSystemDark

    private val initialWantDark: Boolean = when (persistedAppearanceMode) {
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
        AppearanceMode.SYSTEM -> initialSystemDark || initialPrefs.mushafTheme == MushafThemeMode.DARK
    }

    private val _uiState = MutableStateFlow(
        MushafUiState(
            currentPage = initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES),
            renderer = MushafRenderer.fromScript(initialPrefs.mushafScript),
            rewayah = initialPrefs.rewayah,
            searchHighlightedVerse = initialHighlightedVerse,
            readingMode = parseReadingModePref(repository.getPreferenceSync(KEY_READING_MODE)),
            scrollMode = parseScrollModePref(repository.getPreferenceSync(KEY_SCROLL_MODE)),
            pageDesign = MushafPageDesign.fromId(repository.getPreferenceSync(KEY_PAGE_DESIGN)),
            appearanceMode = persistedAppearanceMode,
            activeReadingThemeId = if (initialWantDark) {
                initialSettings?.darkReadingThemeId?.takeIf { it.isNotBlank() }
                    ?: ReadingThemeSpec.DEFAULT_DARK_ID
            } else {
                initialSettings?.readingThemeId?.takeIf { it.isNotBlank() }
                    ?: ReadingThemeSpec.DEFAULT_LIGHT_ID
            },
            tajweedEnabled = initialSettings?.tajweedEnabled ?: true,
            showRewayahDiffs = initialSettings?.rewayahHighlightsEnabled ?: true,
            showThemes = repository.getPreferenceSync(KEY_SHOW_THEMES)?.toBooleanStrictOrNull() ?: false,
            allahNameHighlightColorKey = initialPrefs.allahNameHighlightColorKey
                ?: initialSettings?.allahNameHighlightColor?.toKeyString(),
            wbwInlineEnabled = repository.getPreferenceSync(KEY_WBW_INLINE)?.toBooleanStrictOrNull() ?: false,
            wbwShowTranslation = repository.getPreferenceSync(KEY_WBW_SHOW_TRANSLATION)?.toBooleanStrictOrNull() ?: true,
            wbwShowTransliteration = repository.getPreferenceSync(KEY_WBW_SHOW_TRANSLITERATION)?.toBooleanStrictOrNull() ?: true,
            showTranslationsInVerseMode = repository.getPreferenceSync(KEY_SHOW_TRANSLATIONS_LIST)?.toBooleanStrictOrNull() ?: true,
            arabicTextWeight = parseTextWeightPref(repository.getPreferenceSync(KEY_TEXT_WEIGHT)),
            keepScreenOn = initialSettings?.keepScreenAwake ?: true,
            orientationLock = parseOrientationLockPref(repository.getPreferenceSync(KEY_ORIENTATION_LOCK)),
            fontScale = initialSettings?.arabicFontScale ?: 1.0f,
            translationFontScale = initialSettings?.translationFontScale ?: 1.0f,
            selectedTranslationIds = initialSettings?.activeTranslationIds?.takeIf { it.isNotEmpty() }
                ?: listOf(initialPrefs.translationEditionId),
            mushafRewayatId = initialPlayback.rewayatId,
            playbackRate = initialPlayback.rate,
            savedVerseRepeatCount = initialPlayback.verseRepeatCount,
            savedRangeRepeatCount = initialPlayback.rangeRepeatCount,
            autoPageTurnEnabled = initialPrefs.followAlongEnabled,
            language = initialPrefs.language,
        ),
    )
    val uiState: StateFlow<MushafUiState> = _uiState.asStateFlow()

    private var viewportWidthDp: Float = 360f
    private var viewportHeightDp: Float = 620f
    private var layoutGeneration: Long = 0L
    private var lastAutoTurnVerse: VerseKey? = null
    private var lastObservedTrackRewayahKey: String? = null
    private var lastObservedLightThemeId: String? = initialSettings?.readingThemeId
    private var lastObservedDarkThemeId: String? = initialSettings?.darkReadingThemeId
    private var lastFallbackNoticeKey: Pair<MushafRenderer, RewayahId>? = null
    private var searchFlashJob: Job? = null
    private var verseByVerseJob: Job? = null
    private val activePageJobs = mutableMapOf<Int, Job>()

    init {
        hydrateRustCatalogs()
        observeSharedState()
        observePlaybackNotices()
        checkStartupRendererResolution()
        loadWindowAround(initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES), forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES))
        }
        if (initialHighlightedVerse != null) {
            scheduleSearchFlashClear()
        }
    }

    private fun effectiveDarkFor(mode: AppearanceMode, systemDark: Boolean): Boolean = when (mode) {
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
        AppearanceMode.SYSTEM -> systemDark
    }

    private fun checkStartupRendererResolution() {
        val state = _uiState.value
        viewModelScope.launch {
            val resolution = try {
                repository.resolveMushafRenderer(state.renderer, state.rewayah)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Throwable) {
                null
            } ?: return@launch
            val resolvedRenderer = resolution.effectiveRenderer.toAppModel()
            val fallbackReason = resolution.fallbackReason?.takeIf { it.isNotBlank() }
            if (resolution.hafsOnlyGated || fallbackReason != null) {
                val noticeKey = state.renderer to state.rewayah
                if (lastFallbackNoticeKey != noticeKey) {
                    lastFallbackNoticeKey = noticeKey
                    emitToast(
                        mapRendererFallbackToast(
                            fallbackReason = fallbackReason,
                            hafsOnlyGated = resolution.hafsOnlyGated,
                            rewayah = state.rewayah,
                        ),
                    )
                }
                if (resolvedRenderer != _uiState.value.renderer) {
                    _uiState.update { it.copy(renderer = resolvedRenderer, pageDataMap = emptyMap()) }
                    loadWindowAround(_uiState.value.currentPage, forceReload = true)
                }
            }
        }
    }

    private fun hydrateRustCatalogs() {
        viewModelScope.launch {
            val catalog = repository.getReadingThemeCatalog()
            val allahOptions = repository.getAllahNameHighlightOptions()
            val rewayahMeta = repository.getAllRewayahMeta()
            val tajweedRules = repository.getTajweedRuleDefinitions()
            val translations = repository.getAvailableTranslations()
            val tafaseer = repository.getAvailableTafaseer()
            val reciters = repository.getReciters()

            _uiState.update { state ->
                val settings = repository.observeAppSettings().value
                val wantDark = effectiveDarkFor(state.appearanceMode, currentSystemIsDark) ||
                    isDarkReadingThemeId(state.activeReadingThemeId)
                val resolvedThemeId = catalog.byId(state.activeReadingThemeId)?.id
                    ?: catalog.resolve(
                        readingThemeId = settings.readingThemeId,
                        darkReadingThemeId = settings.darkReadingThemeId,
                        wantDark = wantDark,
                    ).id
                state.copy(
                    themeCatalog = catalog,
                    activeReadingThemeId = resolvedThemeId,
                    allahNameHighlightOptions = allahOptions,
                    rewayahMetaList = rewayahMeta,
                    tajweedRuleDefinitions = tajweedRules,
                    availableTranslations = translations,
                    availableTafaseer = tafaseer,
                    availableReciters = reciters,
                    mushafReciters = mushafReciterOptions(reciters),
                    mushafRewayatId = selectedRewayatId(reciters),
                )
            }
        }
    }

    private fun observeSharedState() {
        viewModelScope.launch {
            val bookmarksFlow = repository.observeBookmarks()
                .distinctUntilChanged()
                .map { list -> BookmarkProjection(list, list.mapTo(HashSet(list.size)) { it.verseKey }) }
            val highlightsFlow = repository.observeHighlights()
                .distinctUntilChanged()
                .map { list -> list.associateBy { it.verseKey } }
            val notesFlow = repository.observeNotes()
                .distinctUntilChanged()
                .map { list -> list.mapTo(HashSet(list.size)) { it.verseKey } }
            val audioSliceFlow = playerBridge.uiState
                .map(::toAudioSlice)
                .distinctUntilChanged()

            combine(
                repository.observePreferences(),
                repository.observeAppSettings(),
                bookmarksFlow,
                highlightsFlow,
                notesFlow,
                audioSliceFlow,
            ) { values ->
                ObservedSharedState(
                    prefs = values[0] as UserPreferences,
                    settings = values[1] as FfiAppSettingsSnapshot?,
                    bookmarks = values[2] as BookmarkProjection,
                    highlightsByVerse = @Suppress("UNCHECKED_CAST") (values[3] as Map<VerseKey, VerseHighlight>),
                    notedVerses = @Suppress("UNCHECKED_CAST") (values[4] as Set<VerseKey>),
                    audio = values[5] as MushafAudioSlice,
                )
            }.collect { observed ->
                val previous = _uiState.value
                val prefs = observed.prefs
                val settings = observed.settings
                val audio = observed.audio

                val nextRenderer = MushafRenderer.fromScript(prefs.mushafScript)
                val nextRewayah = prefs.rewayah
                val nextTajweed = settings?.tajweedEnabled ?: previous.tajweedEnabled
                val nextRewayahDiffs = settings?.rewayahHighlightsEnabled ?: previous.showRewayahDiffs
                // When canonical FfiAppSettingsSnapshot is present, treat it as authoritative even when
                // allahNameHighlightColor == null (OFF) so stale prefs never re-enable it.
                val nextAllahKey = if (settings != null) {
                    settings.allahNameHighlightColor?.toKeyString()
                } else {
                    prefs.allahNameHighlightColorKey
                }

                // Sync external Settings tab changes (theme, keepScreenOn, scales, translations)
                var nextThemeId = previous.activeReadingThemeId
                if (settings != null) {
                    if (settings.darkReadingThemeId != lastObservedDarkThemeId) {
                        lastObservedDarkThemeId = settings.darkReadingThemeId
                        if (previous.themeSpec.isDark) {
                            nextThemeId = settings.darkReadingThemeId
                        }
                    }
                    if (settings.readingThemeId != lastObservedLightThemeId) {
                        lastObservedLightThemeId = settings.readingThemeId
                        if (!previous.themeSpec.isDark) {
                            nextThemeId = settings.readingThemeId
                        }
                    }
                }
                val nextKeepScreenOn = settings?.keepScreenAwake ?: previous.keepScreenOn
                val nextFontScale = settings?.arabicFontScale ?: previous.fontScale
                val nextTranslationFontScale = settings?.translationFontScale ?: previous.translationFontScale
                val nextTranslationIds = settings?.activeTranslationIds?.takeIf { it.isNotEmpty() }
                    ?: previous.selectedTranslationIds

                val translationsChanged = previous.selectedTranslationIds != nextTranslationIds
                val themeChanged = previous.activeReadingThemeId != nextThemeId
                val layoutChanged = previous.renderer != nextRenderer ||
                    previous.rewayah != nextRewayah ||
                    previous.tajweedEnabled != nextTajweed ||
                    previous.showRewayahDiffs != nextRewayahDiffs ||
                    previous.allahNameHighlightColorKey != nextAllahKey ||
                    previous.language != prefs.language ||
                    themeChanged

                val clampedPage = previous.currentPage.coerceIn(1, TOTAL_MUSHAF_PAGES)
                val activeVerse = audio.activeVerses.firstOrNull()
                val isPlaying = audio.isPlaying
                val isActive = audio.isActive

                _uiState.update { state ->
                    state.copy(
                        currentPage = clampedPage,
                        renderer = nextRenderer,
                        rewayah = nextRewayah,
                        activeReadingThemeId = nextThemeId,
                        tajweedEnabled = nextTajweed,
                        showRewayahDiffs = nextRewayahDiffs,
                        allahNameHighlightColorKey = nextAllahKey,
                        keepScreenOn = nextKeepScreenOn,
                        fontScale = nextFontScale,
                        translationFontScale = nextTranslationFontScale,
                        selectedTranslationIds = nextTranslationIds,
                        language = prefs.language,
                        mushafRewayatId = selectedRewayatId(state.availableReciters),
                        bookmarkedVerses = observed.bookmarks.verseKeys,
                        bookmarks = observed.bookmarks.items,
                        highlightsByVerse = observed.highlightsByVerse,
                        notedVerses = observed.notedVerses,
                        activePlayingVerses = audio.activeVerses,
                        isAudioPlaying = isPlaying,
                        isAudioActive = isActive,
                        isAudioLoading = audio.isLoading,
                        playingSurah = audio.surah,
                        playingVerseLabel = audio.verseLabel,
                        isVerseTrackingUnavailable = audio.isTrackingUnavailable,
                        hasVerseTimings = audio.hasTimings,
                        canStepVerses = audio.canStepVerses,
                        playbackRate = audio.rate ?: savedPlaybackRate,
                        repeatRangeStart = audio.rangeStart,
                        repeatRangeEnd = audio.rangeEnd,
                        verseRepeatCount = audio.verseRepeatCount,
                        rangeRepeatCount = audio.rangeRepeatCount,
                        pageDataMap = if (layoutChanged) emptyMap() else state.pageDataMap,
                    )
                }

                if (layoutChanged) {
                    loadWindowAround(clampedPage, forceReload = true)
                }
                if ((layoutChanged || translationsChanged) &&
                    _uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE
                ) {
                    refreshVerseByVerseEntries(clampedPage)
                }

                if (!isActive) lastAutoTurnVerse = null

                // Follow-along auto-page-turn when playback crosses onto a new page
                if (
                    isPlaying &&
                    _uiState.value.autoPageTurnEnabled &&
                    activeVerse != null &&
                    activeVerse != lastAutoTurnVerse
                ) {
                    lastAutoTurnVerse = activeVerse
                    val versePage = repository.getPageForVerse(activeVerse, _uiState.value.script)
                        .coerceIn(1, TOTAL_MUSHAF_PAGES)
                    if (versePage != _uiState.value.currentPage) {
                        onPageSettled(versePage)
                    }
                }

                // Exact develop-ref `usePlayingRewayahObserver` (`A-MS-06`):
                // Suppresses first restored observation; announces subsequent playing-track rewayah
                // transitions with `content:toasts.nowReading` / `content:toasts.showingInHafs`.
                observePlayingTrackRewayahTransition(audio, prefs.language)
            }
        }
    }

    /**
     * Says why playback stopped or lost its verse tracking: the player's own notice is only shown in
     * the full player, which the reader covers. Notices from before the reader opened are not repeated.
     */
    private fun observePlaybackNotices() {
        val initial = playerBridge.uiState.value
        var lastFailure = initial.playbackFailureNotice
        var lastNotice = initial.activeNotice
        var hadSession = initial.mushafState?.active == true
        lastPlayerError = initial.errorMessage
        viewModelScope.launch {
            playerBridge.uiState.collect { ps ->
                val session = ps.mushafState?.takeIf { it.active }
                val failure = ps.playbackFailureNotice
                val error = ps.errorMessage
                val notice = ps.activeNotice
                val isMushafStopped = session == null && (hadSession || awaitingTimings)
                // The player emits one notice per burst of failures; a retry inside the burst counts too.
                val isLoadLost = session == null && hadSession && awaitingTimings
                val isNewFailure = failure != null && (failure != lastFailure || isLoadLost)
                val isNewError = error != null && error != lastPlayerError
                if (isNewFailure) {
                    when {
                        isMushafStopped && awaitingTimings -> emitToast(
                            i18nKey = "reader:playback.timestampsLoadFailed",
                            fallback = "Couldn't load the verse timings. Check your internet connection and try again.",
                        )
                        isMushafStopped -> emitToast(
                            i18nKey = "reader:playback.audioLoadFailed",
                            fallback = "Couldn't play the audio for this surah. Check your internet connection and try again.",
                        )
                        else -> emitToast(
                            i18nKey = "player:playback.failedTitle",
                            fallback = "Couldn't play this recitation",
                        )
                    }
                } else if (isNewError) {
                    // Without a failure notice, Rust refused to repeat verses it cannot track.
                    if (isMushafStopped) {
                        emitToast(
                            i18nKey = "reader:playback.verseTimingUnavailable",
                            fallback = "Verse-by-verse playback isn't available for this reciter on this surah. " +
                                "Try a different reciter.",
                        )
                    } else {
                        emitToast(
                            i18nKey = "player:playback.failedTitle",
                            fallback = "Couldn't play this recitation",
                        )
                    }
                } else if (
                    notice != null && notice != lastNotice &&
                    notice.kind == FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH &&
                    session?.ignoredStartVerseKey != null
                ) {
                    val surah = RustQuranMetadata.surahById(session.currentSurah.toInt())
                    val surahName = if (_uiState.value.language.isRtl) surah?.nameArabic else surah?.name
                    emitToast(
                        i18nKey = "reader:playback.fromBeginning",
                        fallback = "This surah plays from the beginning without verse tracking for this reciter.",
                        params = mapOf("surah" to surahName.orEmpty()),
                    )
                }
                lastFailure = failure
                lastNotice = notice
                lastPlayerError = error
                hadSession = session != null
                awaitingTimings = when {
                    session != null -> !session.hasTimestamps
                    isLoadLost || isNewFailure || isNewError -> false
                    // A start already asked for has not reached the player yet.
                    else -> awaitingTimings
                }
            }
        }
    }

    private fun selectedRewayatId(reciters: List<Reciter>): String? =
        chosenMushafRecording(reciters, savedRewayatId)?.id

    /**
     * Projects Rust's Mushaf session. It stays active while paused behind the main player, adhkar or
     * a word clip; audio of those other owners never shows up as Mushaf playback. Only the `track*`
     * fields describe whatever track the player holds.
     */
    private fun toAudioSlice(ps: PlayerUiState): MushafAudioSlice {
        val session = ps.mushafState?.takeIf { it.active }
        val ownsPlayer = ps.activeChannel == FfiAudioChannel.MUSHAF
        val isRunning = session != null && !session.paused && ownsPlayer
        val isTrackingUnavailable = session?.numberingMode == FfiTimingNumberingMode.DISABLED
        // Stepping takes the player over, so it waits while another source is sounding or the mic is open.
        val isPlayerFree = ownsPlayer || !(ps.isActivelyPlaying || ps.isLoadingTrack || ps.micActive)
        // `currentAyah` counts the reciter's own verses; the reader highlights by Hafs key.
        val verseKeys = session?.takeUnless { it.inBasmalaIntro }?.currentVerseKeys.orEmpty()
        return MushafAudioSlice(
            activeVerses = verseKeys.mapNotNullTo(LinkedHashSet()) { VerseKey.parse(it) },
            verseLabel = session?.takeUnless { it.inBasmalaIntro }?.currentVerseLabel,
            surah = session?.currentSurah?.toInt()?.takeIf { it > 0 },
            isActive = session != null,
            isPlaying = isRunning && ps.isActivelyPlaying,
            isLoading = isRunning && ps.isLoadingTrack,
            isTrackingUnavailable = isTrackingUnavailable,
            hasTimings = session?.hasTimestamps == true,
            canStepVerses = session?.hasTimestamps == true && !isTrackingUnavailable && isPlayerFree,
            rate = session?.rate,
            rangeStart = verseKeyOrNull(session?.rangeStartSurah, session?.rangeStartAyah),
            rangeEnd = verseKeyOrNull(session?.rangeEndSurah, session?.rangeEndAyah),
            verseRepeatCount = session?.verseRepeatCount?.toInt() ?: 1,
            rangeRepeatCount = session?.rangeRepeatCount?.toInt() ?: 1,
            isIdle = ps.status == PlaybackStatus.IDLE,
            trackId = ps.currentTrack?.id,
            trackReciterId = ps.currentTrack?.reciterId,
            trackRewayahId = ps.currentTrack?.rewayahId,
        )
    }

    private fun verseKeyOrNull(surah: UShort?, ayah: UShort?): VerseKey? =
        if (surah != null && ayah != null) VerseKey(surah.toInt(), ayah.toInt()) else null

    private suspend fun observePlayingTrackRewayahTransition(
        audio: MushafAudioSlice,
        language: LanguageCode,
    ) {
        if (audio.trackId == null || audio.isIdle) {
            lastObservedTrackRewayahKey = null
            return
        }
        val rawRewayah = audio.trackRewayahId?.trim()?.takeIf { it.isNotEmpty() }
        val resolvedPair: Pair<RewayahId, Boolean> = if (rawRewayah == null) {
            RewayahId.HAFS to false
        } else {
            resolveTrackRewayah(
                reciterId = audio.trackReciterId,
                rawRewayah = rawRewayah,
            )
        }
        val (resolvedRewayah, isFallback) = resolvedPair
        val key = "${resolvedRewayah.canonicalSlug}|${if (isFallback) "fb" else "ok"}"
        if (lastObservedTrackRewayahKey == null) {
            lastObservedTrackRewayahKey = key
            return
        }
        if (lastObservedTrackRewayahKey == key) return
        lastObservedTrackRewayahKey = key

        if (isFallback) {
            emitToast(
                i18nKey = "content:toasts.showingInHafs",
                fallback = "Showing in Hafs",
            )
        } else {
            val shortLabel = if (language.isRtl) resolvedRewayah.arabicName else resolvedRewayah.shortLabel
            emitToast(
                i18nKey = "content:toasts.nowReading",
                fallback = "Now reading",
                subtitle = shortLabel,
            )
        }
    }

    /**
     * Resolves a playing track's `(reciterId, rewayahId)` to `(RewayahId, isFallback)` matching
     * `develop-ref/hooks/useCurrentTrackRewayah.ts:40-54`:
     * 1. First look up `(reciterId, streamUuid)` in the reciter catalog (availableReciters or
     *    `repository.getReciter(reciterId)`) and trust Rust's `ReciterRewayah.rewayahId`
     *    (`CatalogRewayahStream.mushaf_rewayah`).
     * 2. Only when no catalog stream matches, fall back to canonical slug/alias matching.
     */
    private suspend fun resolveTrackRewayah(
        reciterId: String?,
        rawRewayah: String,
    ): Pair<RewayahId, Boolean> {
        val cachedReciters = _uiState.value.availableReciters
        val reciter = if (!reciterId.isNullOrBlank()) {
            cachedReciters.firstOrNull { it.id == reciterId }
                ?: try {
                    repository.getReciter(reciterId)
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Throwable) {
                    null
                }
        } else {
            null
        }
        val catalogStream = reciter?.rewayat?.firstOrNull { it.id == rawRewayah }
            ?: cachedReciters.asSequence()
                .flatMap { it.rewayat.asSequence() }
                .firstOrNull { it.id == rawRewayah }
        if (catalogStream != null) {
            return catalogStream.rewayahId?.let { it to false } ?: (RewayahId.HAFS to true)
        }
        val matched = matchSupportedRewayahSlug(rawRewayah)
        return if (matched != null) {
            matched to false
        } else {
            RewayahId.HAFS to true
        }
    }

    // ── Viewport Measurement (Drives Exact Rust HarfBuzz Shaping Width) ───────

    fun onViewportMeasured(widthDp: Float, heightDp: Float) {
        val safeW = widthDp.coerceAtLeast(120f)
        val safeH = heightDp.coerceAtLeast(200f)
        val changed = kotlin.math.abs(safeW - viewportWidthDp) >= 2f ||
            kotlin.math.abs(safeH - viewportHeightDp) >= 2f
        if (!changed) return
        viewportWidthDp = safeW
        viewportHeightDp = safeH
        if (!_uiState.value.renderer.usesQcfGlyphs(_uiState.value.rewayah)) {
            loadWindowAround(_uiState.value.currentPage, forceReload = true)
        }
    }

    // ── Navigation & Jumping (Strictly 604 Pages) ─────────────────────────────

    fun onPageSettled(pageNumber: Int) {
        val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        val prevPage = _uiState.value.currentPage
        _uiState.update { it.copy(currentPage = clamped) }
        loadWindowAround(clamped, forceReload = false)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(clamped)
        }
        if (prevPage != clamped) {
            viewModelScope.launch {
                repository.setLastReadPage(clamped)
            }
        }
    }

    fun jumpToPage(pageNumber: Int, highlightVerse: VerseKey? = null, highlightWordPosition: Int? = null) {
        val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        _uiState.update {
            it.copy(
                currentPage = clamped,
                searchHighlightedVerse = highlightVerse,
                searchHighlightedWordPosition = highlightWordPosition,
            )
        }
        if (highlightVerse != null) {
            scheduleSearchFlashClear()
        }
        loadWindowAround(clamped, forceReload = false)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(clamped)
        }
        viewModelScope.launch {
            repository.setLastReadPage(clamped)
        }
    }

    fun jumpToSurah(surahId: Int) {
        viewModelScope.launch {
            val page = repository.getPageForVerse(VerseKey(surahId, 1), _uiState.value.script)
            jumpToPage(page, highlightVerse = VerseKey(surahId, 1))
        }
    }

    fun jumpToVerse(verseKey: VerseKey, highlightWordPosition: Int? = null) {
        viewModelScope.launch {
            val page = repository.getPageForVerse(verseKey, _uiState.value.script)
            jumpToPage(page, highlightVerse = verseKey, highlightWordPosition = highlightWordPosition)
        }
    }

    fun jumpToJuz(juzNumber: Int) {
        viewModelScope.launch {
            val page = repository.getPageForJuz(juzNumber.coerceIn(1, 30), _uiState.value.script)
            jumpToPage(page)
        }
    }

    /**
     * Persists a Mushaf search query under the `"mushaf"` history scope on [viewModelScope] so
     * synchronous dismissal of `MushafSearchView` on jump never cancels the IO write.
     */
    fun recordSearchHistory(rawQuery: String) {
        val trimmed = rawQuery.trim()
        if (trimmed.isEmpty()) return
        viewModelScope.launch {
            try {
                repository.pushSearchHistory(
                    scope = MUSHAF_SEARCH_HISTORY_SCOPE,
                    query = trimmed,
                )
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                // Best-effort search history persistence
            }
        }
    }

    // ── Exact Android Gestures: Single Tap (Immersive) + 400ms Long-Press ────

    fun toggleChrome() {
        _uiState.update { it.copy(isChromeVisible = !it.isChromeVisible) }
    }

    fun setChromeVisible(visible: Boolean) {
        _uiState.update { it.copy(isChromeVisible = visible) }
    }

    /** Called when user long-presses a Mushaf page while its shaping/QCF layout isn't ready yet. */
    fun onLongPressNotReady() {
        emitToast(
            i18nKey = "reader:verseUnits.preparing",
            fallback = "Preparing verses, please try again",
        )
    }

    /**
     * Exact Android 400ms long-press handler for Digital Khatt pages (`dk_v1`, `dk_v2`,
     * `dk_indopak`, non-Hafs `qcf_v2`). Delegates verse-unit resolution to Rust
     * `selectVerseUnitsInRange` (single-unit selection -> opens `VerseActionsSheet` Actions Hub;
     * Fatiha unnumbered Basmala -> silent no-op; unready units -> `reader:verseUnits.preparing` toast).
     */
    fun onLongPressDk(pageNumber: Int, hit: DkLongPressHit) {
        val state = _uiState.value
        if (hit.isBasmalaLine && hit.verseKey.surah == 1 && !state.rewayah.countsFatihahBasmala) {
            return
        }
        if (hit.wordId <= 0L) {
            if (!hit.isBasmalaLine) onLongPressNotReady()
            return
        }
        resolveSingleUnitSelection(
            script = state.script,
            rewayah = state.rewayah,
            pageNumber = pageNumber,
            wordId = hit.wordId,
            fallbackVerseKey = hit.verseKey,
        )
    }

    /**
     * Exact Android 400ms long-press handler for QCF 1440 (`qcf_v2`) pages.
     * Queries Rust `hitTestQcfPage` first, then resolves single-unit selection via Rust
     * `selectVerseUnitsInRange` -> opens `VerseActionsSheet` Actions Hub.
     * Non-ayah areas (Surah headers, Basmala, page margins) on a loaded page are silent no-ops.
     */
    fun onLongPressQcf(pageNumber: Int, dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) {
        val state = _uiState.value
        viewModelScope.launch {
            val rustHit = repository.hitTestQcfPage(pageNumber, dpX, dpY)
            val wordId = rustHit?.wordId?.toLong() ?: fallbackHit?.wordId
            val fallbackVerse = rustHit?.verseKey?.toAppModel() ?: fallbackHit?.verseKey
            if (wordId == null || wordId <= 0L || fallbackVerse == null) {
                // Loaded QCF page miss (Surah banner, Basmala, margin) -> silent no-op (MAJOR-4)
                return@launch
            }
            resolveSingleUnitSelection(
                script = MushafScript.QCF_V2,
                rewayah = state.rewayah,
                pageNumber = pageNumber,
                wordId = wordId,
                fallbackVerseKey = fallbackVerse,
            )
        }
    }

    private fun resolveSingleUnitSelection(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        wordId: Long,
        fallbackVerseKey: VerseKey,
    ) {
        viewModelScope.launch {
            val selection = repository.selectVerseUnitsInRange(
                script = script,
                rewayah = rewayah,
                pageNumber = pageNumber,
                startWordId = wordId,
                currentWordId = wordId,
            )
            if (selection == null) {
                onLongPressNotReady()
                return@launch
            }
            if (selection.isUnnumberedFatihaBasmala) {
                // Exact origin/develop contract: unnumbered Fatiha Basmala (1:0) is a silent no-op!
                return@launch
            }
            val parsedHafs = selection.hafsKeys.mapNotNull { VerseKey.parse(it) }
            val unitKeys = selection.units.map { VerseKey(it.surah.toInt(), it.ayah.toInt()) }
            // Keep canonical Hafs keys strictly separate from Rewayah unit numbering (MAJOR-1) so a
            // single non-Hafs unit (e.g. Warsh 1:1 == Hafs 1:2) never unions into two verses/range!
            val hafsSelectionKeys = parsedHafs.ifEmpty { unitKeys }.toSet()
            if (hafsSelectionKeys.isEmpty()) {
                onLongPressNotReady()
                return@launch
            }
            val primaryKey = selection.units.firstOrNull()?.anchorKey?.let { VerseKey.parse(it) }
                ?: parsedHafs.firstOrNull()
                ?: unitKeys.firstOrNull()
                ?: fallbackVerseKey

            // Exact rendered wordIds belonging to the selected unit(s) for canvas highlighting
            val unitWordIds = buildSet<Long> {
                for (unit in selection.units) {
                    val first = unit.firstWordId.toLong()
                    val last = unit.lastWordId.toLong()
                    if (first > 0L && last >= first) {
                        for (id in first..last) add(id)
                    }
                }
                if (isEmpty() && wordId > 0L) add(wordId)
            }

            _uiState.update {
                it.copy(
                    selectedVerse = primaryKey,
                    selectedVerseKeys = hafsSelectionKeys,
                    selectedWordIds = unitWordIds,
                    selectedWordPosition = null, // null -> opens Actions Hub
                    wordStudyOnly = false,
                )
            }
        }
    }

    /** Opens `VerseActionsSheet` (Actions Hub) for a verse tapped from Verse-by-Verse actions row. */
    fun openVerseActions(verseKey: VerseKey) {
        _uiState.update {
            it.copy(
                selectedVerse = verseKey,
                selectedVerseKeys = setOf(verseKey),
                selectedWordIds = emptySet(),
                selectedWordPosition = null,
                wordStudyOnly = false,
            )
        }
    }

    /**
     * Opens `VerseActionsSheet` directly to Word Study for a word tapped in `VerseByVerseScreen`.
     * Regular verse words pass `wordStudyOnly = false` (Back steps Word Study -> Actions Hub -> close
     * and Gharib/Rasm/Readings links stay enabled); unnumbered Fatiha Basmala passes `wordStudyOnly = true`.
     */
    fun openWordStudy(verseKey: VerseKey, wordPosition: Int, wordStudyOnly: Boolean = false) {
        _uiState.update {
            it.copy(
                selectedVerse = verseKey,
                selectedVerseKeys = setOf(verseKey),
                selectedWordIds = emptySet(),
                selectedWordPosition = wordPosition.coerceAtLeast(1),
                wordStudyOnly = wordStudyOnly,
            )
        }
    }

    fun dismissVerseSelection() {
        _uiState.update {
            it.copy(
                selectedVerse = null,
                selectedVerseKeys = emptySet(),
                selectedWordIds = emptySet(),
                selectedWordPosition = null,
                wordStudyOnly = false,
            )
        }
    }

    fun dismissToast() {
        _uiState.update { it.copy(toast = null) }
    }

    private fun emitToast(
        i18nKey: String,
        fallback: String,
        params: Map<String, String> = emptyMap(),
        subtitle: String? = null,
    ) {
        emitToast(
            MushafToastMessage(
                i18nKey = i18nKey,
                fallback = fallback,
                params = params,
                subtitle = subtitle,
                nonce = System.nanoTime(),
            ),
        )
    }

    private fun emitToast(message: MushafToastMessage) {
        _uiState.update { it.copy(toast = message) }
    }

    // ── Reader Mode, Scroll Mode, Page Design, Renderer & 8 Rewayat ──────────

    fun setReadingMode(mode: MushafReadingMode) {
        _uiState.update { it.copy(readingMode = mode) }
        viewModelScope.launch {
            repository.setPreference(KEY_READING_MODE, mode.id)
        }
        val page = _uiState.value.currentPage
        loadWindowAround(page, forceReload = false)
        if (mode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(page)
        }
    }

    fun setScrollMode(mode: MushafScrollMode) {
        _uiState.update { it.copy(scrollMode = mode) }
        viewModelScope.launch {
            repository.setPreference(KEY_SCROLL_MODE, mode.id)
        }
    }

    fun setPageDesign(design: MushafPageDesign) {
        _uiState.update { it.copy(pageDesign = design) }
        viewModelScope.launch {
            repository.setPreference(KEY_PAGE_DESIGN, design.id)
        }
    }

    /**
     * Synchronizes Mushaf reading theme polarity with the app's active [AppearanceMode] and
     * Android `isSystemInDarkTheme()` (exact `useReadingThemeColors.ts` parity).
     */
    fun syncAppearancePolarity(appearanceMode: AppearanceMode, systemIsDark: Boolean) {
        currentSystemIsDark = systemIsDark
        val wantDark = effectiveDarkFor(appearanceMode, systemIsDark)
        val state = _uiState.value
        val changedMode = state.appearanceMode != appearanceMode
        val polarityMatchesCurrentTheme = state.themeSpec.isDark == wantDark

        // Guard against reverting an optimistic theme pair set by setAppearanceMode/setReadingTheme
        // before async IO persistence completes in RustBayaanRepository.
        val nextThemeId = if (polarityMatchesCurrentTheme) {
            state.activeReadingThemeId
        } else {
            val settings = repository.observeAppSettings().value
            val catalog = state.themeCatalog
            if (!catalog.isEmpty) {
                catalog.resolve(
                    readingThemeId = settings.readingThemeId,
                    darkReadingThemeId = settings.darkReadingThemeId,
                    wantDark = wantDark,
                ).id
            } else if (wantDark) {
                settings.darkReadingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_DARK_ID }
            } else {
                settings.readingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_LIGHT_ID }
            }
        }

        val changedTheme = state.activeReadingThemeId != nextThemeId
        if (!changedMode && !changedTheme) return

        _uiState.update {
            it.copy(
                appearanceMode = appearanceMode,
                activeReadingThemeId = nextThemeId,
                pageDataMap = if (changedTheme) emptyMap() else it.pageDataMap,
            )
        }
        if (changedTheme) {
            loadWindowAround(_uiState.value.currentPage, forceReload = true)
            if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
                refreshVerseByVerseEntries(_uiState.value.currentPage)
            }
        }
    }

    /**
     * Exact `develop-ref` `ReadingThemeContent.tsx:131-161`: switches & persists app appearance
     * mode (`SYSTEM | LIGHT | DARK`) and auto-pairs the light/dark theme at the same picker index
     * whenever the effective polarity flips.
     */
    fun setAppearanceMode(mode: AppearanceMode, systemIsDark: Boolean = currentSystemIsDark) {
        currentSystemIsDark = systemIsDark
        val state = _uiState.value
        val catalog = state.themeCatalog
        val oldDark = state.themeSpec.isDark
        val newDark = effectiveDarkFor(mode, systemIsDark)
        val settings = repository.observeAppSettings().value

        var pairedTheme: ReadingThemeSpec? = null
        val nextThemeId = if (newDark != oldDark) {
            if (!catalog.isEmpty) {
                val oldList = if (oldDark) catalog.darkThemes else catalog.lightThemes
                val newList = if (newDark) catalog.darkThemes else catalog.lightThemes
                val currentIdx = oldList.indexOfFirst { it.id == state.activeReadingThemeId }
                val target = if (currentIdx >= 0 && newList.isNotEmpty()) {
                    newList[currentIdx.coerceIn(0, newList.lastIndex)]
                } else {
                    catalog.counterpartOf(state.themeSpec)
                }
                pairedTheme = target
                target.id
            } else if (newDark) {
                settings.darkReadingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_DARK_ID }
            } else {
                settings.readingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_LIGHT_ID }
            }
        } else {
            state.activeReadingThemeId
        }

        val polarityChanged = oldDark != newDark || state.activeReadingThemeId != nextThemeId
        _uiState.update {
            it.copy(
                appearanceMode = mode,
                activeReadingThemeId = nextThemeId,
                pageDataMap = if (polarityChanged) emptyMap() else it.pageDataMap,
            )
        }

        viewModelScope.launch {
            repository.setPreference(RustSettingsBridge.KEY_APPEARANCE_MODE, mode.name)
            val paired = pairedTheme
            if (paired != null) {
                val patch = if (paired.isDark) {
                    buildSettingsPatch(darkReadingThemeId = paired.id)
                } else {
                    buildSettingsPatch(readingThemeId = paired.id)
                }
                repository.updateAppSettings(patch)
            }
        }

        if (polarityChanged) {
            loadWindowAround(_uiState.value.currentPage, forceReload = true)
            if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
                refreshVerseByVerseEntries(_uiState.value.currentPage)
            }
        }
    }

    fun setReadingTheme(theme: ReadingThemeSpec) {
        val currentState = _uiState.value
        val currentEffectiveDark = effectiveDarkFor(currentState.appearanceMode, currentSystemIsDark)
        val nextAppearanceMode = if (theme.isDark != currentEffectiveDark) {
            if (theme.isDark) AppearanceMode.DARK else AppearanceMode.LIGHT
        } else {
            currentState.appearanceMode
        }
        val modeChanged = nextAppearanceMode != currentState.appearanceMode

        _uiState.update { state ->
            state.copy(
                appearanceMode = nextAppearanceMode,
                activeReadingThemeId = theme.id,
            )
        }
        viewModelScope.launch {
            if (modeChanged) {
                repository.setPreference(RustSettingsBridge.KEY_APPEARANCE_MODE, nextAppearanceMode.name)
            }
            val patch = if (theme.isDark) {
                buildSettingsPatch(darkReadingThemeId = theme.id)
            } else {
                buildSettingsPatch(readingThemeId = theme.id)
            }
            repository.updateAppSettings(patch)
        }
        // Re-shape visible pages because Tajweed dark/light colors and Allah colors depend on isDark
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    /**
     * Switches between the 4 canonical 604-page renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`).
     * Enforces Hafs-only gating via Rust `resolveMushafRenderer`.
     */
    fun setRenderer(renderer: MushafRenderer) {
        val currentRewayah = _uiState.value.rewayah
        viewModelScope.launch {
            val resolution = repository.resolveMushafRenderer(renderer, currentRewayah)
            val resolvedRenderer = resolution.effectiveRenderer.toAppModel()
            if (resolution.hafsOnlyGated) {
                emitToast(
                    i18nKey = "settings:mushafSettings.indopakHafsOnly",
                    fallback = "IndoPak shows Hafs only. Choosing another rewayah switches the font to Madani 1421.",
                    params = mapOf("font" to "Madani 1421"),
                )
                return@launch
            }
            _uiState.update {
                it.copy(
                    renderer = resolvedRenderer,
                    pageDataMap = emptyMap(),
                )
            }
            repository.updatePreferences { it.copy(mushafScript = resolvedRenderer.toMushafScript()) }
            loadWindowAround(_uiState.value.currentPage, forceReload = true)
        }
    }

    /**
     * Switches between all 8 supported Rewayat. If currently on `dk_indopak` (Hafs-only),
     * automatically gates back to `dk_v2` via Rust `resolveMushafRenderer` and emits a notice toast.
     */
    fun setRewayah(rewayah: RewayahId) {
        val currentRenderer = _uiState.value.renderer
        viewModelScope.launch {
            val resolution = repository.resolveMushafRenderer(currentRenderer, rewayah)
            val nextRenderer = if (resolution.hafsOnlyGated) {
                MushafRenderer.DK_V2
            } else {
                currentRenderer
            }
            if (resolution.hafsOnlyGated) {
                emitToast(
                    i18nKey = "reader:savedRewayah.fontChanged",
                    fallback = "IndoPak shows Hafs only, so the font is now Madani 1421.",
                    params = mapOf("font" to "Madani 1421"),
                )
            } else if (resolution.usesDkFallback) {
                emitToast(
                    i18nKey = "settings:mushafSettings.qcfOtherRewayat",
                    fallback = "Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in Madani 1421.",
                    params = mapOf("font" to "Madani 1421"),
                )
            }
            _uiState.update {
                it.copy(
                    rewayah = rewayah,
                    renderer = nextRenderer,
                    pageDataMap = emptyMap(),
                )
            }
            repository.updatePreferences {
                it.copy(
                    rewayah = rewayah,
                    mushafScript = nextRenderer.toMushafScript(),
                )
            }
            loadWindowAround(_uiState.value.currentPage, forceReload = true)
            if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
                refreshVerseByVerseEntries(_uiState.value.currentPage)
            }
        }
    }

    fun setTajweedEnabled(enabled: Boolean) {
        _uiState.update { it.copy(tajweedEnabled = enabled, pageDataMap = emptyMap()) }
        viewModelScope.launch {
            repository.updateAppSettings(buildSettingsPatch(tajweedEnabled = enabled))
        }
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    fun setShowRewayahDiffs(enabled: Boolean) {
        _uiState.update { it.copy(showRewayahDiffs = enabled, pageDataMap = emptyMap()) }
        viewModelScope.launch {
            repository.updateAppSettings(buildSettingsPatch(rewayahHighlightsEnabled = enabled))
        }
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
    }

    fun setShowThemes(enabled: Boolean) {
        _uiState.update { it.copy(showThemes = enabled, pageDataMap = emptyMap()) }
        viewModelScope.launch {
            repository.setPreference(KEY_SHOW_THEMES, enabled.toString())
        }
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
    }

    /** Sets Allah/Rabb divine-name highlight swatch (`"gold"`/`"emerald"`/`"blue"`/`"rose"` or `null` for Off). */
    fun setAllahNameHighlightColor(colorKey: String?) {
        _uiState.update { it.copy(allahNameHighlightColorKey = colorKey, pageDataMap = emptyMap()) }
        viewModelScope.launch {
            repository.updateAppSettings(
                buildSettingsPatch(
                    setAllahNameHighlight = true,
                    allahNameHighlightColor = colorKey?.toFfiAllahHighlightColorOrNull(),
                ),
            )
        }
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    fun setWbwInlineEnabled(enabled: Boolean) {
        _uiState.update { it.copy(wbwInlineEnabled = enabled) }
        viewModelScope.launch {
            repository.setPreference(KEY_WBW_INLINE, enabled.toString())
        }
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    fun setWbwShowTranslation(show: Boolean) {
        _uiState.update { it.copy(wbwShowTranslation = show) }
        viewModelScope.launch {
            repository.setPreference(KEY_WBW_SHOW_TRANSLATION, show.toString())
        }
    }

    fun setWbwShowTransliteration(show: Boolean) {
        _uiState.update { it.copy(wbwShowTransliteration = show) }
        viewModelScope.launch {
            repository.setPreference(KEY_WBW_SHOW_TRANSLITERATION, show.toString())
        }
    }

    fun setShowTranslationsInVerseMode(show: Boolean) {
        _uiState.update { it.copy(showTranslationsInVerseMode = show) }
        viewModelScope.launch {
            repository.setPreference(KEY_SHOW_TRANSLATIONS_LIST, show.toString())
        }
    }

    fun setFontScale(scale: Float) {
        val clamped = scale.coerceIn(0.75f, 1.80f)
        _uiState.update { it.copy(fontScale = clamped) }
        viewModelScope.launch {
            repository.updateAppSettings(buildSettingsPatch(arabicFontScale = clamped))
        }
    }

    fun setTranslationFontScale(scale: Float) {
        val clamped = scale.coerceIn(0.75f, 1.60f)
        _uiState.update { it.copy(translationFontScale = clamped) }
        viewModelScope.launch {
            repository.updateAppSettings(buildSettingsPatch(translationFontScale = clamped))
        }
    }

    fun setArabicTextWeight(weight: MushafTextWeight) {
        _uiState.update { it.copy(arabicTextWeight = weight) }
        viewModelScope.launch {
            repository.setPreference(KEY_TEXT_WEIGHT, weight.name)
        }
    }

    fun setKeepScreenOn(enabled: Boolean) {
        _uiState.update { it.copy(keepScreenOn = enabled) }
        viewModelScope.launch {
            repository.updateAppSettings(buildSettingsPatch(keepScreenAwake = enabled))
        }
    }

    fun setOrientationLock(lock: MushafOrientationLock) {
        _uiState.update { it.copy(orientationLock = lock) }
        viewModelScope.launch {
            repository.setPreference(KEY_ORIENTATION_LOCK, lock.id)
        }
    }

    // ── Multi-Translation Selection ───────────────────────────────────────────

    fun toggleTranslationEdition(editionId: String) {
        val current = _uiState.value.selectedTranslationIds.toMutableList()
        if (editionId in current) {
            if (current.size > 1) current.remove(editionId)
        } else {
            current.add(editionId)
        }
        _uiState.update { it.copy(selectedTranslationIds = current) }
        viewModelScope.launch {
            repository.updateAppSettings(buildSettingsPatch(activeTranslationIds = current))
        }
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    fun reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
        val list = _uiState.value.selectedTranslationIds.toMutableList()
        if (fromIndex !in list.indices || toIndex !in list.indices || fromIndex == toIndex) return
        val moved = list.removeAt(fromIndex)
        list.add(toIndex, moved)
        _uiState.update { it.copy(selectedTranslationIds = list) }
        viewModelScope.launch {
            repository.updateAppSettings(buildSettingsPatch(activeTranslationIds = list))
        }
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    // ── Bookmarks Quick Toggle (Reading List Row Action) ──────────────────────

    fun toggleBookmark(verseKey: VerseKey) {
        viewModelScope.launch {
            repository.toggleBookmark(
                verseKey = verseKey,
                pageNumber = _uiState.value.currentPage,
                label = null,
            )
        }
    }

    // ── Mushaf Audio Playback, A-B Repeat, Word Audio & Reciter Controls ──────

    /** Plays from [verseKey] to the end of its surah. */
    fun playMushafFromVerse(verseKey: VerseKey) {
        val lastAyah = RustQuranMetadata.maxAyahForSurah(verseKey.surah)
        startMushafPlayback(
            start = verseKey,
            rangeEnd = lastAyah?.let { VerseKey(verseKey.surah, it) },
        )
    }

    /** The only place that starts Mushaf audio. */
    private fun startMushafPlayback(
        start: VerseKey,
        rangeStart: VerseKey? = null,
        rangeEnd: VerseKey? = null,
        verseRepeat: Int = 1,
        rangeRepeat: Int = 1,
    ) {
        restartOnResume = false
        playbackStartJob?.cancel()
        playbackStartJob = viewModelScope.launch {
            val recording = chosenMushafRecording(repository.getReciters(), savedRewayatId)
            if (recording == null) {
                _uiState.update { it.copy(pendingPlaybackStart = start) }
                return@launch
            }
            if (!recording.covers(start.surah)) {
                emitToast(
                    i18nKey = "reader:playback.timestampsUnavailable",
                    fallback = "Timestamps unavailable for this reciter on this surah. Try a different reciter.",
                )
                return@launch
            }
            // The verse playing must not go on, or run into its surah's end, while timings load.
            val player = playerBridge.uiState.value
            if (player.activeChannel == FfiAudioChannel.MUSHAF && player.mushafState?.let { it.active && !it.paused } == true) {
                playerBridge.dispatch(AudioCommand.MushafPause)
            }
            awaitingTimings = true
            lastPlayerError = null
            playerBridge.dispatch(
                AudioCommand.PlayMushafFromVerse(
                    start = start,
                    rangeStart = rangeStart,
                    rangeEnd = rangeEnd,
                    verseRepeat = verseRepeat,
                    rangeRepeat = rangeRepeat,
                    reciterId = recording.reciterId,
                    rewayatId = recording.id,
                    rate = savedPlaybackRate,
                ),
            )
        }
    }

    /** The playback options were closed: the next one opens on the page again. */
    fun clearPendingPlaybackStart() {
        _uiState.update { it.copy(pendingPlaybackStart = null) }
    }

    /** First and last verse of the page on screen, or null when the page data is unavailable. */
    suspend fun currentPageVerses(): Pair<VerseKey, VerseKey>? {
        val state = _uiState.value
        val bounds = repository.getPageBounds(state.script, state.currentPage) ?: return null
        return bounds.firstVerse.toAppModel() to bounds.lastVerse.toAppModel()
    }

    /** Plays on from the first verse of the page on screen, with no range and no repeat. */
    fun playCurrentPage() {
        viewModelScope.launch {
            val (firstVerse, _) = currentPageVerses() ?: return@launch
            startMushafPlayback(firstVerse)
        }
    }

    fun togglePlayPause() {
        val state = _uiState.value
        when {
            !state.isAudioActive -> playCurrentPage()
            state.isAudioLoading -> Unit
            state.isAudioPlaying -> playerBridge.dispatch(AudioCommand.MushafPause)
            // Paused before its timings arrived: the player holds no audio of this session to resume.
            restartOnResume || !state.hasVerseTimings -> restartFromPlayingVerse()
            else -> playerBridge.dispatch(AudioCommand.MushafResume)
        }
    }

    fun stopPlayback() {
        restartOnResume = false
        awaitingTimings = false
        playbackStartJob?.cancel()
        playerBridge.dispatch(AudioCommand.MushafStop)
    }

    fun skipNextAyah() = stepVerse(AudioCommand.MushafNextVerse)

    fun skipPreviousAyah() = stepVerse(AudioCommand.MushafPreviousVerse)

    private fun stepVerse(command: AudioCommand) {
        if (!_uiState.value.canStepVerses) return
        if (playerBridge.uiState.value.activeChannel != FfiAudioChannel.MUSHAF) {
            // Rust steps only the session that owns the player, as after a word clip. Take it back and
            // stay paused, so the step moves the verse without starting the audio.
            playerBridge.dispatch(AudioCommand.MushafResume)
            playerBridge.dispatch(AudioCommand.MushafPause)
        }
        playerBridge.dispatch(command)
    }

    /** Sets and saves the Mushaf's own speed; the main player keeps its speed. */
    fun setPlaybackRate(rate: Float) {
        val clamped = rate.coerceIn(0.5f, 2.0f)
        savedPlaybackRate = clamped
        _uiState.update { it.copy(playbackRate = clamped) }
        viewModelScope.launch {
            repository.setPreference(KEY_MUSHAF_PLAYBACK_RATE, clamped.toString())
        }
        if (_uiState.value.isAudioActive) {
            playerBridge.dispatch(AudioCommand.MushafSetRate(clamped))
        }
    }

    /** Chooses the recording for Mushaf playback only; the app's default reciter does not change. */
    fun selectReciter(rewayatId: String) {
        if (rewayatId == _uiState.value.mushafRewayatId && rewayatId == savedRewayatId) return
        savedRewayatId = rewayatId
        _uiState.update { it.copy(mushafRewayatId = rewayatId) }
        viewModelScope.launch {
            repository.setPreference(KEY_MUSHAF_REWAYAT_ID, rewayatId)
            val state = _uiState.value
            when {
                !state.isAudioActive -> Unit
                state.isAudioPlaying || state.isAudioLoading -> restartFromPlayingVerse()
                else -> restartOnResume = true
            }
        }
    }

    private fun restartFromPlayingVerse() {
        val state = _uiState.value
        val verse = state.activePlayingVerse ?: state.playingSurah?.let { VerseKey(it, 1) } ?: return
        startMushafPlayback(
            start = verse,
            rangeStart = state.repeatRangeStart,
            rangeEnd = state.repeatRangeEnd,
            verseRepeat = state.verseRepeatCount,
            rangeRepeat = state.rangeRepeatCount,
        )
    }

    /** Plays the range chosen in the options sheet and remembers its repeat counts. */
    fun playSelectedRange(startVerse: VerseKey, endVerse: VerseKey, verseRepeatCount: Int, rangeRepeatCount: Int) {
        _uiState.update {
            it.copy(savedVerseRepeatCount = verseRepeatCount, savedRangeRepeatCount = rangeRepeatCount)
        }
        viewModelScope.launch {
            repository.setPreference(KEY_MUSHAF_VERSE_REPEAT, verseRepeatCount.toString())
            repository.setPreference(KEY_MUSHAF_RANGE_REPEAT, rangeRepeatCount.toString())
        }
        configureAbRepeat(startVerse, endVerse, verseRepeatCount, rangeRepeatCount)
    }

    /**
     * Starts playback of `startVerse..endVerse`. A count of 0 is endless: by default one verse loops
     * as a verse and several loop as a range.
     */
    fun configureAbRepeat(
        startVerse: VerseKey,
        endVerse: VerseKey = startVerse,
        verseRepeatCount: Int = if (startVerse == endVerse) 0 else 1,
        rangeRepeatCount: Int = 0,
    ) {
        val orderedStart = minOf(startVerse, endVerse)
        startMushafPlayback(
            start = orderedStart,
            rangeStart = orderedStart,
            rangeEnd = maxOf(startVerse, endVerse),
            verseRepeat = verseRepeatCount,
            rangeRepeat = rangeRepeatCount,
        )
    }

    /** Drops the range and the repeat counts; playback goes on from the current verse. */
    fun clearAbRepeat() {
        playerBridge.dispatch(AudioCommand.MushafSetRange(start = null, end = null))
        playerBridge.dispatch(AudioCommand.MushafSetRepeatCounts(verseRepeat = 1, rangeRepeat = 1))
    }

    fun toggleAutoPageTurn() {
        val next = !_uiState.value.autoPageTurnEnabled
        _uiState.update { it.copy(autoPageTurnEnabled = next) }
        viewModelScope.launch {
            repository.updatePreferences { it.copy(followAlongEnabled = next) }
        }
    }

    /** Plays one word on the word channel, so the recitation keeps its queue and position. */
    fun playWordAudio(verseKey: VerseKey, wordPosition: Int, audioUrl: String? = null) {
        playerBridge.dispatch(
            AudioCommand.PlayWord(
                verseKey = verseKey,
                wordPosition = wordPosition.coerceAtLeast(1),
                urlOverride = audioUrl?.takeIf { it.isNotBlank() },
            ),
        )
    }

    // ── Off-Main Sliding Window Pipeline (FfiCancellationToken-backed) ────────

    private fun activeWindowFor(centerPage: Int, mode: MushafReadingMode): Set<Int> {
        return if (mode == MushafReadingMode.DUAL_SPREAD) {
            val spreads = buildMushafSpreads(TOTAL_MUSHAF_PAGES)
            val spreadIdx = spreadIndexForMushafPage(centerPage, TOTAL_MUSHAF_PAGES)
            val pages = mutableSetOf<Int>()
            for (idx in (spreadIdx - 1)..(spreadIdx + 1)) {
                val pair = spreads.getOrNull(idx) ?: continue
                pages += pair.rightPage
                if (pair.leftPage != null) pages += pair.leftPage
            }
            pages
        } else {
            val minPage = (centerPage - 1).coerceAtLeast(1)
            val maxPage = (centerPage + 1).coerceAtMost(TOTAL_MUSHAF_PAGES)
            (minPage..maxPage).toSet()
        }
    }

    private fun loadWindowAround(centerPage: Int, forceReload: Boolean) {
        val state = _uiState.value
        val renderer = state.renderer
        val rewayah = state.rewayah
        val effectiveScript = state.script
        val darkMode = state.themeSpec.isDark
        val tajweedEnabled = state.tajweedEnabled
        val showDiffs = state.showRewayahDiffs && rewayah != RewayahId.HAFS
        val showThemes = state.showThemes
        val allahColorKey = state.allahNameHighlightColorKey
        val numbering = state.language.numberingSystem
        val useQcf = renderer.usesQcfGlyphs(rewayah)
        val windowPages = activeWindowFor(centerPage, state.readingMode)

        if (forceReload) {
            layoutGeneration += 1L
        }
        val expectedGen = layoutGeneration

        // Cancel jobs outside the active window (triggers FfiCancellationToken.cancel() in Rust!)
        val stalePages = activePageJobs.keys.filter { it !in windowPages || forceReload }
        for (stale in stalePages) {
            activePageJobs.remove(stale)?.cancel()
        }

        _uiState.update { current ->
            val trimmed = if (forceReload) {
                emptyMap()
            } else {
                current.pageDataMap.filterKeys { it in windowPages }
            }
            current.copy(
                pageDataMap = trimmed,
                isLoading = centerPage !in trimmed,
            )
        }

        // Prefetch Rust Mushaf SQLite pages around currentPage off-main
        viewModelScope.launch {
            try {
                repository.prefetchMushafNeighbors(effectiveScript, rewayah, centerPage)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Throwable) {
                // Best-effort neighbor prefetch
            }
        }

        val widthDp = viewportWidthDp
        val heightDp = viewportHeightDp

        windowPages.forEach { targetPage ->
            // Do not restart already-loaded OR already-active neighbor jobs when !forceReload (MAJOR-5)
            if (!forceReload && (targetPage in _uiState.value.pageDataMap || activePageJobs[targetPage]?.isActive == true)) {
                return@forEach
            }
            activePageJobs.remove(targetPage)?.cancel()
            var launchedJob: Job? = null
            val job = viewModelScope.launch {
                try {
                    val shapedResultDeferred = async {
                        if (useQcf) {
                            null
                        } else {
                            repository.shapeMushafPageForRenderer(
                                renderer = renderer,
                                rewayah = rewayah,
                                pageNumber = targetPage,
                                viewportWidth = widthDp,
                                viewportHeight = heightDp,
                                darkMode = darkMode,
                                tajweedEnabled = tajweedEnabled,
                            )
                        }
                    }
                    val decorationsDeferred = async {
                        repository.getPageDecorations(
                            script = effectiveScript,
                            rewayah = rewayah,
                            pageNumber = targetPage,
                            numbering = numbering,
                        )
                    }
                    val diffsDeferred = async {
                        if (showDiffs && !useQcf) {
                            repository.getPageRewayahDiffs(effectiveScript, rewayah, targetPage)
                        } else {
                            null
                        }
                    }
                    val allahSpansDeferred = async {
                        if (allahColorKey != null && !useQcf) {
                            repository.getPageAllahNameSpansColored(
                                script = effectiveScript,
                                rewayah = rewayah,
                                pageNumber = targetPage,
                                colorKey = allahColorKey,
                                darkMode = darkMode,
                            )
                        } else {
                            emptyList()
                        }
                    }
                    val allahWordKeysDeferred = async {
                        if (allahColorKey != null && useQcf) {
                            repository.getPageAllahNameWordKeys(effectiveScript, rewayah, targetPage)
                        } else {
                            emptySet()
                        }
                    }
                    val themeZebraDeferred = async {
                        if (showThemes) {
                            repository.getPageThemeZebraEntries(effectiveScript, rewayah, targetPage)
                                .asSequence()
                                .filter { it.isEvenTheme }
                                .map { it.verseKey.toAppModel() }
                                .toSet()
                        } else {
                            emptySet()
                        }
                    }
                    val basmalaDeferred = async {
                        repository.getRewayahBasmalaText(rewayah, null)
                    }

                    val shapedResult = shapedResultDeferred.await()
                    val fallbackReason = shapedResult?.resolution?.fallbackReason?.takeIf { it.isNotBlank() }
                    if (fallbackReason != null) {
                        val noticeKey = renderer to rewayah
                        if (lastFallbackNoticeKey != noticeKey) {
                            lastFallbackNoticeKey = noticeKey
                            emitToast(
                                mapRendererFallbackToast(
                                    fallbackReason = fallbackReason,
                                    hafsOnlyGated = shapedResult.resolution.hafsOnlyGated,
                                    rewayah = rewayah,
                                ),
                            )
                        }
                    }

                    val data = MushafPageRenderData(
                        pageNumber = targetPage,
                        shapedPage = shapedResult?.page,
                        decorations = decorationsDeferred.await(),
                        rewayahDiffs = diffsDeferred.await(),
                        allahNameSpans = allahSpansDeferred.await(),
                        allahNameWordKeys = allahWordKeysDeferred.await(),
                        themeZebraVerses = themeZebraDeferred.await(),
                        basmalaText = basmalaDeferred.await(),
                    )

                    _uiState.update { current ->
                        val stillMatchesConfig = layoutGeneration == expectedGen &&
                            current.renderer == renderer &&
                            current.rewayah == rewayah &&
                            current.themeSpec.isDark == darkMode &&
                            current.tajweedEnabled == tajweedEnabled &&
                            (current.showRewayahDiffs && current.rewayah != RewayahId.HAFS) == showDiffs &&
                            current.showThemes == showThemes &&
                            current.allahNameHighlightColorKey == allahColorKey &&
                            viewportWidthDp == widthDp &&
                            viewportHeightDp == heightDp
                        if (!stillMatchesConfig) {
                            current
                        } else {
                            val active = activeWindowFor(current.currentPage, current.readingMode)
                            if (targetPage in active) {
                                current.copy(
                                    pageDataMap = current.pageDataMap + (targetPage to data),
                                    isLoading = false,
                                )
                            } else {
                                current
                            }
                        }
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } finally {
                    // Identity-checked cleanup so a cancelled old job never clobbers a replacement job
                    val self = launchedJob
                    if (self != null && activePageJobs[targetPage] === self) {
                        activePageJobs.remove(targetPage)
                    }
                }
            }
            launchedJob = job
            activePageJobs[targetPage] = job
        }
    }

    // ── Verse-by-Verse Reading List Projection (Rust getVerseByVersePage) ────

    private fun refreshVerseByVerseEntries(pageNumber: Int) {
        verseByVerseJob?.cancel()
        verseByVerseJob = viewModelScope.launch {
            val state = _uiState.value
            _uiState.update { it.copy(isVerseByVerseLoading = true) }

            val projection = repository.getVerseByVersePage(
                script = state.script,
                rewayah = state.rewayah,
                pageNumber = pageNumber,
                darkMode = state.themeSpec.isDark,
                tajweedEnabled = state.tajweedEnabled && state.rewayah == RewayahId.HAFS,
                numbering = state.language.numberingSystem,
            )

            val editionIds = state.selectedTranslationIds.ifEmpty {
                listOf(repository.observePreferences().value.translationEditionId)
            }
            val loadWbw = state.wbwInlineEnabled
            val lang = state.language

            val entries: List<VerseByVerseDisplayEntry> = projection?.entries.orEmpty().map { entry ->
                async {
                    when (entry) {
                        is FfiReadingEntry.SurahHeader -> VerseByVerseDisplayEntry.SurahHeader(
                            banner = entry.banner,
                            basmala = entry.basmala,
                        )
                        is FfiReadingEntry.Verse -> {
                            val vk = entry.verse.verseKey.toAppModel()
                            val hafsLookupKey = entry.verse.hafsAnchor?.let { VerseKey.parse(it) } ?: vk
                            val translations = if (entry.verse.isUnnumberedBasmala) {
                                emptyList()
                            } else {
                                editionIds.mapNotNull { edId ->
                                    try {
                                        repository.getVerseTranslation(hafsLookupKey, edId)
                                    } catch (cancelled: CancellationException) {
                                        throw cancelled
                                    } catch (_: Throwable) {
                                        null
                                    }
                                }
                            }
                            val wbw = if (loadWbw && !entry.verse.isUnnumberedBasmala) {
                                repository.getWbwWords(hafsLookupKey, lang)
                            } else {
                                emptyList()
                            }
                            VerseByVerseDisplayEntry.VerseRow(
                                readingVerse = entry.verse,
                                verseKey = vk,
                                translations = translations,
                                wbwWords = wbw,
                            )
                        }
                    }
                }
            }.awaitAll()

            if (_uiState.value.currentPage == pageNumber) {
                _uiState.update {
                    it.copy(
                        verseByVerseEntries = entries,
                        isVerseByVerseLoading = false,
                    )
                }
            }
        }
    }

    private fun scheduleSearchFlashClear() {
        searchFlashJob?.cancel()
        searchFlashJob = viewModelScope.launch {
            delay(3_200L)
            _uiState.update {
                it.copy(
                    searchHighlightedVerse = null,
                    searchHighlightedWordPosition = null,
                )
            }
        }
    }

    private fun buildSettingsPatch(
        readingThemeId: String? = null,
        darkReadingThemeId: String? = null,
        tajweedEnabled: Boolean? = null,
        rewayahHighlightsEnabled: Boolean? = null,
        setAllahNameHighlight: Boolean = false,
        allahNameHighlightColor: AllahNameHighlightColor? = null,
        keepScreenAwake: Boolean? = null,
        arabicFontScale: Float? = null,
        translationFontScale: Float? = null,
        activeTranslationIds: List<String>? = null,
    ): FfiAppSettingsPatch = appSettingsPatch(
        readingThemeId = readingThemeId,
        darkReadingThemeId = darkReadingThemeId,
        tajweedEnabled = tajweedEnabled,
        rewayahHighlightsEnabled = rewayahHighlightsEnabled,
        setAllahNameHighlight = setAllahNameHighlight,
        allahNameHighlightColor = allahNameHighlightColor,
        keepScreenAwake = keepScreenAwake,
        arabicFontScale = arabicFontScale,
        translationFontScale = translationFontScale,
        activeTranslationIds = activeTranslationIds,
    )

    @Immutable
    private data class BookmarkProjection(
        val items: List<Bookmark>,
        val verseKeys: Set<VerseKey>,
    )

    @Immutable
    private data class MushafAudioSlice(
        val activeVerses: Set<VerseKey>,
        val verseLabel: String?,
        val surah: Int?,
        val isActive: Boolean,
        val isPlaying: Boolean,
        val isLoading: Boolean,
        val isTrackingUnavailable: Boolean,
        val hasTimings: Boolean,
        val canStepVerses: Boolean,
        val rate: Float?,
        val rangeStart: VerseKey?,
        val rangeEnd: VerseKey?,
        val verseRepeatCount: Int,
        val rangeRepeatCount: Int,
        val isIdle: Boolean,
        val trackId: String?,
        val trackReciterId: String?,
        val trackRewayahId: String?,
    )

    @Immutable
    private data class ObservedSharedState(
        val prefs: UserPreferences,
        val settings: FfiAppSettingsSnapshot?,
        val bookmarks: BookmarkProjection,
        val highlightsByVerse: Map<VerseKey, VerseHighlight>,
        val notedVerses: Set<VerseKey>,
        val audio: MushafAudioSlice,
    )

    companion object {
        internal const val KEY_READING_MODE = "android.mushaf.reading_mode"
        internal const val KEY_SCROLL_MODE = "android.mushaf.scroll_mode"
        internal const val KEY_PAGE_DESIGN = "android.mushaf.page_design"
        internal const val KEY_TEXT_WEIGHT = "android.mushaf.arabic_text_weight"
        internal const val KEY_SHOW_THEMES = "android.mushaf.show_themes"
        internal const val KEY_WBW_INLINE = "android.mushaf.wbw_inline_enabled"
        internal const val KEY_WBW_SHOW_TRANSLATION = "android.mushaf.wbw_show_translation"
        internal const val KEY_WBW_SHOW_TRANSLITERATION = "android.mushaf.wbw_show_transliteration"
        internal const val KEY_SHOW_TRANSLATIONS_LIST = "android.mushaf.show_translations_in_verse_mode"
        internal const val KEY_ORIENTATION_LOCK = "android.mushaf.orientation_lock"
        internal const val MUSHAF_SEARCH_HISTORY_SCOPE = "mushaf"

        fun factory(
            initialPage: Int,
            initialHighlightedVerse: VerseKey?,
            repository: BayaanRepository,
            playerBridge: PlayerBridge,
            initialSystemDark: Boolean = false,
            initialAppearanceMode: AppearanceMode? = null,
        ): ViewModelProvider.Factory = object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T =
                MushafViewModel(
                    initialPage = initialPage,
                    initialHighlightedVerse = initialHighlightedVerse,
                    repository = repository,
                    playerBridge = playerBridge,
                    initialSystemDark = initialSystemDark,
                    initialAppearanceMode = initialAppearanceMode,
                ) as T
        }
    }
}

private val DARK_READING_THEME_IDS: Set<String> = setOf(
    "dark-default",
    "dark-sepia",
    "oled",
    "dark-sage",
    "charcoal",
    "indigo",
    "dark-amber",
)

private fun isDarkReadingThemeId(id: String): Boolean =
    id in DARK_READING_THEME_IDS || id.startsWith("dark")

private fun parseAppearanceModePref(raw: String?): AppearanceMode? =
    raw?.let { value -> AppearanceMode.entries.firstOrNull { it.name.equals(value, ignoreCase = true) } }

private fun parseReadingModePref(raw: String?): MushafReadingMode =
    raw?.let { value ->
        MushafReadingMode.entries.firstOrNull {
            it.id.equals(value, ignoreCase = true) || it.name.equals(value, ignoreCase = true)
        }
    } ?: MushafReadingMode.CLASSIC_PAGE

private fun parseScrollModePref(raw: String?): MushafScrollMode =
    raw?.let { value ->
        MushafScrollMode.entries.firstOrNull {
            it.id.equals(value, ignoreCase = true) || it.name.equals(value, ignoreCase = true)
        }
    } ?: MushafScrollMode.HORIZONTAL

private fun parseTextWeightPref(raw: String?): MushafTextWeight =
    raw?.let { value ->
        MushafTextWeight.entries.firstOrNull { it.name.equals(value, ignoreCase = true) }
    } ?: MushafTextWeight.NORMAL

private fun parseOrientationLockPref(raw: String?): MushafOrientationLock =
    raw?.let { value ->
        MushafOrientationLock.entries.firstOrNull {
            it.id.equals(value, ignoreCase = true) || it.name.equals(value, ignoreCase = true)
        }
    } ?: MushafOrientationLock.AUTO

internal fun matchSupportedRewayahSlug(raw: String): RewayahId? {
    val norm = raw.trim()
        .lowercase()
        .replace('_', '-')
        .replace(' ', '-')
        .replace(Regex("-+"), "-")
    RewayahId.entries.firstOrNull { rew ->
        rew.canonicalSlug.lowercase().replace('_', '-') == norm ||
            rew.name.lowercase() == norm
    }?.let { return it }
    return when (norm) {
        "qalon", "qaloon" -> RewayahId.QALUN
        "al-duri-amr", "al-duri", "aldori", "doori", "duri" -> RewayahId.DURI
        "al-susi", "assosi", "soosi", "susi" -> RewayahId.SUSI
        "al-bazzi", "albizi", "bazzi" -> RewayahId.BAZZI
        "shouba", "shu'bah", "shuba" -> RewayahId.SHUBAH
        "qunbol", "qumbol", "qumbul" -> RewayahId.QUNBUL
        else -> null
    }
}

/**
 * Maps internal Rust `FfiRendererResolution.fallbackReason` machine tokens
 * (`"dk_indopak_hafs_only"`, `"qcf_non_hafs_dk_fallback"`) strictly to canonical
 * localized i18n keys with human-readable fallback text — NEVER exposes raw tokens to users.
 */
internal fun mapRendererFallbackToast(
    fallbackReason: String?,
    hafsOnlyGated: Boolean,
    rewayah: RewayahId,
): MushafToastMessage = when {
    fallbackReason == "dk_indopak_hafs_only" || hafsOnlyGated -> MushafToastMessage(
        i18nKey = "reader:savedRewayah.fontChanged",
        fallback = "IndoPak shows Hafs only, so the font is now Madani 1421.",
        params = mapOf("font" to "Madani 1421"),
    )
    fallbackReason == "qcf_non_hafs_dk_fallback" -> MushafToastMessage(
        i18nKey = "settings:mushafSettings.qcfOtherRewayat",
        fallback = "Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in Madani 1421.",
        params = mapOf("font" to "Madani 1421"),
    )
    else -> MushafToastMessage(
        i18nKey = "settings:mushafSettings.rewayahNotice.showingInstead",
        fallback = "Showing ${rewayah.shortLabel} instead.",
        params = mapOf("rewayah" to rewayah.shortLabel),
    )
}

private fun AllahNameHighlightColor.toKeyString(): String = when (this) {
    AllahNameHighlightColor.GOLD -> "gold"
    AllahNameHighlightColor.EMERALD -> "emerald"
    AllahNameHighlightColor.BLUE -> "blue"
    AllahNameHighlightColor.ROSE -> "rose"
}

private fun String.toFfiAllahHighlightColorOrNull(): AllahNameHighlightColor? = when (trim().lowercase()) {
    "gold" -> AllahNameHighlightColor.GOLD
    "emerald" -> AllahNameHighlightColor.EMERALD
    "blue" -> AllahNameHighlightColor.BLUE
    "rose" -> AllahNameHighlightColor.ROSE
    else -> null
}
