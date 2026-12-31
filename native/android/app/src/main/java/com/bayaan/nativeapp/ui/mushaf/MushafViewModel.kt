package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafThemeMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex

/** The sizes the Settings page offers. */
internal val TRANSLATION_SCALE_RANGE = 0.55f..2.60f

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
    internal val repository: BayaanRepository,
    internal val playerBridge: PlayerBridge,
    initialSystemDark: Boolean = false,
    initialAppearanceMode: AppearanceMode? = null,
    internal val readingAidsStore: MushafReadingAidsStore? = null,
    internal val unitMarksSource: MushafUnitMarksSource? = null,
    initialRewayah: RewayahId? = null,
    initialSurah: Int? = initialHighlightedVerse?.surah,
    analytics: () -> BayaanAnalyticsEvents? = { null },
    /** The surah saved with a page, when that page is the last one read. */
    lastReadSurah: (page: Int) -> Int? = { null },
    /** A page stayed on screen long enough to count as read. */
    onPageRead: () -> Unit = {},
) : ViewModel() {

    internal val initialPrefs = repository.observePreferences().value

    /** The rewayah a link asked for: shown here without being saved, until one is chosen here or in Settings. */
    internal var linkRewayah: RewayahId? = initialRewayah
    internal var lastSavedRewayah: RewayahId = initialPrefs.rewayah
    internal val initialSettings = repository.observeAppSettings().value
    internal val persistedAppearanceMode: AppearanceMode = initialAppearanceMode
        ?: parseAppearanceModePref(repository.getPreferenceSync(RustSettingsBridge.KEY_APPEARANCE_MODE))
        ?: if (initialPrefs.mushafTheme == MushafThemeMode.DARK) AppearanceMode.DARK else AppearanceMode.SYSTEM

    internal val initialPlayback = readSavedMushafPlayback(repository)
    internal var savedRewayatId: String? = initialPlayback.rewayatId
    internal var savedPlaybackRate: Float = initialPlayback.rate
    internal var playbackStartJob: Job? = null

    /** The first and last verse of the running range in the numbering of the rewayah it was chosen in. */
    internal val repeatedUnitKeys: Pair<RewayahId, Pair<String, String>>?
        get() = RepeatedUnits.of(repository, _uiState.value.repeatRangeStart, _uiState.value.repeatRangeEnd)

    /** A Mushaf start or surah change is waiting for verse timings. */
    internal val mushafChoiceWrites = Mutex()

    /** What the screen that opened the reader found for its verse. */
    internal val offeredFlash = initialHighlightedVerse?.let(MushafSearchFlash::take)
    internal val offeredPart = offeredFlash?.anchor?.let(HafsAnchor::parse)

    @Volatile
    internal var currentSystemIsDark: Boolean = initialSystemDark

    internal val initialWantDark: Boolean = when (persistedAppearanceMode) {
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
        AppearanceMode.SYSTEM -> initialSystemDark || initialPrefs.mushafTheme == MushafThemeMode.DARK
    }

    internal val _uiState = MutableStateFlow(
        MushafUiState(
            currentPage = initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES),
            // Reopened at the last-read page with nothing else asked: the surah that was being read there.
            askedSurah = (initialSurah ?: lastReadSurah(initialPage).takeIf { initialHighlightedVerse == null })?.let {
                MushafPagePlace(page = initialPage.coerceIn(1, TOTAL_MUSHAF_PAGES), surah = it)
            },
            recentReads = parseRecentReads(repository.getPreferenceSync(KEY_RECENT_READS)),
            renderer = MushafRenderer.fromScript(initialPrefs.mushafScript),
            rewayah = initialRewayah ?: initialPrefs.rewayah,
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
            transliterationFontScale = readTransliterationScale(repository),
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

    internal var viewportWidthDp: Float = 360f
    internal var viewportHeightDp: Float = 620f
    internal var layoutGeneration: Long = 0L
    internal var lastAutoTurnVerse: VerseKey? = null
    internal var lastObservedTrackRewayahKey: String? = null
    internal var lastObservedLightThemeId: String? = initialSettings?.readingThemeId
    internal var lastObservedDarkThemeId: String? = initialSettings?.darkReadingThemeId
    internal var lastFallbackNoticeKey: Pair<MushafRenderer, RewayahId>? = null
    internal var searchFlashJob: Job? = null
    internal val activePageJobs = mutableMapOf<Int, Job>()
    internal val versePageJobs = mutableMapOf<Int, Job>()
    internal var rewayahJob: Job? = null
    internal var readingAidsJob: Job? = null
    internal var lastObservedSettings: FfiAppSettingsSnapshot = initialSettings

    /** Settings are saved in the order they were changed. */
    internal val settingsWrites = Mutex()
    internal var unsavedFontScale: Float? = null
    internal var unsavedTranslationFontScale: Float? = null
    internal var fontScaleJob: Job? = null

    /** Last-read and recent-reads updates, in the order the pages were reached. */
    internal val placeWrites = Mutex()

    /** The two-page view is on screen, which the window size decides, not [MushafUiState.readingMode]. */
    internal var isSpreadVisible = false

    /** The saved rewayah whose text could not be read: Hafs is shown for this session. */
    internal var fallbackFrom: RewayahId? = null
    internal val readableRewayat = mutableSetOf<RewayahId>()
    internal val unitsBySurah = mutableMapOf<Pair<RewayahId, Int>, List<FfiVerseUnit>>()

    internal val readingSession = MushafReadingSession(analytics, onPageRead)

    private val readerId = UUID.randomUUID().toString()
    private var rewayahToldToPlayer: RewayahId? = null

    init {
        observeShownRewayah()
        hydrateRustCatalogs()
        observeReadPages()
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
        if (offeredFlash?.plays == true) playMushafFromVerse(offeredFlash.verse)
        if (offeredPart != null) {
            openSavedPart(offeredPart)
        } else if (initialHighlightedVerse != null) {
            scheduleSearchFlashClear()
        }
    }

    override fun onCleared() {
        tellPlayerRewayah(null)
        readingSession.end()
    }

    /** A link's rewayah, and Hafs in place of one that cannot be read, are shown without being saved. */
    private fun observeShownRewayah() {
        fun unsaved(shown: RewayahId, saved: RewayahId) = shown.takeIf { it != saved }
        // At once, before anything can start to play.
        tellPlayerRewayah(unsaved(_uiState.value.rewayah, initialPrefs.rewayah))
        viewModelScope.launch {
            combine(
                _uiState.map { it.rewayah }.distinctUntilChanged(),
                repository.observePreferences().map { it.rewayah }.distinctUntilChanged(),
                ::unsaved,
            ).collect(::tellPlayerRewayah)
        }
    }

    private fun tellPlayerRewayah(rewayah: RewayahId?) {
        if (rewayah == rewayahToldToPlayer) return
        rewayahToldToPlayer = rewayah
        playerBridge.dispatch(AudioCommand.MushafShowRewayah(readerId, rewayah))
    }

    /** A mark on one part of a divided verse names it by the word it starts at (`routeAnchorSelection`). */
    private fun openSavedPart(anchor: HafsAnchor) {
        val rewayah = _uiState.value.rewayah
        viewModelScope.launch {
            openSearchTarget(storedVerseTarget(anchor, rewayah, unitsFor(rewayah, anchor.surah)))
        }
    }

    internal fun effectiveDarkFor(mode: AppearanceMode, systemDark: Boolean): Boolean = when (mode) {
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
            initialRewayah: RewayahId? = null,
            initialSurah: Int? = initialHighlightedVerse?.surah,
            analytics: () -> BayaanAnalyticsEvents? = { null },
            lastReadSurah: (page: Int) -> Int? = { null },
            onPageRead: () -> Unit = {},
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
                    initialRewayah = initialRewayah,
                    initialSurah = initialSurah,
                    analytics = analytics,
                    lastReadSurah = lastReadSurah,
                    onPageRead = onPageRead,
                ) as T
        }
    }
}
