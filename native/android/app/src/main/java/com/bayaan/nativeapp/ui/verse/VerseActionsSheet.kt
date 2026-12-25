package com.bayaan.nativeapp.ui.verse

import androidx.activity.compose.BackHandler
import com.bayaan.nativeapp.ui.share.InlineShareCardStudio
import com.bayaan.nativeapp.share.toShareCardContent
import com.bayaan.nativeapp.share.StudioShareCardPresenter
import com.bayaan.nativeapp.share.ShareCardTheme
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.material3.Text
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.LocalShareCardPresenter
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.ShareCardPresenter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.clearOfStatusBar
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.mushaf.EngineUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.mushafSheetTopBorder
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.study.VerseStudyGateway
import com.bayaan.nativeapp.ui.study.VerseStudyStateController
import com.bayaan.nativeapp.ui.study.WordStudyInternalTab
import com.bayaan.nativeapp.ui.study.localizeDigits
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.studyPaletteFor
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.windowDp
import kotlinx.coroutines.launch

/**
 * 1:1 `origin/develop@e7495f2e` `VerseActionsSheet` (`components/sheets/VerseActionsSheet.tsx`)
 * built natively in Jetpack Compose Material 3:
 *
 * - **Material 3 bottom sheet chrome**: `20dp` top corners, `theme.background`, `0.30` scrim,
 *   drag indicator (`40dp x 2.5dp`, `text @ 30%`) on the Actions Hub collapsing to `0dp` on
 *   sub-screens, and tablet clamping (`560dp` max width / `760dp` max height).
 * - **Grouped vertical cards Actions Hub** (4 cards: LISTEN, STUDY, EXPLORE, SHARE — NOT a
 *   generic button grid; ZERO Bookmark Folders; ZERO RFC-018 Community Reflections).
 * - **Exact Android Back-button stepping**:
 *   `ROOT_SEARCH -> WORD_STUDY (or WORD_BY_WORD, where the root was tapped) -> MENU (Hub) -> close`.
 * - **All 11 Study sub-screens** loaded lazily & cancellably (`FfiCancellationToken`) from Rust:
 *   Translations, Tafseer, Word by Word, Word Study (`'words'` & lazy `'books'` I'rab), Gharib,
 *   Rasm (UTF-16 `[markFrom, markTo)`), distinct `similar` & distinct `phrases` (Mutashabihat),
 *   Ayah Themes, Qira'at / 8 Rewayat Readings, Root Explorer (`searchRootById`), and Note /
 *   Highlight / Share (`ShareCardPresenter` seam). Copy is one tap, as in RN.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun VerseActionsSheet(
    verseKey: VerseKey,
    pageNumber: Int,
    isBookmarked: Boolean,
    activeHighlight: VerseHighlight?,
    repository: BayaanRepository,
    onPlayVerse: () -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    onDismiss: () -> Unit,
    initialWordPosition: Int? = null,
    initialScreen: VerseSheetScreen? = null,
    wordStudyOnly: Boolean = false,
    selectionVerseKeys: List<VerseKey> = listOf(verseKey),
    /**
     * The selected verses in [rewayah]'s own numbering (`"2:253"`), which [selectionVerseKeys]
     * cannot say for a verse that is part of a Hafs verse. Without them the sheet acts on every
     * verse of the rewayah holding words of [selectionVerseKeys].
     */
    selectionUnitKeys: List<String> = emptyList(),
    rewayah: RewayahId? = null,
    readingTheme: ReadingThemeSpec? = null,
    selectedTranslationIds: List<String> = emptyList(),
    tajweedEnabled: Boolean = true,
    studyGateway: VerseStudyGateway? = null,
    shareCardPresenter: ShareCardPresenter? = null,
    onToggleTranslationEdition: ((String) -> Unit)? = null,
    onReorderTranslationEdition: ((Int, Int) -> Unit)? = null,
    onRepeatVerse: ((VerseKey) -> Unit)? = null,
    onPlayWordAudio: ((VerseKey, Int, String) -> Unit)? = null,
    onOpenContentSettings: (() -> Unit)? = null,
    /** How thick the reader draws the mushaf's words. */
    arabicTextWeight: MushafTextWeight = MushafTextWeight.NORMAL,
    /** Opens a verse on some of its words, by mushaf slot of the Hafs verse (root search results). */
    onJumpToWords: ((VerseKey, Set<Int>) -> Unit)? = null,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val view = LocalView.current
    var isPreparingCopy by remember { mutableStateOf(false) }
    var shareRequest by remember(verseKey, selectionVerseKeys) { mutableStateOf<ShareCardPresentationRequest?>(null) }
    val configuration = LocalConfiguration.current
    val screenHeightDp = configuration.screenHeightDp
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val strings = LocalBayaanStrings.current
    val bayaanColors = Bayaan.colors
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()

    val resolvedRewayah = rewayah ?: prefs.rewayah
    val palette = remember(bayaanColors, readingTheme) {
        studyPaletteFor(colors = bayaanColors, readingTheme = readingTheme)
    }
    val localSharePresenter = LocalShareCardPresenter.current
    val resolvedSharePresenter = remember(context, shareCardPresenter, localSharePresenter) {
        shareCardPresenter
            ?: (context.applicationContext as? BayaanApplication)?.shareCardPresenter
            ?: localSharePresenter
    }

    val unitMarksSource = remember(context) {
        EngineUnitMarksSource { (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine }
    }
    val analyticsEvents = remember(context) {
        { (context.applicationContext as? BayaanApplication)?.analyticsCoordinator?.events }
    }

    val controller = remember(
        verseKey,
        selectionVerseKeys,
        selectionUnitKeys,
        initialWordPosition,
        initialScreen,
        resolvedRewayah,
        wordStudyOnly,
        repository,
        studyGateway,
    ) {
        if (studyGateway != null) {
            VerseStudyStateController(
                initialVerseKey = verseKey,
                initialWordPosition = initialWordPosition,
                initialSelectedTranslationIds = selectedTranslationIds,
                initialSelectionVerseKeys = selectionVerseKeys,
                initialUnitKeys = selectionUnitKeys,
                initialRewayah = resolvedRewayah,
                initialScreen = initialScreen,
                wordStudyOnly = wordStudyOnly,
                repository = repository,
                gateway = studyGateway,
                analytics = analyticsEvents,
                unitMarksSource = unitMarksSource,
            )
        } else {
            VerseStudyStateController(
                initialVerseKey = verseKey,
                initialWordPosition = initialWordPosition,
                initialSelectedTranslationIds = selectedTranslationIds,
                initialSelectionVerseKeys = selectionVerseKeys,
                initialUnitKeys = selectionUnitKeys,
                initialRewayah = resolvedRewayah,
                initialScreen = initialScreen,
                wordStudyOnly = wordStudyOnly,
                repository = repository,
                analytics = analyticsEvents,
                unitMarksSource = unitMarksSource,
            )
        }
    }
    val studyState by controller.state.collectAsStateWithLifecycle()

    DisposableEffect(controller) {
        onDispose { controller.cancelAll() }
    }

    val viewedTranslation = studyState.selectedTranslationIds.firstOrNull()
        .takeIf { studyState.activeScreen == VerseSheetScreen.TRANSLATION }
    LaunchedEffect(controller, viewedTranslation) {
        if (viewedTranslation != null) controller.trackTranslationViewed()
    }

    // Lightweight Hub load on verse/script/rewayah/language change
    LaunchedEffect(controller, verseKey, prefs.mushafScript, resolvedRewayah, prefs.language) {
        controller.loadForVerse(
            verseKey = verseKey,
            script = prefs.mushafScript,
            rewayah = resolvedRewayah,
            language = prefs.language,
        )
    }

    // Lazy per-sub-screen Rust loading whenever the user opens a sub-screen or switches to I'rab books
    LaunchedEffect(controller, studyState.activeScreen, studyState.wordStudyTab, studyState.verseKey) {
        controller.loadActiveScreenIfNeeded(studyState.activeScreen)
    }
    LaunchedEffect(controller, repository) {
        repository.engineEvents.collect { if (it is FfiEngineEvent.AssetsHydrated) controller.reloadForNewFiles() }
    }

    val activeVerseKey = studyState.verseKey
    val studyRewayahLabel = controller.rewayahShortLabel(studyState.rewayah, strings.isRtl)
    val rangeLabel = strings.localizeDigits(studyState.rangeLabel)
    val allahNameColor = prefs.allahNameHighlightColorKey?.let { key ->
        val option = remember(repository, key) {
            repository.getAllahNameHighlightOptions().firstOrNull { it.key.equals(key, ignoreCase = true) }
        }
        if (option != null) {
            Color(if (palette.isDark) option.darkArgb.toInt() else option.lightArgb.toInt())
        } else {
            BayaanSemantic.AllahHighlight.fromId(key).color(palette.isDark)
        }
    }
    val findAllahNames: (String) -> List<IntRange> = remember(repository) {
        { text ->
            repository.findTextAllahNameSpans(text).map { it.startChar.toInt() until it.endChar.toInt() }
        }
    }
    val effectiveIsBookmarked = if (!studyState.annotationsHydrated && activeVerseKey == verseKey) {
        isBookmarked
    } else {
        studyState.isBookmarked
    }
    val effectiveHighlight = if (!studyState.annotationsHydrated && activeVerseKey == verseKey) {
        activeHighlight
    } else {
        studyState.activeHighlight
    }
    val surah = remember(activeVerseKey.surah) { RustQuranMetadata.surahById(activeVerseKey.surah) }
    val surahDisplayName = remember(surah, activeVerseKey.surah, strings.isRtl) {
        if (strings.isRtl) {
            surah?.nameArabic ?: "سورة ${activeVerseKey.surah}"
        } else {
            surah?.name ?: "Surah ${activeVerseKey.surah}"
        }
    }

    val maxSubScreenHeight = if (isTablet) {
        (AdaptiveSheetMetrics.SheetMaxHeight - 40.dp).coerceAtMost(windowDp(screenHeightDp * 0.85f))
    } else {
        windowDp(screenHeightDp * 0.85f).coerceAtLeast(360.dp)
    }
    val isSubPage = shareRequest != null || studyState.activeScreen != VerseSheetScreen.MENU || studyState.wordStudyOnly
    val showDragHandle = !isSubPage
    val stepBack: () -> Unit = {
        if (shareRequest != null) {
            shareRequest = null
        } else if (!controller.navigateBack()) {
            onDismiss()
        }
    }
    val sheetColors = remember(bayaanColors, readingTheme) {
        if (readingTheme != null && readingTheme.id != bayaanColors.readingTheme.id) {
            BayaanColors.of(readingTheme = readingTheme, accent = bayaanColors.accentChoice)
        } else {
            bayaanColors
        }
    }
    val sheetShape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)

    val sheetContent: @Composable () -> Unit = {
        val shared = shareRequest
        val studioPresenter = resolvedSharePresenter as? StudioShareCardPresenter
        if (shared != null && studioPresenter != null) {
            CompositionLocalProvider(LocalBayaanColors provides sheetColors) {
                ShareSubPage(
                    request = shared,
                    presenter = studioPresenter,
                    palette = palette,
                    height = maxSubScreenHeight,
                    onBack = stepBack,
                    onDone = onDismiss,
                )
            }
        } else AnimatedContent(
            targetState = studyState.activeScreen,
            transitionSpec = {
                fadeIn(animationSpec = tween(250)) togetherWith
                    fadeOut(animationSpec = tween(250))
            },
            label = "verse_actions_drill_in",
        ) { screen ->
            if (screen == VerseSheetScreen.MENU && !studyState.wordStudyOnly) {
                Box(modifier = Modifier.padding(bottom = if (isTablet) 18.dp else 48.dp)) {
                    VerseActionsHub(
                            studyState = studyState,
                            rangeLabel = rangeLabel,
                            surahName = surahDisplayName,
                            isBookmarked = effectiveIsBookmarked,
                            activeHighlight = effectiveHighlight,
                            rewayahShortLabel = studyRewayahLabel,
                            palette = palette,
                            isPreparingCopy = isPreparingCopy,
                            onPlay = {
                                view.lightTap()
                                onPlayVerse()
                                onDismiss()
                            },
                            onRepeat = {
                                view.lightTap()
                                if (onRepeatVerse != null) {
                                    onRepeatVerse(activeVerseKey)
                                } else {
                                    onPlayVerse()
                                }
                                onDismiss()
                            },
                            onToggleBookmark = {
                                view.lightTap()
                                scope.launch {
                                    val wasBookmarked = controller.state.value.isBookmarked
                                    if (controller.toggleBookmark(pageNumber = pageNumber) == wasBookmarked) {
                                        context.showNothingSaved(strings)
                                    }
                                    onDismiss()
                                }
                            },
                            onHighlight = {
                                if (effectiveHighlight != null) {
                                    view.lightTap()
                                    scope.launch {
                                        controller.clearHighlight(effectiveHighlight.id)
                                        onDismiss()
                                    }
                                } else {
                                    controller.openScreen(VerseSheetScreen.HIGHLIGHT)
                                }
                            },
                            onHighlightPicker = { controller.openScreen(VerseSheetScreen.HIGHLIGHT) },
                            onNote = { controller.openScreen(VerseSheetScreen.NOTE) },
                            onOpenScreen = { target -> controller.openScreen(target) },
                            onCopy = {
                                if (!isPreparingCopy) {
                                    view.lightTap()
                                    isPreparingCopy = true
                                    scope.launch {
                                        try {
                                            controller.ensureCopyContextLoaded()
                                            val problem = controller.state.value.selectionProblem
                                            if (problem == null) {
                                                copyPlainTextToClipboard(
                                                    context,
                                                    controller.formatForClipboard(isArabicUi = strings.isRtl),
                                                )
                                                onDismiss()
                                            } else {
                                                context.showSelectionProblem(problem, "copied", studyRewayahLabel, strings)
                                            }
                                        } finally {
                                            isPreparingCopy = false
                                        }
                                    }
                                }
                            },
                            onShare = {
                                view.lightTap()
                                scope.launch {
                                    controller.ensureCopyContextLoaded()
                                    val problem = controller.state.value.selectionProblem
                                    if (problem != null) {
                                        context.showSelectionProblem(problem, "shared", studyRewayahLabel, strings)
                                        return@launch
                                    }
                                    val request = controller.makeShareCardRequest(
                                        readingThemeId = palette.readingThemeId,
                                        isArabicUi = strings.isRtl,
                                    )
                                    // The studio is a page of this sheet, as in RN; other presenters take over.
                                    if (resolvedSharePresenter is StudioShareCardPresenter) {
                                        shareRequest = request
                                    } else {
                                        resolvedSharePresenter.presentShare(request)
                                        onDismiss()
                                    }
                                }
                            },
                        )
                    }
                } else {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(maxSubScreenHeight),
                    ) {
                        // Top < Back header row (exact `VerseActionsSheet.tsx` backRowContainer)
                        SubScreenBackHeader(
                            title = strings.get(screen.titleKey, screen.fallbackTitle),
                            palette = palette,
                            showContentSettings = onOpenContentSettings != null &&
                                (screen == VerseSheetScreen.TRANSLATION || screen == VerseSheetScreen.TAFSEER),
                            onBack = stepBack,
                            onOpenContentSettings = {
                                onDismiss()
                                onOpenContentSettings?.invoke()
                            },
                        )

                        if (studyState.isLoadingHub && studyState.arabicText.isBlank()) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(220.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                CircularProgressIndicator(color = palette.accent)
                            }
                        } else {
                            // Another page or another tafsir starts at its top.
                            val scrollState = key(studyState.verseKey, studyState.unitKeys, studyState.selectedTafseerId) {
                                rememberScrollState()
                            }
                            Column(
                                modifier = Modifier
                                    .weight(1f)
                                    .fillMaxWidth()
                                    .verticalScroll(scrollState)
                                    .padding(bottom = 24.dp),
                                verticalArrangement = Arrangement.spacedBy(
                                    if (screen == VerseSheetScreen.HIGHLIGHT || screen == VerseSheetScreen.NOTE) {
                                        14.dp
                                    } else {
                                        12.dp
                                    },
                                ),
                            ) {
                                // Arabic verse preview, as the reader draws the verse
                                val showPreviewBox = studyState.arabicText.isNotBlank() &&
                                    screen != VerseSheetScreen.WORD_BY_WORD &&
                                    screen != VerseSheetScreen.WORD_STUDY &&
                                    screen != VerseSheetScreen.ROOT_SEARCH &&
                                    screen != VerseSheetScreen.AYAH_THEMES &&
                                    screen != VerseSheetScreen.SIMILAR_VERSES &&
                                    screen != VerseSheetScreen.SHARED_PHRASES
                                // Translation and tafsir head the plain verse with its number.
                                val isPassage = screen == VerseSheetScreen.TRANSLATION ||
                                    screen == VerseSheetScreen.TAFSEER
                                if (isPassage) PassageBadge(label = rangeLabel, palette = palette)
                                if (showPreviewBox) {
                                    VerseArabicPreviewBox(
                                        arabicText = studyState.arabicText,
                                        tajweedSpans = studyState.arabicTajweed.forTheme(palette.isDark),
                                        tajweedEnabled = tajweedEnabled,
                                        rewayah = studyState.rewayah,
                                        palette = palette,
                                        script = studyArabicScript(prefs.mushafScript, studyState.rewayah),
                                        textWeight = arabicTextWeight,
                                        allahNameColor = allahNameColor,
                                        findAllahNames = findAllahNames,
                                        isBoxed = !isPassage,
                                    )
                                }

                                if (screen == VerseSheetScreen.WORD_BY_WORD ||
                                    screen == VerseSheetScreen.WORD_STUDY ||
                                    screen == VerseSheetScreen.GHARIB ||
                                    screen == VerseSheetScreen.RASM ||
                                    screen == VerseSheetScreen.READINGS
                                ) {
                                    WordVersePicker(
                                        studyState = studyState,
                                        palette = palette,
                                        onSelect = { key -> scope.launch { controller.selectWordVerse(key) } },
                                    )
                                }

                                val ownWordRange = studyState.ownWordRange(studyState.activeWordVerse)
                                    .takeIf { it != 1..Int.MAX_VALUE }

                                VerseSubScreenContent(
                                    screen = screen,
                                    studyState = studyState,
                                    controller = controller,
                                    repository = repository,
                                    prefs = prefs,
                                    palette = palette,
                                    strings = strings,
                                    context = context,
                                    scope = scope,
                                    activeVerseKey = activeVerseKey,
                                    effectiveHighlight = effectiveHighlight,
                                    rangeLabel = rangeLabel,
                                    studyRewayahLabel = studyRewayahLabel,
                                    ownWordRange = ownWordRange,
                                    allahNameColor = allahNameColor,
                                    findAllahNames = findAllahNames,
                                    tajweedEnabled = tajweedEnabled,
                                    onDismiss = onDismiss,
                                    onJumpToVerse = onJumpToVerse,
                                    onJumpToWords = onJumpToWords,
                                    onToggleTranslationEdition = onToggleTranslationEdition,
                                    onReorderTranslationEdition = onReorderTranslationEdition,
                                    onPlayWordAudio = onPlayWordAudio,
                                    onOpenContentSettings = onOpenContentSettings,
                                )
                            }

                            // Prev / Next verse stepper footer on Translation & Tafseer screens
                            if (screen == VerseSheetScreen.TRANSLATION || screen == VerseSheetScreen.TAFSEER) {
                                Spacer(modifier = Modifier.height(10.dp))
                                VerseStepperFooter(
                                    verseLabel = rangeLabel,
                                    hasPrev = studyState.hasPreviousVerse,
                                    hasNext = studyState.hasNextVerse,
                                    palette = palette,
                                    onPrevious = {
                                        scope.launch { controller.stepToAdjacentVerse(-1) }
                                    },
                                    onNext = {
                                        scope.launch { controller.stepToAdjacentVerse(1) }
                                    },
                                )
                            }

                            // Pinned bottom Word Stepper footer on Word Study (`WordStudyContent.tsx:612-639,932-962`)
                            if (screen == VerseSheetScreen.WORD_STUDY &&
                                studyState.wordStudyTab == WordStudyInternalTab.WORDS &&
                                !studyState.wordStudyShowAll
                            ) {
                                val totalWords = studyState.wordSequence.size
                                if (totalWords > 1) {
                                    WordStudyPinnedStepperFooter(
                                        currentIndex = studyState.wordIndex,
                                        totalWords = totalWords,
                                        palette = palette,
                                        onPreviousWord = { scope.launch { controller.stepWord(-1) } },
                                        onNextWord = { scope.launch { controller.stepWord(1) } },
                                    )
                                }
                            }
                        }
                    }
                }
            }
    }

    if (isTablet) {
        CompositionLocalProvider(LocalBayaanColors provides sheetColors) {
            AdaptiveActionSheet(
                onDismiss = onDismiss,
                title = null,
                paneLabel = surahDisplayName,
                tabletPresentation = TabletSheetPresentation.CARD,
                scrimAlpha = SHEET_SCRIM_ALPHA,
                sheetState = sheetState,
                isTabletOverride = true,
                // The tablet card is its own window: without this the keyboard covers Save.
                modifier = Modifier.imePadding(),
            ) {
                // Exact Android Back-button stepping inside the tablet AdaptiveActionSheet window:
                // Child BackHandler runs LIFO before AdaptiveActionSheet's outer BackHandler,
                // preserving the full 6-branch VerseStudyStateController.navigateBack() ladder.
                BackHandler(enabled = true) { stepBack() }
                sheetContent()
            }
        }
    } else {
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            sheetState = sheetState,
            modifier = Modifier.skipLayoutWithoutRoom(),
            shape = sheetShape,
            containerColor = palette.background,
            contentColor = palette.text,
            scrimColor = Color.Black.copy(alpha = SHEET_SCRIM_ALPHA),
            tonalElevation = 0.dp,
            contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
            properties = ModalBottomSheetProperties(
                shouldDismissOnBackPress = false,
            ),
            dragHandle = null,
        ) {
            DialogSystemBars(isDark = palette.isDark)
            // Exact Android Back-button stepping inside the ModalBottomSheet window:
            // Sub-screen -> (parent sub-screen / Hub); Hub (or wordStudyOnly root) -> dismisses sheet.
            // Handled unconditionally here so ModalBottomSheetProperties never has to mutate dynamically.
            BackHandler(enabled = true) { stepBack() }

            Column(
                modifier = Modifier
                    .clearOfStatusBar()
                    .fillMaxWidth()
                    .clip(sheetShape)
                    .mushafSheetTopBorder(
                        color = palette.text.copy(alpha = 0.08f),
                        cornerRadius = 20.dp,
                    )
                    // RN's pages are a fixed share of the window, its menu as tall as its rows.
                    .then(if (isSubPage) Modifier.height(maxSubScreenHeight) else Modifier)
                    .navigationBarsPadding(),
            ) {
                if (showDragHandle) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = 14.dp, bottom = 5.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Box(
                            modifier = Modifier
                                .width(40.dp)
                                .height(2.5.dp)
                                .clip(RoundedCornerShape(999.dp))
                                .background(palette.dragHandle),
                        )
                    }
                } else {
                    Spacer(modifier = Modifier.height(12.dp))
                }

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp),
                ) {
                    sheetContent()
                }
            }
        }
    }
}

/** RN's sheets dim the screen with the library's default. */
private const val SHEET_SCRIM_ALPHA = 0.30f

@Composable
private fun PassageBadge(label: String, palette: StudyPalette) {
    val strings = LocalBayaanStrings.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 20.dp, bottom = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (strings.allowsLetterSpacing) 0.3.sp else 0.sp,
            color = palette.textSecondary.copy(alpha = 0.7f),
            modifier = Modifier
                .background(palette.text.copy(alpha = 0.05f), RoundedCornerShape(8.dp))
                .padding(horizontal = 12.dp, vertical = 4.dp),
        )
    }
}

@Composable
private fun ShareSubPage(
    request: ShareCardPresentationRequest,
    presenter: StudioShareCardPresenter,
    palette: StudyPalette,
    height: Dp,
    onBack: () -> Unit,
    onDone: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val engine = remember(presenter) { presenter.resolveEngine() }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .height(height),
    ) {
        SubScreenBackHeader(
            title = strings.get("common:actions.share", "Share"),
            palette = palette,
            showContentSettings = false,
            onBack = onBack,
            onOpenContentSettings = {},
        )
        InlineShareCardStudio(
            content = request.toShareCardContent(),
            onClose = onDone,
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f),
            initialTheme = ShareCardTheme.Reading(request.readingThemeId),
            rewayah = request.rewayah,
            engine = engine,
            showsHeader = false,
        )
    }
}
