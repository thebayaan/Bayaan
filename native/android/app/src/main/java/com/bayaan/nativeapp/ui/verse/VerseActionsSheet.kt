package com.bayaan.nativeapp.ui.verse

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.LocalShareCardPresenter
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.ShareCardPresenter
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.arabicTextWeight
import com.bayaan.nativeapp.ui.mushaf.mushafSheetTopBorder
import com.bayaan.nativeapp.ui.study.AyahThemesStudyTab
import com.bayaan.nativeapp.ui.study.GharibStudyTab
import com.bayaan.nativeapp.ui.study.HighlightSwatchOption
import com.bayaan.nativeapp.ui.study.RasmStudyTab
import com.bayaan.nativeapp.ui.study.ReadingsStudyTab
import com.bayaan.nativeapp.ui.study.RootExplorerStudyTab
import com.bayaan.nativeapp.ui.study.RustTajweedFormatter
import com.bayaan.nativeapp.ui.study.SelectionProblem
import com.bayaan.nativeapp.ui.study.SharedPhrasesStudyTab
import com.bayaan.nativeapp.ui.study.SimilarVersesStudyTab
import com.bayaan.nativeapp.ui.study.StudyCard
import com.bayaan.nativeapp.ui.study.StudyHighlightPalette
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.TafseerStudyTab
import com.bayaan.nativeapp.ui.study.TajweedColorSpan
import com.bayaan.nativeapp.ui.study.TranslationStudyTab
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.study.VerseStudyGateway
import com.bayaan.nativeapp.ui.study.VerseStudyStateController
import com.bayaan.nativeapp.ui.study.VerseStudyUiState
import com.bayaan.nativeapp.ui.study.WordByWordStudyTab
import com.bayaan.nativeapp.ui.study.WordStudyInternalTab
import com.bayaan.nativeapp.ui.study.WordStudyTab
import com.bayaan.nativeapp.ui.study.combineTafseerPassages
import com.bayaan.nativeapp.ui.study.hafsVerseRef
import com.bayaan.nativeapp.ui.study.localizeDigits
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.study.studyPaletteFor
import com.bayaan.nativeapp.ui.study.withAllahNames
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.launch

/**
 * 1:1 `origin/develop@e7495f2e` `VerseActionsSheet` (`components/sheets/VerseActionsSheet.tsx`)
 * built natively in Jetpack Compose Material 3:
 *
 * - **Material 3 bottom sheet chrome**: `20dp` top corners, `theme.background`, `0.50` scrim,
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
            )
        }
    }
    val studyState by controller.state.collectAsStateWithLifecycle()

    DisposableEffect(controller) {
        onDispose { controller.cancelAll() }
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
        (AdaptiveSheetMetrics.SheetMaxHeight - 40.dp).coerceAtMost((screenHeightDp * 0.85f).dp)
    } else {
        (screenHeightDp * 0.85f).dp.coerceAtLeast(360.dp)
    }
    val showDragHandle = studyState.activeScreen == VerseSheetScreen.MENU && !studyState.wordStudyOnly
    val sheetShape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)

    val sheetContent: @Composable () -> Unit = {
        AnimatedContent(
            targetState = studyState.activeScreen,
            transitionSpec = {
                fadeIn(animationSpec = tween(250)) togetherWith
                    fadeOut(animationSpec = tween(250))
            },
            label = "verse_actions_drill_in",
        ) { screen ->
            if (screen == VerseSheetScreen.MENU && !studyState.wordStudyOnly) {
                Box(modifier = Modifier.padding(bottom = if (isTablet) 8.dp else 24.dp)) {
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
                                    controller.toggleBookmark(pageNumber = pageNumber)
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
                                    resolvedSharePresenter.presentShare(request)
                                    onDismiss()
                                }
                            },
                        )
                    }
                } else {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(
                                min = if (screen.isFullHeight) 360.dp else 240.dp,
                                max = maxSubScreenHeight,
                            ),
                    ) {
                        // Top < Back header row (exact `VerseActionsSheet.tsx` backRowContainer)
                        SubScreenBackHeader(
                            screen = screen,
                            verseRefLabel = rangeLabel,
                            palette = palette,
                            showContentSettings = onOpenContentSettings != null &&
                                (screen == VerseSheetScreen.TRANSLATION || screen == VerseSheetScreen.TAFSEER),
                            onBack = {
                                if (!controller.navigateBack()) {
                                    onDismiss()
                                }
                            },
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
                                    .weight(1f, fill = false)
                                    .fillMaxWidth()
                                    .verticalScroll(scrollState)
                                    .padding(bottom = 24.dp),
                                verticalArrangement = Arrangement.spacedBy(12.dp),
                            ) {
                                // Arabic verse preview, as the reader draws the verse
                                val showPreviewBox = studyState.arabicText.isNotBlank() &&
                                    screen != VerseSheetScreen.WORD_BY_WORD &&
                                    screen != VerseSheetScreen.WORD_STUDY &&
                                    screen != VerseSheetScreen.ROOT_SEARCH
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

                                when (screen) {
                                    VerseSheetScreen.HIGHLIGHT -> HighlightSubScreen(
                                        activeHighlight = effectiveHighlight,
                                        swatches = studyState.highlightSwatches,
                                        palette = palette,
                                        onSelectColor = { hex ->
                                            scope.launch {
                                                controller.setHighlightColor(hex)
                                                onDismiss()
                                            }
                                        },
                                        onRemoveHighlight = { id ->
                                            scope.launch {
                                                controller.clearHighlight(id)
                                                onDismiss()
                                            }
                                        },
                                    )

                                    VerseSheetScreen.NOTE -> PersonalNoteSubScreen(
                                        noteDraft = studyState.noteDraft,
                                        hasExisting = studyState.existingNote != null,
                                        rangeLabel = if (studyState.isRange) rangeLabel else null,
                                        palette = palette,
                                        onDraftChange = controller::updateNoteDraft,
                                        onSave = {
                                            scope.launch {
                                                if (controller.saveNote() != null) {
                                                    onDismiss()
                                                } else {
                                                    Toast.makeText(
                                                        context,
                                                        strings.get(
                                                            "sheets:selectionFailure.nothingDoneRetry.saved",
                                                            "Nothing was saved. Please try again.",
                                                        ),
                                                        Toast.LENGTH_LONG,
                                                    ).show()
                                                }
                                            }
                                        },
                                        onDelete = {
                                            scope.launch {
                                                controller.deleteNote()
                                                onDismiss()
                                            }
                                        },
                                    )

                                    VerseSheetScreen.TRANSLATION -> TranslationStudyTab(
                                        translations = studyState.translations,
                                        availableEditions = studyState.availableTranslations,
                                        selectedEditionIds = studyState.selectedTranslationIds,
                                        fontScale = studyState.fontScale,
                                        palette = palette,
                                        isLoading = studyState.isLoadingTranslations,
                                        onFontScaleChange = controller::setFontScale,
                                        onToggleEdition = { id ->
                                            onToggleTranslationEdition?.invoke(id)
                                            scope.launch { controller.toggleTranslationEdition(id) }
                                        },
                                        onReorderEdition = { from, to ->
                                            onReorderTranslationEdition?.invoke(from, to)
                                            scope.launch { controller.reorderTranslationEdition(from, to) }
                                        },
                                        otherTranslations = studyState.otherTranslations,
                                        onSwitchEdition = { id ->
                                            scope.launch { controller.switchTranslationEdition(id) }
                                        },
                                    )

                                    VerseSheetScreen.TAFSEER -> TafseerStudyTab(
                                        tafseer = remember(
                                            studyState.tafseerPassages,
                                            studyState.rewayahVerses,
                                            strings,
                                        ) {
                                            val verse = studyState.rewayahVerses.singleOrNull()
                                            if (verse == null) {
                                                studyState.tafseer
                                            } else {
                                                combineTafseerPassages(
                                                    passages = studyState.tafseerPassages,
                                                    verse = verse,
                                                    rewayahLabel = controller.rewayahShortLabel(studyState.rewayah, false),
                                                    hafsRef = { ref ->
                                                        hafsVerseRef(strings.localizeDigits(ref), studyState.rewayah, strings)
                                                    },
                                                )
                                            }
                                        },
                                        availableTafaseer = studyState.availableTafaseer,
                                        selectedTafseerId = studyState.selectedTafseerId,
                                        fontScale = studyState.fontScale,
                                        palette = palette,
                                        isLoading = studyState.isLoadingTafseer,
                                        onSelectTafseer = { id ->
                                            scope.launch { controller.selectTafseerEdition(id) }
                                        },
                                        onFontScaleChange = controller::setFontScale,
                                        onOpenContentSettings = onOpenContentSettings?.let { open ->
                                            {
                                                onDismiss()
                                                open()
                                            }
                                        },
                                    )

                                    VerseSheetScreen.WORD_BY_WORD -> if (studyState.wordsLoadFailed) {
                                        StudyLoadFailedNotice(
                                            message = strings.get("sheets:wordView.loadFailed", "Couldn't load the words."),
                                            palette = palette,
                                            onRetry = { scope.launch { controller.ensureWbwLoaded(force = true) } },
                                        )
                                    } else WordByWordStudyTab(
                                        verseKey = studyState.activeWordVerse,
                                        words = studyState.wbwWords,
                                        wordStudy = studyState.wordStudy,
                                        rewayah = studyState.rewayah,
                                        language = prefs.language,
                                        tajweedEnabled = tajweedEnabled,
                                        fontScale = studyState.fontScale,
                                        palette = palette,
                                        initialSelectedPosition = studyState.selectedWordPosition,
                                        onSelectWord = controller::selectWord,
                                        ownWordRange = ownWordRange,
                                        isLoading = studyState.isLoadingWbw,
                                        rewayahShortLabel = studyRewayahLabel,
                                        resolveWordAudioUrl = { word -> controller.resolveWordAudioUrl(word) },
                                        tajweedSpansProvider = { word ->
                                            studyState.wordTajweed[word.position]?.forTheme(palette.isDark).orEmpty()
                                        },
                                        onPlayWordAudio = { word, url ->
                                            if (onPlayWordAudio != null) {
                                                onPlayWordAudio(word.verseKey, word.position, url)
                                            } else {
                                                scope.launch {
                                                    runCatching {
                                                        repository.audioPlayWord(
                                                            verseKey = word.verseKey,
                                                            wordPosition = word.position,
                                                            urlOverride = url,
                                                        )
                                                    }
                                                }
                                            }
                                        },
                                        onOpenWordDetail = { pos ->
                                            controller.openScreen(
                                                screen = VerseSheetScreen.WORD_STUDY,
                                                wordPosition = pos,
                                                fromWbw = true,
                                            )
                                        },
                                        onOpenRootSearch = { rootText, lemma ->
                                            scope.launch {
                                                controller.openRootSearch(rootText, lemma)
                                            }
                                        },
                                    )

                                    VerseSheetScreen.WORD_STUDY -> if (
                                        studyState.wordStudyTab == WordStudyInternalTab.WORDS && studyState.wordsLoadFailed
                                    ) {
                                        WordStudyTabSwitch(
                                            activeTab = studyState.wordStudyTab,
                                            palette = palette,
                                            onSelectTab = controller::selectWordStudyTab,
                                        )
                                        StudyLoadFailedNotice(
                                            message = strings.get("sheets:wordView.loadFailed", "Couldn't load the words."),
                                            palette = palette,
                                            onRetry = {
                                                scope.launch { controller.ensureWordStudyWordsLoaded(force = true) }
                                            },
                                        )
                                    } else if (
                                        studyState.wordStudyTab == WordStudyInternalTab.BOOKS && studyState.booksLoadFailed
                                    ) {
                                        WordStudyTabSwitch(
                                            activeTab = studyState.wordStudyTab,
                                            palette = palette,
                                            onSelectTab = controller::selectWordStudyTab,
                                        )
                                        StudyLoadFailedNotice(
                                            message = strings.get("sheets:irab.loadFailed", "Couldn't load the i'rab."),
                                            palette = palette,
                                            onRetry = {
                                                scope.launch { controller.ensureWordStudyBooksLoaded(force = true) }
                                            },
                                        )
                                    } else WordStudyTab(
                                        verseKey = studyState.activeWordVerse,
                                        rewayah = studyState.rewayah,
                                        activeTab = studyState.wordStudyTab,
                                        showAllWords = studyState.wordStudyShowAll,
                                        words = studyState.wbwWords,
                                        ownWordRange = ownWordRange,
                                        wordStudy = studyState.wordStudy,
                                        booksTab = studyState.wordStudyBooksTab,
                                        rewayahReadings = studyState.rewayahReadings,
                                        gharibSources = studyState.gharibSources,
                                        rasmSources = studyState.rasmSources,
                                        selectedWordPosition = studyState.selectedWordPosition,
                                        language = prefs.language,
                                        tajweedEnabled = tajweedEnabled,
                                        fontScale = studyState.fontScale,
                                        palette = palette,
                                        isLoadingWords = studyState.isLoadingWordStudyWords,
                                        isLoadingBooks = studyState.isLoadingWordStudyBooks,
                                        rewayahShortLabel = { rw -> controller.rewayahShortLabel(rw, strings.isRtl) },
                                        resolveWordAudioUrl = { word -> controller.resolveWordAudioUrl(word) },
                                        tajweedSpansProvider = { word ->
                                            studyState.wordTajweed[word.position]?.forTheme(palette.isDark).orEmpty()
                                        },
                                        wordSequence = studyState.wordSequence,
                                        onOpenOtherVerseWord = { verse, position ->
                                            scope.launch { controller.selectWordVerse(verse, position) }
                                        },
                                        onSelectTab = controller::selectWordStudyTab,
                                        onToggleShowAll = controller::setWordStudyShowAll,
                                        onSelectWord = controller::selectWord,
                                        onPlayWordAudio = { word, url ->
                                            if (onPlayWordAudio != null) {
                                                onPlayWordAudio(word.verseKey, word.position, url)
                                            } else {
                                                scope.launch {
                                                    runCatching {
                                                        repository.audioPlayWord(
                                                            verseKey = word.verseKey,
                                                            wordPosition = word.position,
                                                            urlOverride = url,
                                                        )
                                                    }
                                                }
                                            }
                                        },
                                        onOpenRootSearch = { rootText, lemma ->
                                            scope.launch {
                                                controller.openRootSearch(rootText, lemma)
                                            }
                                        },
                                        onOpenReadingsScreen = if (!studyState.wordStudyOnly) {
                                            {
                                                controller.openScreen(
                                                    screen = VerseSheetScreen.READINGS,
                                                    returnTo = VerseSheetScreen.WORD_STUDY,
                                                )
                                            }
                                        } else {
                                            null
                                        },
                                        onOpenGharibScreen = if (!studyState.wordStudyOnly) {
                                            {
                                                controller.openScreen(
                                                    screen = VerseSheetScreen.GHARIB,
                                                    returnTo = VerseSheetScreen.WORD_STUDY,
                                                )
                                            }
                                        } else {
                                            null
                                        },
                                        onOpenRasmScreen = if (!studyState.wordStudyOnly) {
                                            {
                                                controller.openScreen(
                                                    screen = VerseSheetScreen.RASM,
                                                    returnTo = VerseSheetScreen.WORD_STUDY,
                                                )
                                            }
                                        } else {
                                            null
                                        },
                                    )

                                    VerseSheetScreen.GHARIB -> GharibStudyTab(
                                        bundle = studyState.wordStudy,
                                        sources = studyState.gharibSources,
                                        palette = palette,
                                        fontScale = studyState.fontScale,
                                        isLoading = studyState.isLoadingGharib,
                                    )

                                    VerseSheetScreen.RASM -> RasmStudyTab(
                                        bundle = studyState.wordStudy,
                                        sources = studyState.rasmSources,
                                        palette = palette,
                                        fontScale = studyState.fontScale,
                                        isLoading = studyState.isLoadingRasm,
                                    )

                                    VerseSheetScreen.READINGS -> ReadingsStudyTab(
                                        verseKey = studyState.activeWordVerse,
                                        readings = studyState.rewayahReadings,
                                        currentRewayah = studyState.rewayah,
                                        palette = palette,
                                        fontScale = studyState.fontScale,
                                        isLoading = studyState.isLoadingReadings,
                                        rewayahShortLabel = { rw -> controller.rewayahShortLabel(rw, strings.isRtl) },
                                    )

                                    VerseSheetScreen.SIMILAR_VERSES -> SimilarVersesStudyTab(
                                        sourceVerseKey = studyState.qulVerseKey ?: activeVerseKey,
                                        matches = studyState.similarMatches,
                                        verseArabicPreviews = studyState.similarArabicPreviews,
                                        rewayah = studyState.rewayah,
                                        palette = palette,
                                        isLoading = studyState.isLoadingSimilar,
                                        rewayahShortLabel = studyRewayahLabel,
                                        textFailed = studyState.rewayahTextFailed,
                                        script = studyArabicScript(prefs.mushafScript, studyState.rewayah),
                                        allahNameColor = allahNameColor,
                                        findAllahNames = findAllahNames,
                                        onRetry = {
                                            scope.launch { controller.ensureSimilarVersesLoaded(force = true) }
                                        },
                                        onJumpToVerse = { target ->
                                            onDismiss()
                                            onJumpToVerse(target)
                                        },
                                    )

                                    VerseSheetScreen.SHARED_PHRASES -> SharedPhrasesStudyTab(
                                        sourceVerseKey = studyState.qulVerseKey ?: activeVerseKey,
                                        phraseTexts = studyState.sharedPhraseTexts,
                                        phraseGroups = studyState.sharedPhraseGroups,
                                        verseArabicPreviews = studyState.similarArabicPreviews,
                                        previewTajweed = studyState.previewTajweed,
                                        rewayah = studyState.rewayah,
                                        tajweedEnabled = tajweedEnabled,
                                        palette = palette,
                                        isLoading = studyState.isLoadingSharedPhrases,
                                        rewayahShortLabel = studyRewayahLabel,
                                        textFailed = studyState.rewayahTextFailed,
                                        script = studyArabicScript(prefs.mushafScript, studyState.rewayah),
                                        allahNameColor = allahNameColor,
                                        findAllahNames = findAllahNames,
                                        onRetry = {
                                            scope.launch { controller.ensureSharedPhrasesLoaded(force = true) }
                                        },
                                        onRequestPreview = { key ->
                                            scope.launch { controller.ensureSimilarPreviews(listOf(key)) }
                                        },
                                        onJumpToVerse = { target ->
                                            onDismiss()
                                            onJumpToVerse(target)
                                        },
                                    )

                                    VerseSheetScreen.AYAH_THEMES -> AyahThemesStudyTab(
                                        themes = studyState.ayahThemes,
                                        palette = palette,
                                        isLoading = studyState.isLoadingAyahThemes,
                                        onJumpToVerse = { target ->
                                            onDismiss()
                                            onJumpToVerse(target)
                                        },
                                    )

                                    VerseSheetScreen.ROOT_SEARCH -> RootExplorerStudyTab(
                                        target = studyState.rootTarget,
                                        result = studyState.rootSearchResult,
                                        selectedLemmaId = studyState.selectedRootLemmaId,
                                        arabicPreviews = studyState.rootArabicPreviews,
                                        rewayah = studyState.rewayah,
                                        tajweedEnabled = tajweedEnabled,
                                        palette = palette,
                                        isLoading = studyState.isLoadingRootSearch,
                                        onSelectLemma = { lemmaId ->
                                            scope.launch { controller.filterRootByLemmaId(lemmaId) }
                                        },
                                        onRequestMorePreviews = { keys ->
                                            scope.launch { controller.ensureRootPreviewsFor(keys) }
                                        },
                                        onJumpToVerse = { target ->
                                            onDismiss()
                                            onJumpToVerse(target)
                                        },
                                        onOpenHit = onJumpToWords?.let { jump ->
                                            { key, positions ->
                                                onDismiss()
                                                jump(key, positions)
                                            }
                                        },
                                    )

                                    VerseSheetScreen.MENU -> Unit
                                }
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
        val tabletColors = remember(bayaanColors, readingTheme) {
            if (readingTheme != null && readingTheme.id != bayaanColors.readingTheme.id) {
                BayaanColors.of(readingTheme = readingTheme, accent = bayaanColors.accentChoice)
            } else {
                bayaanColors
            }
        }
        CompositionLocalProvider(LocalBayaanColors provides tabletColors) {
            AdaptiveActionSheet(
                onDismiss = onDismiss,
                title = null,
                paneLabel = surahDisplayName,
                tabletPresentation = TabletSheetPresentation.CARD,
                scrimAlpha = 0.50f,
                sheetState = sheetState,
                isTabletOverride = true,
            ) {
                // Exact Android Back-button stepping inside the tablet AdaptiveActionSheet window:
                // Child BackHandler runs LIFO before AdaptiveActionSheet's outer BackHandler,
                // preserving the full 6-branch VerseStudyStateController.navigateBack() ladder.
                BackHandler(enabled = true) {
                    if (!controller.navigateBack()) {
                        onDismiss()
                    }
                }
                sheetContent()
            }
        }
    } else {
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            sheetState = sheetState,
            modifier = Modifier,
            shape = sheetShape,
            containerColor = palette.background,
            contentColor = palette.text,
            scrimColor = Color.Black.copy(alpha = 0.50f),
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
            BackHandler(enabled = true) {
                if (!controller.navigateBack()) {
                    onDismiss()
                }
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(sheetShape)
                    .mushafSheetTopBorder(
                        color = palette.text.copy(alpha = 0.08f),
                        cornerRadius = 20.dp,
                    )
                    .navigationBarsPadding(),
            ) {
                if (showDragHandle) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = 10.dp, bottom = 6.dp),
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

// ── 4 Grouped Vertical Cards Actions Hub (`origin/develop` VerseActionsSheet.tsx) ─

@Composable
private fun VerseActionsHub(
    studyState: VerseStudyUiState,
    rangeLabel: String,
    surahName: String,
    isBookmarked: Boolean,
    activeHighlight: VerseHighlight?,
    rewayahShortLabel: String,
    palette: StudyPalette,
    isPreparingCopy: Boolean,
    onPlay: () -> Unit,
    onRepeat: () -> Unit,
    onToggleBookmark: () -> Unit,
    onHighlight: () -> Unit,
    onHighlightPicker: () -> Unit,
    onNote: () -> Unit,
    onOpenScreen: (VerseSheetScreen) -> Unit,
    onCopy: () -> Unit,
    onShare: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val isRange = studyState.isRange
    val highlightTitle = strings.get("sheets:highlight.title", "Highlight Color")

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        // Centered Header: Surah Name (18sp Bold) + Verse Ref (13sp Medium textTertiary)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 4.dp, bottom = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = surahName,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                color = palette.text,
                textAlign = TextAlign.Center,
            )
            val subtitle = if (studyState.rewayah == RewayahId.HAFS) {
                rangeLabel
            } else {
                listOf(rangeLabel, rewayahShortLabel).filter { it.isNotBlank() }.joinToString(" · ")
            }
            Text(
                text = subtitle,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = palette.textTertiary,
                textAlign = TextAlign.Center,
            )
        }

        // Card 1: LISTEN
        StudyCard(palette = palette) {
            VerseActionRow(
                label = if (isRange) {
                    strings.get("sheets:verseActions.playSelection", "Play Selection")
                } else {
                    strings.get("sheets:verseActions.playFromHere", "Play from Here")
                },
                palette = palette,
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Play,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onPlay,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = strings.get("sheets:verseActions.repeat", "Repeat"),
                palette = palette,
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Repeat,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(24.dp),
                    )
                },
                onClick = onRepeat,
            )
        }

        // Card 2: STUDY (Flat 1-tap Bookmark [ZERO Folders!], 5-swatch Highlight, Personal Note)
        StudyCard(palette = palette) {
            VerseActionRow(
                label = if (isBookmarked) {
                    strings.get("sheets:verseActions.removeBookmark", "Remove Bookmark")
                } else {
                    strings.get("sheets:verseActions.bookmark", "Bookmark")
                },
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = if (isBookmarked) {
                            BayaanMushafIcons.BookmarkFilled
                        } else {
                            BayaanMushafIcons.BookmarkOutline
                        },
                        contentDescription = null,
                        tint = if (isBookmarked) palette.bookmarkTint else palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onToggleBookmark,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = if (activeHighlight != null) {
                    strings.get("sheets:highlight.remove", "Remove Highlight")
                } else {
                    strings.get("sheets:verseActions.highlight", "Highlight")
                },
                palette = palette,
                leadingIcon = {
                    if (activeHighlight != null) {
                        Icon(
                            imageVector = Icons.Filled.RemoveCircleOutline,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    } else {
                        Icon(
                            imageVector = BayaanMushafIcons.Highlight,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                },
                trailing = activeHighlight?.let { hl ->
                    val swatch = StudyHighlightPalette.resolveSwatchColor(hl.colorHex, studyState.highlightSwatches)
                    if (swatch != null) {
                        {
                            Box(
                                modifier = Modifier
                                    .size(20.dp)
                                    .clip(CircleShape)
                                    .background(swatch)
                                    .border(1.dp, palette.text.copy(alpha = 0.28f), CircleShape)
                                    .clickable(role = Role.Button, onClick = onHighlightPicker)
                                    .semantics { contentDescription = highlightTitle },
                            )
                        }
                    } else {
                        null
                    }
                },
                onClick = onHighlight,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = if (studyState.existingNote != null) {
                    strings.get("sheets:note.editTitleWithoutRef", "Edit Note")
                } else {
                    strings.get("sheets:verseActions.addNote", "Add Note")
                },
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = BayaanMushafIcons.PageQuill,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onNote,
            )
        }

        // Card 3: EXPLORE (Exact `origin/develop` VerseActionsSheet.tsx rows & custom Bayaan vectors —
        //                  NO top-level Readings row, NO RFC-018 Community Reflections;
        //                  DISTINCT Similar Verses & Shared Phrases!)
        StudyCard(palette = palette) {
            VerseActionRow(
                label = strings.get("sheets:verseActions.translation", "Translation"),
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = Icons.Filled.Translate,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(19.dp),
                    )
                },
                onClick = { onOpenScreen(VerseSheetScreen.TRANSLATION) },
            )
            if (!isRange) {
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.tafseer", "Tafseer"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.StackedVolumes,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.TAFSEER) },
                )
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.theme", "Theme"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.GroupedLines,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.AYAH_THEMES) },
                )
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.wordByWord", "Word by Word"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.Breakdown,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.WORD_BY_WORD) },
                )
            }
            VerseCardDivider(palette)
            VerseActionRow(
                label = strings.get("sheets:verseActions.wordStudy", "Word Study"),
                palette = palette,
                leadingIcon = {
                    Icon(
                        imageVector = BayaanMushafIcons.FileTreeOutline,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = { onOpenScreen(VerseSheetScreen.WORD_STUDY) },
            )
            if (studyState.hasSimilarVerses && !isRange) {
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.similarVerses", "Similar Verses"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.MirrorWaves,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.SIMILAR_VERSES) },
                )
            }
            if (studyState.hasSharedPhrases && !isRange) {
                VerseCardDivider(palette)
                VerseActionRow(
                    label = strings.get("sheets:verseActions.sharedPhrases", "Shared Phrases"),
                    palette = palette,
                    leadingIcon = {
                        Icon(
                            imageVector = BayaanMushafIcons.ChainLinks,
                            contentDescription = null,
                            tint = palette.text,
                            modifier = Modifier.size(18.dp),
                        )
                    },
                    onClick = { onOpenScreen(VerseSheetScreen.SHARED_PHRASES) },
                )
            }
        }

        // Card 4: SHARE (Copy + ShareCardPresenter seam)
        StudyCard(palette = palette) {
            VerseActionRow(
                label = strings.get("common:actions.copy", "Copy"),
                palette = palette,
                trailing = if (isPreparingCopy) {
                    {
                        CircularProgressIndicator(
                            color = palette.text,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                } else {
                    null
                },
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Copy,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onCopy,
            )
            VerseCardDivider(palette)
            VerseActionRow(
                label = strings.get("common:actions.share", "Share"),
                palette = palette,
                leadingIcon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Share,
                        contentDescription = null,
                        tint = palette.text,
                        modifier = Modifier.size(18.dp),
                    )
                },
                onClick = onShare,
            )
        }
    }
}

@Composable
private fun VerseCardDivider(palette: StudyPalette) {
    HorizontalDivider(
        thickness = 1.dp,
        color = palette.rowDivider,
        modifier = Modifier.padding(horizontal = 14.dp),
    )
}

@Composable
private fun VerseActionRow(
    label: String,
    palette: StudyPalette,
    leadingIcon: @Composable () -> Unit,
    trailing: (@Composable () -> Unit)? = null,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier.size(24.dp),
            contentAlignment = Alignment.Center,
        ) {
            leadingIcon()
        }
        Spacer(modifier = Modifier.width(10.dp))
        Text(
            text = label,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text,
            modifier = Modifier.weight(1f),
        )
        trailing?.invoke()
    }
}

@Composable
private fun SubScreenBackHeader(
    screen: VerseSheetScreen,
    verseRefLabel: String,
    palette: StudyPalette,
    showContentSettings: Boolean,
    onBack: () -> Unit,
    onOpenContentSettings: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .clickable(role = Role.Button, onClick = onBack)
                .padding(vertical = 4.dp, horizontal = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Icon(
                imageVector = if (LocalLayoutDirection.current == LayoutDirection.Rtl) {
                    BayaanMushafIcons.ChevronRight
                } else {
                    BayaanMushafIcons.ChevronLeft
                },
                contentDescription = strings.get("common:actions.back", "Back"),
                tint = palette.text,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = strings.get(screen.titleKey, screen.fallbackTitle),
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
            )
        }

        if (showContentSettings) {
            Icon(
                imageVector = Icons.Filled.Settings,
                contentDescription = strings.get("sheets:verseActions.contentSettings", "Content settings"),
                tint = palette.text.copy(alpha = 0.55f),
                modifier = Modifier
                    .size(20.dp)
                    .clickable(role = Role.Button, onClick = onOpenContentSettings),
            )
        }
    }
}

/**
 * Exact `develop-ref` `WordStudyContent.tsx:612-639,932-962` pinned bottom word stepper footer:
 * hairline top border `text@8%`, physical-LEFT `‹ Next`, centered `Word N of M`, physical-RIGHT `Previous ›`.
 */
@Composable
private fun WordStudyPinnedStepperFooter(
    currentIndex: Int,
    totalWords: Int,
    palette: StudyPalette,
    onPreviousWord: () -> Unit,
    onNextWord: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val canPrevious = currentIndex > 0
    val canNext = currentIndex < totalWords - 1

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(palette.background),
    ) {
        HorizontalDivider(
            thickness = 1.dp,
            color = palette.text.copy(alpha = 0.08f),
        )
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 12.dp, bottom = 14.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    modifier = Modifier
                        .heightIn(min = 44.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(enabled = canNext, role = Role.Button, onClick = onNextWord)
                        .padding(horizontal = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Icon(
                        imageVector = BayaanMushafIcons.ChevronLeft,
                        contentDescription = strings.get("sheets:wordView.nextWord", "Next word"),
                        tint = if (canNext) palette.text else palette.text.copy(alpha = 0.35f),
                        modifier = Modifier.size(18.dp),
                    )
                    Text(
                        text = strings.get("sheets:wordView.next", "Next"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (canNext) palette.text else palette.text.copy(alpha = 0.35f),
                    )
                }

                Text(
                    text = strings.format(
                        "sheets:irab.wordOf",
                        mapOf(
                            "n" to strings.formatNumber(currentIndex + 1),
                            "total" to strings.formatNumber(totalWords),
                        ),
                        fallback = "Word ${currentIndex + 1} of $totalWords",
                    ),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.text.copy(alpha = 0.80f),
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                )

                Row(
                    modifier = Modifier
                        .heightIn(min = 44.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(enabled = canPrevious, role = Role.Button, onClick = onPreviousWord)
                        .padding(horizontal = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = strings.get("sheets:wordView.previous", "Previous"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (canPrevious) palette.text else palette.text.copy(alpha = 0.35f),
                    )
                    Icon(
                        imageVector = BayaanMushafIcons.ChevronRight,
                        contentDescription = strings.get("sheets:wordView.previousWord", "Previous word"),
                        tint = if (canPrevious) palette.text else palette.text.copy(alpha = 0.35f),
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }
    }
}

/**
 * Names the Hafs verse the word screens show when it is not simply the selected verse: word data is
 * per Hafs verse. Offers the others when the selection has words of several.
 */
@Composable
private fun WordVersePicker(
    studyState: VerseStudyUiState,
    palette: StudyPalette,
    onSelect: (VerseKey) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val keys = studyState.studyVerseKeys
    val isPlainVerse = keys.size == 1 && (
        studyState.rewayah == RewayahId.HAFS ||
            studyState.rewayahVerses.singleOrNull()?.let { it.wholeHafsKey == it.key } == true
        )
    if (isPlainVerse) return
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        keys.forEach { key ->
            val isActive = key == studyState.activeWordVerse
            Surface(
                shape = RoundedCornerShape(10.dp),
                color = if (isActive) palette.text.copy(alpha = 0.10f) else palette.cardBackground,
                border = BorderStroke(1.dp, palette.cardBorder),
                modifier = if (keys.size > 1) {
                    Modifier.selectable(
                        selected = isActive,
                        role = Role.Tab,
                        onClick = { onSelect(key) },
                    )
                } else {
                    Modifier
                },
            ) {
                Text(
                    text = hafsVerseRef(
                        verseRef = strings.localizeDigits(key.asKeyString()),
                        rewayah = studyState.rewayah,
                        strings = strings,
                    ),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.text,
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }
        }
    }
}

// ── Arabic Verse Preview (`SkiaVersePreview.tsx`) ──────────────────────────────

@Composable
private fun VerseArabicPreviewBox(
    arabicText: String,
    tajweedSpans: List<TajweedColorSpan>,
    tajweedEnabled: Boolean,
    rewayah: RewayahId,
    palette: StudyPalette,
    script: MushafScript,
    textWeight: MushafTextWeight,
    allahNameColor: Color?,
    findAllahNames: (String) -> List<IntRange>,
) {
    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val formatted = remember(arabicText, tajweedSpans, tajweedEnabled, rewayah, palette.text, allahNameColor) {
        val verse = RustTajweedFormatter.applySpans(
            text = arabicText,
            spans = tajweedSpans,
            defaultColor = palette.text,
            tajweedEnabled = tajweedEnabled,
            rewayah = rewayah,
        )
        withAllahNames(verse, allahNameColor, findAllahNames)
    }
    var layout by remember(formatted) { mutableStateOf<TextLayoutResult?>(null) }
    Surface(
        shape = RoundedCornerShape(12.dp),
        color = palette.previewBackground,
        border = BorderStroke(1.dp, palette.previewBorder),
        modifier = Modifier.fillMaxWidth(),
    ) {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            Text(
                text = formatted,
                fontFamily = arabicFontFamily,
                fontSize = PREVIEW_FONT_SIZE_SP.sp,
                lineHeight = 36.sp,
                letterSpacing = 0.sp,
                color = palette.text,
                onTextLayout = { layout = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(14.dp)
                    .arabicTextWeight(textWeight, PREVIEW_FONT_SIZE_SP) { layout },
            )
        }
    }
}

private const val PREVIEW_FONT_SIZE_SP = 21f

/** A word screen whose data could not be read, with another try. */
@Composable
private fun StudyLoadFailedNotice(
    message: String,
    palette: StudyPalette,
    onRetry: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            text = message,
            fontSize = 14.sp,
            color = palette.textSecondary,
            textAlign = TextAlign.Center,
        )
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = palette.pillBackground,
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clickable(role = Role.Button, onClick = onRetry),
        ) {
            Text(
                text = strings.get("common:actions.tryAgain", "Try again"),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
            )
        }
    }
}

/** The Words | I'rab books switch of [WordStudyTab], for the tab whose content could not load. */
@Composable
private fun WordStudyTabSwitch(
    activeTab: WordStudyInternalTab,
    palette: StudyPalette,
    onSelectTab: (WordStudyInternalTab) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .selectableGroup()
            .clip(RoundedCornerShape(10.dp))
            .background(palette.text.copy(alpha = 0.05f))
            .padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        WordStudyInternalTab.entries.forEach { tab ->
            val isActive = activeTab == tab
            Surface(
                shape = RoundedCornerShape(8.dp),
                color = if (isActive) palette.background else Color.Transparent,
                shadowElevation = if (isActive) 1.dp else 0.dp,
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = 36.dp)
                    .selectable(selected = isActive, role = Role.Tab, onClick = { onSelectTab(tab) }),
            ) {
                Box(modifier = Modifier.padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
                    Text(
                        text = when (tab) {
                            WordStudyInternalTab.WORDS -> strings.get("sheets:wordView.tabWords", "Words")
                            WordStudyInternalTab.BOOKS -> strings.get("sheets:irab.tabBooks", "I'rab books")
                        },
                        fontSize = 13.sp,
                        fontWeight = if (isActive) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (isActive) palette.text else palette.textSecondary,
                    )
                }
            }
        }
    }
}

// ── 5-Swatch Pastel Highlight Sub-Screen (`HighlightContent.tsx`) ─────────────

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun HighlightSubScreen(
    activeHighlight: VerseHighlight?,
    swatches: List<HighlightSwatchOption>,
    palette: StudyPalette,
    onSelectColor: (String) -> Unit,
    onRemoveHighlight: (String) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            text = strings.get("sheets:highlight.chooseColor", "CHOOSE COLOR"),
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (strings.allowsLetterSpacing) 1.2.sp else 0.sp,
            color = palette.textTertiary,
        )

        StudyCard(palette = palette) {
            FlowRow(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(16.dp),
                horizontalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterHorizontally),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                swatches.forEach { swatch ->
                    val isSelected = activeHighlight?.colorHex.equals(swatch.hex, ignoreCase = true) ||
                        activeHighlight?.colorHex.equals(swatch.id, ignoreCase = true)
                    val colorName = strings.get("sheets:highlight.colors.${swatch.id}", swatch.displayName)
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .clip(CircleShape)
                            .background(swatch.swatchColor)
                            .border(
                                width = if (isSelected) 2.5.dp else 1.5.dp,
                                color = if (isSelected) {
                                    palette.text.copy(alpha = 0.40f)
                                } else {
                                    palette.text.copy(alpha = 0.08f)
                                },
                                shape = CircleShape,
                            )
                            .selectable(
                                selected = isSelected,
                                role = Role.RadioButton,
                                onClick = { onSelectColor(swatch.hex) },
                            )
                            .semantics { contentDescription = colorName },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (isSelected) {
                            Icon(
                                imageVector = Icons.Filled.Check,
                                contentDescription = null,
                                tint = Color(0xFF333333),
                                modifier = Modifier.size(20.dp),
                            )
                        }
                    }
                }
            }
        }

        if (activeHighlight != null) {
            Surface(
                shape = RoundedCornerShape(12.dp),
                color = palette.destructiveBackground,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { onRemoveHighlight(activeHighlight.id) },
            ) {
                Row(
                    modifier = Modifier.padding(vertical = 13.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = Icons.Filled.RemoveCircleOutline,
                        contentDescription = null,
                        tint = palette.destructive,
                        modifier = Modifier.size(16.dp),
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = strings.get("sheets:highlight.remove", "Remove Highlight"),
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.destructive,
                    )
                }
            }
        }
    }
}

// ── Single & Multi-Verse Note Editor (`NoteContent.tsx`) ──────────────────────

@Composable
private fun PersonalNoteSubScreen(
    noteDraft: String,
    hasExisting: Boolean,
    rangeLabel: String?,
    palette: StudyPalette,
    onDraftChange: (String) -> Unit,
    onSave: () -> Unit,
    onDelete: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val focusRequester = remember { FocusRequester() }
    LaunchedEffect(Unit) { focusRequester.requestFocus() }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (!rangeLabel.isNullOrBlank()) {
            Text(
                text = strings.format(
                    "sheets:note.title",
                    mapOf("ref" to rangeLabel),
                    fallback = "Note for $rangeLabel",
                ),
                fontSize = 12.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.textTertiary,
            )
        }

        OutlinedTextField(
            value = noteDraft,
            onValueChange = onDraftChange,
            placeholder = {
                Text(
                    text = strings.get("sheets:note.placeholder", "Write your note here..."),
                    color = palette.textSecondary.copy(alpha = 0.50f),
                )
            },
            minLines = 5,
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedTextColor = palette.text,
                unfocusedTextColor = palette.text,
                focusedBorderColor = palette.accent,
                unfocusedBorderColor = palette.cardBorder,
                focusedContainerColor = palette.cardBackground,
                unfocusedContainerColor = palette.cardBackground,
            ),
            modifier = Modifier
                .fillMaxWidth()
                .focusRequester(focusRequester),
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Button(
                onClick = onSave,
                enabled = noteDraft.isNotBlank(),
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = palette.accent,
                    contentColor = palette.onAccent,
                ),
                modifier = Modifier.weight(1f),
            ) {
                Text(
                    text = if (hasExisting) {
                        strings.get("sheets:note.update", "Update Note")
                    } else {
                        strings.get("sheets:note.save", "Save Note")
                    },
                    fontWeight = FontWeight.SemiBold,
                )
            }
            if (hasExisting) {
                OutlinedButton(
                    onClick = onDelete,
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(1.dp, palette.destructive.copy(alpha = 0.4f)),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Delete,
                        contentDescription = strings.get("sheets:note.delete", "Delete Note"),
                        tint = palette.destructive,
                        modifier = Modifier.size(16.dp),
                    )
                    Spacer(modifier = Modifier.width(4.dp))
                    Text(
                        text = strings.get("common:actions.delete", "Delete"),
                        color = palette.destructive,
                    )
                }
            }
        }
    }
}

@Composable
private fun VerseStepperFooter(
    verseLabel: String,
    hasPrev: Boolean,
    hasNext: Boolean,
    palette: StudyPalette,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
) {
    val strings = LocalBayaanStrings.current

    HorizontalDivider(color = palette.rowDivider)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = palette.cardBackground,
            border = BorderStroke(1.dp, palette.cardBorder),
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clickable(enabled = hasPrev, role = Role.Button, onClick = onPrevious),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = null,
                    tint = if (hasPrev) palette.text else palette.text.copy(alpha = 0.25f),
                    modifier = Modifier.size(15.dp),
                )
                Text(
                    text = strings.get("sheets:translationContent.prev", "Prev"),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (hasPrev) palette.text else palette.text.copy(alpha = 0.25f),
                )
            }
        }

        Text(
            text = verseLabel,
            fontSize = 12.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.textTertiary,
        )

        Surface(
            shape = RoundedCornerShape(10.dp),
            color = palette.cardBackground,
            border = BorderStroke(1.dp, palette.cardBorder),
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clickable(enabled = hasNext, role = Role.Button, onClick = onNext),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = strings.get("common:actions.next", "Next"),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (hasNext) palette.text else palette.text.copy(alpha = 0.25f),
                )
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                    contentDescription = null,
                    tint = if (hasNext) palette.text else palette.text.copy(alpha = 0.25f),
                    modifier = Modifier.size(15.dp),
                )
            }
        }
    }
}

/** The light tap RN gives on every action of the menu. */
private fun View.lightTap() {
    performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
}

/** Says why nothing was [done] ("copied" or "shared"). */
private fun Context.showSelectionProblem(
    problem: SelectionProblem,
    done: String,
    rewayahLabel: String,
    strings: BayaanStrings,
) {
    val rewayah = mapOf("rewayah" to rewayahLabel)
    val lines = when (problem) {
        SelectionProblem.UNNUMBERED -> listOf(
            strings.format(
                "sheets:selectionFailure.unnumbered",
                rewayah,
                fallback = "Not a numbered verse in $rewayahLabel",
            ),
            strings.get("sheets:selectionFailure.nothingDone.$done", "Nothing was $done."),
        )
        SelectionProblem.LOAD_FAILED -> listOf(
            strings.format(
                "sheets:selectionFailure.loadFailed",
                rewayah,
                fallback = "Couldn't load the $rewayahLabel text",
            ),
            strings.get(
                "sheets:selectionFailure.nothingDoneRetry.$done",
                "Nothing was $done. Please try again.",
            ),
        )
    }
    Toast.makeText(this, lines.joinToString("\n"), Toast.LENGTH_LONG).show()
}

private fun copyPlainTextToClipboard(context: Context, text: String) {
    val manager = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    manager.setPrimaryClip(ClipData.newPlainText("Bayaan Quran Verse", text))
}
