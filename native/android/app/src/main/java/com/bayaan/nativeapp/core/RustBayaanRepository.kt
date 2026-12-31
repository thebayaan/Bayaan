package com.bayaan.nativeapp.core

import android.util.Log
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.MushafThemeMode
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.Closeable
import java.io.File
import java.util.UUID
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/**
 * Production [BayaanRepository] executing all Rust UniFFI calls on [ioDispatcher]
 * (`Dispatchers.IO`), hydrating settings/themes/annotations strictly from Rust `UserDb`,
 * and reacting to Rust `BayaanEngineObserver` push events ([FfiEngineEvent]).
 *
 * Zero Kotlin preview repositories, zero Kotlin API clients, zero Kotlin local JSON caches,
 * and zero hardcoded Quran catalogs exist here.
 */
class RustBayaanRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val documentsDir: File? = null,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val onLastReadPageChanged: ((page: Int, totalPages: Int, scriptName: String) -> Unit)? = null,
    private val clockMs: () -> Long = System::currentTimeMillis,
    scope: CoroutineScope? = null,
    /** A bundled Mushaf page could not be read: its database is missing or damaged. */
    onMushafPageUnreadable: () -> Unit = {},
) : BayaanRepository,
    MushafRepository by RustMushafRepository(nativeEngine, ioDispatcher, onMushafPageUnreadable),
    StudyRepository by RustStudyRepository(nativeEngine, ioDispatcher),
    ContentRepository by RustContentRepository(nativeEngine, documentsDir, ioDispatcher),
    AudioRepository by RustAudioRepository(nativeEngine, ioDispatcher),
    TimingRepository by RustTimingRepository(nativeEngine, ioDispatcher),
    ListeningRepository by RustListeningRepository(nativeEngine, ioDispatcher),
    Closeable {

    private val repoJob = SupervisorJob(scope?.coroutineContext?.get(Job))
    private val repoScope = CoroutineScope(
        repoJob + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )

    /** Settings are written in the order they were changed, not in the order threads get to them. */
    private val settingWrites = Mutex()

    override val engineEvents: SharedFlow<FfiEngineEvent> = nativeEngine.engineEvents
    override val isHydrated: StateFlow<Boolean> = nativeEngine.isHydrated

    private val cachedReadingThemes: List<ReadingThemeDef> = nativeEngine.getReadingThemes()
    private val cachedThemeCatalog: ReadingThemeCatalog =
        ReadingThemeCatalog.fromFfi(cachedReadingThemes)

    private val _appSettings = MutableStateFlow(nativeEngine.getAppSettings())
    private val _readingAids = MutableStateFlow(
        nativeEngine.getReadingAids(_appSettings.value.language.toAppModel()),
    )
    @Volatile
    private var explicitMushafTheme: MushafThemeMode? = null
    private val _preferences = MutableStateFlow(preferencesFrom(_appSettings.value))

    private val nativeBookmarks = MutableStateFlow(nativeEngine.listBookmarks())
    private val nativeNotes = MutableStateFlow(nativeEngine.listNotes())
    private val nativeHighlights = MutableStateFlow(nativeEngine.listAllHighlights())

    init {
        repoScope.launch(start = CoroutineStart.UNDISPATCHED) {
            nativeEngine.engineEvents.collect { event ->
                when (event) {
                    is FfiEngineEvent.UserDataChanged -> {
                        for (domain in event.domains) {
                            when (domain) {
                                // Read without its turn, older settings could be shown after a newer change.
                                FfiUserDataDomain.SETTINGS -> settingWrites.withLock { refreshSettingsFromRust() }
                                FfiUserDataDomain.BOOKMARKS ->
                                    nativeBookmarks.value = nativeEngine.listBookmarks()
                                FfiUserDataDomain.NOTES ->
                                    nativeNotes.value = nativeEngine.listNotes()
                                FfiUserDataDomain.HIGHLIGHTS ->
                                    nativeHighlights.value = nativeEngine.listAllHighlights()
                                else -> Unit
                            }
                        }
                    }
                    else -> Unit
                }
            }
        }
    }

    override fun close() {
        repoJob.cancel()
    }

    private fun refreshSettingsFromRust() {
        val snapshot = nativeEngine.getAppSettings()
        _appSettings.value = snapshot
        _preferences.value = preferencesFrom(snapshot)
        refreshReadingAids()
    }

    /** [snapshot] with the choices that are saved outside the app settings. */
    private fun preferencesFrom(snapshot: FfiAppSettingsSnapshot): UserPreferences =
        snapshot.toUserPreferences(
            followAlongEnabled = parseFollowAlongPreference(getPreferenceSync(KEY_FOLLOW_ALONG)) ?: true,
            mushafThemeOverride = explicitMushafTheme,
            appearanceModePref = getPreferenceSync(KEY_APPEARANCE_MODE),
        )

    private fun refreshReadingAids() {
        _readingAids.value = nativeEngine.getReadingAids(_appSettings.value.language.toAppModel())
    }

    // ── Engine Lifecycle, Themes & Canonical Settings ─────────────────────────

    override fun getReadingThemes(): List<ReadingThemeDef> = cachedReadingThemes

    override fun getReadingThemeCatalog(): ReadingThemeCatalog = cachedThemeCatalog

    override fun observeAppSettings(): StateFlow<FfiAppSettingsSnapshot> = _appSettings.asStateFlow()

    override suspend fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot = settingWrites.withLock {
        withContext(ioDispatcher) {
            if (patch.readingThemeId != null || patch.darkReadingThemeId != null) {
                explicitMushafTheme = null
            }
            val updated = nativeEngine.updateAppSettings(patch)
            _preferences.value = preferencesFrom(updated)
            _appSettings.value = updated
            refreshReadingAids()
            updated
        }
    }

    override suspend fun whatsNewShouldShow(currentVersion: String): Boolean =
        withContext(ioDispatcher) {
            nativeEngine.whatsNewShouldShow(currentVersion)
        }

    override suspend fun whatsNewMarkSeen(version: String) = withContext(ioDispatcher) {
        nativeEngine.whatsNewMarkSeen(version)
    }

    // ── Surahs & Navigation Metadata ──────────────────────────────────────────

    override suspend fun getSurahs(): List<SurahMeta> = withContext(ioDispatcher) {
        nativeEngine.getSurahs()
    }

    override suspend fun getSurah(surahId: Int): SurahMeta? = withContext(ioDispatcher) {
        nativeEngine.getSurah(surahId)
    }

    override suspend fun getPageForVerse(verseKey: VerseKey, script: MushafScript): Int =
        withContext(ioDispatcher) {
            nativeEngine.getPageForVerse(verseKey, script)
        }

    override suspend fun getPageForJuz(juzNumber: Int, script: MushafScript): Int =
        withContext(ioDispatcher) {
            nativeEngine.getPageForJuz(juzNumber, script)
        }

    override suspend fun getSupportedRewayat(): List<RewayahId> = withContext(ioDispatcher) {
        nativeEngine.getSupportedRewayat()
    }

    // ── User Collection (100% Rust WAL UserDb) ────────────────────────────────

    override fun observeBookmarks(): Flow<List<Bookmark>> = nativeBookmarks.asStateFlow()

    override suspend fun toggleBookmark(
        verseKey: VerseKey,
        pageNumber: Int?,
        label: String?,
        rewayah: RewayahId?,
        anchor: String?,
    ): Boolean = withContext(ioDispatcher) {
        fun isBookmarked(): Boolean = if (anchor != null) {
            nativeEngine.hasBookmark(anchor)
        } else {
            nativeEngine.listBookmarks().any { it.verseKey == verseKey }
        }
        val existing = isBookmarked()
        val persisted = if (existing) {
            nativeEngine.removeBookmark(verseKey, anchor)
        } else {
            val now = clockMs()
            nativeEngine.addBookmark(
                Bookmark(
                    id = "bm_" + (anchor ?: verseKey.asKeyString()).replace(':', '_'),
                    verseKey = verseKey,
                    pageNumber = pageNumber?.coerceIn(1, TOTAL_MUSHAF_PAGES),
                    folderId = null,
                    label = label,
                    createdAtMs = now,
                    updatedAtMs = now,
                ),
                rewayah = rewayah ?: _preferences.value.rewayah,
                anchor = anchor,
            )
        }
        nativeBookmarks.value = nativeEngine.listBookmarks()
        if (!persisted) {
            Log.w(TAG, "toggleBookmark write returned false for $verseKey (wasBookmarked=$existing)")
        }
        isBookmarked()
    }

    override fun observeNotes(): Flow<List<VerseNote>> = nativeNotes.asStateFlow()

    override suspend fun getNoteForVerse(verseKey: VerseKey): VerseNote? =
        withContext(ioDispatcher) {
            nativeEngine.notesForVerse(verseKey).firstOrNull()
        }

    override suspend fun getNotesForVerse(verseKey: VerseKey): List<VerseNote> =
        withContext(ioDispatcher) {
            nativeEngine.notesForVerse(verseKey)
        }

    override suspend fun saveNote(
        verseKey: VerseKey,
        body: String,
        tags: List<String>,
        rewayah: RewayahId?,
    ): VerseNote = withContext(ioDispatcher) {
        val existing = nativeEngine.notesForVerse(verseKey).firstOrNull()
        val saved = if (existing != null) {
            updateNote(existing.id, body)
        } else {
            val rangeTag = tags.firstOrNull { it.startsWith(NOTE_RANGE_TAG) }
            val range = rangeTag?.removePrefix(NOTE_RANGE_TAG)?.split(',')?.mapNotNull { VerseKey.parse(it) }
            if (range.isNullOrEmpty()) {
                addNote(listOf(verseKey), body, tags, rewayah)
            } else {
                addNote(range, body, tags.filterNot { it == rangeTag }, rewayah)
            }
        }
        saved ?: existing?.copy(body = body) ?: newNote(verseKey, body, tags)
    }

    override suspend fun addNote(
        verseKeys: List<VerseKey>,
        body: String,
        tags: List<String>,
        rewayah: RewayahId?,
        anchors: List<String>?,
    ): VerseNote? = withContext(ioDispatcher) {
        val keys = verseKeys.distinct()
        val first = keys.firstOrNull() ?: return@withContext null
        val savedRewayah = rewayah ?: _preferences.value.rewayah
        val savedKeys = anchors?.takeIf { it.isNotEmpty() } ?: keys.map { it.asKeyString() }
        val note = newNote(first, body, tags)
            .copy(rewayah = savedRewayah, anchor = savedKeys.first(), anchors = savedKeys)
        val persisted = nativeEngine.addNote(note, keys, savedRewayah, anchors)
        nativeNotes.value = nativeEngine.listNotes()
        note.takeIf { persisted }
    }

    override suspend fun updateNote(noteId: String, body: String): VerseNote? =
        withContext(ioDispatcher) {
            val persisted = nativeEngine.updateNote(noteId, body, clockMs())
            nativeNotes.value = nativeEngine.listNotes()
            if (persisted) nativeEngine.getNote(noteId) else null
        }

    private fun newNote(verseKey: VerseKey, body: String, tags: List<String>): VerseNote {
        val now = clockMs()
        return VerseNote(
            id = "note_${UUID.randomUUID()}",
            verseKey = verseKey,
            body = body,
            tags = tags,
            createdAtMs = now,
            updatedAtMs = now,
        )
    }

    override suspend fun deleteNote(noteId: String) = withContext(ioDispatcher) {
        if (!nativeEngine.deleteNote(noteId)) {
            Log.w(TAG, "deleteNote returned false for noteId=$noteId")
        }
        nativeNotes.value = nativeEngine.listNotes()
    }

    override fun observeHighlights(): Flow<List<VerseHighlight>> = nativeHighlights.asStateFlow()

    override suspend fun setHighlight(
        verseKey: VerseKey,
        colorHex: String,
        wordFrom: Int?,
        wordTo: Int?,
        rewayah: RewayahId?,
        anchor: String?,
    ): VerseHighlight? = withContext(ioDispatcher) {
        val now = clockMs()
        val highlight = VerseHighlight(
            id = "hl_" + (anchor ?: verseKey.asKeyString()).replace(':', '_'),
            verseKey = verseKey,
            wordFrom = wordFrom,
            wordTo = wordTo,
            colorHex = colorHex,
            createdAtMs = now,
            updatedAtMs = now,
        )
        val saved = nativeEngine.upsertHighlight(highlight, rewayah ?: _preferences.value.rewayah, anchor)
        if (saved == null) {
            Log.w(TAG, "setHighlight failed to persist highlight ${highlight.id} for $verseKey")
        }
        nativeHighlights.value = nativeEngine.listAllHighlights()
        saved
    }

    override suspend fun removeHighlight(highlightId: String) = withContext(ioDispatcher) {
        if (!nativeEngine.deleteHighlight(highlightId)) {
            Log.w(TAG, "removeHighlight returned false for highlightId=$highlightId")
        }
        nativeHighlights.value = nativeEngine.listAllHighlights()
    }

    override suspend fun getLastReadPage(): Int = withContext(ioDispatcher) {
        nativeEngine.getLastReadPage()
    }

    override suspend fun setLastReadPage(pageNumber: Int, surahId: Int?) {
        withContext(ioDispatcher) {
            val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
            val prefs = _preferences.value
            if (!nativeEngine.saveLastReadPage(clamped, prefs.rewayah, surahId)) {
                Log.w(TAG, "setLastReadPage failed to persist page=$clamped")
            }
            onLastReadPageChanged?.invoke(
                clamped,
                TOTAL_MUSHAF_PAGES,
                prefs.mushafScript.displayName,
            )
        }
    }

    // ── Localization & Preferences (Single Source of Truth in Rust UserDb) ────

    override fun observePreferences(): StateFlow<UserPreferences> = _preferences.asStateFlow()

    override fun getPreferenceSync(key: String): String? =
        runCatching { nativeEngine.getPreference(key) }.getOrNull()

    override suspend fun getPreference(key: String): String? = withContext(ioDispatcher) {
        runCatching { nativeEngine.getPreference(key) }.getOrNull()
    }

    override suspend fun setPreference(key: String, value: String): Unit = settingWrites.withLock {
        withContext(ioDispatcher) {
            runCatching { nativeEngine.setPreference(key, value, clockMs()) }
            if (key == KEY_APPEARANCE_MODE || key == KEY_FOLLOW_ALONG) {
                refreshSettingsFromRust()
            }
        }
    }

    override suspend fun updatePreferences(transform: (UserPreferences) -> UserPreferences): Unit = settingWrites.withLock {
        withContext(ioDispatcher) {
            val current = _preferences.value
            val next = transform(current)
            val resolvedLightTheme = when {
                next.readingThemeId != current.readingThemeId -> next.readingThemeId
                next.mushafTheme != current.mushafTheme -> when (next.mushafTheme) {
                    MushafThemeMode.LIGHT -> "default"
                    MushafThemeMode.SEPIA -> "parchment"
                    MushafThemeMode.PARCHMENT -> "default"
                    MushafThemeMode.DARK -> null
                }
                else -> null
            }
            val resolvedDarkTheme = when {
                next.darkReadingThemeId != current.darkReadingThemeId -> next.darkReadingThemeId
                next.mushafTheme != current.mushafTheme && next.mushafTheme == MushafThemeMode.DARK -> "dark-default"
                else -> null
            }
            val translationIds = when {
                next.activeTranslationIds != current.activeTranslationIds -> next.activeTranslationIds
                next.translationEditionId != current.translationEditionId -> listOf(next.translationEditionId)
                else -> null
            }
            val patch = appSettingsPatch(
                language = next.language.takeIf { it != current.language }?.toFfi(),
                readingThemeId = resolvedLightTheme,
                darkReadingThemeId = resolvedDarkTheme,
                mushafScript = next.mushafScript.takeIf { it != current.mushafScript }?.toFfi(),
                rewayah = next.rewayah.takeIf { it != current.rewayah }?.toFfi(),
                tajweedEnabled = next.tajweedEnabled.takeIf { it != current.tajweedEnabled },
                rewayahHighlightsEnabled = next.rewayahHighlightsEnabled.takeIf { it != current.rewayahHighlightsEnabled },
                setAllahNameHighlight = next.allahNameHighlightColorKey != current.allahNameHighlightColorKey,
                allahNameHighlightColor = next.allahNameHighlightColorKey?.toFfiAllahNameHighlightColor(),
                keepScreenAwake = next.keepScreenAwake.takeIf { it != current.keepScreenAwake },
                arabicFontScale = next.arabicFontScale.takeIf { it != current.arabicFontScale },
                translationFontScale = next.translationFontScale.takeIf { it != current.translationFontScale },
                activeTranslationIds = translationIds,
                setActiveTafseer = next.tafseerEditionId != current.tafseerEditionId,
                activeTafseerId = next.tafseerEditionId.takeIf { it != current.tafseerEditionId },
                setDefaultReciter = next.reciterId != current.reciterId || next.defaultRewayatId != current.defaultRewayatId,
                defaultReciterId = next.reciterId.takeIf { it.isNotBlank() },
                defaultRewayatId = next.defaultRewayatId,
                playbackSpeed = next.playbackSpeed.takeIf { it != current.playbackSpeed },
                hapticsEnabled = next.hapticsEnabled.takeIf { it != current.hapticsEnabled },
                analyticsConsent = next.analyticsConsent.takeIf { it != current.analyticsConsent },
            )
            if (next.mushafTheme != current.mushafTheme) {
                explicitMushafTheme = next.mushafTheme
            } else if (next.readingThemeId != current.readingThemeId) {
                explicitMushafTheme = null
            }
            // Before updateAppSettings: its change event makes the preferences read this again.
            if (next.followAlongEnabled != current.followAlongEnabled) {
                nativeEngine.setPreference(
                    KEY_FOLLOW_ALONG,
                    """{"state":{"followAlongEnabled":${next.followAlongEnabled}},"version":0}""",
                    clockMs(),
                )
            }
            val updated = nativeEngine.updateAppSettings(patch)
            _appSettings.value = updated
            _preferences.value = preferencesFrom(updated)
            refreshReadingAids()
        }
    }

    override fun observeReadingAids(): StateFlow<FfiReadingAidsSettings> = _readingAids.asStateFlow()

    override suspend fun updateReadingAids(patch: FfiReadingAidsPatch): Unit = settingWrites.withLock {
        withContext(ioDispatcher) {
            nativeEngine.updateReadingAids(_appSettings.value.language.toAppModel(), patch)
            refreshReadingAids()
        }
    }

    override suspend fun getSupportedLanguages(): List<LanguageCode> = withContext(ioDispatcher) {
        nativeEngine.getSupportedLanguages()
    }

    override fun localizedString(namespace: String, key: String, fallback: String): String =
        nativeEngine.localizedString(namespace, key, fallback)

    override fun formatNumber(value: Long): String = nativeEngine.formatNumber(value)

    // ── Reciters, Downloads, Timestamps & Audio Coordinator ───────────────────

    override suspend fun buildSurahTrack(
        surahId: Int,
        reciterId: String,
        rewayahId: String?,
    ): AudioTrack = withContext(ioDispatcher) {
        val surah = nativeEngine.getSurah(surahId) ?: nativeEngine.getSurahs().first()
        val reciter = nativeEngine.getReciter(reciterId) ?: replacementForMissingDefault(reciterId)
        val stream = reciter?.let {
            it.streamForSurah(surah.id, requestedId = rewayahId, savedId = savedRewayahFor(it))
        }
        val resolvedRewayahId = stream?.id ?: rewayahId
        val url = if (reciter != null && stream == null) {
            ""
        } else {
            nativeEngine.buildSurahAudioUrl(reciter?.id ?: reciterId, resolvedRewayahId, surah.id).orEmpty()
        }
        val localPath = documentsDir?.let { docs ->
            nativeEngine.resolveLocalSurahPath(
                reciterId = reciter?.id ?: reciterId,
                rewayatId = resolvedRewayahId,
                surahId = surah.id,
                documentsDir = docs,
            )
        }
        val padded = surah.id.toString().padStart(3, '0')
        AudioTrack(
            id = "${reciter?.id ?: reciterId}:${resolvedRewayahId.orEmpty()}:$padded",
            source = AudioSourceKind.MAIN,
            title = surah.name,
            subtitle = surah.nameArabic,
            artist = reciter?.name ?: localizedString("common", "terms.reciter", "Reciter"),
            url = url,
            localPath = localPath,
            artworkUrl = reciter?.imageUrl,
            durationMs = null,
            surah = surah.id,
            reciterId = reciter?.id ?: reciterId,
            rewayahId = resolvedRewayahId,
        )
    }

    /**
     * The default reciter for a blank id, or for a default who left the catalogue. Any other unknown
     * id stays unknown.
     */
    private fun replacementForMissingDefault(reciterId: String): Reciter? {
        val pickedId = _preferences.value.reciterId
        if (reciterId.isNotBlank() && reciterId != pickedId) return null
        return chooseDefaultReciter(
            pickedId = pickedId,
            byId = nativeEngine::getReciter,
            all = nativeEngine::getReciters,
            hasHafs = { reciter -> reciter.rewayat.any { it.rewayahId == RewayahId.HAFS } },
        )
    }

    private fun savedRewayahFor(reciter: Reciter): String? =
        reciterRewayahPreferenceKeys(reciter.id).firstNotNullOfOrNull { key ->
            nativeEngine.getPreference(key)?.takeIf { it.isNotBlank() }
        }

    private companion object {
        const val TAG = "RustBayaanRepository"

        /** A range note's verses, passed to [saveNote] as `verse_keys:S:A,S:A`. */
        const val NOTE_RANGE_TAG = "verse_keys:"

        const val KEY_APPEARANCE_MODE = "android.ui.appearance_mode"

        /** The key and JSON shape of the earlier app version, whose value is migrated as it is. */
        const val KEY_FOLLOW_ALONG = "follow-along-store"
    }
}

/** Null when nothing usable is saved. */
internal fun parseFollowAlongPreference(raw: String?): Boolean? {
    val root = raw?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() } as? JsonObject
    val state = root?.get("state") as? JsonObject
    return (state?.get("followAlongEnabled") as? JsonPrimitive)?.booleanOrNull
}

private fun FfiAppSettingsSnapshot.toUserPreferences(
    followAlongEnabled: Boolean,
    mushafThemeOverride: MushafThemeMode?,
    appearanceModePref: String?,
): UserPreferences = UserPreferences(
    language = language.toAppModel(),
    mushafScript = mushafScript.toAppModel(),
    rewayah = rewayah.toAppModel(),
    mushafTheme = mushafThemeOverride ?: when {
        appearanceModePref.equals("DARK", ignoreCase = true) -> MushafThemeMode.DARK
        readingThemeId == "parchment" -> MushafThemeMode.SEPIA
        readingThemeId in setOf("dark-default", "dark-sepia", "oled", "dark-sage", "charcoal", "indigo", "dark-amber") ->
            MushafThemeMode.DARK
        else -> MushafThemeMode.PARCHMENT
    },
    readingThemeId = readingThemeId,
    darkReadingThemeId = darkReadingThemeId,
    translationEditionId = activeTranslationIds.firstOrNull() ?: DEFAULT_TRANSLATION_ID,
    activeTranslationIds = activeTranslationIds,
    tafseerEditionId = activeTafseerId ?: "169",
    reciterId = defaultReciterId?.takeIf { it.isNotBlank() } ?: BUILT_IN_DEFAULT_RECITER_ID,
    defaultRewayatId = defaultRewayatId,
    followAlongEnabled = followAlongEnabled,
    tajweedEnabled = tajweedEnabled,
    rewayahHighlightsEnabled = rewayahHighlightsEnabled,
    allahNameHighlightColorKey = allahNameHighlightColor?.toKey(),
    keepScreenAwake = keepScreenAwake,
    arabicFontScale = arabicFontScale,
    translationFontScale = translationFontScale,
    playbackSpeed = playbackSpeed,
    hapticsEnabled = hapticsEnabled,
    analyticsConsent = analyticsConsent,
)

internal fun AllahNameHighlightColor.toKey(): String = when (this) {
    AllahNameHighlightColor.GOLD -> "gold"
    AllahNameHighlightColor.EMERALD -> "emerald"
    AllahNameHighlightColor.BLUE -> "blue"
    AllahNameHighlightColor.ROSE -> "rose"
}

internal fun String.toFfiAllahNameHighlightColor(): AllahNameHighlightColor? = when (trim().lowercase()) {
    "gold" -> AllahNameHighlightColor.GOLD
    "emerald" -> AllahNameHighlightColor.EMERALD
    "blue" -> AllahNameHighlightColor.BLUE
    "rose" -> AllahNameHighlightColor.ROSE
    else -> null
}
