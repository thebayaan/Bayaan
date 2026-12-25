package com.bayaan.nativeapp.ui.mushaf

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import androidx.activity.compose.ReportDrawnWhen
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.SystemTextShareCardPresenter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayActions
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayHost
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationSheets
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.hifz.rememberMushafRecitation
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.RealDensity
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull

/**
 * Complete Production-Parity 3-Mode Android Mushaf Reader Screen:
 *
 * 1. **Classic Page Mushaf**: Strictly 604 pages across all 4 canonical renderers (`dk_v1`,
 *    `dk_v2`, `dk_indopak` Hafs-only, `qcf_v2` COLR/CPAL) and all 8 Rewayat. Supports both
 *    physical-RTL `HorizontalPager(reverseLayout = true)` (restoring outer `LocalLayoutDirection`
 *    inside each page) and continuous top-aligned `LazyColumn` vertical scrolling (`centerOpeningPages = false`).
 * 2. **Dual-Page Tablet / Landscape Spread**: [MushafSpreadView] displaying right-then-left
 *    facing pages across 302 spreads with realistic center binding crease shadow.
 * 3. **Verse-by-Verse Reading List**: [VerseByVerseScreen] driven by Rust `getVerseByVersePage`
 *    with word-tap -> Word Study (`wordStudyOnly = false` for normal verses, `true` for unnumbered Basmala).
 *
 * Exact Android `origin/develop` contracts:
 * - Phone orientation lock restored to `SCREEN_ORIENTATION_PORTRAIT` on dispose (`ANDROID_SPEC §3.1`).
 * - Single tap -> `toggleImmersive()` (hides chrome + system status bar smoothly).
 * - 400ms Long-Press (`maxDistance = 20dp`) -> single-unit selection via Rust `selectVerseUnitsInRange` ->
 *   opens [VerseActionsSheet] (Actions Hub); unnumbered Fatiha Basmala is a silent no-op.
 * - ZERO Auto-Scroll WPM, ZERO Sajdah markers, ZERO Bookmark Folders; optional Recitation chrome is
 *   strictly gated behind [com.bayaan.nativeapp.ui.hifz.RecitationAvailability] (dormant / hidden in
 *   default production Android builds and non-Hafs rewayat).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MushafScreen(
    initialPage: Int,
    initialHighlightedVerse: VerseKey?,
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onNavigateBack: () -> Unit,
    modifier: Modifier = Modifier,
    onShareVerseCard: (VerseKey) -> Unit = {},
    appearanceMode: AppearanceMode? = null,
    onSelectAppearanceMode: ((AppearanceMode) -> Unit)? = null,
    recitationOverlayState: MushafRecitationOverlayState = MushafRecitationOverlayState.Dormant,
    recitationActions: MushafRecitationOverlayActions = MushafRecitationOverlayActions.NoOp,
    /** Opens the page where translations and tafsirs are downloaded. */
    onOpenContentSettings: (() -> Unit)? = LocalOpenContentSettings.current,
    /** The rewayah a link asked for: this reader shows it, the saved rewayah does not change. */
    initialRewayah: RewayahId? = null,
    /** The surah the reader was opened for, when its page holds others too; nothing is highlighted. */
    initialSurah: Int? = initialHighlightedVerse?.surah,
) {
    val systemDark = isSystemInDarkTheme()
    val localAppDark = Bayaan.colors.isDark
    val effectiveInitialSystemDark = if (appearanceMode == null) localAppDark || systemDark else systemDark

    // The route keeps the page it was opened with. When Android ends the app in the background, the reader
    // comes back to the page being read, without flashing the verse it once opened on.
    var resumePage by rememberSaveable { mutableIntStateOf(initialPage) }
    var isResumed by rememberSaveable { mutableStateOf(false) }
    // Once another rewayah was shown, the reader must not come back to the link's one.
    var isLinkRewayahLeft by rememberSaveable { mutableStateOf(false) }
    val context = LocalContext.current
    val readingAidsStore = remember(context) {
        EngineReadingAidsStore { (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine }
    }

    val unitMarksSource = remember(context) {
        EngineUnitMarksSource { (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine }
    }

    val application = context.applicationContext
    val viewModel: MushafViewModel = viewModel(
        key = "mushaf_${initialPage}_${initialHighlightedVerse?.asKeyString() ?: "none"}_${initialRewayah?.name}_$initialSurah",
        factory = MushafViewModel.factory(
            initialPage = resumePage,
            initialHighlightedVerse = initialHighlightedVerse.takeUnless { isResumed },
            repository = repository,
            playerBridge = playerBridge,
            initialSystemDark = effectiveInitialSystemDark,
            initialAppearanceMode = appearanceMode,
            readingAidsStore = readingAidsStore,
            unitMarksSource = unitMarksSource,
            initialRewayah = initialRewayah.takeUnless { isLinkRewayahLeft },
            initialSurah = initialSurah.takeUnless { isResumed },
            analytics = { (application as? BayaanApplication)?.analyticsCoordinator?.events },
            lastReadSurah = { page ->
                (application as? BayaanApplication)?.nativeEngine?.engine?.let { lastReadSurahStartingOn(it, page) }
            },
        ),
    )
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val themeSpec = uiState.themeSpec
    val strings = LocalBayaanStrings.current
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val isTabletLandscape = isTablet && configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    val view = LocalView.current
    val outerLayoutDirection = LocalLayoutDirection.current

    LaunchedEffect(appearanceMode, systemDark, localAppDark) {
        val targetMode = appearanceMode ?: uiState.appearanceMode
        val effectiveSystemDark = if (appearanceMode == null) localAppDark || systemDark else systemDark
        viewModel.syncAppearancePolarity(
            appearanceMode = targetMode,
            systemIsDark = effectiveSystemDark,
        )
    }

    LaunchedEffect(uiState.currentPage) {
        resumePage = uiState.currentPage
        isResumed = true
    }

    LaunchedEffect(uiState.rewayah) {
        if (initialRewayah != null && uiState.rewayah != initialRewayah) isLinkRewayahLeft = true
    }

    // Settings and the translations page may have changed these while the reader was behind them.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        viewModel.refreshReadingAids()
        viewModel.refreshDownloadedEditions()
    }

    var showQuickJump by rememberSaveable { mutableStateOf(false) }
    var quickJumpAutoFocusSearch by rememberSaveable { mutableStateOf(false) }
    var showSettings by rememberSaveable { mutableStateOf(false) }
    var showAudioOptions by rememberSaveable { mutableStateOf(false) }

    // A download may have finished with the reader on screen.
    LaunchedEffect(showSettings) {
        if (showSettings) viewModel.refreshDownloadedEditions()
    }

    LaunchedEffect(showAudioOptions) {
        if (showAudioOptions) viewModel.onAudioOptionsOpened()
    }
    var tappedMark by remember { mutableStateOf<MushafRecitationWordMark?>(null) }
    // Null in the default build, which has no recitation.
    val recitation = rememberMushafRecitation(
        repository = repository,
        currentPage = uiState.currentPage,
        script = uiState.script,
        rewayah = uiState.rewayah,
        onTurnPage = viewModel::turnToPage,
    )
    val recitationState = recitation?.state ?: recitationOverlayState
    val recitationHandler = recitation?.actions ?: recitationActions
    val openRecitationMark: (MushafRecitationWordMark) -> Unit = { mark ->
        recitationHandler.onMistakeMarkTap(mark)
        tappedMark = mark
    }
    AnnounceRecitationMarks(recitationState)

    val windowToken = rememberReaderWindowToken()

    // Keep-Screen-On lifecycle binding
    DisposableEffect(view, uiState.keepScreenOn) {
        view.keepScreenOn = uiState.keepScreenOn
        onDispose {
            if (windowToken.isOwner) view.keepScreenOn = false
        }
    }

    // Orientation preference lifecycle binding (`MAJOR-6` & `ANDROID_SPEC §3.1`):
    // Phones allow rotation inside Mushaf when AUTO, and MUST restore SCREEN_ORIENTATION_PORTRAIT
    // on exit so the rest of the app stays locked to portrait on phones.
    DisposableEffect(context, isTablet, uiState.orientationLock) {
        val activity = context.findActivity()
        if (activity != null) {
            activity.requestedOrientation = when (uiState.orientationLock) {
                MushafOrientationLock.AUTO -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                MushafOrientationLock.PORTRAIT -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                MushafOrientationLock.LANDSCAPE -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            }
        }
        onDispose {
            if (windowToken.isOwner) {
                activity?.requestedOrientation = if (isTablet) {
                    ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                } else {
                    ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                }
            }
        }
    }

    // Edge-to-edge system bar appearance + immersive status bar toggle
    DisposableEffect(view, themeSpec.isDark, uiState.isChromeVisible) {
        val activity = context.findActivity()
        val window = activity?.window
        if (window != null) {
            val controller = WindowCompat.getInsetsController(window, view)
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.isAppearanceLightStatusBars = !themeSpec.isDark
            controller.isAppearanceLightNavigationBars = !themeSpec.isDark

            if (uiState.isChromeVisible) {
                controller.show(WindowInsetsCompat.Type.statusBars())
            } else {
                controller.hide(WindowInsetsCompat.Type.statusBars())
            }
        }
        onDispose {
            val disposeWindow = context.findActivity()?.window
            if (disposeWindow != null && windowToken.isOwner) {
                WindowCompat.getInsetsController(disposeWindow, view)
                    .show(WindowInsetsCompat.Type.statusBars())
            }
        }
    }

    // Auto-dismiss transient toast after 2.4s, or longer for one with a second sentence
    LaunchedEffect(uiState.toast?.nonce) {
        val toast = uiState.toast
        if (toast != null) {
            delay(if (toast.text(strings).length > 40) 4_000L else 2_400L)
            viewModel.dismissToast()
        }
    }

    val surface = readerSurface(uiState.readingMode, uiState.scrollMode, isTabletLandscape)
    LaunchedEffect(surface) { viewModel.setSpreadVisible(surface == ReaderSurface.SPREAD) }

    // Page state of each surface (strictly 604 pages)
    val firstIndex = (uiState.currentPage - 1).coerceIn(0, TOTAL_MUSHAF_PAGES - 1)
    val horizontalPagerState = rememberPagerState(initialPage = firstIndex, pageCount = { TOTAL_MUSHAF_PAGES })
    val verticalListState = rememberLazyListState(initialFirstVisibleItemIndex = firstIndex)

    // The view follows jumps and playback, never the page it reported itself.
    val followedJump = remember { mutableIntStateOf(uiState.jumpCount) }
    LaunchedEffect(uiState.jumpCount, surface) {
        val target = viewModel.uiState.value
        val targetIndex = (target.currentPage - 1).coerceIn(0, TOTAL_MUSHAF_PAGES - 1)
        val isAnimated = target.isJumpAnimated && followedJump.intValue != target.jumpCount
        followedJump.intValue = target.jumpCount
        when (surface) {
            ReaderSurface.PAGES, ReaderSurface.VERSE_PAGES -> horizontalPagerState.goTo(targetIndex, isAnimated)
            ReaderSurface.PAGE_SCROLL ->
                if (isAnimated && abs(verticalListState.firstVisibleItemIndex - targetIndex) == 1) {
                    verticalListState.animateScrollToItem(targetIndex)
                } else {
                    verticalListState.scrollToItem(targetIndex)
                }
            // These follow the current page themselves.
            ReaderSurface.SPREAD, ReaderSurface.VERSE_SCROLL -> Unit
        }
    }

    LaunchedEffect(surface) {
        val shownPages = when (surface) {
            ReaderSurface.PAGES, ReaderSurface.VERSE_PAGES -> snapshotFlow { horizontalPagerState.currentPage + 1 }
            ReaderSurface.PAGE_SCROLL -> snapshotFlow { verticalListState.layoutInfo.readPage() }.filterNotNull()
            ReaderSurface.SPREAD, ReaderSurface.VERSE_SCROLL -> return@LaunchedEffect
        }
        // The first page is where this surface was left, before the effect above moves it.
        shownPages
            .distinctUntilChanged()
            .drop(1)
            .collect { viewModel.onPageSettled(it) }
    }

    // Signal Android TTFD (`StartupTimingMetric.timeToFullDisplayMs`) once the initial Mushaf page is ready.
    ReportDrawnWhen {
        if (uiState.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            uiState.currentPage in uiState.verseEntriesByPage || uiState.currentPage in uiState.failedVersePages
        } else {
            uiState.currentPage in uiState.pageDataMap || uiState.currentPage in uiState.failedPages
        }
    }

    val userAnnotations = remember(
        uiState.bookmarkedVerses,
        uiState.highlightsByVerse,
        uiState.unitMarks,
        uiState.rewayah,
        uiState.selectedVerseKeys,
        uiState.selectedWordIds,
        uiState.joinedHafsVerses,
        uiState.playingWordIds,
        uiState.searchHighlightedWordIds,
    ) {
        MushafUserAnnotations(
            bookmarkedVerses = uiState.bookmarkedVerses.expandedBy(uiState.joinedHafsVerses),
            highlightsByVerse = uiState.highlightsByVerse.expandedBy(uiState.joinedHafsVerses),
            unitMarks = uiState.unitMarks?.takeIf { it.rewayah == uiState.rewayah },
            selectedVerseKeys = uiState.selectedVerseKeys,
            selectedWordIds = uiState.selectedWordIds,
            playingWordIds = uiState.playingWordIds,
            flashWordIds = uiState.searchHighlightedWordIds,
        )
    }
    val playingVerses = remember(uiState.activePlayingVerses, uiState.joinedHafsVerses) {
        uiState.activePlayingVerses.expandedBy(uiState.joinedHafsVerses)
    }
    val spreadPages = remember(uiState.pageDataMap) {
        MushafPageDataMap(uiState.pageDataMap)
    }

    val currentDecorations = uiState.pageDataMap[uiState.currentPage]?.decorations
    val headerSurahName = uiState.headerSurah?.let { localizedSurahName(strings, it) }?.takeIf { it.isNotBlank() }
    val playingSurahName = uiState.playingSurah?.let { localizedSurahName(strings, it) }.orEmpty()

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(themeSpec.pageBg),
    ) {
        // ── Main Reader Surface (3 Reading Modes) ─────────────────────────────
        val pageFrame: @Composable (Int, MushafPageDesign, Boolean, Modifier) -> Unit =
            { pageNumber, pageDesign, isPaged, frameModifier ->
                Box(modifier = frameModifier) {
                    // A page is fitted to the screen, so the size of the interface does not count.
                    RealDensity {
                        MushafPageFrame(
                            pageNumber = pageNumber,
                            pageData = uiState.pageDataMap[pageNumber],
                            repository = repository,
                            renderer = uiState.renderer,
                            rewayah = uiState.rewayah,
                            pageDesign = pageDesign,
                            themeSpec = themeSpec,
                            tajweedEnabled = uiState.tajweedEnabled,
                            showRewayahDiffs = uiState.showRewayahDiffs,
                            allahNameHighlightEnabled = uiState.allahNameHighlightEnabled,
                            allahNameColor = uiState.allahNameColor,
                            activePlayingVerses = playingVerses,
                            userAnnotations = userAnnotations,
                            searchHighlightedVerse = uiState.searchHighlightedVerse,
                            searchHighlightedWordPositions = uiState.searchHighlightedWordPositions,
                            arabicTextWeight = uiState.arabicTextWeight,
                            onViewportMeasured = viewModel::onViewportMeasured,
                            onToggleImmersive = viewModel::toggleChrome,
                            onLongPressDk = { hit -> viewModel.onLongPressDk(pageNumber, hit) },
                            onLongPressQcf = { x, y, fb -> viewModel.onLongPressQcf(pageNumber, x, y, fb) },
                            onLongPressNotReady = viewModel::onLongPressNotReady,
                            symmetricEdges = isPaged && isTablet,
                            centerOpeningPages = isPaged,
                            continuous = !isPaged,
                            playingBasmalaSurah = uiState.playingBasmalaSurah,
                            recitation = recitationState,
                            onRecitationMarkTap = openRecitationMark,
                            modifier = if (isPaged) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
                        )
                    }
                    if (pageNumber in uiState.failedPages) {
                        PageLoadFailed(themeSpec, onRetry = viewModel::reloadPages, Modifier.matchParentSize())
                    }
                }
            }
        // The cutout and side navigation bar of a phone held sideways stay clear of the text.
        Box(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal)),
        ) {
            when (surface) {
                // Explicit LTR pager + reverseLayout = true guarantees physical RTL Arabic book turn;
                // restore outerLayoutDirection inside each page so Arabic metadata/RTL works properly.
                ReaderSurface.PAGES, ReaderSurface.VERSE_PAGES ->
                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                        HorizontalPager(
                            state = horizontalPagerState,
                            reverseLayout = true,
                            beyondViewportPageCount = 1,
                            key = { pageIndex -> pageIndex + 1 },
                            modifier = Modifier.fillMaxSize(),
                        ) { pageIndex ->
                            CompositionLocalProvider(LocalLayoutDirection provides outerLayoutDirection) {
                                if (surface == ReaderSurface.PAGES) {
                                    pageFrame(pageIndex + 1, uiState.pageDesign, true, Modifier.fillMaxSize())
                                } else {
                                    VerseListPage(
                                        pageNumber = pageIndex + 1,
                                        // Only here a list names its surahs and juz and has the page design.
                                        pageDesign = uiState.pageDesign,
                                        uiState = uiState,
                                        themeSpec = themeSpec,
                                        viewModel = viewModel,
                                    )
                                }
                            }
                        }
                    }

                // Continuous vertical Mushaf scroll: the lines of one page follow those of the page before.
                // The room for the bars stays when they are hidden, so the text does not jump.
                ReaderSurface.PAGE_SCROLL -> {
                    FollowRecitedVerse(verticalListState, uiState)
                    LazyColumn(
                        state = verticalListState,
                        contentPadding = PaddingValues(
                            top = WindowInsets.statusBarsIgnoringVisibility.asPaddingValues().calculateTopPadding() + 60.dp,
                            bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 80.dp,
                        ),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        items(
                            count = TOTAL_MUSHAF_PAGES,
                            key = { pageIndex -> pageIndex + 1 },
                        ) { pageIndex ->
                            pageFrame(
                                pageIndex + 1,
                                MushafPageDesign.FULLSCREEN,
                                false,
                                Modifier.fillMaxWidth(),
                            )
                        }
                    }
                }

                // One list of the whole mushaf.
                ReaderSurface.VERSE_SCROLL -> {
                    val continuous = remember(uiState.verseEntriesByPage, uiState.failedVersePages) {
                        ContinuousVerseList(uiState.verseEntriesByPage, uiState.failedVersePages)
                    }
                    VerseListPage(
                        pageNumber = uiState.currentPage,
                        pageDesign = null,
                        uiState = uiState,
                        themeSpec = themeSpec,
                        viewModel = viewModel,
                        continuous = continuous,
                    )
                }

                ReaderSurface.SPREAD -> {
                    MushafSpreadView(
                        currentPage = uiState.currentPage,
                        pages = spreadPages,
                        repository = repository,
                        renderer = uiState.renderer,
                        rewayah = uiState.rewayah,
                        pageDesign = uiState.pageDesign,
                        themeSpec = themeSpec,
                        tajweedEnabled = uiState.tajweedEnabled,
                        showRewayahDiffs = uiState.showRewayahDiffs,
                        allahNameHighlightEnabled = uiState.allahNameHighlightEnabled,
                        allahNameColor = uiState.allahNameColor,
                        activePlayingVerses = playingVerses,
                        userAnnotations = userAnnotations,
                        searchHighlightedVerse = uiState.searchHighlightedVerse,
                        searchHighlightedWordPositions = uiState.searchHighlightedWordPositions,
                        arabicTextWeight = uiState.arabicTextWeight,
                        onViewportMeasured = viewModel::onViewportMeasured,
                        onSpreadSettled = viewModel::onSpreadSettled,
                        onToggleImmersive = viewModel::toggleChrome,
                        onLongPressDk = viewModel::onLongPressDk,
                        onLongPressQcf = viewModel::onLongPressQcf,
                        onLongPressNotReady = viewModel::onLongPressNotReady,
                        playingBasmalaSurah = uiState.playingBasmalaSurah,
                        recitation = recitationState,
                        onRecitationMarkTap = openRecitationMark,
                        modifier = Modifier.fillMaxSize(),
                    )
                    if (uiState.currentPage in uiState.failedPages) {
                        PageLoadFailed(themeSpec, onRetry = viewModel::reloadPages)
                    }
                }
            }
        }

        // ── Exact Flat Android Top Chrome Bar (`main.tsx:1668-1759`) ──────────
        MushafTopChromeBar(
            visible = uiState.isChromeVisible,
            pageNumber = uiState.currentPage,
            decorations = currentDecorations,
            rewayah = uiState.rewayah,
            themeSpec = themeSpec,
            onNavigateBack = onNavigateBack,
            onOpenQuickJump = {
                quickJumpAutoFocusSearch = false
                showQuickJump = true
            },
            onOpenSettings = { showSettings = true },
            surahName = headerSurahName,
            juzNumber = uiState.headerJuz,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth(),
        )

        // ── Exact Flat 52dp Android Bottom Bar (`MushafPlayerBar.tsx:171-521`) ─
        MushafBottomChromeBar(
            visible = uiState.isChromeVisible,
            activeSurahName = playingSurahName,
            activePlayingVerse = uiState.activePlayingVerse,
            isAudioPlaying = uiState.isAudioPlaying,
            isAudioActive = uiState.isAudioActive,
            themeSpec = themeSpec,
            onOpenSearch = {
                quickJumpAutoFocusSearch = true
                showQuickJump = true
            },
            onTogglePlayPause = viewModel::togglePlayPause,
            onSkipPrevious = viewModel::skipPreviousAyah,
            onSkipNext = viewModel::skipNextAyah,
            onOpenAudioOptions = { showAudioOptions = true },
            onStopAudio = viewModel::stopPlayback,
            rewayah = uiState.rewayah,
            recitationOverlayState = recitationState,
            onToggleRecitationMic = { recitationHandler.onToggleMic(uiState.currentPage) },
            isAudioLoading = uiState.isAudioLoading,
            activeVerseLabel = uiState.playingVerseLabel ?: uiState.activePlayingVerse?.asKeyString(),
            isVerseTrackingUnavailable = uiState.isVerseTrackingUnavailable,
            isVerseNavEnabled = uiState.canStepVerses,
            playbackError = uiState.playbackError?.text(strings),
            onPeekAyah = { recitationHandler.onPeekAyah(uiState.currentPage) },
            onPeekWord = { recitationHandler.onPeekWord(uiState.currentPage) },
            onStopRecitation = recitationHandler::onStop,
            onToggleRecitationHideText = recitationHandler::onToggleHideText,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth(),
        )

        // ── Dormant In-Mushaf Recitation Status Host (0 nodes when disabled) ──
        // The bottom bar has the status line itself.
        if (!uiState.isChromeVisible) {
            MushafRecitationOverlayHost(
                state = recitationState,
                rewayahId = uiState.rewayah.canonicalSlug,
                isDarkTheme = themeSpec.isDark,
                textColor = themeSpec.text,
                surfaceColor = themeSpec.background,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(bottom = 18.dp),
            )
        }

        // ── Transient Toast Banner (`reader:verseUnits.preparing`, Rewayah notices) ──
        AnimatedVisibility(
            visible = uiState.toast != null,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(
                    start = 24.dp,
                    end = 24.dp,
                    bottom = if (uiState.isChromeVisible) 76.dp else 28.dp,
                ),
        ) {
            val toast = uiState.toast
            if (toast != null) {
                Surface(
                    shape = RoundedCornerShape(14.dp),
                    color = themeSpec.text,
                    border = BorderStroke(1.dp, themeSpec.pageBg.copy(alpha = 0.14f)),
                    shadowElevation = 6.dp,
                    // TalkBack reads it like the system toast React Native shows.
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                ) {
                    Text(
                        text = toast.text(strings),
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = themeSpec.pageBg,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                    )
                }
            }
        }
    }

    // ── Mushaf Search & Quick Jump Overlay (Fullscreen Phone / 560x740 Tablet Dialog) ──
    if (showQuickJump) {
        MushafSearchView(
            currentPage = uiState.currentPage,
            script = uiState.script,
            bookmarks = uiState.bookmarks,
            repository = repository,
            themeSpec = themeSpec,
            isTablet = isTablet,
            autoFocusSearch = quickJumpAutoFocusSearch,
            onJumpToPage = { p ->
                showQuickJump = false
                viewModel.jumpToPage(p)
            },
            onJumpToSurah = { s ->
                showQuickJump = false
                viewModel.jumpToSurah(s)
            },
            onJumpToVerse = { vk ->
                showQuickJump = false
                viewModel.jumpToVerse(vk)
            },
            onJumpToJuz = { j ->
                showQuickJump = false
                viewModel.jumpToJuz(j)
            },
            onDismiss = { showQuickJump = false },
            rewayah = uiState.rewayah,
            onOpenVerse = { target ->
                showQuickJump = false
                viewModel.openSearchTarget(target)
            },
            recentReads = uiState.recentReads,
            onResumeRead = { index ->
                showQuickJump = false
                viewModel.resumeRead(index)
            },
            onClearRecentReads = viewModel::clearRecentReads,
        )
    }

    // ── Mushaf Display & Rewayah Settings Sheet ───────────────────────────────
    if (showSettings) {
        MushafSettingsSheet(
            uiState = uiState,
            isTablet = isTablet,
            onSelectReadingMode = viewModel::setReadingMode,
            onSelectScrollMode = viewModel::setScrollMode,
            onSelectPageDesign = viewModel::setPageDesign,
            onSelectRenderer = viewModel::setRenderer,
            onSelectRewayah = viewModel::setRewayah,
            onSelectReadingTheme = { spec ->
                viewModel.setReadingTheme(spec)
                val updatedMode = viewModel.uiState.value.appearanceMode
                if (appearanceMode != null && updatedMode != appearanceMode) {
                    onSelectAppearanceMode?.invoke(updatedMode)
                }
            },
            onSelectAppearanceMode = { mode ->
                viewModel.setAppearanceMode(mode, systemDark)
                onSelectAppearanceMode?.invoke(mode)
            },
            onSetTajweedEnabled = viewModel::setTajweedEnabled,
            onSetShowRewayahDiffs = viewModel::setShowRewayahDiffs,
            onSetShowThemes = viewModel::setShowThemes,
            onSelectAllahNameColor = viewModel::setAllahNameHighlightColor,
            onSelectTextWeight = viewModel::setArabicTextWeight,
            onSetFontScale = viewModel::setFontScale,
            onSetTranslationFontScale = viewModel::setTranslationFontScale,
            onSetShowTranslationsInVerseMode = viewModel::setShowTranslationsInVerseMode,
            onSetWbwInlineEnabled = viewModel::setWbwInlineEnabled,
            onSetWbwShowTranslation = viewModel::setWbwShowTranslation,
            onSetWbwShowTransliteration = viewModel::setWbwShowTransliteration,
            onToggleTranslationEdition = viewModel::toggleTranslationEdition,
            onSetShowTransliteration = viewModel::setShowTransliteration,
            onSetTransliterationFontScale = viewModel::setTransliterationFontScale,
            recitationModel = recitation?.modelInfo,
            onRemoveRecitationModel = { recitation?.removeModels?.invoke() },
            onDismiss = { showSettings = false },
        )
    }

    // ── Audio Playback & A-B Repeat Options Sheet ─────────────────────────────
    val pendingStart = uiState.pendingPlaybackStart
    if (showAudioOptions || pendingStart != null) {
        val pageVerses by produceState<Pair<VerseKey, VerseKey>?>(initialValue = null) {
            value = viewModel.currentPageVerses()
        }
        val rangeStart = uiState.repeatRangeStart
        val rangeEnd = uiState.repeatRangeEnd
        // "Play from here" has an end but no start: its options open on the page.
        val defaultRange = when {
            pendingStart != null -> pendingStart to VerseKey(
                pendingStart.surah,
                RustQuranMetadata.maxAyahForSurah(pendingStart.surah) ?: pendingStart.ayah,
            )
            rangeStart != null && rangeEnd != null -> rangeStart to rangeEnd
            else -> pageVerses
        }
        // A verse that is part of a Hafs verse: the Hafs range alone would reopen on the whole one.
        val activeRangeUnits = viewModel.repeatedUnitKeys
            ?.takeIf { (rewayah, _) -> pendingStart == null && rewayah == uiState.rewayah }
            ?.let { (_, keys) ->
                val first = unitVerseKeyOrNull(keys.first)
                val last = unitVerseKeyOrNull(keys.second)
                if (first != null && last != null) first to last else null
            }
        MushafAudioOptionsSheet(
            reciters = uiState.mushafReciters,
            selectedRewayatId = uiState.mushafRewayatId,
            playbackRate = uiState.playbackRate,
            autoPageTurnEnabled = uiState.autoPageTurnEnabled,
            hasActiveAbRepeat = uiState.hasActiveAbRepeat,
            defaultRangeStart = defaultRange?.first,
            defaultRangeEnd = defaultRange?.second,
            defaultVerseRepeatCount = uiState.savedVerseRepeatCount,
            defaultRangeRepeatCount = uiState.savedRangeRepeatCount,
            themeSpec = themeSpec,
            onSelectReciter = viewModel::selectReciter,
            onSetPlaybackRate = viewModel::setPlaybackRate,
            onToggleAutoPageTurn = viewModel::toggleAutoPageTurn,
            onPlayRange = viewModel::playSelectedRange,
            onClearAbRepeat = viewModel::clearAbRepeat,
            onDismiss = {
                showAudioOptions = false
                viewModel.clearPendingPlaybackStart()
            },
            rewayah = uiState.rewayah,
            isTablet = isTablet,
            defaultStartUnit = uiState.pendingPlaybackUnitKey?.let(::unitVerseKeyOrNull),
            activeRangeUnits = activeRangeUnits,
        )
    }

    // ── Verse Actions Hub & 11-Tab Study Sheet ────────────────────────────────
    val selectedVerse = uiState.selectedVerse
    if (selectedVerse != null) {
        val shareCardPresenter = remember(context, onShareVerseCard) {
            (context.applicationContext as? BayaanApplication)?.shareCardPresenter
                ?: SystemTextShareCardPresenter { _, request ->
                    onShareVerseCard(VerseKey(request.surahNumber, request.ayahStart))
                }
        }
        val selectedMarks = uiState.unitMarks
            ?.takeIf { it.rewayah == uiState.rewayah && uiState.selectedUnitKeys.isNotEmpty() }
        VerseActionsSheet(
            verseKey = selectedVerse,
            pageNumber = uiState.currentPage,
            isBookmarked = selectedMarks?.bookmarkedUnitKeys?.containsAll(uiState.selectedUnitKeys)
                ?: (selectedVerse in uiState.bookmarkedVerses),
            activeHighlight = if (selectedMarks != null) {
                selectedMarks.highlightByUnitKey[uiState.selectedUnitKeys.first()]
            } else {
                uiState.highlightsByVerse[selectedVerse]
            },
            repository = repository,
            onPlayVerse = { viewModel.playMushafFromVerse(selectedVerse, uiState.selectedUnitKeys.firstOrNull()) },
            onJumpToVerse = { targetVerse ->
                viewModel.dismissVerseSelection()
                viewModel.jumpToVerse(targetVerse)
            },
            onDismiss = viewModel::dismissVerseSelection,
            initialWordPosition = uiState.selectedWordPosition,
            initialScreen = if (uiState.selectedWordPosition != null) {
                VerseSheetScreen.WORD_STUDY
            } else {
                VerseSheetScreen.MENU
            },
            wordStudyOnly = uiState.wordStudyOnly,
            selectionVerseKeys = uiState.selectedVerseKeys.toList().ifEmpty { listOf(selectedVerse) },
            selectionUnitKeys = uiState.selectedUnitKeys,
            rewayah = uiState.rewayah,
            readingTheme = themeSpec,
            selectedTranslationIds = uiState.selectedTranslationIds,
            // The sheet's word views are Hafs in every rewayah; its verse text checks the rewayah itself.
            tajweedEnabled = uiState.tajweedEnabled,
            shareCardPresenter = shareCardPresenter,
            onToggleTranslationEdition = viewModel::toggleTranslationEdition,
            onReorderTranslationEdition = viewModel::reorderTranslationEdition,
            onRepeatVerse = { vk ->
                val selection = uiState.selectedVerseKeys.takeIf { vk in it }
                viewModel.configureAbRepeat(
                    startVerse = selection?.min() ?: vk,
                    endVerse = selection?.max() ?: vk,
                    unitKeys = if (selection != null) uiState.selectedUnitKeys else emptyList(),
                )
            },
            onPlayWordAudio = { vk, pos, url -> viewModel.playWordAudio(vk, pos, url) },
            arabicTextWeight = uiState.arabicTextWeight,
            onJumpToWords = { verseKey, positions ->
                viewModel.dismissVerseSelection()
                viewModel.openSearchTarget(
                    MushafVerseTarget(verseKey, rewayah = uiState.rewayah, flashPositions = positions),
                )
            },
            onOpenContentSettings = onOpenContentSettings?.let { open ->
                {
                    viewModel.dismissVerseSelection()
                    open()
                }
            },
        )
    }

    // ── Possible Mistake of the Reader's Own Recitation (opt-in builds) ────────
    tappedMark?.let { mark ->
        // The take is held while the reader looks at the mark, and goes on listening after it.
        DisposableEffect(recitationHandler) { onDispose { recitationHandler.onMistakeSheetClosed() } }
        RecitationMistakeSheet(
            mark = mark,
            repository = repository,
            script = uiState.script,
            themeSpec = themeSpec,
            onListen = { verseKey ->
                tappedMark = null
                viewModel.configureAbRepeat(verseKey, verseRepeatCount = 1, rangeRepeatCount = 1)
            },
            onReadCorrectly = { corrected ->
                tappedMark = null
                recitationHandler.onDismissMistake(corrected)
            },
            onDismiss = { tappedMark = null },
        )
    }
    if (recitation != null) {
        MushafRecitationSheets(
            recitation = recitation,
            repository = repository,
            script = uiState.script,
            themeSpec = themeSpec,
            onShowVerse = { viewModel.jumpToVerse(it) },
        )
    }
}

private enum class ReaderSurface { PAGES, PAGE_SCROLL, SPREAD, VERSE_PAGES, VERSE_SCROLL }

private fun readerSurface(
    mode: MushafReadingMode,
    scrollMode: MushafScrollMode,
    isTabletLandscape: Boolean,
): ReaderSurface {
    val isHorizontal = scrollMode == MushafScrollMode.HORIZONTAL
    return when (mode) {
        MushafReadingMode.VERSE_BY_VERSE ->
            if (isHorizontal) ReaderSurface.VERSE_PAGES else ReaderSurface.VERSE_SCROLL
        MushafReadingMode.DUAL_SPREAD -> ReaderSurface.SPREAD
        MushafReadingMode.CLASSIC_PAGE -> when {
            !isHorizontal -> ReaderSurface.PAGE_SCROLL
            isTabletLandscape -> ReaderSurface.SPREAD
            else -> ReaderSurface.PAGES
        }
    }
}

private suspend fun PagerState.goTo(index: Int, isAnimated: Boolean) {
    when {
        currentPage == index && !isScrollInProgress -> Unit
        isAnimated && abs(currentPage - index) == 1 -> animateScrollToPage(index)
        else -> scrollToPage(index)
    }
}

@Composable
private fun PageLoadFailed(themeSpec: ReadingThemeSpec, onRetry: () -> Unit, modifier: Modifier = Modifier) {
    val strings = LocalBayaanStrings.current
    MushafLoadFailedNotice(
        title = strings.get("reader:mushaf.loadFailedTitle", fallback = "Couldn't load the mushaf"),
        body = strings.get(
            "reader:mushaf.loadFailedBody",
            fallback = "Check that your device has some free storage, then try again.",
        ),
        themeSpec = themeSpec,
        onRetry = onRetry,
        modifier = modifier,
    )
}

/** One page of the verse list, or all of them as one list. */
@Composable
private fun VerseListPage(
    pageNumber: Int,
    pageDesign: MushafPageDesign?,
    uiState: MushafUiState,
    themeSpec: ReadingThemeSpec,
    viewModel: MushafViewModel,
    /** The whole mushaf in one list, in place of the one page. */
    continuous: ContinuousVerseList? = null,
) {
    if (continuous == null && pageNumber in uiState.failedVersePages) {
        MushafLoadFailedNotice(
            title = verseListFailedTitle(LocalBayaanStrings.current, uiState.rewayah),
            body = null,
            themeSpec = themeSpec,
            onRetry = viewModel::reloadPages,
        )
        return
    }
    VerseByVerseScreen(
        pageNumber = pageNumber,
        rewayah = uiState.rewayah,
        entries = uiState.verseEntriesByPage[pageNumber].orEmpty(),
        isLoading = pageNumber !in uiState.verseEntriesByPage,
        themeSpec = themeSpec,
        tajweedEnabled = uiState.tajweedEnabled,
        allahNameColor = uiState.allahNameColor,
        fontScale = uiState.fontScale,
        translationFontScale = uiState.translationFontScale,
        arabicTextWeight = uiState.arabicTextWeight,
        showTranslations = uiState.showTranslationsInVerseMode,
        wbwInlineEnabled = uiState.wbwInlineEnabled,
        wbwShowTranslation = uiState.wbwShowTranslation,
        wbwShowTransliteration = uiState.wbwShowTransliteration,
        activePlayingVerse = uiState.activePlayingVerse.takeIf { uiState.isAudioPlaying },
        bookmarkedVerses = uiState.bookmarkedVerses,
        notedVerses = uiState.notedVerses,
        highlightsByVerse = uiState.highlightsByVerse,
        unitMarks = uiState.unitMarks?.takeIf { it.rewayah == uiState.rewayah },
        selectedVerseKeys = uiState.selectedVerseKeys,
        searchHighlightedVerse = uiState.searchHighlightedVerse,
        // The same with the bars hidden, so the text does not jump when they go.
        contentPadding = PaddingValues(top = 76.dp, bottom = 76.dp),
        onWordTap = { vk, pos, studyOnly -> viewModel.openWordStudy(vk, pos, studyOnly) },
        onOpenVerseActions = { vk -> viewModel.openVerseActions(vk) },
        onNavigatePage = viewModel::turnToPage,
        script = uiState.script,
        showTransliteration = uiState.showTransliteration,
        isAudioPlaying = uiState.isAudioPlaying,
        onToggleChrome = viewModel::toggleChrome,
        onOpenRow = { row -> viewModel.openVerseActions(row) },
        activePlayingVerses = if (uiState.isAudioPlaying) uiState.activePlayingVerses else emptySet(),
        playingUnitKeys = if (uiState.isAudioPlaying) uiState.playingUnitKeys else emptySet(),
        selectedUnitKeys = uiState.selectedUnitKeys,
        playingBasmalaSurah = uiState.playingBasmalaSurah.takeIf { uiState.isAudioPlaying },
        transliterationFontScale = uiState.transliterationFontScale,
        searchHighlightedUnitKey = uiState.searchHighlightedUnitKey,
        jumpCount = uiState.jumpCount,
        isJumpTarget = uiState.jumpPage == pageNumber,
        askedSurah = uiState.askedSurah?.takeIf { it.page == pageNumber }?.surah,
        pageDesign = pageDesign,
        continuous = continuous,
        jumpPage = uiState.jumpPage,
        isTurn = uiState.isJumpAnimated,
        onShownPage = viewModel::onPageSettled,
        onRetry = viewModel::reloadPages,
        followsToNextPage = uiState.autoPageTurnEnabled,
        modifier = Modifier.fillMaxSize(),
    )
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
