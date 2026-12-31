package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.core.ffi.FfiBasmalaMarker
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.FfiTajweedRuleMeta
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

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
    /** The place of a page of the continuous list that is not loaded. */
    @Immutable
    data class WaitingPage(val pageNumber: Int, val hasFailed: Boolean) : VerseByVerseDisplayEntry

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
    val selectedTranslationIds: List<String> = listOf(DEFAULT_TRANSLATION_ID),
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
    /** The verse of [rewayah] it was, in the rewayah's own number. */
    val pendingPlaybackUnitKey: String? = null,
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

private val DARK_READING_THEME_IDS: Set<String> = setOf(
    "dark-default",
    "dark-sepia",
    "oled",
    "dark-sage",
    "charcoal",
    "indigo",
    "dark-amber",
)

internal fun isDarkReadingThemeId(id: String): Boolean =
    id in DARK_READING_THEME_IDS || id.startsWith("dark")
