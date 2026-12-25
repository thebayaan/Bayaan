package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

internal fun MushafViewModel.observeSharedState() {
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
            .map { toAudioSlice(it) }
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

            if (prefs.rewayah != lastSavedRewayah) {
                lastSavedRewayah = prefs.rewayah
                linkRewayah = null
            }
            if (prefs.rewayah != fallbackFrom) fallbackFrom = null
            val linked = linkRewayah
            val savedRenderer = MushafRenderer.fromScript(prefs.mushafScript)
            // IndoPak has Hafs only, and a link does not change the saved font either.
            val nextRenderer = if (linked != null) savedRenderer.effectiveFor(linked) else savedRenderer
            val nextRewayah = linked ?: if (fallbackFrom != null) RewayahId.HAFS else prefs.rewayah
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
            // The speed can be changed outside the reader too, and the next start uses the last one.
            audio.rate?.let { savedPlaybackRate = it }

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

@Immutable
private data class BookmarkProjection(
    val items: List<Bookmark>,
    val verseKeys: Set<VerseKey>,
    val hafsVerseKeys: Set<VerseKey>,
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
