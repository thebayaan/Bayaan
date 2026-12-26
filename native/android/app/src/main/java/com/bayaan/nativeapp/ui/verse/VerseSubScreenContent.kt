package com.bayaan.nativeapp.ui.verse

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.study.AyahThemesStudyTab
import com.bayaan.nativeapp.ui.study.GharibStudyTab
import com.bayaan.nativeapp.ui.study.RasmStudyTab
import com.bayaan.nativeapp.ui.study.ReadingsStudyTab
import com.bayaan.nativeapp.ui.study.RootExplorerStudyTab
import com.bayaan.nativeapp.ui.study.SharedPhrasesStudyTab
import com.bayaan.nativeapp.ui.study.SimilarVersesStudyTab
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.TafseerStudyTab
import com.bayaan.nativeapp.ui.study.TranslationStudyTab
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.study.VerseStudyStateController
import com.bayaan.nativeapp.ui.study.VerseStudyUiState
import com.bayaan.nativeapp.ui.study.WordByWordStudyTab
import com.bayaan.nativeapp.ui.study.WordStudyInternalTab
import com.bayaan.nativeapp.ui.study.WordStudyTab
import com.bayaan.nativeapp.ui.study.combineTafseerPassages
import com.bayaan.nativeapp.ui.study.hafsVerseRef
import com.bayaan.nativeapp.ui.study.localizeDigits
import com.bayaan.nativeapp.ui.study.studyArabicScript
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

@Composable
internal fun VerseSubScreenContent(
    screen: VerseSheetScreen,
    studyState: VerseStudyUiState,
    controller: VerseStudyStateController,
    repository: BayaanRepository,
    prefs: UserPreferences,
    palette: StudyPalette,
    strings: BayaanStrings,
    context: Context,
    scope: CoroutineScope,
    activeVerseKey: VerseKey,
    effectiveHighlight: VerseHighlight?,
    rangeLabel: String,
    studyRewayahLabel: String,
    ownWordRange: IntRange?,
    allahNameColor: Color?,
    findAllahNames: (String) -> List<IntRange>,
    tajweedEnabled: Boolean,
    onDismiss: () -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    onJumpToWords: ((VerseKey, Set<Int>) -> Unit)?,
    onToggleTranslationEdition: ((String) -> Unit)?,
    onReorderTranslationEdition: ((Int, Int) -> Unit)?,
    onPlayWordAudio: ((VerseKey, Int, String) -> Unit)?,
    onOpenContentSettings: (() -> Unit)?,
) {
    when (screen) {
        VerseSheetScreen.HIGHLIGHT -> HighlightSubScreen(
            activeHighlight = effectiveHighlight,
            swatches = studyState.highlightSwatches,
            palette = palette,
            onSelectColor = { hex ->
                scope.launch {
                    if (controller.setHighlightColor(hex)) {
                        onDismiss()
                    } else {
                        context.showNothingSaved(strings)
                    }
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
            rangeLabel = if (studyState.isRange) rangeLabel else null,
            palette = palette,
            onDraftChange = controller::updateNoteDraft,
            onSave = {
                scope.launch {
                    if (controller.saveNote() != null) {
                        onDismiss()
                    } else {
                        context.showNothingSaved(strings)
                    }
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
