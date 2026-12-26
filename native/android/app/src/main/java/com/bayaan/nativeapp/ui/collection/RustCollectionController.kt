package com.bayaan.nativeapp.ui.collection

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAnnotatedHighlight
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCollectionCounts
import com.bayaan.core.ffi.FfiDownloadDeleteReport
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiFlatBookmark
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiMultiVerseNote
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.DownloadStatus
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.analytics.PlaylistAction
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.ui.settings.DownloadsController
import com.bayaan.nativeapp.ui.uploads.resolveUploadAudioFile
import java.io.Closeable
import java.io.File
import java.util.UUID
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.updateAndGet
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * Strictly thin Collection & Downloads controller backed 100% by Rust `BayaanEngine`
 * (`UserDb` + `DownloadCoordinator`) and Android's WorkManager/OkHttp [BayaanDownloadExecutor]
 * / [BayaanDownloadsBridge].
 *
 * - ZERO `SharedPreferences` domain stores (deletes `bayaan_library` completely).
 * - ZERO bookmark folders (flat bookmarks only).
 * - ZERO duplicated playlist validation, color selection, download grouping, or queue rules.
 */
class RustCollectionController(
    private val engineProvider: () -> BayaanEngine,
    private val documentsDir: File,
    private val downloadExecutor: BayaanDownloadExecutor? = null,
    private val downloadsController: DownloadsController? = null,
    engineEvents: SharedFlow<FfiEngineEvent>? = null,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val clockMs: () -> Long = System::currentTimeMillis,
    scope: CoroutineScope? = null,
    private val analytics: () -> BayaanAnalyticsEvents? = { null },
) : Closeable {

    private val names = CollectionNames()
    private val downloads = CollectionDownloadLists(names, downloadExecutor)
    private val queue = CollectionDownloadQueue(engineProvider, documentsDir, names, downloadExecutor, downloadsController)
    private val tracks = CollectionPlayableTracks(engineProvider, documentsDir, names, clockMs)

    private val favoriteWrites = Mutex()

    /** One reload at a time, so an older read cannot be published over a newer one. */
    private val reloads = Mutex()

    /** Bulk downloads of this process, so their progress and result outlive the screen. */
    internal val downloadBatches: CollectionDownloadBatches by lazy {
        downloadExecutor?.let(CollectionDownloadBatches::of)
            ?: CollectionDownloadBatches(MutableStateFlow(emptyMap()))
    }

    /** For the shared sheets that talk to the engine themselves; null once it cannot be had. */
    internal fun engineOrNull(): BayaanEngine? = runCatching { engineProvider() }.getOrNull()

    private val controllerJob = SupervisorJob(scope?.coroutineContext?.get(Job))
    private val controllerScope = CoroutineScope(controllerJob + ioDispatcher)

    private val _uiState = MutableStateFlow(CollectionUiState())
    val uiState: StateFlow<CollectionUiState> = _uiState.asStateFlow()

    init {
        if (engineEvents != null) {
            controllerScope.launch(start = CoroutineStart.UNDISPATCHED) {
                engineEvents.collect { event ->
                    when (event) {
                        is FfiEngineEvent.AssetsHydrated -> refreshAllOrStopLoading()
                        // The executor's tasks carry the progress, and a finished download also
                        // arrives as UserDataChanged. Reading the library on every tick is costly.
                        is FfiEngineEvent.DownloadProgress ->
                            if (downloadExecutor == null) refreshDownloadsOnly()
                        is FfiEngineEvent.UserDataChanged -> {
                            val relevant = event.domains.any {
                                it == FfiUserDataDomain.BOOKMARKS ||
                                    it == FfiUserDataDomain.HIGHLIGHTS ||
                                    it == FfiUserDataDomain.NOTES ||
                                    it == FfiUserDataDomain.PLAYLISTS ||
                                    it == FfiUserDataDomain.LOVED_TRACKS ||
                                    it == FfiUserDataDomain.FAVORITE_RECITERS ||
                                    it == FfiUserDataDomain.DOWNLOADS ||
                                    it == FfiUserDataDomain.UPLOADS ||
                                    it == FfiUserDataDomain.SETTINGS
                            }
                            if (relevant) refreshAllOrStopLoading()
                        }
                        else -> Unit
                    }
                }
            }
        }
        if (downloadExecutor != null) {
            controllerScope.launch(start = CoroutineStart.UNDISPATCHED) {
                downloadExecutor.tasks.collect { map ->
                    updateActiveDownloadsFromExecutor(map)
                }
            }
        }
    }

    override fun close() {
        controllerJob.cancel()
    }

    /** Updates active locale flag so Rust resolves EN vs AR reciter/surah/rewayah labels. */
    fun setArabicLocale(isArabic: Boolean) {
        if (names.arabicLocale != isArabic) {
            names.arabicLocale = isArabic
            controllerScope.launch { refreshAllOrStopLoading() }
        }
    }

    /** Triggers an asynchronous full reload from Rust `UserDb` + `DownloadCoordinator`. */
    fun requestRefresh() {
        controllerScope.launch { refreshAllOrStopLoading() }
    }

    /** [refreshAll] that keeps the current state when the engine fails, and ends the loading state. */
    internal suspend fun refreshAllOrStopLoading() {
        try {
            refreshAll()
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            Log.w("CollectionController", "Collection refresh failed", error)
            _uiState.update { it.copy(isLoading = false) }
        }
    }

    /** Loads complete Collection state directly from Rust `BayaanEngine`. */
    suspend fun refreshAll(): CollectionUiState = withContext(ioDispatcher) {
        reloads.withLock { reloadAll() }
    }

    private fun reloadAll(): CollectionUiState {
        val engine = engineProvider()
        val isArabic = names.arabicLocale || runCatching {
            engine.currentLanguage() == FfiLanguageCode.AR
        }.getOrDefault(false)
        val langCode = if (isArabic) FfiLanguageCode.AR else FfiLanguageCode.EN

        val surahs = runCatching { engine.surahs() }.getOrDefault(emptyList())
        val surahsMap = surahs.associateBy { it.id.toInt() }
        names.cachedSurahsById = surahsMap

        val rewayahMetaMap = FfiRewayahId.entries.associateWith { rid ->
            runCatching { engine.rewayahMeta(rid) }.getOrNull()
        }.filterValues { it != null }.mapValues { it.value!! }
        names.cachedRewayahMeta = rewayahMetaMap
        val canonicalRewayat = names.loadCanonicalRewayat(engine)

        val palette = loadHighlightPalette(engine)
        val paletteByColor = palette.associateBy { it.color }

        val recitersList = runCatching { engine.listRecitersSortedByName(isArabic) }.getOrDefault(emptyList())
        val recitersMap = recitersList.associateBy { it.id }
        val customRecitersMap = runCatching { engine.listCustomReciters() }
            .getOrDefault(emptyList())
            .associateBy { it.id }
        val uploadsMap = runCatching { engine.listUserUploads() }
            .getOrDefault(emptyList())
            .associateBy { it.id }

        val downloadedRaw = runCatching { engine.listDownloadedSurahs() }.getOrDefault(emptyList())
        val downloadedSet = downloads.downloadedKeys(downloadedRaw)

        val savedVerses = SavedVerseReader(
            engine = engine,
            hafsVerseText = { rewayah, surah, ayah -> fetchVerseText(engine, rewayah, surah, ayah) },
            sanitize = ::singleSpaced,
        )
        val flatBookmarks = runCatching { engine.listFlatBookmarks() }.getOrDefault(emptyList()).map { bm ->
            val surahId = bm.surahNumber.toInt()
            val ayah = bm.ayahNumber.toInt()
            val saved = savedVerses.describe(bm.rewayahId, listOf(bm.verseKey), surahId, ayah)
            ResolvedBookmark(
                id = bm.id,
                verseKey = bm.verseKey,
                surahNumber = surahId,
                ayahNumber = ayah,
                pageNumber = bm.pageNumber?.toInt(),
                label = bm.label,
                rewayahId = bm.rewayahId,
                rewayahShortLabel = names.rewayahShortLabel(rewayahMetaMap, bm.rewayahId, isArabic),
                surahName = names.surahDisplayName(surahsMap[surahId], surahId, isArabic),
                arabicPreview = saved.text,
                createdAtMs = bm.createdAtMs,
                displaySurah = saved.displaySurah,
                displayAyah = saved.displayAyah,
                displayEndSurah = saved.displayEndSurah,
                displayEndAyah = saved.displayEndAyah,
                isHafsReference = saved.isHafsReference,
            )
        }

        val annotatedHighlights = runCatching { engine.listAnnotatedHighlights() }.getOrDefault(emptyList()).map { hl ->
            val surahId = hl.surahNumber.toInt()
            val ayah = hl.ayahNumber.toInt()
            val saved = savedVerses.describe(hl.rewayahId, listOf(hl.verseKey), surahId, ayah)
            val spec = paletteByColor[hl.color]
            ResolvedHighlight(
                id = hl.id,
                verseKey = hl.verseKey,
                surahNumber = surahId,
                ayahNumber = ayah,
                color = hl.color,
                colorArgb = spec?.tintArgb ?: defaultHighlightArgb(hl.color),
                swatchHex = spec?.rgbHex ?: defaultHighlightHex(hl.color),
                pageNumber = hl.pageNumber?.toInt(),
                rewayahId = hl.rewayahId,
                rewayahShortLabel = names.rewayahShortLabel(rewayahMetaMap, hl.rewayahId, isArabic),
                surahName = names.surahDisplayName(surahsMap[surahId], surahId, isArabic),
                arabicPreview = saved.text,
                updatedAtMs = hl.updatedAtMs,
                displaySurah = saved.displaySurah,
                displayAyah = saved.displayAyah,
                displayEndSurah = saved.displayEndSurah,
                displayEndAyah = saved.displayEndAyah,
                isHafsReference = saved.isHafsReference,
            )
        }

        val multiVerseNotes = runCatching { engine.listMultiVerseNotes() }
            .getOrDefault(emptyList())
            .filter { it.content.isNotBlank() }
            .map { note ->
                val surahId = note.surahNumber.toInt()
                val ayah = note.ayahNumber.toInt()
                val keys = savedNoteKeys(note.verseKeys, note.tags, note.verseKey)
                val saved = savedVerses.describe(note.rewayahId, keys, surahId, ayah)
                ResolvedNote(
                    id = note.id,
                    verseKey = note.verseKey,
                    surahNumber = surahId,
                    ayahNumber = ayah,
                    content = note.content,
                    verseKeys = keys,
                    tags = note.tags,
                    rewayahId = note.rewayahId,
                    rewayahShortLabel = names.rewayahShortLabel(rewayahMetaMap, note.rewayahId, isArabic),
                    surahName = names.surahDisplayName(surahsMap[surahId], surahId, isArabic),
                    arabicPreview = saved.text,
                    createdAtMs = note.createdAtMs,
                    updatedAtMs = note.updatedAtMs,
                    displaySurah = saved.displaySurah,
                    displayAyah = saved.displayAyah,
                    displayEndSurah = saved.displayEndSurah,
                    displayEndAyah = saved.displayEndAyah,
                    isHafsReference = saved.isHafsReference,
                )
            }

        val favRecitersRaw = runCatching { engine.listFavoriteReciters() }.getOrDefault(emptyList())
        val favReciterIds = favRecitersRaw.map { it.reciterId }.toSet()
        val favReciters = favRecitersRaw.map { fav ->
            val reciter = recitersMap[fav.reciterId] ?: runCatching { engine.getReciter(fav.reciterId) }.getOrNull()
            val displayName = names.resolveReciterName(engine, fav.reciterId, reciter, customRecitersMap, isArabic)
            val firstStream = reciter?.rewayat?.firstOrNull()
            ResolvedFavoriteReciter(
                reciterId = fav.reciterId,
                displayName = displayName,
                imageUrl = reciter?.imageUrl,
                primaryRewayahLabel = names.resolveLocalizedRewayahName(
                    engine = engine,
                    rewayatId = firstStream?.id,
                    fallbackDisplayName = firstStream?.displayName,
                    canonicalRewayat = canonicalRewayat,
                    isArabic = isArabic,
                ).orEmpty(),
                rewayatCount = reciter?.rewayat?.size ?: 0,
                createdAtMs = fav.createdAtMs,
                reciterLookupName = reciter?.name,
            )
        }

        val lovedRaw = runCatching { engine.listFavoriteSurahs() }.getOrDefault(emptyList())
        val lovedTracks = lovedRaw.map { fav ->
            val surahId = fav.surahNumber.toInt()
            val upload = fav.userRecitationId?.let { uploadsMap[it] }
            val uploadSurah = upload?.surahNumber?.toInt()
            val shownSurah = uploadSurah ?: surahId
            val reciterId = fav.reciterId ?: upload?.reciterId
            val reciter = reciterId?.let { recitersMap[it] ?: runCatching { engine.getReciter(it) }.getOrNull() }
            val rewayatId = fav.rewayatId ?: if (upload == null) names.defaultRewayatIdForSurah(reciter, surahId) else null
            val rewayahStream = rewayatId?.let { rid -> reciter?.rewayat?.firstOrNull { it.id == rid } }
            val downloaded = if (!fav.userRecitationId.isNullOrBlank()) {
                upload != null
            } else {
                reciterId != null &&
                    downloads.isDownloadedForPlayback(downloadedSet, reciterId, reciter, surahId, rewayatId)
            }
            val uploadBy = upload?.let { names.uploadReciter(engine, it, customRecitersMap, isArabic) }
            ResolvedLovedTrack(
                id = fav.id,
                surahNumber = surahId,
                surahName = names.rowSurahName(engine, surahsMap, shownSurah, isArabic),
                reciterId = reciterId,
                reciterDisplayName = uploadBy?.name ?: names.storedReciterName(
                    engine, reciterId, reciter, customRecitersMap, isArabic,
                ),
                reciterImageUrl = if (uploadBy != null) uploadBy.imageUrl else reciter?.imageUrl,
                rewayatId = rewayatId,
                rewayahDisplayName = names.resolveLocalizedRewayahName(
                    engine = engine,
                    rewayatId = if (upload == null) rewayatId else null,
                    fallbackDisplayName = if (upload == null) rewayahStream?.displayName else upload.rewayah,
                    canonicalRewayat = canonicalRewayat,
                    isArabic = isArabic,
                ),
                userRecitationId = fav.userRecitationId,
                localUploadPath = upload?.localPath?.let { resolveUploadPath(it) },
                uploadTitle = names.uploadDisplayTitle(upload, surahsMap, isArabic),
                isDownloaded = downloaded,
                createdAtMs = fav.createdAtMs,
                reciterLookupName = if (uploadBy != null) uploadBy.lookupName else reciter?.name,
                uploadReciterId = uploadBy?.reciterId,
                uploadSurahNumber = uploadSurah,
                uploadIsSurah = names.isSurahUpload(upload),
                styleKey = if (upload == null) names.styleKeyFor(rewayahStream) else null,
                storedRewayatId = fav.rewayatId,
            )
        }

        val playlists = runCatching { engine.listPlaylists() }.getOrDefault(emptyList()).map { pl ->
            ResolvedPlaylist(
                id = pl.id,
                name = pl.name,
                description = pl.description,
                colorHex = pl.color.ifBlank { CANONICAL_PLAYLIST_COLORS.first() },
                itemCount = pl.itemCount.toInt(),
                createdAtMs = pl.createdAtMs,
                updatedAtMs = pl.updatedAtMs,
            )
        }

        val resolvedDownloads = downloadedRaw.map { dl ->
            downloads.resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customRecitersMap, isArabic, langCode)
        }
        val groupedRows = downloads.groupedRows(engine, surahsMap, recitersMap, customRecitersMap, isArabic, langCode)

        val activeDownloads = downloads.loadActiveSurahDownloads(engine, surahsMap, recitersMap, customRecitersMap, isArabic)
        val counts = runCatching { engine.collectionCounts() }.getOrElse {
            FfiCollectionCounts(
                playlists = playlists.size.toUInt(),
                favoriteReciters = favReciters.size.toUInt(),
                downloads = resolvedDownloads.size.toUInt(),
                lovedSurahs = lovedTracks.size.toUInt(),
                bookmarks = flatBookmarks.size.toUInt(),
                notes = multiVerseNotes.size.toUInt(),
                uploads = uploadsMap.size.toUInt(),
            )
        }

        val activeRewayah = runCatching { engine.getAppSettings().rewayah }.getOrDefault(FfiRewayahId.HAFS)
        val next = CollectionUiState(
            isLoading = false,
            counts = counts,
            bookmarks = flatBookmarks,
            highlights = annotatedHighlights,
            highlightPalette = palette,
            notes = multiVerseNotes,
            favoriteReciters = favReciters,
            favoriteReciterIds = favReciterIds,
            lovedTracks = lovedTracks,
            playlists = playlists,
            downloadedSurahs = resolvedDownloads,
            groupedDownloads = groupedRows,
            activeDownloads = activeDownloads,
            catalogReciters = recitersList,
            surahs = surahs,
            activeRewayah = activeRewayah,
            activeRewayahShortLabel = names.rewayahShortLabel(rewayahMetaMap, activeRewayah, isArabic),
        )
        // Download progress may have moved on since the lists were read.
        return _uiState.updateAndGet { next.copy(activeDownloads = downloads.liveActiveDownloads() ?: next.activeDownloads) }
    }

    // ── Flat Bookmarks (ZERO Folders!) ────────────────────────────────────────

    suspend fun addFlatBookmark(
        surahNumber: Int,
        ayahNumber: Int,
        pageNumber: Int? = null,
        label: String? = null,
        rewayahId: FfiRewayahId = FfiRewayahId.HAFS,
        anchorOverride: String? = null,
    ): Boolean = withContext(ioDispatcher) {
        val anchor = anchorOverride ?: "$surahNumber:$ayahNumber"
        val now = clockMs()
        val inserted = engineProvider().addFlatBookmark(
            FfiFlatBookmark(
                id = "bm-$anchor",
                verseKey = anchor,
                surahNumber = surahNumber.toUShort(),
                ayahNumber = ayahNumber.toUShort(),
                pageNumber = pageNumber?.toUShort(),
                label = label,
                rewayahId = rewayahId,
                createdAtMs = now,
                updatedAtMs = now,
            ),
        )
        refreshAll()
        inserted
    }

    suspend fun removeFlatBookmark(anchor: String): Boolean = withContext(ioDispatcher) {
        val removed = engineProvider().removeFlatBookmark(anchor)
        refreshAll()
        removed
    }

    suspend fun isFlatBookmarked(anchor: String): Boolean = withContext(ioDispatcher) {
        engineProvider().isFlatBookmarked(anchor)
    }

    // ── 5-Color Highlights ────────────────────────────────────────────────────

    suspend fun upsertHighlight(
        surahNumber: Int,
        ayahNumber: Int,
        color: FfiHighlightColor,
        pageNumber: Int? = null,
        rewayahId: FfiRewayahId = FfiRewayahId.HAFS,
        anchorOverride: String? = null,
    ): FfiAnnotatedHighlight = withContext(ioDispatcher) {
        val anchor = anchorOverride ?: "$surahNumber:$ayahNumber"
        val now = clockMs()
        val saved = engineProvider().upsertAnnotatedHighlight(
            FfiAnnotatedHighlight(
                id = "hl-$anchor",
                verseKey = anchor,
                surahNumber = surahNumber.toUShort(),
                ayahNumber = ayahNumber.toUShort(),
                color = color,
                pageNumber = pageNumber?.toUShort(),
                rewayahId = rewayahId,
                createdAtMs = now,
                updatedAtMs = now,
            ),
        )
        refreshAll()
        saved
    }

    suspend fun removeHighlight(anchor: String): Boolean = withContext(ioDispatcher) {
        val removed = engineProvider().removeHighlightByAnchor(anchor)
        refreshAll()
        removed
    }

    // ── Multi-Verse Notes ─────────────────────────────────────────────────────

    suspend fun addMultiVerseNote(
        surahNumber: Int,
        startAyah: Int,
        endAyah: Int = startAyah,
        content: String,
        rewayahId: FfiRewayahId = FfiRewayahId.HAFS,
        tags: List<String> = emptyList(),
    ): String? = withContext(ioDispatcher) {
        val trimmed = content.trim()
        if (trimmed.isEmpty()) return@withContext null
        val clampedEnd = endAyah.coerceAtLeast(startAyah)
        insertNote(
            keys = (startAyah..clampedEnd).map { "$surahNumber:$it" },
            surahNumber = surahNumber,
            ayahNumber = startAyah,
            content = trimmed,
            rewayahId = rewayahId,
            tags = tags,
        )
    }

    /** Verses of [surah] in the numbering of the active rewayah. Empty when its data does not load. */
    suspend fun verseUnits(surah: Int): List<FfiVerseUnit> = withContext(ioDispatcher) {
        loadVerseUnits(_uiState.value.activeRewayah, surah)
    }

    /**
     * Saves a note on verses numbered in the active rewayah, stored by their Hafs anchors
     * (`VerseNoteSheet.tsx:saveNote`). Returns null, saving nothing, when those verses are not found.
     */
    suspend fun addNoteInActiveRewayah(
        surahNumber: Int,
        startAyah: Int,
        endAyah: Int,
        content: String,
    ): String? = withContext(ioDispatcher) {
        val rewayah = _uiState.value.activeRewayah
        if (rewayah == FfiRewayahId.HAFS) {
            return@withContext addMultiVerseNote(surahNumber, startAyah, endAyah, content)
        }
        val trimmed = content.trim()
        if (trimmed.isEmpty()) return@withContext null
        val range = startAyah..endAyah.coerceAtLeast(startAyah)
        val keys = loadVerseUnits(rewayah, surahNumber).filter { it.ayah.toInt() in range }.map { it.anchorKey }
        val first = keys.firstOrNull()?.let(::parseSavedAnchor) ?: return@withContext null
        insertNote(
            keys = keys,
            surahNumber = first.surah,
            ayahNumber = first.ayah,
            content = trimmed,
            rewayahId = rewayah,
            tags = emptyList(),
        )
    }

    /**
     * Text of the verses a new note is about, numbered in the active rewayah. A long range gives its
     * first verses, which fill the editor's preview. Empty when the text does not load.
     */
    suspend fun newNotePreview(surahNumber: Int, startAyah: Int, endAyah: Int): String = withContext(ioDispatcher) {
        runCatching {
            val engine = engineProvider()
            val rewayah = _uiState.value.activeRewayah
            val range = startAyah..endAyah.coerceIn(startAyah, startAyah + NEW_NOTE_PREVIEW_VERSES - 1)
            if (rewayah == FfiRewayahId.HAFS) {
                range.map { fetchVerseText(engine, rewayah, surahNumber, it) }
                    .filter { it.isNotBlank() }
                    .joinToString(" ")
            } else {
                val keys = loadVerseUnits(rewayah, surahNumber).filter { it.ayah.toInt() in range }.map { it.anchorKey }
                val reader = SavedVerseReader(
                    engine = engine,
                    hafsVerseText = { r, surah, ayah -> fetchVerseText(engine, r, surah, ayah) },
                    sanitize = ::singleSpaced,
                )
                keys.firstOrNull()?.let(::parseSavedAnchor)
                    ?.let { reader.describe(rewayah, keys, it.surah, it.ayah).text }
                    .orEmpty()
            }
        }.getOrDefault("")
    }

    private fun loadVerseUnits(rewayah: FfiRewayahId, surah: Int): List<FfiVerseUnit> =
        runCatching { engineProvider().rewayahVerseUnitsForSurah(rewayah, surah.toUShort()) }
            .getOrDefault(emptyList())

    private suspend fun insertNote(
        keys: List<String>,
        surahNumber: Int,
        ayahNumber: Int,
        content: String,
        rewayahId: FfiRewayahId,
        tags: List<String>,
    ): String {
        val now = clockMs()
        val id = "note-$now-${UUID.randomUUID().toString().take(8)}"
        engineProvider().addMultiVerseNote(
            FfiMultiVerseNote(
                id = id,
                verseKey = keys.first(),
                surahNumber = surahNumber.toUShort(),
                ayahNumber = ayahNumber.toUShort(),
                content = content,
                verseKeys = keys,
                tags = tags,
                rewayahId = rewayahId,
                createdAtMs = now,
                updatedAtMs = now,
            ),
        )
        // The note is saved: a failed refresh must not make the editor offer to save it again.
        refreshAllOrStopLoading()
        return id
    }

    suspend fun updateNote(noteId: String, content: String): Boolean = withContext(ioDispatcher) {
        val trimmed = content.trim()
        if (trimmed.isEmpty()) return@withContext false
        val updated = engineProvider().updateNoteContent(noteId, trimmed, clockMs())
        refreshAllOrStopLoading()
        updated
    }

    suspend fun deleteNote(noteId: String): Boolean = withContext(ioDispatcher) {
        val deleted = engineProvider().deleteNote(noteId)
        refreshAll()
        deleted
    }

    // ── Favorite Reciters ─────────────────────────────────────────────────────

    /** A toggle flips the stored value, so two quick taps have to run one after the other. */
    suspend fun toggleFavoriteReciter(reciterId: String, rewayatId: String? = null): Boolean =
        favoriteWrites.withLock {
            withContext(ioDispatcher) {
                val isNowFavorite = engineProvider().toggleFavoriteReciter(reciterId, rewayatId, clockMs())
                refreshAll()
                isNowFavorite
            }
        }

    suspend fun removeFavoriteReciter(reciterId: String): Boolean = withContext(ioDispatcher) {
        val removed = engineProvider().removeFavoriteReciter(reciterId)
        refreshAll()
        removed
    }

    suspend fun setFavoriteRecitersBatch(reciterIds: List<String>) = withContext(ioDispatcher) {
        engineProvider().setFavoriteRecitersBatch(reciterIds, clockMs())
        refreshAll()
    }

    suspend fun rankReciters(query: String, candidates: List<FfiCatalogReciter>): List<FfiCatalogReciter> =
        withContext(ioDispatcher) {
            val trimmed = query.trim()
            if (trimmed.isEmpty()) return@withContext candidates
            val byId = candidates.associateBy { it.id }
            runCatching { engineProvider().rankRecitersWithin(trimmed, candidates.map { it.id }) }
                .getOrDefault(emptyList())
                .mapNotNull { byId[it] }
        }

    /** [candidates] matching [query] in the shared surah search, best first. */
    suspend fun rankSurahs(query: String, candidates: List<FfiSurahMeta>): List<FfiSurahMeta> =
        withContext(ioDispatcher) {
            val trimmed = query.trim()
            if (trimmed.isEmpty()) return@withContext candidates
            val hits = runCatching { engineProvider().searchSurahs(trimmed, null, null) }
                .getOrDefault(emptyList())
            val byId = candidates.associateBy { it.id.toInt() }
            hits.mapNotNull { byId[it.surahId.toInt()] }
        }

    // ── Loved Surahs (Strict Upload Isolation) ────────────────────────────────

    suspend fun toggleLovedRecitation(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String? = null,
    ): Boolean = withContext(ioDispatcher) {
        val nowLoved = engineProvider().toggleLovedRecitation(
            surahNumber = surahNumber.toUShort(),
            reciterId = reciterId,
            rewayatId = rewayatId,
            userRecitationId = userRecitationId,
            nowMs = clockMs(),
        )
        logEvent { favoriteToggled(surahNumber, reciterId.orEmpty(), isAdded = nowLoved) }
        refreshAll()
        nowLoved
    }

    suspend fun isLovedRecitation(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String? = null,
    ): Boolean = withContext(ioDispatcher) {
        engineProvider().isLovedRecitation(
            surahNumber = surahNumber.toUShort(),
            reciterId = reciterId,
            rewayatId = rewayatId,
            userRecitationId = userRecitationId,
        )
    }

    suspend fun clearAllLovedSurahs(): Int = withContext(ioDispatcher) {
        val cleared = engineProvider().clearFavoriteSurahs().toInt()
        refreshAll()
        cleared
    }

    // ── User Playlists CRUD, Tracks & Drag-to-Reorder ─────────────────────────

    fun pickNextPlaylistColor(): String {
        val existing = _uiState.value.playlists.map { it.colorHex }
        return runCatching { engineProvider().pickNextPlaylistColor(existing) }
            .getOrDefault(CANONICAL_PLAYLIST_COLORS.first())
    }

    suspend fun createPlaylist(name: String, colorHex: String? = null): ResolvedPlaylist? =
        withContext(ioDispatcher) {
            val engine = engineProvider()
            val validated = runCatching { engine.validatePlaylistName(name) }.getOrNull() ?: return@withContext null
            val existingColors = runCatching { engine.listPlaylists().map { it.color } }.getOrDefault(emptyList())
            val color = colorHex?.takeIf { it.isNotBlank() } ?: engine.pickNextPlaylistColor(existingColors)
            val now = clockMs()
            val id = "playlist_${now}_${UUID.randomUUID().toString().take(8)}"
            engine.createPlaylist(
                FfiUserPlaylist(
                    id = id,
                    name = validated,
                    description = null,
                    color = color,
                    createdAtMs = now,
                    updatedAtMs = now,
                    itemCount = 0u,
                ),
            )
            logEvent { playlistModified(PlaylistAction.CREATE, trackCount = 0) }
            val updated = refreshAll()
            updated.playlists.firstOrNull { it.id == id }
        }

    suspend fun updatePlaylist(playlistId: String, name: String, colorHex: String): Boolean =
        withContext(ioDispatcher) {
            val engine = engineProvider()
            val validated = runCatching { engine.validatePlaylistName(name) }.getOrNull() ?: return@withContext false
            val ok = engine.updatePlaylist(playlistId, validated, null, colorHex, clockMs())
            refreshAll()
            ok
        }

    suspend fun deletePlaylist(playlistId: String): Boolean = withContext(ioDispatcher) {
        val ok = engineProvider().deletePlaylist(playlistId)
        refreshAll()
        ok
    }

    suspend fun loadPlaylistTracks(playlistId: String): List<ResolvedPlaylistTrack> = withContext(ioDispatcher) {
        val engine = engineProvider()
        val isArabic = names.arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
        val surahsMap = names.cachedSurahsById.ifEmpty {
            runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
        }
        val uploadsMap = runCatching { engine.listUserUploads().associateBy { it.id } }.getOrDefault(emptyMap())
        val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())
        val downloadedSet = downloads.downloadedKeys(
            runCatching { engine.listDownloadedSurahs() }.getOrDefault(emptyList()),
        )
        val canonicalRewayat = names.loadCanonicalRewayat(engine)

        runCatching { engine.listPlaylistTracks(playlistId) }
            .getOrDefault(emptyList())
            .map { item ->
                val surahId = item.surahNumber.toInt()
                val upload = item.userRecitationId?.let { uploadsMap[it] }
                val uploadSurah = upload?.surahNumber?.toInt()
                val shownSurah = uploadSurah ?: surahId
                val reciter = runCatching { engine.getReciter(item.reciterId) }.getOrNull()
                val rewayatId = item.rewayatId ?: if (upload == null) names.defaultRewayatIdForSurah(reciter, surahId) else null
                val stream = rewayatId?.let { rid -> reciter?.rewayat?.firstOrNull { it.id == rid } }
                val downloaded = if (!item.userRecitationId.isNullOrBlank()) {
                    upload != null
                } else {
                    downloads.isDownloadedForPlayback(downloadedSet, item.reciterId, reciter, surahId, rewayatId)
                }
                val uploadBy = upload?.let { names.uploadReciter(engine, it, customReciters, isArabic) }
                ResolvedPlaylistTrack(
                    id = item.id,
                    playlistId = item.playlistId,
                    surahNumber = surahId,
                    surahName = names.rowSurahName(engine, surahsMap, shownSurah, isArabic),
                    reciterId = item.reciterId,
                    reciterDisplayName = uploadBy?.name ?: names.storedReciterName(
                        engine, item.reciterId, reciter, customReciters, isArabic,
                    ),
                    reciterImageUrl = if (uploadBy != null) uploadBy.imageUrl else reciter?.imageUrl,
                    rewayatId = rewayatId,
                    rewayahDisplayName = names.resolveLocalizedRewayahName(
                        engine = engine,
                        rewayatId = if (upload == null) rewayatId else null,
                        fallbackDisplayName = if (upload == null) stream?.displayName else upload.rewayah,
                        canonicalRewayat = canonicalRewayat,
                        isArabic = isArabic,
                    ),
                    userRecitationId = item.userRecitationId,
                    localUploadPath = upload?.localPath?.let { resolveUploadPath(it) },
                    uploadTitle = names.uploadDisplayTitle(upload, surahsMap, isArabic),
                    orderIndex = item.orderIndex.toInt(),
                    isDownloaded = downloaded,
                    reciterLookupName = if (uploadBy != null) uploadBy.lookupName else reciter?.name,
                    uploadReciterId = uploadBy?.reciterId,
                    uploadSurahNumber = uploadSurah,
                    uploadIsSurah = names.isSurahUpload(upload),
                    styleKey = if (upload == null) names.styleKeyFor(stream) else null,
                )
            }
    }

    suspend fun addTrackToPlaylist(
        playlistId: String,
        surahNumber: Int,
        reciterId: String,
        rewayatId: String? = null,
        userRecitationId: String? = null,
    ): Boolean = withContext(ioDispatcher) {
        val engine = engineProvider()
        val existingCount = runCatching { engine.listPlaylistTracks(playlistId).size }.getOrDefault(0)
        val now = clockMs()
        val track = FfiPlaylistTrack(
            id = "plitem_${now}_${UUID.randomUUID().toString().take(8)}",
            playlistId = playlistId,
            surahNumber = surahNumber.toUShort(),
            reciterId = reciterId,
            rewayatId = rewayatId,
            userRecitationId = userRecitationId,
            orderIndex = existingCount.toUInt(),
            addedAtMs = now,
        )
        val inserted = engine.addPlaylistTrackDedup(track, now)
        val count = refreshAll().playlists.firstOrNull { it.id == playlistId }?.itemCount ?: 0
        logEvent { playlistModified(PlaylistAction.ADD_TRACK, trackCount = count) }
        inserted
    }

    suspend fun removePlaylistTrack(itemId: String): Boolean = withContext(ioDispatcher) {
        val removed = engineProvider().removePlaylistItem(itemId)
        logEvent { playlistModified(PlaylistAction.REMOVE_TRACK, trackCount = 0) }
        refreshAll()
        removed
    }

    suspend fun reorderPlaylistTracks(playlistId: String, orderedItemIds: List<String>) =
        withContext(ioDispatcher) {
            engineProvider().reorderPlaylistItems(playlistId, orderedItemIds, clockMs())
            refreshAll()
        }

    // ── Downloads UI & ReciterDownloads (Rust UserDb + DownloadCoordinator) ───

    suspend fun loadDownloadsForReciter(reciterId: String): List<ResolvedDownloadedSurah> =
        withContext(ioDispatcher) {
            val engine = engineProvider()
            val isArabic = names.arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
            val langCode = if (isArabic) FfiLanguageCode.AR else FfiLanguageCode.EN
            val surahsMap = names.cachedSurahsById.ifEmpty {
                runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
            }
            val reciter = runCatching { engine.getReciter(reciterId) }.getOrNull()
            val recitersMap = if (reciter != null) mapOf(reciter.id to reciter) else emptyMap()
            val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())
            runCatching { engine.downloadsForReciterSorted(reciterId) }
                .getOrDefault(emptyList())
                .map { dl ->
                    downloads.resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customReciters, isArabic, langCode)
                }
        }

    /** Empty when nothing could be queued, e.g. the reciter left the catalogue. */
    suspend fun enqueueSurahDownload(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        title: String? = null,
        subtitle: String? = null,
    ): List<DownloadStatus> = withContext(ioDispatcher) {
        val statuses = queue.queueSurah(reciterId, rewayatId, surahNumber, title, subtitle)
        if (statuses.isNotEmpty()) refreshDownloadsOnly()
        statuses
    }

    /** Queues every item and reloads the download lists once at the end. */
    suspend fun enqueueBulkSurahDownloads(
        items: List<Triple<String, String?, Int>>,
    ): BulkDownloadResult = withContext(ioDispatcher) {
        val result = queue.queueAll(items)
        if (result.surahs > 0) refreshDownloadsOnly()
        result
    }

    suspend fun pauseDownload(taskId: String) = withContext(ioDispatcher) {
        queue.pause(taskId)
        refreshDownloadsOnly()
    }

    suspend fun resumeDownload(taskId: String) = withContext(ioDispatcher) {
        queue.resume(taskId)
        refreshDownloadsOnly()
    }

    suspend fun cancelDownload(taskId: String) = withContext(ioDispatcher) {
        queue.cancel(taskId)
        refreshDownloadsOnly()
    }

    /**
     * Switches the active Mushaf rewayah in Rust `UserDb` before jumping to a saved bookmark,
     * highlight, or note (`bookmarks.tsx:handleBookmarkPress`).
     */
    suspend fun applySavedRewayah(rewayahId: FfiRewayahId): SavedRewayahResult = withContext(ioDispatcher) {
        runCatching {
            val engine = engineProvider()
            if (engine.getAppSettings().rewayah == rewayahId) {
                SavedRewayahResult.UNCHANGED
            } else {
                engine.updateAppSettings(appSettingsPatch(rewayah = rewayahId))
                SavedRewayahResult.CHANGED
            }
        }.getOrElse { error ->
            Log.w("CollectionController", "Switching to the saved rewayah failed", error)
            SavedRewayahResult.FAILED
        }
    }

    /** Short name of [rewayahId] in the language of the labels in [uiState]. */
    fun rewayahShortLabel(rewayahId: FfiRewayahId): String =
        names.rewayahShortLabel(names.cachedRewayahMeta, rewayahId, names.arabicLocale)

    suspend fun deleteDownloadedSurah(
        reciterId: String,
        rewayatId: String,
        surahNumber: Int,
    ): FfiDownloadDeleteReport = withContext(ioDispatcher) {
        val report = engineProvider().deleteDownloadedSurahAndFiles(
            reciterId = reciterId,
            rewayatId = rewayatId,
            surahNumber = surahNumber.toUShort(),
            documentsDir = documentsDir.absolutePath,
        )
        refreshAll()
        report
    }

    suspend fun deleteReciterDownloads(reciterId: String): FfiDownloadDeleteReport = withContext(ioDispatcher) {
        val report = engineProvider().deleteReciterDownloadsAndFiles(
            reciterId = reciterId,
            documentsDir = documentsDir.absolutePath,
        )
        refreshAll()
        report
    }

    suspend fun deleteAllDownloads(): FfiDownloadDeleteReport = withContext(ioDispatcher) {
        val report = engineProvider().deleteAllDownloadsAndFiles(documentsDir.absolutePath)
        refreshAll()
        report
    }

    // ── Audio Queue Builders (100% Delegated to Rust!) ────────────────────────

    suspend fun buildDownloadsPlayAllTracks(): List<AudioTrack> =
        withContext(ioDispatcher) { tracks.buildDownloadsPlayAllTracks() }

    suspend fun buildDownloadsShuffleTracks(reciterId: String? = null): List<AudioTrack> =
        withContext(ioDispatcher) { tracks.buildDownloadsShuffleTracks(reciterId) }

    suspend fun buildReciterDownloadsPlayAllTracks(reciterId: String): List<AudioTrack> =
        withContext(ioDispatcher) { tracks.buildReciterDownloadsPlayAllTracks(reciterId) }

    suspend fun buildReciterDownloadsTracksFrom(
        reciterId: String,
        surahNumber: Int,
        rewayatId: String,
    ): List<AudioTrack> =
        withContext(ioDispatcher) { tracks.buildReciterDownloadsTracksFrom(reciterId, surahNumber, rewayatId) }

    suspend fun buildAudioTrackForLoved(track: ResolvedLovedTrack): AudioTrack? =
        withContext(ioDispatcher) { tracks.buildAudioTrackForLoved(track) }

    suspend fun buildAudioTrackForPlaylistItem(track: ResolvedPlaylistTrack): AudioTrack? =
        withContext(ioDispatcher) { tracks.buildAudioTrackForPlaylistItem(track) }

    // ── Internal Helpers ──────────────────────────────────────────────────────

    /** The product events of the React Native stores; the coordinator checks consent. */
    private fun logEvent(event: BayaanAnalyticsEvents.() -> Unit) {
        runCatching { analytics()?.event() }
            .onFailure { Log.w("CollectionController", "Recording an analytics event failed", it) }
    }

    internal suspend fun refreshDownloadsOnly() = withContext(ioDispatcher) {
        reloads.withLock { reloadDownloads() }
    }

    private fun reloadDownloads() {
        val engine = engineProvider()
        val isArabic = names.arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
        val langCode = if (isArabic) FfiLanguageCode.AR else FfiLanguageCode.EN
        val current = _uiState.value
        val surahsMap = names.cachedSurahsById.ifEmpty {
            runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
        }
        val recitersMap = current.catalogReciters.associateBy { it.id }
        val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())

        val downloadedRaw = runCatching { engine.listDownloadedSurahs() }.getOrDefault(emptyList())
        val resolvedDownloads = downloadedRaw.map { dl ->
            downloads.resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customReciters, isArabic, langCode)
        }
        val groupedRows = downloads.groupedRows(engine, surahsMap, recitersMap, customReciters, isArabic, langCode)
        val activeDownloads = downloads.loadActiveSurahDownloads(engine, surahsMap, recitersMap, customReciters, isArabic)
        val counts = runCatching { engine.collectionCounts() }.getOrNull()
        // Only the download fields: the executor publishes progress without waiting for a reload.
        _uiState.update {
            it.copy(
                counts = counts ?: it.counts,
                downloadedSurahs = resolvedDownloads,
                groupedDownloads = groupedRows,
                activeDownloads = downloads.liveActiveDownloads() ?: activeDownloads,
            )
        }
    }

    private fun updateActiveDownloadsFromExecutor(projections: Map<String, DownloadTaskProjection>) {
        val active = downloads.activeSurahTasks(projections)
        _uiState.update { it.copy(activeDownloads = active) }
    }

    /** As the Uploads screen resolves it, so a path from another install still finds its file. */
    private fun resolveUploadPath(rawPath: String): String =
        resolveUploadAudioFile(documentsDir, rawPath).absolutePath

    private fun fetchVerseText(engine: BayaanEngine, rewayah: FfiRewayahId, surah: Int, ayah: Int): String =
        runCatching {
            val raw = engine.getVerseArabicText(rewayah, FfiVerseKey(surah.toUShort(), ayah.toUShort()))
            withVerseEnd(raw, ayah)
        }.getOrDefault("")

    /** [raw] with the verse's number in its ornament at the end, which some texts bring along (`SkiaVersePreview`). */
    private fun withVerseEnd(raw: String, ayah: Int): String {
        val text = singleSpaced(raw)
        if (text.isEmpty() || END_OF_AYAH in text) return text
        return "$text $END_OF_AYAH${ayah.toString().map { ARABIC_ZERO + (it - '0') }.joinToString("")}"
    }

    private fun singleSpaced(raw: String): String = raw.replace(MULTISPACE_REGEX, " ").trim()

    companion object {
        private const val NEW_NOTE_PREVIEW_VERSES = 10
        private const val END_OF_AYAH = '\u06DD'
        private const val ARABIC_ZERO = '\u0660'
        private val MULTISPACE_REGEX = Regex("\\s+")
        internal fun parseSurahTaskId(taskId: String): Pair<String, Int>? {
            // Canonical Rust surah taskId: "surah:{reciterId}:{rewayatId}:{surah}" or "surah:{reciterId}:{surah}"
            if (!taskId.startsWith("surah:")) return null
            val parts = taskId.split(':')
            val surah = parts.lastOrNull()?.toIntOrNull() ?: return null
            val reciterId = parts.getOrNull(1)?.takeIf { it.isNotBlank() } ?: return null
            return reciterId to surah
        }

        /** The rewayah of a surah task id; null for a task saved without one. */
        internal fun parseSurahTaskRewayat(taskId: String): String? {
            val parts = taskId.split(':')
            if (parts.size != 4 || parts[0] != "surah") return null
            return parts[2].takeIf { it.isNotBlank() }
        }
    }
}
