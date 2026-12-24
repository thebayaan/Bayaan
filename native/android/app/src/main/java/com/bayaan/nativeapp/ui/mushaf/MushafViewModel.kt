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
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.FfiTajweedRuleMeta
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MushafPlaybackError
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
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.media.MushafPlayerPreferences
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

private const val DEFAULT_ALLAH_NAME_COLOR = "gold"

/** Kept by the React Native settings while the highlight was off. */
private const val KEY_MIGRATED_ALLAH_NAME_COLOR = "mushaf.allahNameHighlightColor"

/** The sizes the Settings page offers. */
private val TRANSLATION_SCALE_RANGE = 0.55f..2.60f

/** The translation that ships with the app. */
private const val FALLBACK_TRANSLATION_ID = "saheeh"

/** Digital Khatt type size for a line one unit wide (`SkiaPage.tsx` 1000 * 0.9 / 16200). */
private const val DK_FONT_SIZE_PER_LINE_WIDTH = 900f / 16200f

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
        /** Words of a Hafs row; the list loads the Hafs grids of another rewayah's row itself. */
        val wbwWords: List<WbwWord>,
        /** Notes on Hafs translations that the rewayah divides between rows. */
        val translationNotes: List<String> = emptyList(),
        /** Ids of the words that read differently from Hafs. */
        val diffWordIds: Set<Long> = emptySet(),
        val diffBackground: Color? = null,
        /** Silah marks: character ranges in the text of the word with that id. */
        val silahSpans: Map<Long, List<IntRange>> = emptyMap(),
        val silahColor: Color? = null,
        /** Every second theme is shaded while thematic highlighting is on. */
        val isEvenTheme: Boolean = false,
    ) : VerseByVerseDisplayEntry
}

/** A page with the surah and juz the header names on it. */
@Immutable
data class MushafPagePlace(
    val page: Int,
    val surah: Int,
    val juz: Int? = null,
)

@Immutable
data class MushafUiState(
    val currentPage: Int = 1,
    val renderer: MushafRenderer = MushafRenderer.DK_V2,
    val rewayah: RewayahId = RewayahId.HAFS,
    val pageDataMap: Map<Int, MushafPageRenderData> = emptyMap(),
    val selectedVerse: VerseKey? = null,
    val selectedVerseKeys: Set<VerseKey> = emptySet(),
    /** The selected verses in [rewayah]'s own numbering ("2:253"); empty when only Hafs verses are known. */
    val selectedUnitKeys: List<String> = emptyList(),
    val selectedWordIds: Set<Long> = emptySet(),
    val selectedWordPosition: Int? = null,
    val wordStudyOnly: Boolean = false,
    val searchHighlightedVerse: VerseKey? = null,
    /** Words of [searchHighlightedVerse] to light; empty: all of it. */
    val searchHighlightedWordPositions: Set<Int> = emptySet(),
    /** The searched verse of a rewayah other than Hafs, in its numbering, and its word ids. */
    val searchHighlightedUnitKey: String? = null,
    val searchHighlightedWordIds: Set<Long> = emptySet(),
    /** Every Hafs verse in the reciter's current verse; it can span several. */
    val activePlayingVerses: Set<VerseKey> = emptySet(),
    /** The verses of a rewayah other than Hafs being recited, in its numbering, and their word ids. */
    val playingUnitKeys: Set<String> = emptySet(),
    val playingWordIds: Set<Long> = emptySet(),
    /** Surah whose basmala is being recited, before its first verse. */
    val playingBasmalaSurah: Int? = null,
    /** Hafs verses that [rewayah] joins into one, on the pages loaded so far. */
    val joinedHafsVerses: Map<VerseKey, Set<VerseKey>> = emptyMap(),
    /** The marks by verse of a rewayah other than Hafs; null in Hafs and until they are read. */
    val unitMarks: MushafUnitMarks? = null,
    val highlightsByVerse: Map<VerseKey, VerseHighlight> = emptyMap(),
    val bookmarkedVerses: Set<VerseKey> = emptySet(),
    val bookmarks: List<Bookmark> = emptyList(),
    val notedVerses: Set<VerseKey> = emptySet(),
    val isLoading: Boolean = false,
    /** Pages whose text could not be read. */
    val failedPages: Set<Int> = emptySet(),
    /** Rises with every move the reader did not make by scrolling, which the page view must follow. */
    val jumpCount: Int = 0,
    /** The last such move goes on from the page before it, so it slides. */
    val isJumpAnimated: Boolean = false,
    /** The page the last such move went to; at first the page the reader opened on. */
    val jumpPage: Int = currentPage,
    /** The surah the reader asked for, while its page is open. */
    val askedSurah: MushafPagePlace? = null,
    val pagePlace: MushafPagePlace? = null,
    val recentReads: List<MushafRecentRead> = emptyList(),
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
    /** The colour the highlight had last, for when it is switched on again. */
    val lastAllahNameColorKey: String = DEFAULT_ALLAH_NAME_COLOR,
    val allahNameHighlightOptions: List<FfiAllahNameHighlightOption> = emptyList(),
    val rewayahMetaList: List<FfiRewayahMeta> = emptyList(),
    val tajweedRuleDefinitions: List<FfiTajweedRuleMeta> = emptyList(),
    val wbwInlineEnabled: Boolean = false,
    val wbwShowTranslation: Boolean = true,
    val wbwShowTransliteration: Boolean = false,
    val showTranslationsInVerseMode: Boolean = true,
    val showTransliteration: Boolean = false,
    val fontScale: Float = 1.0f,
    val translationFontScale: Float = 1.0f,
    val transliterationFontScale: Float = 1.0f,
    val arabicTextWeight: MushafTextWeight = MushafTextWeight.NORMAL,
    val keepScreenOn: Boolean = true,
    val recitationCheckMistakes: Boolean = true,
    val recitationMistakeHaptics: Boolean = true,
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
    /** Why playback was refused when trying again cannot help; another reciter can. */
    val playbackError: MushafToastMessage? = null,
    // Verse-by-Verse Reading List entries (powered by Rust getVerseByVersePage), by page
    val verseEntriesByPage: Map<Int, List<VerseByVerseDisplayEntry>> = emptyMap(),
    val failedVersePages: Set<Int> = emptySet(),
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

    val verseByVerseEntries: List<VerseByVerseDisplayEntry>
        get() = verseEntriesByPage[currentPage].orEmpty()

    /** Several surahs can open on one page: the one asked for, else the last to start there. */
    val headerSurah: Int?
        get() = askedSurah?.takeIf { it.page == currentPage }?.surah
            ?: pagePlace?.takeIf { it.page == currentPage }?.surah

    val headerJuz: Int? get() = pagePlace?.takeIf { it.page == currentPage }?.juz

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
    private val readingAidsStore: MushafReadingAidsStore? = null,
    private val unitMarksSource: MushafUnitMarksSource? = null,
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
    private val mushafChoiceWrites = Mutex()

    /** What the screen that opened the reader found for its verse. */
    private val offeredFlash = initialHighlightedVerse?.let(MushafSearchFlash::take)
    private val offeredPart = offeredFlash?.anchor?.let(HafsAnchor::parse)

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
            askedSurah = initialHighlightedVerse?.let {
                MushafPagePlace(page = initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES), surah = it.surah)
            },
            recentReads = parseRecentReads(repository.getPreferenceSync(KEY_RECENT_READS)),
            renderer = MushafRenderer.fromScript(initialPrefs.mushafScript),
            rewayah = initialPrefs.rewayah,
            // A saved part of a verse is found once the verses are read: the whole verse is not lit first.
            searchHighlightedVerse = initialHighlightedVerse.takeIf { offeredPart == null },
            searchHighlightedWordPositions = offeredFlash?.wordPositions.orEmpty(),
            readingMode = parseReadingModePref(initialSettings.viewMode),
            scrollMode = parseScrollModePref(initialSettings.scrollDirection),
            pageDesign = MushafPageDesign.fromId(initialSettings.pageDesign),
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
            showThemes = initialSettings.showThemes,
            allahNameHighlightColorKey = initialPrefs.allahNameHighlightColorKey
                ?: initialSettings?.allahNameHighlightColor?.toKeyString(),
            lastAllahNameColorKey = initialSettings.allahNameHighlightColor?.toKeyString()
                ?: readLastAllahNameColor(repository),
            wbwInlineEnabled = initialSettings.showWbw,
            wbwShowTranslation = initialPrefs.language != LanguageCode.AR,
            showTranslationsInVerseMode = initialPrefs.language != LanguageCode.AR,
            arabicTextWeight = MushafTextWeight.fromId(initialSettings.arabicTextWeight),
            recitationCheckMistakes = initialSettings.recitationCheckMistakes,
            recitationMistakeHaptics = initialSettings.recitationMistakeHaptics,
            keepScreenOn = initialSettings?.keepScreenAwake ?: true,
            orientationLock = parseOrientationLockPref(repository.getPreferenceSync(KEY_ORIENTATION_LOCK)),
            fontScale = initialSettings?.arabicFontScale ?: 1.0f,
            translationFontScale = initialSettings?.translationFontScale ?: 1.0f,
            transliterationFontScale = repository.getPreferenceSync(RustSettingsBridge.KEY_TRANSLITERATION_FONT_SCALE)
                ?.trim('"')?.toFloatOrNull()?.takeIf { it.isFinite() }?.coerceIn(TRANSLATION_SCALE_RANGE) ?: 1.0f,
            selectedTranslationIds = initialSettings?.activeTranslationIds?.takeIf { it.isNotEmpty() }
                ?: listOf(initialPrefs.translationEditionId),
            mushafRewayatId = initialPlayback.rewayatId,
            playbackRate = initialPlayback.rate,
            savedVerseRepeatCount = initialPlayback.verseRepeatCount,
            savedRangeRepeatCount = initialPlayback.rangeRepeatCount,
            autoPageTurnEnabled = repository.getPreferenceSync(KEY_AUTO_PAGE_TURN)?.toBooleanStrictOrNull()
                ?: true,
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
    private val activePageJobs = mutableMapOf<Int, Job>()
    private val versePageJobs = mutableMapOf<Int, Job>()
    private var rewayahJob: Job? = null
    private var readingAidsJob: Job? = null
    private var lastObservedSettings: FfiAppSettingsSnapshot = initialSettings

    /** Settings are saved in the order they were changed. */
    private val settingsWrites = Mutex()
    private var unsavedFontScale: Float? = null
    private var unsavedTranslationFontScale: Float? = null
    private var fontScaleJob: Job? = null

    /** Last-read and recent-reads updates, in the order the pages were reached. */
    private val placeWrites = Mutex()

    /** The two-page view is on screen, which the window size decides, not [MushafUiState.readingMode]. */
    private var isSpreadVisible = false

    /** The saved rewayah whose text could not be read: Hafs is shown for this session. */
    private var fallbackFrom: RewayahId? = null
    private val readableRewayat = mutableSetOf<RewayahId>()
    private val unitsBySurah = mutableMapOf<Pair<RewayahId, Int>, List<FfiVerseUnit>>()

    init {
        hydrateRustCatalogs()
        observeSharedState()
        observeUnitMarks()
        observePlaybackNotices()
        observeHydration()
        refreshReadingAids()
        observeReadingAids()
        checkStartupRendererResolution()
        loadWindowAround(initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES), forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES))
        }
        rememberPlace(initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES), isNewPlace = true)
        if (offeredPart != null) {
            openSavedPart(offeredPart)
        } else if (initialHighlightedVerse != null) {
            scheduleSearchFlashClear()
        }
    }

    /** A mark on one part of a divided verse names it by the word it starts at (`routeAnchorSelection`). */
    private fun openSavedPart(anchor: HafsAnchor) {
        val rewayah = _uiState.value.rewayah
        viewModelScope.launch {
            openSearchTarget(storedVerseTarget(anchor, rewayah, unitsFor(rewayah, anchor.surah)))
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
            // Mushaf 1440 with another rewayah is the reader's own choice, explained in the settings.
            if (!resolution.hafsOnlyGated) return@launch
            val noticeKey = state.renderer to state.rewayah
            if (lastFallbackNoticeKey != noticeKey) {
                lastFallbackNoticeKey = noticeKey
                emitToast(
                    mapRendererFallbackToast(
                        fallbackReason = resolution.fallbackReason?.takeIf { it.isNotBlank() },
                        hafsOnlyGated = true,
                        rewayah = state.rewayah,
                        fontName = fontLabel(),
                    ),
                )
            }
            val resolvedRenderer = resolution.effectiveRenderer.toAppModel()
            if (resolvedRenderer != _uiState.value.renderer) {
                _uiState.update { it.copy(renderer = resolvedRenderer, pageDataMap = emptyMap()) }
                loadWindowAround(_uiState.value.currentPage, forceReload = true)
            }
        }
    }

    /** The bundled files are still being copied on the first launch: load again once they are there. */
    private fun observeHydration() {
        viewModelScope.launch {
            if (!repository.isHydrated.value) {
                repository.isHydrated.first { it }
                reloadEverything()
            }
        }
        viewModelScope.launch {
            repository.engineEvents.collect { event ->
                // A downloaded catalogue has reciters and recordings the one before it lacks.
                if (event is FfiEngineEvent.CatalogUpdated) hydrateRustCatalogs()
                if (event !is FfiEngineEvent.AssetsHydrated) return@collect
                val state = _uiState.value
                val isPageMissing = state.pageDataMap[state.currentPage]?.decorations == null
                if (isPageMissing || fallbackFrom != null ||
                    state.failedVersePages.isNotEmpty() || state.mushafReciters.isEmpty()
                ) {
                    reloadEverything()
                }
            }
        }
    }

    private fun reloadEverything() {
        unitsBySurah.clear()
        hydrateRustCatalogs()
        // The files are new: the saved rewayah shown as Hafs until now may be there.
        fallbackFrom?.let { saved ->
            fallbackFrom = null
            _uiState.update {
                it.copy(
                    rewayah = saved,
                    pageDataMap = emptyMap(),
                    verseEntriesByPage = emptyMap(),
                    joinedHafsVerses = emptyMap(),
                )
            }
        }
        reloadPages()
        rememberPlace(_uiState.value.currentPage, isNewPlace = true)
    }

    /** Loads the page on screen again, after its text could not be read. */
    fun reloadPages() {
        val page = _uiState.value.currentPage
        loadWindowAround(page, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(page)
        }
    }

    /** The player's display options and Settings change them too, also while the reader stays on screen. */
    private fun observeReadingAids() {
        viewModelScope.launch {
            repository.observeReadingAids().drop(1).collect { refreshReadingAids() }
        }
    }

    /** Reads the translations and tafsirs on the phone again, as some may have been downloaded or removed. */
    fun refreshDownloadedEditions() {
        viewModelScope.launch {
            val translations = repository.getAvailableTranslations()
            val tafaseer = repository.getAvailableTafaseer()
            val previous = _uiState.value
            if (translations == previous.availableTranslations && tafaseer == previous.availableTafaseer) {
                return@launch
            }
            _uiState.update { it.copy(availableTranslations = translations, availableTafaseer = tafaseer) }
            // The list's text changes with the editions; before the first list of them it is already right.
            val editionsChanged = previous.availableTranslations.isNotEmpty() &&
                translations != previous.availableTranslations
            if (editionsChanged && previous.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
                refreshVerseByVerseEntries(_uiState.value.currentPage)
            }
        }
    }

    /** Reads the options of the current language again, as Settings may have changed them. */
    fun refreshReadingAids() {
        val language = _uiState.value.language
        readingAidsJob?.cancel()
        readingAidsJob = viewModelScope.launch {
            // After the reader's own changes that are still being saved.
            val saved = settingsWrites.withLock { readingAidsStore?.load(language) }
            val showsEnglish = language != LanguageCode.AR
            _uiState.update {
                it.copy(
                    showTranslationsInVerseMode = saved?.showTranslation ?: showsEnglish,
                    showTransliteration = saved?.showTransliteration ?: false,
                    wbwShowTranslation = saved?.wbwShowTranslation ?: showsEnglish,
                    wbwShowTransliteration = saved?.wbwShowTransliteration ?: false,
                )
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

    /** The marks of the pages at hand, by the verses of the rewayah on screen. */
    private fun observeUnitMarks() {
        val source = unitMarksSource ?: return
        val places = _uiState
            .map { Triple(it.rewayah, it.script, activeWindowFor(it.currentPage, it.readingMode)) }
            .distinctUntilChanged()
        viewModelScope.launch {
            combine(
                places,
                repository.observeBookmarks().distinctUntilChanged(),
                repository.observeHighlights().distinctUntilChanged(),
                repository.observeNotes().distinctUntilChanged(),
            ) { place, _, highlights, _ -> place to highlights }.collectLatest { (place, highlights) ->
                val (rewayah, script, pages) = place
                val marks = if (rewayah == RewayahId.HAFS) null else readUnitMarks(source, rewayah, script, pages, highlights)
                _uiState.update { if (it.rewayah == rewayah) it.copy(unitMarks = marks) else it }
            }
        }
    }

    private suspend fun readUnitMarks(
        source: MushafUnitMarksSource,
        rewayah: RewayahId,
        script: MushafScript,
        pages: Set<Int>,
        highlights: List<VerseHighlight>,
    ): MushafUnitMarks? {
        val surahs = pages.mapNotNull { page -> orNull { repository.getPageBounds(script, page) } }
            .flatMapTo(sortedSetOf()) { it.firstVerse.surah.toInt()..it.lastVerse.surah.toInt() }
        var all = MushafUnitMarks(rewayah)
        for (surah in surahs) {
            val units = unitsFor(rewayah, surah)
            val marks = source.marksOf(rewayah, surah)
            if (units.isEmpty() || marks == null) return null
            all += mushafUnitMarks(marks, units, highlights, rewayah)
        }
        return all
    }

    private fun observeSharedState() {
        viewModelScope.launch {
            val bookmarksFlow = repository.observeBookmarks()
                .distinctUntilChanged()
                .map { list ->
                    BookmarkProjection(
                        items = list,
                        verseKeys = list.mapTo(HashSet(list.size)) { it.verseKey },
                        hafsVerseKeys = list.shownIn(RewayahId.HAFS) { it.anchor }.mapTo(HashSet()) { it.verseKey },
                    )
                }
            val highlightsFlow = repository.observeHighlights().distinctUntilChanged()
            val notesFlow = repository.observeNotes().distinctUntilChanged()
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
                    highlights = @Suppress("UNCHECKED_CAST") (values[3] as List<VerseHighlight>),
                    notes = @Suppress("UNCHECKED_CAST") (values[4] as List<VerseNote>),
                    audio = values[5] as MushafAudioSlice,
                )
            }.collect { observed ->
                val prefs = observed.prefs
                val settings = observed.settings
                val audio = observed.audio

                val nextRenderer = MushafRenderer.fromScript(prefs.mushafScript)
                if (prefs.rewayah != fallbackFrom) fallbackFrom = null
                val nextRewayah = if (fallbackFrom != null) RewayahId.HAFS else prefs.rewayah
                val playingUnits = playingUnits(audio, nextRewayah)
                // Read after every suspension: the reader can change things meanwhile.
                val previous = _uiState.value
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
                // A size still being dragged is newer than the one the settings report.
                val nextFontScale = unsavedFontScale ?: settings?.arabicFontScale ?: previous.fontScale
                val nextTranslationFontScale = unsavedTranslationFontScale
                    ?: settings?.translationFontScale
                    ?: previous.translationFontScale
                val nextTranslationIds = settings?.activeTranslationIds?.takeIf { it.isNotEmpty() }
                    ?: previous.selectedTranslationIds

                // The options shared with Settings change here only when Settings changed them: the
                // reader's own choice shows at once, before it is saved.
                val before = lastObservedSettings
                val now = settings ?: before
                lastObservedSettings = now
                val nextReadingMode = if (now.viewMode != before.viewMode) {
                    readingModeFor(now.viewMode, previous.readingMode)
                } else {
                    previous.readingMode
                }
                val nextShowThemes = if (now.showThemes != before.showThemes) now.showThemes else previous.showThemes
                val nextWbwInline = if (now.showWbw != before.showWbw) now.showWbw else previous.wbwInlineEnabled

                val translationsChanged = previous.selectedTranslationIds != nextTranslationIds
                val themeChanged = previous.activeReadingThemeId != nextThemeId
                val layoutChanged = previous.renderer != nextRenderer ||
                    previous.rewayah != nextRewayah ||
                    previous.tajweedEnabled != nextTajweed ||
                    previous.showRewayahDiffs != nextRewayahDiffs ||
                    previous.allahNameHighlightColorKey != nextAllahKey ||
                    previous.showThemes != nextShowThemes ||
                    previous.language != prefs.language ||
                    themeChanged

                val textChanged = previous.renderer != nextRenderer || previous.rewayah != nextRewayah
                val activeVerse = audio.activeVerses.firstOrNull()
                val isPlaying = audio.isPlaying
                val isActive = audio.isActive

                _uiState.update { state ->
                    state.copy(
                        renderer = nextRenderer,
                        rewayah = nextRewayah,
                        activeReadingThemeId = nextThemeId,
                        tajweedEnabled = nextTajweed,
                        showRewayahDiffs = nextRewayahDiffs,
                        allahNameHighlightColorKey = nextAllahKey,
                        keepScreenOn = nextKeepScreenOn,
                        lastAllahNameColorKey = nextAllahKey ?: state.lastAllahNameColorKey,
                        readingMode = nextReadingMode,
                        scrollMode = if (now.scrollDirection != before.scrollDirection) {
                            parseScrollModePref(now.scrollDirection)
                        } else {
                            state.scrollMode
                        },
                        pageDesign = if (now.pageDesign != before.pageDesign) {
                            MushafPageDesign.fromId(now.pageDesign)
                        } else {
                            state.pageDesign
                        },
                        arabicTextWeight = if (now.arabicTextWeight != before.arabicTextWeight) {
                            MushafTextWeight.fromId(now.arabicTextWeight)
                        } else {
                            state.arabicTextWeight
                        },
                        showThemes = nextShowThemes,
                        wbwInlineEnabled = nextWbwInline,
                        recitationCheckMistakes = now.recitationCheckMistakes,
                        recitationMistakeHaptics = now.recitationMistakeHaptics,
                        fontScale = nextFontScale,
                        translationFontScale = nextTranslationFontScale,
                        selectedTranslationIds = nextTranslationIds,
                        language = prefs.language,
                        mushafRewayatId = selectedRewayatId(state.availableReciters),
                        bookmarkedVerses = if (nextRewayah == RewayahId.HAFS) {
                            observed.bookmarks.hafsVerseKeys
                        } else {
                            observed.bookmarks.verseKeys
                        },
                        bookmarks = observed.bookmarks.items,
                        highlightsByVerse = observed.highlights.shownIn(nextRewayah) { it.anchor }.associateBy { it.verseKey },
                        notedVerses = observed.notes.shownIn(nextRewayah) { it.anchor }.mapTo(HashSet()) { it.verseKey },
                        activePlayingVerses = audio.activeVerses,
                        playingUnitKeys = playingUnits.mapTo(LinkedHashSet()) { it.key },
                        playingWordIds = playingUnits.flatMapTo(HashSet()) {
                            it.firstWordId.toLong()..it.lastWordId.toLong()
                        },
                        playingBasmalaSurah = audio.basmalaSurah,
                        joinedHafsVerses = if (state.rewayah == nextRewayah) state.joinedHafsVerses else emptyMap(),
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
                        verseEntriesByPage = if (textChanged) emptyMap() else state.verseEntriesByPage,
                    )
                }

                if (previous.language != prefs.language) refreshReadingAids()
                val page = _uiState.value.currentPage
                if (layoutChanged) {
                    loadWindowAround(page, forceReload = true)
                } else if (previous.readingMode != nextReadingMode) {
                    loadWindowAround(page, forceReload = false)
                }
                if (nextReadingMode == MushafReadingMode.VERSE_BY_VERSE &&
                    (
                        layoutChanged || translationsChanged ||
                            previous.readingMode != nextReadingMode ||
                            previous.wbwInlineEnabled != nextWbwInline
                        )
                ) {
                    refreshVerseByVerseEntries(page)
                }

                // Playing again returns to the verse being recited, wherever the reader paged to.
                if (!isPlaying) lastAutoTurnVerse = null

                // Follow-along auto-page-turn when playback crosses onto a new page
                if (
                    isPlaying &&
                    _uiState.value.autoPageTurnEnabled &&
                    activeVerse != null &&
                    activeVerse != lastAutoTurnVerse
                ) {
                    lastAutoTurnVerse = activeVerse
                    val versePage = orNull { repository.getPageForVerse(activeVerse, _uiState.value.script) }
                    if (versePage != null && versePage != _uiState.value.currentPage) {
                        turnToPage(versePage)
                    }
                }

                // Exact develop-ref `usePlayingRewayahObserver` (`A-MS-06`):
                // Suppresses first restored observation; announces subsequent playing-track rewayah
                // transitions with `content:toasts.nowReading` / `content:toasts.showingInHafs`.
                observePlayingTrackRewayahTransition(audio)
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
        var lastError = initial.errorMessage
        // One that only another reciter clears stays on the bar, as React Native keeps it.
        var lastMushafError = initial.mushafPlaybackError
            ?.takeIf { it.canRetry || initial.mushafState?.active == true }
        viewModelScope.launch {
            playerBridge.uiState.collect { ps ->
                val session = ps.mushafState?.takeIf { it.active }
                val mushafError = ps.mushafPlaybackError
                val failure = ps.playbackFailureNotice
                val error = ps.errorMessage
                val notice = ps.activeNotice
                val isNewFailure = (failure != null && failure != lastFailure) || (error != null && error != lastError)
                if (mushafError != null && mushafError != lastMushafError) {
                    showMushafError(mushafError, isSessionActive = session != null)
                } else if (isNewFailure) {
                    // Not named by the Mushaf player, or not yet: then its own message replaces this one.
                    emitToast(
                        i18nKey = "player:playback.failedTitle",
                        fallback = "Couldn't play this recitation",
                    )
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
                val isErrorDismissed = mushafError == null && lastMushafError?.canRetry == false
                if ((session != null || isErrorDismissed) && _uiState.value.playbackError != null) {
                    _uiState.update { it.copy(playbackError = null) }
                }
                lastFailure = failure
                lastNotice = notice
                lastError = error
                lastMushafError = mushafError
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
            rewayatId = session?.rewayatId,
            ownEntryKey = session
                ?.takeIf { it.numberingMode == FfiTimingNumberingMode.RIWAYAH }
                ?.let { "${it.currentSurah}:${it.currentAyah}" },
            basmalaSurah = session?.takeIf { it.inBasmalaIntro }?.currentSurah?.toInt(),
        )
    }

    private fun verseKeyOrNull(surah: UShort?, ayah: UShort?): VerseKey? =
        if (surah != null && ayah != null) VerseKey(surah.toInt(), ayah.toInt()) else null

    /**
     * A load failure may clear on another try: a notice, and Play stays. Only another reciter helps
     * with the rest, so the idle bar offers that instead; a running session has no idle bar.
     */
    private fun showMushafError(error: MushafPlaybackError, isSessionActive: Boolean) {
        val fallback = when (error) {
            MushafPlaybackError.TIMESTAMPS_UNAVAILABLE ->
                "Timestamps unavailable for this reciter on this surah. Try a different reciter."
            MushafPlaybackError.TIMESTAMPS_LOAD_FAILED ->
                "Couldn't load the verse timings. Check your internet connection and try again."
            MushafPlaybackError.AUDIO_LOAD_FAILED ->
                "Couldn't play the audio for this surah. Check your internet connection and try again."
            MushafPlaybackError.VERSE_TIMING_UNAVAILABLE ->
                "Verse-by-verse playback isn't available for this reciter on this surah. Try a different reciter."
        }
        if (error.canRetry || isSessionActive) {
            emitToast(
                i18nKey = "reader:playback.unavailable",
                fallback = "Playback unavailable",
                subtitle = repository.localizedString("reader", error.messageKey.substringAfter(':'), fallback),
            )
            return
        }
        _uiState.update { state ->
            state.copy(
                playbackError = MushafToastMessage(i18nKey = error.messageKey, fallback = fallback),
                // The bar now says what a notice of the same failure said a moment ago.
                toast = state.toast?.takeUnless {
                    it.i18nKey == "player:playback.failedTitle" || it.i18nKey == "reader:playback.unavailable"
                },
            )
        }
    }

    private suspend fun unitsFor(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> =
        unitsBySurah[rewayah to surah]
            ?: orNull { repository.rewayahVerseUnitsForSurah(rewayah, surah) }.orEmpty().also {
                if (it.isNotEmpty()) unitsBySurah[rewayah to surah] = it
            }

    /**
     * The verses of [rewayah] being recited: exactly the reciter's own when he recites it in its own
     * numbering, else every verse holding a Hafs verse he recites (`playbackBandUnitKeys`). Empty in Hafs.
     */
    private suspend fun playingUnits(audio: MushafAudioSlice, rewayah: RewayahId): List<FfiVerseUnit> {
        val surah = audio.surah
        if (rewayah == RewayahId.HAFS || surah == null || audio.activeVerses.isEmpty()) return emptyList()
        val units = unitsFor(rewayah, surah)
        if (audio.ownEntryKey != null && recordingRewayah(audio.rewayatId) == rewayah) {
            units.firstOrNull { it.key == audio.ownEntryKey }?.let { return listOf(it) }
        }
        val hafsKeys = audio.activeVerses.mapTo(HashSet()) { it.asKeyString() }
        return units.filter { unit -> unit.hafsKeys.any(hafsKeys::contains) }
    }

    private fun recordingRewayah(rewayatId: String?): RewayahId? =
        _uiState.value.availableReciters.firstNotNullOfOrNull { reciter ->
            reciter.rewayat.firstOrNull { it.id == rewayatId }
        }?.rewayahId

    private suspend fun observePlayingTrackRewayahTransition(
        audio: MushafAudioSlice,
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
            emitToast(
                i18nKey = "content:toasts.nowReading",
                fallback = "Now reading",
                subtitle = shortLabel(resolvedRewayah),
            )
        }
    }

    /**
     * Resolves a playing track's `(reciterId, rewayahId)` to `(RewayahId, isFallback)` matching
     * `develop-ref/hooks/useCurrentTrackRewayah.ts:40-54`:
     * 1. First look up `(reciterId, streamUuid)` in the reciter catalog (availableReciters or
     *    `repository.getReciter(reciterId)`) and trust Rust's `ReciterRewayah.rewayahId`
     *    (`CatalogRewayahStream.mushaf_rewayah`).
     * 2. Only when no catalog stream matches, let Rust read it as a name.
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
        val matched = repository.bundledRewayahNamed(rawRewayah)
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

    /** The reader scrolled to [pageNumber]. */
    fun onPageSettled(pageNumber: Int) = moveToPage(pageNumber, PageMove.SCROLL)

    /** A spread shows two pages: the one being read stays current while its spread is on screen. */
    fun onSpreadSettled(rightPage: Int) {
        val current = _uiState.value.currentPage
        if (current != rightPage && current != rightPage + 1) onPageSettled(rightPage)
    }

    /** Goes on to a page near by: the place being read moves along. */
    fun turnToPage(pageNumber: Int) = moveToPage(pageNumber, PageMove.TURN)

    fun jumpToPage(
        pageNumber: Int,
        highlightVerse: VerseKey? = null,
        highlightWordPositions: Set<Int> = emptySet(),
        highlightUnit: FfiVerseUnit? = null,
    ) {
        _uiState.update {
            it.copy(
                searchHighlightedVerse = highlightVerse,
                searchHighlightedWordPositions = highlightWordPositions,
                searchHighlightedUnitKey = highlightUnit?.key,
                // The words found, when they are known; else the whole verse, which can be part of a
                // Hafs verse or several of them.
                searchHighlightedWordIds = if (highlightUnit != null && highlightWordPositions.isEmpty()) {
                    (highlightUnit.firstWordId.toLong()..highlightUnit.lastWordId.toLong()).toSet()
                } else {
                    emptySet()
                },
            )
        }
        moveToPage(pageNumber, PageMove.JUMP, askedSurah = highlightVerse?.surah)
        if (highlightVerse != null) {
            scheduleSearchFlashClear()
        }
    }

    private enum class PageMove { SCROLL, TURN, JUMP, RESUME }

    private fun moveToPage(pageNumber: Int, move: PageMove, askedSurah: Int? = null) {
        val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        val previousPage = _uiState.value.currentPage
        _uiState.update {
            it.copy(
                currentPage = clamped,
                askedSurah = askedSurah?.let { surah -> MushafPagePlace(clamped, surah) }
                    ?: it.askedSurah?.takeIf { asked -> asked.page == clamped },
                jumpCount = if (move == PageMove.SCROLL) it.jumpCount else it.jumpCount + 1,
                isJumpAnimated = move == PageMove.TURN,
                jumpPage = if (move == PageMove.SCROLL) it.jumpPage else clamped,
            )
        }
        loadWindowAround(clamped, forceReload = false)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(clamped, forceReload = false)
        }
        if (move != PageMove.SCROLL || previousPage != clamped) {
            rememberPlace(clamped, isNewPlace = move == PageMove.JUMP)
        }
    }

    /**
     * Saves [page] as last read, on opening the reader too, and keeps the recent reads: a new place
     * leaves the old one in the list, a page turn moves the place being read.
     */
    private fun rememberPlace(page: Int, isNewPlace: Boolean) {
        viewModelScope.launch {
            placeWrites.withLock {
                val openedSurah = _uiState.value.askedSurah?.takeIf { it.page == page }?.surah
                orNull { repository.setLastReadPage(page, openedSurah) }
                val bounds = orNull { repository.getPageBounds(_uiState.value.script, page) } ?: return@withLock
                val place = MushafPagePlace(
                    page = page,
                    surah = bounds.lastVerse.surah.toInt(),
                    juz = bounds.juz.toInt().takeIf { it > 0 },
                )
                val read = MushafRecentRead(place.surah, page, System.currentTimeMillis())
                val reads = _uiState.value.recentReads
                val nextReads = if (isNewPlace) reads.withNewPlace(read) else reads.withPlaceMovedTo(read)
                _uiState.update {
                    it.copy(
                        pagePlace = if (it.currentPage == page) place else it.pagePlace,
                        recentReads = nextReads,
                    )
                }
                if (nextReads != reads) saveRecentReads(nextReads)
            }
        }
    }

    private suspend fun saveRecentReads(reads: List<MushafRecentRead>) {
        orNull { repository.setPreference(KEY_RECENT_READS, reads.toRecentReadsJson()) }
    }

    /** Returns to the place at [index] of the recent reads and goes on from there. */
    fun resumeRead(index: Int) {
        viewModelScope.launch {
            val page = placeWrites.withLock {
                val reads = _uiState.value.recentReads
                val read = reads.getOrNull(index) ?: return@launch
                val nextReads = reads.withResumed(index, System.currentTimeMillis())
                _uiState.update { it.copy(recentReads = nextReads) }
                saveRecentReads(nextReads)
                read.page
            }
            moveToPage(page, PageMove.RESUME)
        }
    }

    fun clearRecentReads() {
        viewModelScope.launch {
            placeWrites.withLock {
                _uiState.update { it.copy(recentReads = emptyList()) }
                saveRecentReads(emptyList())
            }
        }
    }

    fun jumpToSurah(surahId: Int) {
        viewModelScope.launch {
            val page = orNull { repository.getPageForVerse(VerseKey(surahId, 1), _uiState.value.script) }
                ?: return@launch
            _uiState.update { it.withoutSearchHighlight() }
            moveToPage(page, PageMove.JUMP, askedSurah = surahId)
        }
    }

    fun jumpToVerse(verseKey: VerseKey) {
        viewModelScope.launch {
            val page = orNull { repository.getPageForVerse(verseKey, _uiState.value.script) } ?: return@launch
            jumpToPage(page, highlightVerse = verseKey)
        }
    }

    /**
     * Opens a verse found in the search, a saved search or a bookmark: in the rewayah it belongs to, and
     * on the page that holds its words, which can be the one after its Hafs verse starts.
     */
    fun openSearchTarget(target: MushafVerseTarget) {
        rewayahJob?.cancel()
        rewayahJob = viewModelScope.launch {
            if (target.rewayah != _uiState.value.rewayah) switchRewayah(target.rewayah, isForVerse = true)
            // When its rewayah could not be read, the verse opens in the one on screen.
            val unit = target.unit.takeIf { target.rewayah == _uiState.value.rewayah }
            val page = pageOf(target, unit) ?: return@launch
            jumpToPage(
                page,
                highlightVerse = target.verseKey,
                highlightWordPositions = target.flashPositions,
                highlightUnit = unit,
            )
        }
    }

    private suspend fun pageOf(target: MushafVerseTarget, unit: FfiVerseUnit?): Int? {
        val state = _uiState.value
        val firstPage = orNull { repository.getPageForVerse(target.verseKey, state.script) } ?: return null
        val position = target.flashPositions.minOrNull()
        val wordId = unit?.firstWordId?.toLong()
        if (position == null && wordId == null) return firstPage
        for (page in firstPage..(firstPage + 1).coerceAtMost(TOTAL_MUSHAF_PAGES)) {
            val lines = orNull { repository.getMushafPage(page, state.script, state.rewayah) }?.lines.orEmpty()
            val isHere = lines.any { line ->
                line.words.any { word ->
                    if (position != null) {
                        word.verseKey == target.verseKey && word.position == position
                    } else {
                        word.id == wordId
                    }
                }
            }
            if (isHere) return page
        }
        return firstPage
    }

    fun jumpToJuz(juzNumber: Int) {
        viewModelScope.launch {
            val page = orNull { repository.getPageForJuz(juzNumber.coerceIn(1, 30), _uiState.value.script) }
                ?: return@launch
            jumpToPage(page)
        }
    }

    /** The screen shows two facing pages: the window then holds the neighbouring spreads. */
    fun setSpreadVisible(visible: Boolean) {
        if (isSpreadVisible == visible) return
        isSpreadVisible = visible
        loadWindowAround(_uiState.value.currentPage, forceReload = false)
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
            val selectedUnits = if (rewayah == RewayahId.HAFS) emptyList() else selection.units.map { it.key }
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
                    selectedUnitKeys = selectedUnits,
                    selectedWordIds = unitWordIds,
                    selectedWordPosition = null, // null -> opens Actions Hub
                    wordStudyOnly = false,
                )
            }
        }
    }

    /** Opens `VerseActionsSheet` (Actions Hub) for a row of the verse list. */
    fun openVerseActions(row: VerseByVerseDisplayEntry.VerseRow) {
        openVerseActions(row.verseKey, row.hafsVerseKeys(), row.readingVerse.unitKey)
    }

    /** [selection] holds every Hafs verse of the row; [unitKey] names its verse in the shown rewayah. */
    fun openVerseActions(
        verseKey: VerseKey,
        selection: Set<VerseKey> = setOf(verseKey),
        unitKey: String? = null,
    ) {
        _uiState.update {
            it.copy(
                selectedVerse = verseKey,
                selectedVerseKeys = selection,
                selectedUnitKeys = it.unitKeys(unitKey ?: it.onlyRowWith(selection)?.readingVerse?.unitKey),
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
        val position = wordPosition.coerceAtLeast(1)
        _uiState.update { state ->
            val row = if (wordStudyOnly) null else state.rowWithWord(verseKey, position)
            state.copy(
                selectedVerse = verseKey,
                selectedVerseKeys = setOf(verseKey),
                selectedUnitKeys = state.unitKeys(row?.readingVerse?.unitKey),
                selectedWordIds = emptySet(),
                selectedWordPosition = position,
                wordStudyOnly = wordStudyOnly,
            )
        }
    }

    private fun MushafUiState.unitKeys(unitKey: String?): List<String> =
        if (rewayah == RewayahId.HAFS) emptyList() else listOfNotNull(unitKey)

    private fun MushafUiState.verseRows(): List<VerseByVerseDisplayEntry.VerseRow> =
        verseByVerseEntries.filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()

    /** The row holding exactly [verses], when no other row shares them. */
    private fun MushafUiState.onlyRowWith(verses: Set<VerseKey>): VerseByVerseDisplayEntry.VerseRow? =
        if (rewayah == RewayahId.HAFS) null else verseRows().filter { it.hafsVerseKeys() == verses }.singleOrNull()

    private fun MushafUiState.rowWithWord(verseKey: VerseKey, position: Int): VerseByVerseDisplayEntry.VerseRow? =
        verseRows().firstOrNull { row ->
            row.readingVerse.words.any {
                it.qulPosition.toInt() == position && it.verseKey.toAppModel() == verseKey
            }
        }

    fun dismissVerseSelection() {
        _uiState.update {
            it.copy(
                selectedVerse = null,
                selectedVerseKeys = emptySet(),
                selectedUnitKeys = emptyList(),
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
            // The two-page view follows the window, so it is saved as the page view.
            saveSettings(
                appSettingsPatch().copy(viewMode = if (mode == MushafReadingMode.VERSE_BY_VERSE) mode.id else "mushaf"),
            )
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
            saveSettings(appSettingsPatch().copy(scrollDirection = mode.id))
        }
    }

    fun setPageDesign(design: MushafPageDesign) {
        _uiState.update { it.copy(pageDesign = design) }
        viewModelScope.launch {
            saveSettings(appSettingsPatch().copy(pageDesign = design.id))
        }
    }

    private suspend fun saveSettings(patch: FfiAppSettingsPatch) {
        settingsWrites.withLock { repository.updateAppSettings(patch) }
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
            if (mode == AppearanceMode.SYSTEM && !catalog.isEmpty) {
                // System goes back to the theme saved for that side; it does not replace it.
                catalog.resolve(
                    readingThemeId = settings.readingThemeId,
                    darkReadingThemeId = settings.darkReadingThemeId,
                    wantDark = newDark,
                ).id
            } else if (!catalog.isEmpty) {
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
                saveSettings(patch)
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
            saveSettings(patch)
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
                    params = mapOf("font" to fontLabel()),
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
            reloadPages()
        }
    }

    /**
     * Switches between all 8 supported Rewayat. If currently on `dk_indopak` (Hafs-only),
     * automatically gates back to `dk_v2` via Rust `resolveMushafRenderer` and emits a notice toast.
     * A rewayah whose text cannot be read is not chosen: the one on screen stays.
     */
    fun setRewayah(rewayah: RewayahId) {
        rewayahJob?.cancel()
        rewayahJob = viewModelScope.launch { switchRewayah(rewayah) }
    }

    /** [isForVerse]: the switch only serves to open a verse saved in that rewayah. */
    private suspend fun switchRewayah(rewayah: RewayahId, isForVerse: Boolean = false) {
        val before = _uiState.value
        // Hafs was only standing in for the saved rewayah: choosing it is a change, as it is now saved.
        val isKeepingHafs = fallbackFrom != null && rewayah == RewayahId.HAFS
        val resolution = repository.resolveMushafRenderer(before.renderer, rewayah)
        val nextRenderer = if (resolution.hafsOnlyGated) MushafRenderer.DK_V2 else before.renderer
        if (rewayah != before.rewayah && repository.isHydrated.value) {
            val script = nextRenderer.effectiveFor(rewayah).toMushafScript()
            val page = orNull { repository.getMushafPage(before.currentPage, script, rewayah) }
            if (page == null || page.lines.isEmpty()) {
                emitToast(
                    i18nKey = "settings:mushafSettings.fallback.title",
                    fallback = "Couldn't load ${rewayah.shortLabel}",
                    params = mapOf("rewayah" to shortLabel(rewayah)),
                    subtitle = rewayahNotice("stillShowing", "Still showing {{rewayah}}.", before.rewayah),
                )
                return
            }
        }
        if (isForVerse) {
            emitToast(
                i18nKey = "reader:savedRewayah.opening",
                fallback = "Opening in ${rewayah.shortLabel}",
                params = mapOf("rewayah" to shortLabel(rewayah)),
            )
        } else if (resolution.hafsOnlyGated) {
            emitToast(
                i18nKey = "reader:savedRewayah.fontChanged",
                fallback = "IndoPak shows Hafs only, so the font is now Madani 1421.",
                params = mapOf("font" to fontLabel()),
            )
        } else if (resolution.usesDkFallback) {
            emitToast(
                i18nKey = "settings:mushafSettings.qcfOtherRewayat",
                fallback = "Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in Madani 1421.",
                params = mapOf("font" to fontLabel()),
            )
        } else if (rewayah != before.rewayah || isKeepingHafs) {
            emitToast(
                i18nKey = "settings:mushafSettings.rewayahNotice.nowReading",
                fallback = "Now reading",
                subtitle = shortLabel(rewayah),
            )
        }
        fallbackFrom = null
        _uiState.update {
            it.withoutSearchHighlight().copy(
                rewayah = rewayah,
                renderer = nextRenderer,
                pageDataMap = emptyMap(),
                verseEntriesByPage = emptyMap(),
                joinedHafsVerses = emptyMap(),
            )
        }
        reloadPages()
        repository.updatePreferences {
            it.copy(
                rewayah = rewayah,
                mushafScript = nextRenderer.toMushafScript(),
            )
        }
    }

    private fun shortLabel(rewayah: RewayahId): String = repository.localizedString(
        "content",
        "rewayah.short.${rewayah.canonicalSlug}",
        if (_uiState.value.language.isRtl) rewayah.arabicName else rewayah.shortLabel,
    )

    /** The name of the font that stands in for one without the rewayah. */
    private fun fontLabel(): String =
        repository.localizedString("settings", "mushafSettings.fonts.dkV2.label", "Madani 1421")

    private fun rewayahNotice(key: String, fallback: String, shown: RewayahId): String = repository
        .localizedString("settings", "mushafSettings.rewayahNotice.$key", fallback)
        .replace("{{rewayah}}", shortLabel(shown))

    /**
     * The saved rewayah cannot be read: Hafs is shown for this session, and the choice is kept for the
     * next one. A rewayah that was readable before is only missing this page.
     */
    private fun showHafsInstead(rewayah: RewayahId) {
        if (rewayah == RewayahId.HAFS || rewayah in readableRewayat || _uiState.value.rewayah != rewayah) return
        fallbackFrom = rewayah
        _uiState.update {
            it.copy(
                rewayah = RewayahId.HAFS,
                pageDataMap = emptyMap(),
                verseEntriesByPage = emptyMap(),
                joinedHafsVerses = emptyMap(),
            )
        }
        emitToast(
            i18nKey = "settings:mushafSettings.fallback.title",
            fallback = "Couldn't load ${rewayah.shortLabel}",
            params = mapOf("rewayah" to shortLabel(rewayah)),
            subtitle = rewayahNotice("showingInstead", "Showing {{rewayah}} instead.", RewayahId.HAFS),
        )
        reloadPages()
    }

    fun setTajweedEnabled(enabled: Boolean) {
        _uiState.update { it.copy(tajweedEnabled = enabled, pageDataMap = emptyMap()) }
        viewModelScope.launch {
            saveSettings(buildSettingsPatch(tajweedEnabled = enabled))
        }
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    fun setShowRewayahDiffs(enabled: Boolean) {
        _uiState.update { it.copy(showRewayahDiffs = enabled, pageDataMap = emptyMap()) }
        viewModelScope.launch {
            saveSettings(buildSettingsPatch(rewayahHighlightsEnabled = enabled))
        }
        reloadPages()
    }

    fun setShowThemes(enabled: Boolean) {
        _uiState.update { it.copy(showThemes = enabled, pageDataMap = emptyMap()) }
        viewModelScope.launch {
            saveSettings(appSettingsPatch().copy(showThemes = enabled))
        }
        reloadPages()
    }

    /** Sets Allah/Rabb divine-name highlight swatch (`"gold"`/`"emerald"`/`"blue"`/`"rose"` or `null` for Off). */
    fun setAllahNameHighlightColor(colorKey: String?) {
        _uiState.update {
            it.copy(
                allahNameHighlightColorKey = colorKey,
                lastAllahNameColorKey = colorKey ?: it.lastAllahNameColorKey,
                pageDataMap = emptyMap(),
            )
        }
        viewModelScope.launch {
            // The setting first: a second tap must not be saved before this one.
            saveSettings(
                buildSettingsPatch(
                    setAllahNameHighlight = true,
                    allahNameHighlightColor = colorKey?.toFfiAllahHighlightColorOrNull(),
                ),
            )
            if (colorKey != null) repository.setPreference(KEY_LAST_ALLAH_NAME_COLOR, colorKey)
        }
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    fun setWbwInlineEnabled(enabled: Boolean) {
        _uiState.update { it.copy(wbwInlineEnabled = enabled) }
        viewModelScope.launch {
            saveSettings(appSettingsPatch().copy(showWbw = enabled))
        }
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }

    fun setWbwShowTranslation(show: Boolean) {
        _uiState.update { it.copy(wbwShowTranslation = show) }
        saveReadingAids(FfiReadingAidsPatch(wbwShowTranslation = show))
    }

    fun setWbwShowTransliteration(show: Boolean) {
        _uiState.update { it.copy(wbwShowTransliteration = show) }
        saveReadingAids(FfiReadingAidsPatch(wbwShowTransliteration = show))
    }

    fun setShowTranslationsInVerseMode(show: Boolean) {
        _uiState.update { it.copy(showTranslationsInVerseMode = show) }
        saveReadingAids(FfiReadingAidsPatch(showTranslation = show))
    }

    fun setShowTransliteration(show: Boolean) {
        _uiState.update { it.copy(showTransliteration = show) }
        saveReadingAids(FfiReadingAidsPatch(showTransliteration = show))
    }

    private fun saveReadingAids(patch: FfiReadingAidsPatch) {
        val store = readingAidsStore ?: return
        val language = _uiState.value.language
        viewModelScope.launch {
            settingsWrites.withLock { store.update(language, patch) }
        }
    }

    fun setFontScale(scale: Float) {
        val clamped = scale.coerceIn(0.75f, 1.80f)
        unsavedFontScale = clamped
        _uiState.update { it.copy(fontScale = clamped) }
        saveFontScales()
    }

    fun setTranslationFontScale(scale: Float) {
        val clamped = scale.coerceIn(TRANSLATION_SCALE_RANGE)
        unsavedTranslationFontScale = clamped
        _uiState.update { it.copy(translationFontScale = clamped) }
        saveFontScales()
    }

    /** A dragged slider reports many sizes: while one is being saved only the newest waits. */
    private fun saveFontScales() {
        if (fontScaleJob?.isActive == true) return
        fontScaleJob = viewModelScope.launch {
            while (unsavedFontScale != null || unsavedTranslationFontScale != null) {
                val arabic = unsavedFontScale
                val translation = unsavedTranslationFontScale
                saveSettings(buildSettingsPatch(arabicFontScale = arabic, translationFontScale = translation))
                if (unsavedFontScale == arabic) unsavedFontScale = null
                if (unsavedTranslationFontScale == translation) unsavedTranslationFontScale = null
            }
        }
    }

    fun setTransliterationFontScale(scale: Float) {
        val clamped = scale.coerceIn(TRANSLATION_SCALE_RANGE)
        _uiState.update { it.copy(transliterationFontScale = clamped) }
        viewModelScope.launch {
            settingsWrites.withLock {
                repository.setPreference(RustSettingsBridge.KEY_TRANSLITERATION_FONT_SCALE, clamped.toString())
            }
        }
    }

    fun setArabicTextWeight(weight: MushafTextWeight) {
        _uiState.update { it.copy(arabicTextWeight = weight) }
        viewModelScope.launch {
            saveSettings(appSettingsPatch().copy(arabicTextWeight = weight.id))
        }
    }

    fun setRecitationCheckMistakes(enabled: Boolean) {
        _uiState.update { it.copy(recitationCheckMistakes = enabled) }
        viewModelScope.launch {
            saveSettings(appSettingsPatch(recitationCheckMistakes = enabled))
        }
    }

    fun setRecitationMistakeHaptics(enabled: Boolean) {
        _uiState.update { it.copy(recitationMistakeHaptics = enabled) }
        viewModelScope.launch {
            saveSettings(appSettingsPatch(recitationMistakeHaptics = enabled))
        }
    }

    fun setKeepScreenOn(enabled: Boolean) {
        _uiState.update { it.copy(keepScreenOn = enabled) }
        viewModelScope.launch {
            saveSettings(buildSettingsPatch(keepScreenAwake = enabled))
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
            saveSettings(buildSettingsPatch(activeTranslationIds = current))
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
            saveSettings(buildSettingsPatch(activeTranslationIds = list))
        }
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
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
        val bounds = orNull { repository.getPageBounds(state.script, state.currentPage) } ?: return null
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

    /** The options sheet opened: it answers a refusal, and lists reciters added meanwhile. */
    fun onAudioOptionsOpened() {
        // Cleared in the player too, so the bar does not show it again when the reader is reopened.
        if (_uiState.value.playbackError != null) playerBridge.dispatch(AudioCommand.DismissPlaybackFailure)
        _uiState.update { it.copy(playbackError = null) }
        hydrateRustCatalogs()
    }

    fun stopPlayback() {
        _uiState.update { it.copy(playbackError = null) }
        restartOnResume = false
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
            saveMushafChoice { it.copy(rate = clamped) }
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
            val reciterName = _uiState.value.availableReciters
                .firstOrNull { reciter -> reciter.rewayat.any { it.id == rewayatId } }
                ?.name
            saveMushafChoice { it.copy(rewayatId = rewayatId, reciterName = reciterName) }
            val state = _uiState.value
            when {
                !state.isAudioActive -> Unit
                state.isAudioPlaying || state.isAudioLoading -> restartFromPlayingVerse()
                else -> restartOnResume = true
            }
        }
    }

    /** Kept where the Mushaf player looks too, so a start from outside the reader uses the choice. */
    private suspend fun saveMushafChoice(transform: (MushafPlayerPreferences) -> MushafPlayerPreferences) {
        mushafChoiceWrites.withLock { orNull { MushafPlayerPreferences.update(repository, transform) } }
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
            saveMushafChoice {
                it.copy(verseRepeatCount = verseRepeatCount, rangeRepeatCount = rangeRepeatCount)
            }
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
            repository.setPreference(KEY_AUTO_PAGE_TURN, next.toString())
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
        val showsSpread = mode == MushafReadingMode.DUAL_SPREAD ||
            (isSpreadVisible && mode == MushafReadingMode.CLASSIC_PAGE)
        return if (showsSpread) {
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
            // A page that failed is tried again whenever the reader comes back to it.
            val failed: Set<Int> = if (forceReload) {
                emptySet()
            } else {
                current.failedPages.filterTo(HashSet()) { it in windowPages && it != centerPage }
            }
            current.copy(
                pageDataMap = trimmed,
                failedPages = failed,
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
                    // In a scope of its own, a call that fails ends only this page.
                    val data = coroutineScope {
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
                                    fontSizePx = widthDp * DK_FONT_SIZE_PER_LINE_WIDTH,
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
                                orNull { repository.getPageRewayahDiffs(effectiveScript, rewayah, targetPage) }
                            } else {
                                null
                            }
                        }
                        val allahSpansDeferred = async {
                            if (allahColorKey != null && !useQcf) {
                                orNull {
                                    repository.getPageAllahNameSpansColored(
                                        script = effectiveScript,
                                        rewayah = rewayah,
                                        pageNumber = targetPage,
                                        colorKey = allahColorKey,
                                        darkMode = darkMode,
                                    )
                                }.orEmpty()
                            } else {
                                emptyList()
                            }
                        }
                        val allahWordKeysDeferred = async {
                            if (allahColorKey != null && useQcf) {
                                orNull { repository.getPageAllahNameWordKeys(effectiveScript, rewayah, targetPage) }
                                    .orEmpty()
                            } else {
                                emptySet()
                            }
                        }
                        val themeZebraDeferred = async {
                            if (showThemes) evenThemeVerses(effectiveScript, rewayah, targetPage) else emptySet()
                        }
                        val basmalaDeferred = async {
                            repository.getRewayahBasmalaText(rewayah, null)
                        }

                        val shapedResult = shapedResultDeferred.await()
                        val fallbackReason = shapedResult?.resolution?.fallbackReason?.takeIf { it.isNotBlank() }
                        if (fallbackReason != null && shapedResult.resolution.hafsOnlyGated) {
                            val noticeKey = renderer to rewayah
                            if (lastFallbackNoticeKey != noticeKey) {
                                lastFallbackNoticeKey = noticeKey
                                emitToast(
                                    mapRendererFallbackToast(
                                        fallbackReason = fallbackReason,
                                        hafsOnlyGated = true,
                                        rewayah = rewayah,
                                        fontName = fontLabel(),
                                    ),
                                )
                            }
                        }

                        MushafPageRenderData(
                            pageNumber = targetPage,
                            shapedPage = shapedResult?.page,
                            decorations = decorationsDeferred.await(),
                            rewayahDiffs = diffsDeferred.await(),
                            allahNameSpans = allahSpansDeferred.await(),
                            allahNameWordKeys = allahWordKeysDeferred.await(),
                            themeZebraVerses = themeZebraDeferred.await(),
                            basmalaText = basmalaDeferred.await(),
                        )
                    }
                    val joined: Map<VerseKey, Set<VerseKey>> = if (rewayah == RewayahId.HAFS) {
                        emptyMap()
                    } else {
                        joinedHafsVersesOn(effectiveScript, rewayah, targetPage)
                    }

                    if (!useQcf && data.shapedPage == null) {
                        // Without its database a page has no text. Before the first launch's files are
                        // copied that is no failure: observeHydration loads the page again.
                        if (repository.isHydrated.value) onPageFailed(targetPage, rewayah, expectedGen)
                        return@launch
                    }
                    if (rewayah != RewayahId.HAFS) readableRewayat += rewayah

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
                        val active = activeWindowFor(current.currentPage, current.readingMode)
                        if (stillMatchesConfig && targetPage in active) {
                            current.copy(
                                pageDataMap = current.pageDataMap + (targetPage to data),
                                joinedHafsVerses = current.joinedHafsVerses + joined,
                                isLoading = false,
                            )
                        } else {
                            current
                        }
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    // A half-copied file fails too, and is no failure either.
                    if (repository.isHydrated.value) onPageFailed(targetPage, rewayah, expectedGen)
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

    /**
     * Loads the rows of [centerPage] and its neighbours, so the next page is there while it slides in.
     * Rows already shown stay until their replacements are ready.
     */
    private fun refreshVerseByVerseEntries(centerPage: Int, forceReload: Boolean = true) {
        val window = ((centerPage - 1).coerceAtLeast(1)..(centerPage + 1).coerceAtMost(TOTAL_MUSHAF_PAGES)).toSet()
        for (stale in versePageJobs.keys.filter { forceReload || it !in window }) {
            versePageJobs.remove(stale)?.cancel()
        }
        _uiState.update { state ->
            state.copy(
                verseEntriesByPage = state.verseEntriesByPage.filterKeys { it in window },
                failedVersePages = if (forceReload) {
                    emptySet()
                } else {
                    state.failedVersePages.filterTo(HashSet()) { it in window && it != centerPage }
                },
            )
        }
        // The page on screen first.
        for (page in window.sortedBy { it != centerPage }) {
            if (!forceReload &&
                (page in _uiState.value.verseEntriesByPage || versePageJobs[page]?.isActive == true)
            ) {
                continue
            }
            versePageJobs[page] = viewModelScope.launch { loadVerseEntries(page) }
        }
    }

    private suspend fun loadVerseEntries(pageNumber: Int) {
        val state = _uiState.value
        val entries = orNull {
            coroutineScope {
                repository.getVerseByVersePage(
                    script = state.script,
                    rewayah = state.rewayah,
                    pageNumber = pageNumber,
                    darkMode = state.themeSpec.isDark,
                    tajweedEnabled = state.tajweedEnabled && state.rewayah == RewayahId.HAFS,
                    numbering = state.language.numberingSystem,
                )?.entries?.let { verseEntries(state, pageNumber, it) }
            }
        }
        _uiState.update { current ->
            when {
                current.rewayah != state.rewayah || current.script != state.script -> current
                entries != null -> current.copy(
                    verseEntriesByPage = current.verseEntriesByPage + (pageNumber to entries),
                    failedVersePages = current.failedVersePages - pageNumber,
                )
                repository.isHydrated.value -> current.copy(failedVersePages = current.failedVersePages + pageNumber)
                else -> current
            }
        }
        if (entries == null && repository.isHydrated.value && pageNumber == _uiState.value.currentPage) {
            showHafsInstead(state.rewayah)
        }
    }

    private suspend fun verseEntries(
        state: MushafUiState,
        pageNumber: Int,
        entries: List<FfiReadingEntry>,
    ): List<VerseByVerseDisplayEntry> = coroutineScope {
        val isHafs = state.rewayah == RewayahId.HAFS
        // A verse that crosses a page is whole on both, so its marks come from both.
        val diffsByPage = if (state.showRewayahDiffs && !isHafs) {
            entries.asSequence()
                .filterIsInstance<FfiReadingEntry.Verse>()
                .flatMap { it.verse.words }
                .mapTo(sortedSetOf(pageNumber)) { it.pageNumber.toInt() }
                .mapNotNull { page ->
                    orNull { repository.getPageRewayahDiffs(state.script, state.rewayah, page) }?.let { page to it }
                }
        } else {
            emptyList()
        }
        val diffs = diffsByPage.firstOrNull()?.second
        val diffWordIds = diffsByPage.flatMapTo(HashSet()) { (_, page) -> page.wordDiffs.map { it.wordId.toLong() } }
        val silahSpans = buildMap {
            for ((page, pageDiffs) in diffsByPage) {
                if (pageDiffs.silahSpans.isEmpty()) continue
                orNull { repository.getMushafPage(page, state.script, state.rewayah) }
                    ?.let { putAll(silahRangesByWord(it.lines, pageDiffs.silahSpans)) }
            }
        }
        val evenThemes = if (state.showThemes) {
            evenThemeVerses(state.script, state.rewayah, pageNumber)
        } else {
            emptySet()
        }
        val editionIds = state.selectedTranslationIds.ifEmpty {
            listOf(repository.observePreferences().value.translationEditionId)
        }
        suspend fun translationOf(verseKey: VerseKey, editionId: String) =
            orNull { repository.getVerseTranslation(verseKey, editionId) }?.takeIf { it.text.isNotBlank() }

        entries.map { entry ->
            async {
                when (entry) {
                    is FfiReadingEntry.SurahHeader -> VerseByVerseDisplayEntry.SurahHeader(
                        banner = entry.banner,
                        basmala = entry.basmala,
                    )
                    is FfiReadingEntry.Verse -> {
                        val verse = entry.verse
                        val verseKey = verse.verseKey.toAppModel()
                        val parts = when {
                            // Its words are Hafs 1:1, which no verse of these rewayat counts.
                            verse.isUnnumberedBasmala -> listOf(HafsRowPart(VerseKey(1, 1), true, null))
                            isHafs -> listOf(HafsRowPart(verseKey, true, null))
                            else -> hafsRowParts(
                                unitKey = verse.unitKey,
                                hafsKeys = verse.hafsKeys,
                                surahUnits = unitsFor(state.rewayah, verseKey.surah),
                                rewayahLabel = shortLabel(state.rewayah),
                            ).ifEmpty { listOf(HafsRowPart(verseKey, true, null)) }
                        }
                        val wordIds = verse.words.mapTo(HashSet()) { it.wordId.toLong() }
                        VerseByVerseDisplayEntry.VerseRow(
                            readingVerse = verse,
                            verseKey = verseKey,
                            translations = parts.filter { it.showsTranslation }.flatMap { part ->
                                // None of the chosen editions is on the phone: Saheeh, which always is.
                                editionIds.mapNotNull { translationOf(part.hafsKey, it) }
                                    .ifEmpty { listOfNotNull(translationOf(part.hafsKey, FALLBACK_TRANSLATION_ID)) }
                            },
                            wbwWords = if (state.wbwInlineEnabled && isHafs) {
                                orNull { repository.getWbwWords(verseKey, state.language) }.orEmpty()
                            } else {
                                emptyList()
                            },
                            translationNotes = parts.mapNotNull { it.note },
                            diffWordIds = diffWordIds.filterTo(HashSet()) { it in wordIds },
                            diffBackground = diffs?.let { Color(it.diffBackgroundArgb.toInt()) },
                            silahSpans = silahSpans.filterKeys { it in wordIds },
                            silahColor = diffs?.let { Color(it.silahColorArgb.toInt()) },
                            isEvenTheme = parts.first().hafsKey in evenThemes,
                        )
                    }
                }
            }
        }.awaitAll()
    }

    private suspend fun evenThemeVerses(script: MushafScript, rewayah: RewayahId, pageNumber: Int): Set<VerseKey> =
        orNull { repository.getPageThemeZebraEntries(script, rewayah, pageNumber) }.orEmpty()
            .filter { it.isEvenTheme }
            .mapTo(HashSet()) { it.verseKey.toAppModel() }

    private suspend fun joinedHafsVersesOn(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): Map<VerseKey, Set<VerseKey>> {
        val bounds = orNull { repository.getPageBounds(script, pageNumber) } ?: return emptyMap()
        val joined = HashMap<VerseKey, Set<VerseKey>>()
        for (surah in bounds.firstVerse.surah.toInt()..bounds.lastVerse.surah.toInt()) {
            joined += joinedHafsVerses(unitsFor(rewayah, surah))
        }
        return joined
    }

    private fun onPageFailed(pageNumber: Int, rewayah: RewayahId, generation: Long) {
        if (generation != layoutGeneration) return
        _uiState.update {
            it.copy(
                failedPages = it.failedPages + pageNumber,
                isLoading = if (it.currentPage == pageNumber) false else it.isLoading,
            )
        }
        if (pageNumber == _uiState.value.currentPage) showHafsInstead(rewayah)
    }

    private fun scheduleSearchFlashClear() {
        searchFlashJob?.cancel()
        searchFlashJob = viewModelScope.launch {
            delay(3_200L)
            _uiState.update { it.withoutSearchHighlight() }
        }
    }

    private fun MushafUiState.withoutSearchHighlight(): MushafUiState = copy(
        searchHighlightedVerse = null,
        searchHighlightedWordPositions = emptySet(),
        searchHighlightedUnitKey = null,
        searchHighlightedWordIds = emptySet(),
    )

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
        val hafsVerseKeys: Set<VerseKey>,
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
        val rewayatId: String?,
        /** The reciter's current verse, when his recording has its own rewayah's numbering. */
        val ownEntryKey: String?,
        val basmalaSurah: Int?,
    )

    @Immutable
    private data class ObservedSharedState(
        val prefs: UserPreferences,
        val settings: FfiAppSettingsSnapshot?,
        val bookmarks: BookmarkProjection,
        val highlights: List<VerseHighlight>,
        val notes: List<VerseNote>,
        val audio: MushafAudioSlice,
    )

    companion object {
        internal const val KEY_AUTO_PAGE_TURN = "android.mushaf.auto_page_turn"
        internal const val KEY_LAST_ALLAH_NAME_COLOR = "android.mushaf.allah_color"
        internal const val KEY_ORIENTATION_LOCK = "android.mushaf.orientation_lock"

        fun factory(
            initialPage: Int,
            initialHighlightedVerse: VerseKey?,
            repository: BayaanRepository,
            playerBridge: PlayerBridge,
            initialSystemDark: Boolean = false,
            initialAppearanceMode: AppearanceMode? = null,
            readingAidsStore: MushafReadingAidsStore? = null,
            unitMarksSource: MushafUnitMarksSource? = null,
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
                    readingAidsStore = readingAidsStore,
                    unitMarksSource = unitMarksSource,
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

/** Settings knows pages and list; the two-page view stays when the choice is still pages. */
private fun readingModeFor(viewMode: String, shown: MushafReadingMode): MushafReadingMode {
    val chosen = parseReadingModePref(viewMode)
    return if (chosen == MushafReadingMode.CLASSIC_PAGE && shown == MushafReadingMode.DUAL_SPREAD) shown else chosen
}

internal fun readLastAllahNameColor(repository: BayaanRepository): String =
    sequenceOf(MushafViewModel.KEY_LAST_ALLAH_NAME_COLOR, KEY_MIGRATED_ALLAH_NAME_COLOR)
        .mapNotNull { repository.getPreferenceSync(it)?.trim('"')?.lowercase() }
        .firstOrNull { it.toFfiAllahHighlightColorOrNull() != null }
        ?: DEFAULT_ALLAH_NAME_COLOR

/** The value, or null when it cannot be read (a missing or damaged database). */
private inline fun <T> orNull(block: () -> T): T? = try {
    block()
} catch (cancelled: CancellationException) {
    throw cancelled
} catch (_: Exception) {
    null
}

private fun parseOrientationLockPref(raw: String?): MushafOrientationLock =
    raw?.let { value ->
        MushafOrientationLock.entries.firstOrNull {
            it.id.equals(value, ignoreCase = true) || it.name.equals(value, ignoreCase = true)
        }
    } ?: MushafOrientationLock.AUTO

/**
 * The rewayah a recording or upload names ("Warsh A'n Nafi'", "warsh"), or null when the name is unknown or this
 * app has no text for it.
 */
internal fun BayaanRepository.bundledRewayahNamed(name: String): RewayahId? =
    audioResolveTrackRewayah(rewayahName = name.replace('_', '-'), rawRewayahId = null, hadExplicitRewayah = true)
        .takeIf { !it.isFallback }
        ?.rewayah?.toAppModel()

/**
 * Maps internal Rust `FfiRendererResolution.fallbackReason` machine tokens
 * (`"dk_indopak_hafs_only"`, `"qcf_non_hafs_dk_fallback"`) strictly to canonical
 * localized i18n keys with human-readable fallback text — NEVER exposes raw tokens to users.
 */
internal fun mapRendererFallbackToast(
    fallbackReason: String?,
    hafsOnlyGated: Boolean,
    rewayah: RewayahId,
    fontName: String = "Madani 1421",
): MushafToastMessage = when {
    fallbackReason == "dk_indopak_hafs_only" || hafsOnlyGated -> MushafToastMessage(
        i18nKey = "reader:savedRewayah.fontChanged",
        fallback = "IndoPak shows Hafs only, so the font is now Madani 1421.",
        params = mapOf("font" to fontName),
    )
    fallbackReason == "qcf_non_hafs_dk_fallback" -> MushafToastMessage(
        i18nKey = "settings:mushafSettings.qcfOtherRewayat",
        fallback = "Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in Madani 1421.",
        params = mapOf("font" to fontName),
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
