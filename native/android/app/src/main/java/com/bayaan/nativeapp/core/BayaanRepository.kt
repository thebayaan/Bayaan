package com.bayaan.nativeapp.core

import androidx.compose.runtime.Stable
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Ergonomic sparse patch builder over Rust [FfiAppSettingsPatch] so Android UI layers
 * mutate individual persisted settings in Rust `UserDb` without passing all 24 fields.
 */
fun appSettingsPatch(
    language: FfiLanguageCode? = null,
    readingThemeId: String? = null,
    darkReadingThemeId: String? = null,
    mushafScript: FfiMushafScript? = null,
    rewayah: FfiRewayahId? = null,
    tajweedEnabled: Boolean? = null,
    rewayahHighlightsEnabled: Boolean? = null,
    setAllahNameHighlight: Boolean = false,
    allahNameHighlightColor: AllahNameHighlightColor? = null,
    keepScreenAwake: Boolean? = null,
    arabicFontScale: Float? = null,
    translationFontScale: Float? = null,
    activeTranslationIds: List<String>? = null,
    setActiveTafseer: Boolean = false,
    activeTafseerId: String? = null,
    setDefaultReciter: Boolean = false,
    defaultReciterId: String? = null,
    defaultRewayatId: String? = null,
    playbackSpeed: Float? = null,
    recitationHideText: Boolean? = null,
    hapticsEnabled: Boolean? = null,
    analyticsConsent: Boolean? = null,
    recitationCheckMistakes: Boolean? = null,
    recitationMistakeHaptics: Boolean? = null,
): FfiAppSettingsPatch = FfiAppSettingsPatch(
    language = language,
    readingThemeId = readingThemeId,
    darkReadingThemeId = darkReadingThemeId,
    mushafScript = mushafScript,
    rewayah = rewayah,
    tajweedEnabled = tajweedEnabled,
    rewayahHighlightsEnabled = rewayahHighlightsEnabled,
    setAllahNameHighlight = setAllahNameHighlight,
    allahNameHighlightColor = allahNameHighlightColor,
    keepScreenAwake = keepScreenAwake,
    arabicFontScale = arabicFontScale,
    translationFontScale = translationFontScale,
    activeTranslationIds = activeTranslationIds,
    setActiveTafseer = setActiveTafseer,
    activeTafseerId = activeTafseerId,
    setDefaultReciter = setDefaultReciter,
    defaultReciterId = defaultReciterId,
    defaultRewayatId = defaultRewayatId,
    playbackSpeed = playbackSpeed,
    recitationHideText = recitationHideText,
    hapticsEnabled = hapticsEnabled,
    analyticsConsent = analyticsConsent,
    recitationCheckMistakes = recitationCheckMistakes,
    recitationMistakeHaptics = recitationMistakeHaptics,
)

/**
 * Coroutine-friendly repository facade wrapping all Rust `BayaanEngine` operations
 * (`bayaan-quran`, `bayaan-mushaf`, `bayaan-db`, `bayaan-i18n`, `bayaan-content`, and `bayaan-audio`).
 *
 * Every suspending call executes off the main thread (`Dispatchers.IO`) in
 * [RustBayaanRepository], backed strictly by the live Rust engine (zero Kotlin fallback catalogs).
 */
@Stable
interface BayaanRepository :
    MushafRepository,
    StudyRepository,
    ContentRepository,
    AudioRepository,
    TimingRepository,
    ListeningRepository {

    // ── Engine Lifecycle, Events & Reading Themes ─────────────────────────────

    /** Push event stream emitted by Rust via `BayaanEngineObserver`. */
    val engineEvents: SharedFlow<FfiEngineEvent>

    /** True once Phase 2 `hydrateBackground` (or `reloadAssetsDir`) has completed. */
    val isHydrated: StateFlow<Boolean>

    /** Returns all 14 canonical Reading Themes (7 light + 7 dark) directly from Rust. */
    fun getReadingThemes(): List<ReadingThemeDef>

    /** Returns the Compose-ready [ReadingThemeCatalog] hydrated from Rust `getReadingThemes()`. */
    fun getReadingThemeCatalog(): ReadingThemeCatalog

    /** Live canonical settings persisted inside Rust `UserDb` (`getAppSettings`/`updateAppSettings`). */
    fun observeAppSettings(): StateFlow<FfiAppSettingsSnapshot>

    /** Atomically applies a sparse settings patch into Rust `UserDb` and returns the new snapshot. */
    suspend fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot

    suspend fun whatsNewShouldShow(currentVersion: String): Boolean
    suspend fun whatsNewMarkSeen(version: String)

    // ── Surahs & Navigation Metadata ──────────────────────────────────────────

    suspend fun getSurahs(): List<SurahMeta>
    suspend fun getSurah(surahId: Int): SurahMeta?
    suspend fun getPageForVerse(
        verseKey: VerseKey,
        script: MushafScript = MushafScript.MADANI_1421,
    ): Int
    suspend fun getPageForJuz(
        juzNumber: Int,
        script: MushafScript = MushafScript.MADANI_1421,
    ): Int
    suspend fun getSupportedRewayat(): List<RewayahId>

    // ── User Collection (Bookmarks, Notes, Highlights, Reading Progress) ──────

    // New rows are saved with [rewayah], the one being read; null means the saved Mushaf rewayah.

    fun observeBookmarks(): Flow<List<Bookmark>>
    /**
     * [anchor] is `S:A`, or `S:A:W` for a verse unit that starts inside a Hafs verse; it defaults to
     * [verseKey]. Each anchor has its own bookmark and highlight. Returns whether it is bookmarked now.
     */
    suspend fun toggleBookmark(
        verseKey: VerseKey,
        pageNumber: Int?,
        label: String? = null,
        rewayah: RewayahId? = null,
        anchor: String? = null,
    ): Boolean

    fun observeNotes(): Flow<List<VerseNote>>
    suspend fun getNoteForVerse(verseKey: VerseKey): VerseNote?

    /** Every note that covers [verseKey], newest first. */
    suspend fun getNotesForVerse(verseKey: VerseKey): List<VerseNote> =
        listOfNotNull(getNoteForVerse(verseKey))
    suspend fun saveNote(
        verseKey: VerseKey,
        body: String,
        tags: List<String> = emptyList(),
        rewayah: RewayahId? = null,
    ): VerseNote

    /**
     * Adds a note that covers [verseKeys], next to any notes already there. Returns null when it
     * was not saved. [anchors] replaces the stored keys when verse units start inside a Hafs verse.
     */
    suspend fun addNote(
        verseKeys: List<VerseKey>,
        body: String,
        tags: List<String> = emptyList(),
        rewayah: RewayahId? = null,
        anchors: List<String>? = null,
    ): VerseNote? = null

    /** Changes a note's text only. Returns null when it was not saved. */
    suspend fun updateNote(noteId: String, body: String): VerseNote? = null
    suspend fun deleteNote(noteId: String)

    fun observeHighlights(): Flow<List<VerseHighlight>>

    /** Returns null when the highlight was not saved. */
    suspend fun setHighlight(
        verseKey: VerseKey,
        colorHex: String,
        wordFrom: Int? = null,
        wordTo: Int? = null,
        rewayah: RewayahId? = null,
        anchor: String? = null,
    ): VerseHighlight?
    suspend fun removeHighlight(highlightId: String)

    suspend fun getLastReadPage(): Int

    /**
     * [surahId] is the surah the reader opened; a page can start several. Null keeps the surah
     * already saved for this page, and forgets one saved for another page.
     */
    suspend fun setLastReadPage(pageNumber: Int, surahId: Int? = null)

    // ── Localization & Preferences ────────────────────────────────────────────

    fun observePreferences(): StateFlow<UserPreferences>
    suspend fun updatePreferences(transform: (UserPreferences) -> UserPreferences)
    fun getPreferenceSync(key: String): String? = null
    suspend fun getPreference(key: String): String? = getPreferenceSync(key)
    suspend fun setPreference(key: String, value: String) {}

    /** Translation and transliteration switches of the current interface language. */
    fun observeReadingAids(): StateFlow<FfiReadingAidsSettings> = defaultReadingAids

    /** Changes the switches of the current interface language only. */
    suspend fun updateReadingAids(patch: FfiReadingAidsPatch) {}

    suspend fun getSupportedLanguages(): List<LanguageCode>
    fun localizedString(namespace: String, key: String, fallback: String): String
    fun formatNumber(value: Long): String

    // ── Reciters, Downloads, Timestamps & Audio Coordinator (Media3) ──────────

    /**
     * Builds the track that plays [surahId] by [reciterId], in the recitation [streamForSurah] picks.
     * A blank [reciterId] means the default reciter. The track's url is blank when the reciter has no
     * recording of the surah.
     */
    suspend fun buildSurahTrack(
        surahId: Int,
        reciterId: String,
        rewayahId: String? = null,
    ): AudioTrack
}

private val defaultReadingAids: StateFlow<FfiReadingAidsSettings> = MutableStateFlow(
    FfiReadingAidsSettings(
        showTranslation = true,
        showTransliteration = false,
        wbwShowTranslation = true,
        wbwShowTransliteration = false,
    ),
)
