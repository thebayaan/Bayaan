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
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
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
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.distinctUntilChanged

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
) {
    val systemDark = isSystemInDarkTheme()
    val localAppDark = Bayaan.colors.isDark
    val effectiveInitialSystemDark = if (appearanceMode == null) localAppDark || systemDark else systemDark

    val viewModel: MushafViewModel = viewModel(
        key = "mushaf_${initialPage}_${initialHighlightedVerse?.asKeyString() ?: "none"}",
        factory = MushafViewModel.factory(
            initialPage = initialPage,
            initialHighlightedVerse = initialHighlightedVerse,
            repository = repository,
            playerBridge = playerBridge,
            initialSystemDark = effectiveInitialSystemDark,
            initialAppearanceMode = appearanceMode,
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
    val context = LocalContext.current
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

    var showQuickJump by rememberSaveable { mutableStateOf(false) }
    var quickJumpAutoFocusSearch by rememberSaveable { mutableStateOf(false) }
    var showSettings by rememberSaveable { mutableStateOf(false) }
    var showAudioOptions by rememberSaveable { mutableStateOf(false) }

    // Keep-Screen-On lifecycle binding
    DisposableEffect(view, uiState.keepScreenOn) {
        view.keepScreenOn = uiState.keepScreenOn
        onDispose {
            view.keepScreenOn = false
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
            activity?.requestedOrientation = if (isTablet) {
                ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            } else {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            }
        }
    }

    // Edge-to-edge system bar appearance + immersive status bar toggle
    DisposableEffect(view, themeSpec.isDark, uiState.isChromeVisible, uiState.readingMode) {
        val activity = context.findActivity()
        val window = activity?.window
        if (window != null) {
            val controller = WindowCompat.getInsetsController(window, view)
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.isAppearanceLightStatusBars = !themeSpec.isDark
            controller.isAppearanceLightNavigationBars = !themeSpec.isDark

            val hideStatusBars = !uiState.isChromeVisible &&
                uiState.readingMode != MushafReadingMode.VERSE_BY_VERSE
            if (hideStatusBars) {
                controller.hide(WindowInsetsCompat.Type.statusBars())
            } else {
                controller.show(WindowInsetsCompat.Type.statusBars())
            }
        }
        onDispose {
            val disposeWindow = context.findActivity()?.window
            if (disposeWindow != null) {
                WindowCompat.getInsetsController(disposeWindow, view)
                    .show(WindowInsetsCompat.Type.statusBars())
            }
        }
    }

    // Auto-dismiss transient toast after 2.4s
    LaunchedEffect(uiState.toast?.nonce) {
        if (uiState.toast != null) {
            delay(2_400L)
            viewModel.dismissToast()
        }
    }

    // Horizontal pager & continuous vertical LazyColumn state (strictly 604 pages)
    val horizontalPagerState = rememberPagerState(
        initialPage = (uiState.currentPage - 1).coerceIn(0, TOTAL_MUSHAF_PAGES - 1),
        pageCount = { TOTAL_MUSHAF_PAGES },
    )
    val verticalListState = rememberLazyListState(
        initialFirstVisibleItemIndex = (uiState.currentPage - 1).coerceIn(0, TOTAL_MUSHAF_PAGES - 1),
    )

    // Keep active Classic scroll surface synced with jumpToPage / follow-along auto-turn
    LaunchedEffect(uiState.currentPage, uiState.readingMode, uiState.scrollMode) {
        if (uiState.readingMode != MushafReadingMode.CLASSIC_PAGE) return@LaunchedEffect
        val targetIndex = (uiState.currentPage - 1).coerceIn(0, TOTAL_MUSHAF_PAGES - 1)
        when (uiState.scrollMode) {
            MushafScrollMode.HORIZONTAL -> {
                if (horizontalPagerState.currentPage != targetIndex) {
                    horizontalPagerState.scrollToPage(targetIndex)
                }
            }
            MushafScrollMode.VERTICAL -> {
                if (verticalListState.firstVisibleItemIndex != targetIndex) {
                    verticalListState.scrollToItem(targetIndex)
                }
            }
        }
    }

    LaunchedEffect(horizontalPagerState, uiState.readingMode, uiState.scrollMode) {
        if (uiState.readingMode != MushafReadingMode.CLASSIC_PAGE ||
            uiState.scrollMode != MushafScrollMode.HORIZONTAL
        ) {
            return@LaunchedEffect
        }
        snapshotFlow { horizontalPagerState.currentPage + 1 }
            .distinctUntilChanged()
            .collect { settledPage ->
                viewModel.onPageSettled(settledPage)
            }
    }

    LaunchedEffect(verticalListState, uiState.readingMode, uiState.scrollMode) {
        if (uiState.readingMode != MushafReadingMode.CLASSIC_PAGE ||
            uiState.scrollMode != MushafScrollMode.VERTICAL
        ) {
            return@LaunchedEffect
        }
        snapshotFlow { verticalListState.firstVisibleItemIndex + 1 }
            .distinctUntilChanged()
            .collect { visiblePage ->
                viewModel.onPageSettled(visiblePage)
            }
    }

    // Signal Android TTFD (`StartupTimingMetric.timeToFullDisplayMs`) once the initial Mushaf page is ready.
    ReportDrawnWhen { uiState.pageDataMap[uiState.currentPage] != null }

    val userAnnotations = remember(
        uiState.bookmarkedVerses,
        uiState.highlightsByVerse,
        uiState.selectedVerseKeys,
        uiState.selectedWordIds,
    ) {
        MushafUserAnnotations(
            bookmarkedVerses = uiState.bookmarkedVerses,
            highlightsByVerse = uiState.highlightsByVerse,
            selectedVerseKeys = uiState.selectedVerseKeys,
            selectedWordIds = uiState.selectedWordIds,
        )
    }
    val spreadPages = remember(uiState.pageDataMap) {
        MushafPageDataMap(uiState.pageDataMap)
    }

    val currentDecorations = uiState.pageDataMap[uiState.currentPage]?.decorations
    val playingSurahName = uiState.playingSurah?.let { localizedSurahName(strings, it) }.orEmpty()

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(themeSpec.pageBg),
    ) {
        // ── Main Reader Surface (3 Reading Modes) ─────────────────────────────
        val effectiveReadingMode = if (
            uiState.readingMode == MushafReadingMode.CLASSIC_PAGE &&
            isTabletLandscape &&
            uiState.scrollMode == MushafScrollMode.HORIZONTAL
        ) {
            MushafReadingMode.DUAL_SPREAD
        } else {
            uiState.readingMode
        }
        when (effectiveReadingMode) {
            MushafReadingMode.CLASSIC_PAGE -> {
                when (uiState.scrollMode) {
                    MushafScrollMode.HORIZONTAL -> {
                        // Explicit LTR pager + reverseLayout = true guarantees physical RTL Arabic book turn;
                        // restore outerLayoutDirection inside each page so Arabic metadata/RTL works properly.
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                            HorizontalPager(
                                state = horizontalPagerState,
                                reverseLayout = true,
                                beyondViewportPageCount = 1,
                                key = { pageIndex -> pageIndex + 1 },
                                modifier = Modifier.fillMaxSize(),
                            ) { pageIndex ->
                                val pageNumber = pageIndex + 1
                                CompositionLocalProvider(LocalLayoutDirection provides outerLayoutDirection) {
                                    MushafPageFrame(
                                        pageNumber = pageNumber,
                                        pageData = uiState.pageDataMap[pageNumber],
                                        repository = repository,
                                        renderer = uiState.renderer,
                                        rewayah = uiState.rewayah,
                                        pageDesign = uiState.pageDesign,
                                        themeSpec = themeSpec,
                                        tajweedEnabled = uiState.tajweedEnabled,
                                        showRewayahDiffs = uiState.showRewayahDiffs,
                                        allahNameHighlightEnabled = uiState.allahNameHighlightEnabled,
                                        allahNameColor = uiState.allahNameColor,
                                        activePlayingVerses = uiState.activePlayingVerses,
                                        userAnnotations = userAnnotations,
                                        searchHighlightedVerse = uiState.searchHighlightedVerse,
                                        searchHighlightedWordPosition = uiState.searchHighlightedWordPosition,
                                        arabicTextWeight = uiState.arabicTextWeight,
                                        onViewportMeasured = viewModel::onViewportMeasured,
                                        onToggleImmersive = viewModel::toggleChrome,
                                        onLongPressDk = { hit -> viewModel.onLongPressDk(pageNumber, hit) },
                                        onLongPressQcf = { x, y, fb -> viewModel.onLongPressQcf(pageNumber, x, y, fb) },
                                        onLongPressNotReady = viewModel::onLongPressNotReady,
                                        symmetricEdges = isTablet,
                                        centerOpeningPages = true,
                                        modifier = Modifier.fillMaxSize(),
                                    )
                                }
                            }
                        }
                    }

                    MushafScrollMode.VERTICAL -> {
                        // Continuous top-aligned vertical Mushaf scroll (no snap lock; opening pages top-aligned)
                        LazyColumn(
                            state = verticalListState,
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(
                                count = TOTAL_MUSHAF_PAGES,
                                key = { pageIndex -> pageIndex + 1 },
                            ) { pageIndex ->
                                val pageNumber = pageIndex + 1
                                MushafPageFrame(
                                    pageNumber = pageNumber,
                                    pageData = uiState.pageDataMap[pageNumber],
                                    repository = repository,
                                    renderer = uiState.renderer,
                                    rewayah = uiState.rewayah,
                                    pageDesign = MushafPageDesign.FULLSCREEN,
                                    themeSpec = themeSpec,
                                    tajweedEnabled = uiState.tajweedEnabled,
                                    showRewayahDiffs = uiState.showRewayahDiffs,
                                    allahNameHighlightEnabled = uiState.allahNameHighlightEnabled,
                                    allahNameColor = uiState.allahNameColor,
                                    activePlayingVerses = uiState.activePlayingVerses,
                                    userAnnotations = userAnnotations,
                                    searchHighlightedVerse = uiState.searchHighlightedVerse,
                                    searchHighlightedWordPosition = uiState.searchHighlightedWordPosition,
                                    arabicTextWeight = uiState.arabicTextWeight,
                                    onViewportMeasured = viewModel::onViewportMeasured,
                                    onToggleImmersive = viewModel::toggleChrome,
                                    onLongPressDk = { hit -> viewModel.onLongPressDk(pageNumber, hit) },
                                    onLongPressQcf = { x, y, fb -> viewModel.onLongPressQcf(pageNumber, x, y, fb) },
                                    onLongPressNotReady = viewModel::onLongPressNotReady,
                                    symmetricEdges = false,
                                    centerOpeningPages = false,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .fillParentMaxHeight(),
                                )
                            }
                        }
                    }
                }
            }

            MushafReadingMode.DUAL_SPREAD -> {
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
                    activePlayingVerses = uiState.activePlayingVerses,
                    userAnnotations = userAnnotations,
                    searchHighlightedVerse = uiState.searchHighlightedVerse,
                    searchHighlightedWordPosition = uiState.searchHighlightedWordPosition,
                    arabicTextWeight = uiState.arabicTextWeight,
                    onViewportMeasured = viewModel::onViewportMeasured,
                    onSpreadSettled = viewModel::onPageSettled,
                    onToggleImmersive = viewModel::toggleChrome,
                    onLongPressDk = viewModel::onLongPressDk,
                    onLongPressQcf = viewModel::onLongPressQcf,
                    onLongPressNotReady = viewModel::onLongPressNotReady,
                    modifier = Modifier.fillMaxSize(),
                )
            }

            MushafReadingMode.VERSE_BY_VERSE -> {
                VerseByVerseScreen(
                    pageNumber = uiState.currentPage,
                    rewayah = uiState.rewayah,
                    entries = uiState.verseByVerseEntries,
                    isLoading = uiState.isVerseByVerseLoading,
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
                    activePlayingVerse = uiState.activePlayingVerse,
                    bookmarkedVerses = uiState.bookmarkedVerses,
                    notedVerses = uiState.notedVerses,
                    highlightsByVerse = uiState.highlightsByVerse,
                    selectedVerseKeys = uiState.selectedVerseKeys,
                    searchHighlightedVerse = uiState.searchHighlightedVerse,
                    contentPadding = PaddingValues(
                        top = if (uiState.isChromeVisible) 76.dp else 18.dp,
                        bottom = if (uiState.isChromeVisible) 76.dp else 28.dp,
                    ),
                    onWordTap = { vk, pos, studyOnly -> viewModel.openWordStudy(vk, pos, studyOnly) },
                    onOpenVerseActions = viewModel::openVerseActions,
                    onNavigatePage = viewModel::jumpToPage,
                    modifier = Modifier.fillMaxSize(),
                )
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
            recitationOverlayState = recitationOverlayState,
            onToggleRecitationMic = { recitationActions.onToggleMic(uiState.currentPage) },
            isAudioLoading = uiState.isAudioLoading,
            activeVerseLabel = uiState.playingVerseLabel ?: uiState.activePlayingVerse?.asKeyString(),
            isVerseTrackingUnavailable = uiState.isVerseTrackingUnavailable,
            isVerseNavEnabled = uiState.canStepVerses,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth(),
        )

        // ── Dormant In-Mushaf Recitation Status Host (0 nodes when disabled) ──
        MushafRecitationOverlayHost(
            state = recitationOverlayState,
            rewayahId = uiState.rewayah.canonicalSlug,
            isDarkTheme = themeSpec.isDark,
            textColor = themeSpec.text,
            surfaceColor = themeSpec.background,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = if (uiState.isChromeVisible) 66.dp else 18.dp),
        )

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
                val baseMessage = if (toast.params.isNotEmpty()) {
                    strings.format(toast.i18nKey, toast.params, fallback = toast.fallback)
                } else {
                    strings.get(toast.i18nKey, fallback = toast.fallback)
                }
                val message = if (!toast.subtitle.isNullOrBlank()) {
                    "$baseMessage: ${toast.subtitle}"
                } else {
                    baseMessage
                }
                Surface(
                    shape = RoundedCornerShape(14.dp),
                    color = themeSpec.text,
                    border = BorderStroke(1.dp, themeSpec.pageBg.copy(alpha = 0.14f)),
                    shadowElevation = 6.dp,
                ) {
                    Text(
                        text = message,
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
            onRecordSearchHistory = viewModel::recordSearchHistory,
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
        VerseActionsSheet(
            verseKey = selectedVerse,
            pageNumber = uiState.currentPage,
            isBookmarked = selectedVerse in uiState.bookmarkedVerses,
            activeHighlight = uiState.highlightsByVerse[selectedVerse],
            repository = repository,
            onPlayVerse = { viewModel.playMushafFromVerse(selectedVerse) },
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
            rewayah = uiState.rewayah,
            readingTheme = themeSpec,
            selectedTranslationIds = uiState.selectedTranslationIds,
            tajweedEnabled = uiState.tajweedEnabled && uiState.rewayah == RewayahId.HAFS,
            shareCardPresenter = shareCardPresenter,
            onToggleTranslationEdition = viewModel::toggleTranslationEdition,
            onReorderTranslationEdition = viewModel::reorderTranslationEdition,
            onRepeatVerse = { vk ->
                val selection = uiState.selectedVerseKeys.takeIf { vk in it } ?: setOf(vk)
                viewModel.configureAbRepeat(startVerse = selection.min(), endVerse = selection.max())
            },
            onPlayWordAudio = { vk, pos, url -> viewModel.playWordAudio(vk, pos, url) },
        )
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
