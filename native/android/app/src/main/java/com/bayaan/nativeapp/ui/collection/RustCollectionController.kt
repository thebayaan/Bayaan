package com.bayaan.nativeapp.ui.collection

import android.util.Log
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAnnotatedHighlight
import com.bayaan.core.ffi.FfiCanonicalRewayahEntry
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiCollectionCounts
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiDownloadDeleteReport
import com.bayaan.core.ffi.FfiDownloadQueueItem
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiDownloadsListRow
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiFlatBookmark
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiMultiVerseNote
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.DownloadStatus
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.RecitationStyle as FfiRecitationStyle
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.BayaanDownloadsBridge
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.findDownloadedSurahFile
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.ui.settings.DownloadsController
import com.bayaan.nativeapp.ui.uploads.UserUpload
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
import kotlinx.coroutines.ensureActive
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

/** Exact 7 Collection Hub categories matching `origin/develop/app/(tabs)/(c.collection)/index.tsx`. */
enum class CollectionCategoryId(val tintHex: Long, val deepLinkSegment: String) {
    PLAYLISTS(0xFF6366F1L, "playlists"),
    RECITERS(0xFF3B82F6L, "favorite-reciters"),
    DOWNLOADS(0xFF10AC84L, "downloads"),
    LOVED(0xFFFF6B6BL, "loved"),
    BOOKMARKS(0xFFF59E0BL, "bookmarks"),
    NOTES(0xFF3B82F6L, "notes"),
    UPLOADS(0xFF8B5CF6L, "uploads");

    val tintColor: Color get() = Color(tintHex)
}

/** Internal navigation stack destinations inside the Collection tab. */
sealed interface CollectionDestination {
    data object Hub : CollectionDestination
    data object Playlists : CollectionDestination
    data class PlaylistDetail(val playlistId: String) : CollectionDestination
    data object FavoriteReciters : CollectionDestination
    data object Downloads : CollectionDestination
    data class ReciterDownloads(val reciterId: String) : CollectionDestination
    data object Loved : CollectionDestination
    data object Bookmarks : CollectionDestination
    data object Highlights : CollectionDestination
    data object Notes : CollectionDestination

    companion object {
        /** Maps deep-link sections (`bayaan://collection/{section}`) into typed destinations. */
        fun fromDeepLinkSection(section: String?): CollectionDestination = when (section?.trim()?.lowercase()) {
            "playlists" -> Playlists
            "favorite-reciters", "reciters" -> FavoriteReciters
            "downloads" -> Downloads
            "loved" -> Loved
            "bookmarks" -> Bookmarks
            "highlights" -> Highlights
            "notes" -> Notes
            else -> Hub
        }
    }
}

/** Exact 12 canonical playlist colors (`CreatePlaylistSheet.tsx:30-43`). */
val CANONICAL_PLAYLIST_COLORS: List<String> = listOf(
    "#6366F1", // Indigo
    "#8B5CF6", // Purple
    "#EC4899", // Pink
    "#EF4444", // Red
    "#F97316", // Orange
    "#EAB308", // Yellow
    "#22C55E", // Green
    "#06B6D4", // Cyan
    "#3B82F6", // Blue
    "#84CC16", // Lime
    "#F59E0B", // Amber
    "#10B981", // Emerald
)

/** Resolved flat bookmark UI projection (strictly ZERO bookmark folders). */
@Immutable
data class ResolvedBookmark(
    val id: String,
    val verseKey: String,
    override val surahNumber: Int,
    override val ayahNumber: Int,
    val pageNumber: Int?,
    val label: String?,
    val rewayahId: FfiRewayahId,
    val rewayahShortLabel: String,
    val surahName: String,
    val arabicPreview: String,
    val createdAtMs: Long,
    override val displaySurah: Int = 0,
    override val displayAyah: Int = 0,
    override val displayEndSurah: Int = 0,
    override val displayEndAyah: Int = 0,
    override val isHafsReference: Boolean = false,
) : SavedVerse {
    override val savedKeys: List<String> get() = listOf(verseKey)
    val domainVerseKey: VerseKey get() = VerseKey(surahNumber, ayahNumber)
}

/** Resolved 5-color highlight UI projection backed by Rust `listAnnotatedHighlights()`. */
@Immutable
data class ResolvedHighlight(
    val id: String,
    val verseKey: String,
    override val surahNumber: Int,
    override val ayahNumber: Int,
    val color: FfiHighlightColor,
    val colorArgb: Long,
    val swatchHex: String,
    val pageNumber: Int?,
    val rewayahId: FfiRewayahId,
    val rewayahShortLabel: String,
    val surahName: String,
    val arabicPreview: String,
    val updatedAtMs: Long,
    override val displaySurah: Int = 0,
    override val displayAyah: Int = 0,
    override val displayEndSurah: Int = 0,
    override val displayEndAyah: Int = 0,
    override val isHafsReference: Boolean = false,
) : SavedVerse {
    override val savedKeys: List<String> get() = listOf(verseKey)
    val domainVerseKey: VerseKey get() = VerseKey(surahNumber, ayahNumber)
}

/** Resolved single- or multi-verse reflection note UI projection backed by Rust `listMultiVerseNotes()`. */
@Immutable
data class ResolvedNote(
    val id: String,
    val verseKey: String,
    override val surahNumber: Int,
    override val ayahNumber: Int,
    val content: String,
    val verseKeys: List<String>,
    val tags: List<String>,
    val rewayahId: FfiRewayahId,
    val rewayahShortLabel: String,
    val surahName: String,
    val arabicPreview: String,
    val createdAtMs: Long,
    val updatedAtMs: Long,
    override val displaySurah: Int = 0,
    override val displayAyah: Int = 0,
    override val displayEndSurah: Int = 0,
    override val displayEndAyah: Int = 0,
    override val isHafsReference: Boolean = false,
) : SavedVerse {
    override val savedKeys: List<String> get() = verseKeys
    val isMultiVerse: Boolean get() = verseKeys.size > 1
    val domainVerseKey: VerseKey get() = VerseKey(surahNumber, ayahNumber)
}

/** Resolved favorite reciter UI projection backed by Rust `listFavoriteReciters()`. */
@Immutable
data class ResolvedFavoriteReciter(
    val reciterId: String,
    val displayName: String,
    val imageUrl: String?,
    val primaryRewayahLabel: String,
    val rewayatCount: Int,
    val createdAtMs: Long,
    val reciterLookupName: String? = null,
)

/** Resolved loved track UI projection (catalog recitation OR isolated user upload). */
@Immutable
data class ResolvedLovedTrack(
    val id: String,
    val surahNumber: Int,
    val surahName: String,
    val reciterId: String?,
    val reciterDisplayName: String,
    val reciterImageUrl: String?,
    val rewayatId: String?,
    val rewayahDisplayName: String?,
    val userRecitationId: String?,
    val localUploadPath: String?,
    val uploadTitle: String?,
    val isDownloaded: Boolean,
    val createdAtMs: Long,
    val reciterLookupName: String? = null,
    /** Surah the upload is tagged with now; [surahNumber] is what it was loved under. */
    val uploadSurahNumber: Int? = null,
    /** The upload is filed as a recitation of [uploadSurahNumber]: its row is numbered like a surah. */
    val uploadIsSurah: Boolean = false,
    /** Translation key of the recitation style; null for uploads and unknown styles. */
    val styleKey: String? = null,
    /** Rewayah the row was saved with; [rewayatId] stands in the default for a row without one. */
    val storedRewayatId: String? = rewayatId,
    /** Reciter the upload is tagged with now, catalogue or custom; [reciterId] is what it was loved under. */
    val uploadReciterId: String? = null,
) {
    val isUpload: Boolean get() = !userRecitationId.isNullOrBlank()

    /** A catalogue recitation whose reciter is still in the catalogue. */
    val isCatalogRecitation: Boolean
        get() = !isUpload && reciterLookupName != null && !reciterId.isNullOrBlank()
    val uniqueKey: String
        get() = "${reciterId.orEmpty()}:$surahNumber:${rewayatId.orEmpty()}:${userRecitationId.orEmpty()}"
}

/** Resolved playlist summary backed by Rust `listPlaylists()`. */
@Immutable
data class ResolvedPlaylist(
    val id: String,
    val name: String,
    val description: String?,
    val colorHex: String,
    val itemCount: Int,
    val createdAtMs: Long,
    val updatedAtMs: Long,
)

/** Resolved playlist track item (catalog recitation OR user upload) ordered by Rust `orderIndex`. */
@Immutable
data class ResolvedPlaylistTrack(
    val id: String,
    val playlistId: String,
    val surahNumber: Int,
    val surahName: String,
    val reciterId: String,
    val reciterDisplayName: String,
    val reciterImageUrl: String?,
    val rewayatId: String?,
    val rewayahDisplayName: String?,
    val userRecitationId: String?,
    val localUploadPath: String?,
    val uploadTitle: String?,
    val orderIndex: Int,
    val isDownloaded: Boolean,
    val reciterLookupName: String? = null,
    /** Surah the upload is tagged with now; [surahNumber] is what it was added under. */
    val uploadSurahNumber: Int? = null,
    /** The upload is filed as a recitation of [uploadSurahNumber]: its row is numbered like a surah. */
    val uploadIsSurah: Boolean = false,
    /** Translation key of the recitation style; null for uploads and unknown styles. */
    val styleKey: String? = null,
    /** Reciter the upload is tagged with now, catalogue or custom; [reciterId] is what it was added under. */
    val uploadReciterId: String? = null,
) {
    val isUpload: Boolean get() = !userRecitationId.isNullOrBlank()

    /** A catalogue recitation whose reciter left the catalogue. It stays listed so it can be removed. */
    val isMissingReciter: Boolean get() = !isUpload && reciterLookupName == null

    val isCatalogRecitation: Boolean get() = !isUpload && !isMissingReciter && reciterId.isNotBlank()
}

/** Resolved completed downloaded surah row backed by Rust `UserDb.downloaded_surahs`. */
@Immutable
data class ResolvedDownloadedSurah(
    val reciterId: String,
    val reciterDisplayName: String,
    val reciterImageUrl: String?,
    val rewayatId: String,
    val rewayahDisplayName: String?,
    val styleKey: String?,
    val surahNumber: Int,
    val surahName: String,
    val localPath: String,
    val fileSizeBytes: Long,
    val formattedSize: String,
    val downloadedAtMs: Long,
    val reciterLookupName: String? = null,
) {
    val uniqueKey: String get() = "$reciterId:$surahNumber:$rewayatId"
}

/** Root Downloads row projection mirrored 1:1 from Rust `groupDownloadsForView()`. */
sealed interface ResolvedDownloadsRow {
    data class SingleTrack(val track: ResolvedDownloadedSurah) : ResolvedDownloadsRow
    data class ReciterGroup(
        val reciterId: String,
        val reciterDisplayName: String,
        val reciterImageUrl: String?,
        val downloadCount: Int,
        val totalSizeBytes: Long,
        val formattedTotalSize: String,
        val downloads: List<ResolvedDownloadedSurah>,
        val reciterLookupName: String? = null,
    ) : ResolvedDownloadsRow
}

/** Active/queued/paused/failed Surah audio transfer tracked by Rust `DownloadCoordinator`. */
@Immutable
data class ActiveSurahDownloadTask(
    val taskId: String,
    val title: String,
    val subtitle: String,
    val reciterId: String?,
    val surahNumber: Int?,
    val state: DownloadState,
    val bytesDone: Long,
    val bytesTotal: Long?,
    val errorMessage: String?,
    val rewayatId: String? = null,
) {
    val progress: Float
        get() = when {
            state == DownloadState.COMPLETED -> 1f
            bytesTotal != null && bytesTotal > 0L -> (bytesDone.toFloat() / bytesTotal.toFloat()).coerceIn(0f, 1f)
            else -> 0f
        }

    val percent: Int get() = (progress * 100f).toInt().coerceIn(0, 100)
}

/** Canonical 5-color highlight palette item hydrated strictly from Rust `verseHighlightPalette()`. */
@Immutable
data class HighlightColorChoice(
    val color: FfiHighlightColor,
    val id: String,
    val rgbHex: String,
    val tintArgb: Long,
)

/** Complete immutable Collection UI state hydrated strictly from Rust `BayaanEngine`. */
@Immutable
data class CollectionUiState(
    val isLoading: Boolean = true,
    val counts: FfiCollectionCounts = FfiCollectionCounts(0u, 0u, 0u, 0u, 0u, 0u, 0u),
    val bookmarks: List<ResolvedBookmark> = emptyList(),
    val highlights: List<ResolvedHighlight> = emptyList(),
    val highlightPalette: List<HighlightColorChoice> = emptyList(),
    val notes: List<ResolvedNote> = emptyList(),
    val favoriteReciters: List<ResolvedFavoriteReciter> = emptyList(),
    val favoriteReciterIds: Set<String> = emptySet(),
    val lovedTracks: List<ResolvedLovedTrack> = emptyList(),
    val playlists: List<ResolvedPlaylist> = emptyList(),
    val downloadedSurahs: List<ResolvedDownloadedSurah> = emptyList(),
    val groupedDownloads: List<ResolvedDownloadsRow> = emptyList(),
    val activeDownloads: List<ActiveSurahDownloadTask> = emptyList(),
    val catalogReciters: List<FfiCatalogReciter> = emptyList(),
    val surahs: List<FfiSurahMeta> = emptyList(),
    val activeRewayah: FfiRewayahId = FfiRewayahId.HAFS,
    val activeRewayahShortLabel: String = "",
)

/** What a bulk download queued: the task ids, how many surahs those cover, and how many it could not queue. */
data class BulkDownloadResult(val taskIds: List<String>, val surahs: Int, val unqueued: Int)

/** What opening a saved verse did to the rewayah of the Mushaf. */
enum class SavedRewayahResult { UNCHANGED, CHANGED, FAILED }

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
) : Closeable {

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

    @Volatile
    private var arabicLocale: Boolean = false

    @Volatile
    private var cachedSurahsById: Map<Int, FfiSurahMeta> = emptyMap()

    @Volatile
    private var cachedRewayahMeta: Map<FfiRewayahId, FfiRewayahMeta> = emptyMap()

    init {
        if (engineEvents != null) {
            controllerScope.launch(start = CoroutineStart.UNDISPATCHED) {
                engineEvents.collect { event ->
                    when (event) {
                        is FfiEngineEvent.AssetsHydrated -> refreshAllOrStopLoading()
                        is FfiEngineEvent.DownloadProgress -> refreshDownloadsOnly()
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
        if (arabicLocale != isArabic) {
            arabicLocale = isArabic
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
        val isArabic = arabicLocale || runCatching {
            engine.currentLanguage() == FfiLanguageCode.AR
        }.getOrDefault(false)
        val langCode = if (isArabic) FfiLanguageCode.AR else FfiLanguageCode.EN

        val surahs = runCatching { engine.surahs() }.getOrDefault(emptyList())
        val surahsMap = surahs.associateBy { it.id.toInt() }
        cachedSurahsById = surahsMap

        val rewayahMetaMap = FfiRewayahId.entries.associateWith { rid ->
            runCatching { engine.rewayahMeta(rid) }.getOrNull()
        }.filterValues { it != null }.mapValues { it.value!! }
        cachedRewayahMeta = rewayahMetaMap
        val canonicalRewayat = loadCanonicalRewayat(engine)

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
        val downloadedSet = downloadedKeys(downloadedRaw)

        val savedVerses = SavedVerseReader(
            engine = engine,
            hafsVerseText = { rewayah, surah, ayah -> fetchVerseText(engine, rewayah, surah, ayah) },
            sanitize = ::sanitizeVersePreviewText,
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
                rewayahShortLabel = rewayahShortLabel(rewayahMetaMap, bm.rewayahId, isArabic),
                surahName = surahDisplayName(surahsMap[surahId], surahId, isArabic),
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
                rewayahShortLabel = rewayahShortLabel(rewayahMetaMap, hl.rewayahId, isArabic),
                surahName = surahDisplayName(surahsMap[surahId], surahId, isArabic),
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
                    rewayahShortLabel = rewayahShortLabel(rewayahMetaMap, note.rewayahId, isArabic),
                    surahName = surahDisplayName(surahsMap[surahId], surahId, isArabic),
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
            val displayName = resolveReciterName(engine, fav.reciterId, reciter, customRecitersMap, isArabic)
            val firstStream = reciter?.rewayat?.firstOrNull()
            ResolvedFavoriteReciter(
                reciterId = fav.reciterId,
                displayName = displayName,
                imageUrl = reciter?.imageUrl,
                primaryRewayahLabel = resolveLocalizedRewayahName(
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
            val rewayatId = fav.rewayatId ?: if (upload == null) defaultRewayatIdForSurah(reciter, surahId) else null
            val rewayahStream = rewayatId?.let { rid -> reciter?.rewayat?.firstOrNull { it.id == rid } }
            val downloaded = if (!fav.userRecitationId.isNullOrBlank()) {
                upload != null
            } else {
                reciterId != null &&
                    isDownloadedForPlayback(downloadedSet, reciterId, reciter, surahId, rewayatId)
            }
            val uploadBy = upload?.let { uploadReciter(engine, it, customRecitersMap, isArabic) }
            ResolvedLovedTrack(
                id = fav.id,
                surahNumber = surahId,
                surahName = rowSurahName(engine, surahsMap, shownSurah, isArabic),
                reciterId = reciterId,
                reciterDisplayName = uploadBy?.name ?: storedReciterName(
                    engine, reciterId, reciter, customRecitersMap, isArabic,
                ),
                reciterImageUrl = if (uploadBy != null) uploadBy.imageUrl else reciter?.imageUrl,
                rewayatId = rewayatId,
                rewayahDisplayName = resolveLocalizedRewayahName(
                    engine = engine,
                    rewayatId = if (upload == null) rewayatId else null,
                    fallbackDisplayName = if (upload == null) rewayahStream?.displayName else upload.rewayah,
                    canonicalRewayat = canonicalRewayat,
                    isArabic = isArabic,
                ),
                userRecitationId = fav.userRecitationId,
                localUploadPath = upload?.localPath?.let { resolveUploadPath(it) },
                uploadTitle = uploadDisplayTitle(upload, surahsMap, isArabic),
                isDownloaded = downloaded,
                createdAtMs = fav.createdAtMs,
                reciterLookupName = if (uploadBy != null) uploadBy.lookupName else reciter?.name,
                uploadReciterId = uploadBy?.reciterId,
                uploadSurahNumber = uploadSurah,
                uploadIsSurah = isSurahUpload(upload),
                styleKey = if (upload == null) styleKeyFor(rewayahStream) else null,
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
            resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customRecitersMap, isArabic, langCode)
        }
        val groupedRows = runCatching { engine.groupDownloadsForView() }.getOrDefault(emptyList()).map { row ->
            when (row) {
                is FfiDownloadsListRow.SingleTrack -> ResolvedDownloadsRow.SingleTrack(
                    track = resolveDownloadedSurah(
                        engine, row.download, surahsMap, recitersMap, customRecitersMap, isArabic, langCode,
                    ),
                )
                is FfiDownloadsListRow.ReciterGroup -> {
                    val g = row.group
                    val reciter = recitersMap[g.reciterId] ?: runCatching { engine.getReciter(g.reciterId) }.getOrNull()
                    ResolvedDownloadsRow.ReciterGroup(
                        reciterId = g.reciterId,
                        reciterDisplayName = resolveReciterName(engine, g.reciterId, reciter, customRecitersMap, isArabic),
                        reciterImageUrl = reciter?.imageUrl,
                        downloadCount = g.downloadCount.toInt(),
                        totalSizeBytes = g.totalSizeBytes.toLong(),
                        formattedTotalSize = formatSize(engine, g.totalSizeBytes, langCode),
                        downloads = g.downloads.map { dl ->
                            resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customRecitersMap, isArabic, langCode)
                        },
                        reciterLookupName = reciter?.name,
                    )
                }
            }
        }

        val activeDownloads = loadActiveSurahDownloads(engine, surahsMap, recitersMap, customRecitersMap, isArabic)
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
            activeRewayahShortLabel = rewayahShortLabel(rewayahMetaMap, activeRewayah, isArabic),
        )
        // Download progress may have moved on since the lists were read.
        return _uiState.updateAndGet { next.copy(activeDownloads = liveActiveDownloads() ?: next.activeDownloads) }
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
            val hits = runCatching { engineProvider().rankReciters(trimmed, null, null) }
                .getOrDefault(emptyList())
            val byId = candidates.associateBy { it.id }
            hits.mapNotNull { byId[it.reciterId] }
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
        val isArabic = arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
        val surahsMap = cachedSurahsById.ifEmpty {
            runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
        }
        val uploadsMap = runCatching { engine.listUserUploads().associateBy { it.id } }.getOrDefault(emptyMap())
        val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())
        val downloadedSet = downloadedKeys(
            runCatching { engine.listDownloadedSurahs() }.getOrDefault(emptyList()),
        )
        val canonicalRewayat = loadCanonicalRewayat(engine)

        runCatching { engine.listPlaylistTracks(playlistId) }
            .getOrDefault(emptyList())
            .map { item ->
                val surahId = item.surahNumber.toInt()
                val upload = item.userRecitationId?.let { uploadsMap[it] }
                val uploadSurah = upload?.surahNumber?.toInt()
                val shownSurah = uploadSurah ?: surahId
                val reciter = runCatching { engine.getReciter(item.reciterId) }.getOrNull()
                val rewayatId = item.rewayatId ?: if (upload == null) defaultRewayatIdForSurah(reciter, surahId) else null
                val stream = rewayatId?.let { rid -> reciter?.rewayat?.firstOrNull { it.id == rid } }
                val downloaded = if (!item.userRecitationId.isNullOrBlank()) {
                    upload != null
                } else {
                    isDownloadedForPlayback(downloadedSet, item.reciterId, reciter, surahId, rewayatId)
                }
                val uploadBy = upload?.let { uploadReciter(engine, it, customReciters, isArabic) }
                ResolvedPlaylistTrack(
                    id = item.id,
                    playlistId = item.playlistId,
                    surahNumber = surahId,
                    surahName = rowSurahName(engine, surahsMap, shownSurah, isArabic),
                    reciterId = item.reciterId,
                    reciterDisplayName = uploadBy?.name ?: storedReciterName(
                        engine, item.reciterId, reciter, customReciters, isArabic,
                    ),
                    reciterImageUrl = if (uploadBy != null) uploadBy.imageUrl else reciter?.imageUrl,
                    rewayatId = rewayatId,
                    rewayahDisplayName = resolveLocalizedRewayahName(
                        engine = engine,
                        rewayatId = if (upload == null) rewayatId else null,
                        fallbackDisplayName = if (upload == null) stream?.displayName else upload.rewayah,
                        canonicalRewayat = canonicalRewayat,
                        isArabic = isArabic,
                    ),
                    userRecitationId = item.userRecitationId,
                    localUploadPath = upload?.localPath?.let { resolveUploadPath(it) },
                    uploadTitle = uploadDisplayTitle(upload, surahsMap, isArabic),
                    orderIndex = item.orderIndex.toInt(),
                    isDownloaded = downloaded,
                    reciterLookupName = if (uploadBy != null) uploadBy.lookupName else reciter?.name,
                    uploadReciterId = uploadBy?.reciterId,
                    uploadSurahNumber = uploadSurah,
                    uploadIsSurah = isSurahUpload(upload),
                    styleKey = if (upload == null) styleKeyFor(stream) else null,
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
        refreshAll()
        inserted
    }

    suspend fun removePlaylistTrack(itemId: String): Boolean = withContext(ioDispatcher) {
        val removed = engineProvider().removePlaylistItem(itemId)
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
            val isArabic = arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
            val langCode = if (isArabic) FfiLanguageCode.AR else FfiLanguageCode.EN
            val surahsMap = cachedSurahsById.ifEmpty {
                runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
            }
            val reciter = runCatching { engine.getReciter(reciterId) }.getOrNull()
            val recitersMap = if (reciter != null) mapOf(reciter.id to reciter) else emptyMap()
            val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())
            runCatching { engine.downloadsForReciterSorted(reciterId) }
                .getOrDefault(emptyList())
                .map { dl ->
                    resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customReciters, isArabic, langCode)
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
        val statuses = queueSurah(reciterId, rewayatId, surahNumber, title, subtitle)
        if (statuses.isNotEmpty()) refreshDownloadsOnly()
        statuses
    }

    /** Queues without reloading the download lists. Empty when the surah could not be planned. */
    private fun queueSurah(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        title: String?,
        subtitle: String?,
    ): List<DownloadStatus> = try {
        val executor = downloadExecutor
        if (executor != null) {
            executor.enqueueSurah(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surah = surahNumber,
                title = title,
                subtitle = subtitle,
            )
        } else {
            val engine = engineProvider()
            val plan = engine.downloadPlanSurah(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surah = surahNumber.toUShort(),
                docsDir = documentsDir.absolutePath,
            )
            engine.downloadEnqueuePlan(plan)
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        Log.w("CollectionController", "Queueing a surah download failed", error)
        emptyList()
    }

    /** Queues every item and reloads the download lists once at the end. */
    suspend fun enqueueBulkSurahDownloads(
        items: List<Triple<String, String?, Int>>,
    ): BulkDownloadResult = withContext(ioDispatcher) {
        val engine = engineProvider()
        val isArabic = resolveIsArabic(engine)
        val surahsMap = cachedSurahsById.ifEmpty {
            runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
        }
        val taskIds = LinkedHashSet<String>()
        var queued = 0
        var unqueued = 0
        for ((reciterId, rewayatId, surahNumber) in items) {
            ensureActive()
            val surahTitle = surahDisplayName(surahsMap[surahNumber], surahNumber, isArabic)
            val reciterName = runCatching { engine.reciterDisplayName(reciterId, isArabic) }.getOrNull() ?: reciterId
            val statuses = queueSurah(reciterId, rewayatId, surahNumber, surahTitle, reciterName)
            if (statuses.isEmpty()) {
                unqueued++
            } else {
                queued++
                statuses.forEach { taskIds += it.taskId }
            }
        }
        if (queued > 0) refreshDownloadsOnly()
        BulkDownloadResult(taskIds.toList(), surahs = queued, unqueued = unqueued)
    }

    suspend fun pauseDownload(taskId: String) = withContext(ioDispatcher) {
        when {
            downloadsController != null -> downloadsController.pause(taskId)
            downloadExecutor != null -> downloadExecutor.pause(taskId)
            else -> runCatching { engineProvider().downloadPause(taskId) }
        }
        refreshDownloadsOnly()
    }

    suspend fun resumeDownload(taskId: String) = withContext(ioDispatcher) {
        when {
            downloadsController != null -> downloadsController.resume(taskId)
            downloadExecutor != null -> downloadExecutor.resume(taskId)
            else -> runCatching { engineProvider().downloadResume(taskId) }
        }
        refreshDownloadsOnly()
    }

    suspend fun cancelDownload(taskId: String) = withContext(ioDispatcher) {
        when {
            downloadsController != null -> downloadsController.cancel(taskId)
            downloadExecutor != null -> downloadExecutor.cancel(taskId)
            else -> runCatching { engineProvider().downloadCancel(taskId) }
        }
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
        rewayahShortLabel(cachedRewayahMeta, rewayahId, arabicLocale)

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

    suspend fun buildDownloadsPlayAllTracks(): List<AudioTrack> = withContext(ioDispatcher) {
        val engine = engineProvider()
        val items = runCatching { engine.buildDownloadsPlayAllQueue(documentsDir.absolutePath) }
            .getOrDefault(emptyList())
        mapDownloadQueueItemsToAudioTracks(engine, items)
    }

    suspend fun buildDownloadsShuffleTracks(reciterId: String? = null): List<AudioTrack> =
        withContext(ioDispatcher) {
            val engine = engineProvider()
            val items = runCatching {
                engine.buildDownloadsShuffleQueue(
                    reciterId = reciterId,
                    documentsDir = documentsDir.absolutePath,
                    seed = clockMs().toULong(),
                )
            }.getOrDefault(emptyList())
            mapDownloadQueueItemsToAudioTracks(engine, items)
        }

    suspend fun buildReciterDownloadsPlayAllTracks(reciterId: String): List<AudioTrack> =
        withContext(ioDispatcher) {
            val engine = engineProvider()
            val items = runCatching {
                engine.buildReciterDownloadsPlayAllQueue(reciterId, documentsDir.absolutePath)
            }.getOrDefault(emptyList())
            mapDownloadQueueItemsToAudioTracks(engine, items)
        }

    suspend fun buildReciterDownloadsTracksFrom(
        reciterId: String,
        surahNumber: Int,
        rewayatId: String,
    ): List<AudioTrack> = withContext(ioDispatcher) {
        val engine = engineProvider()
        val items = runCatching {
            engine.buildReciterDownloadsQueueFromTrack(
                reciterId = reciterId,
                surahNumber = surahNumber.toUShort(),
                rewayatId = rewayatId,
                documentsDir = documentsDir.absolutePath,
            )
        }.getOrDefault(emptyList())
        mapDownloadQueueItemsToAudioTracks(engine, items)
    }

    suspend fun buildAudioTrackForLoved(track: ResolvedLovedTrack): AudioTrack? = withContext(ioDispatcher) {
        val engine = engineProvider()
        val uploadId = track.userRecitationId
        if (!uploadId.isNullOrBlank()) {
            // A deleted upload has nothing to play: the catalogue recording is not what was saved.
            val path = track.localUploadPath?.takeIf { it.isNotBlank() } ?: return@withContext null
            return@withContext AudioTrack(
                id = UserUpload.trackIdFor(uploadId),
                source = AudioSourceKind.MAIN,
                title = track.uploadTitle ?: track.surahName,
                subtitle = track.rewayahDisplayName.orEmpty(),
                artist = track.reciterDisplayName,
                url = File(path).toURI().toString(),
                localPath = path,
                artworkUrl = track.reciterImageUrl,
                surah = track.uploadSurahNumber,
                reciterId = track.uploadReciterId,
                rewayahId = track.rewayatId,
            )
        }
        val rid = track.reciterId ?: return@withContext null
        buildCatalogAudioTrack(
            engine = engine,
            surahNumber = track.surahNumber,
            surahName = track.surahName,
            reciterId = rid,
            reciterName = track.reciterDisplayName,
            reciterImageUrl = track.reciterImageUrl,
            rewayatId = track.rewayatId,
            rewayahLabel = track.rewayahDisplayName,
        )
    }

    suspend fun buildAudioTrackForPlaylistItem(track: ResolvedPlaylistTrack): AudioTrack? =
        withContext(ioDispatcher) {
            val engine = engineProvider()
            val uploadId = track.userRecitationId
            if (!uploadId.isNullOrBlank()) {
                val path = track.localUploadPath?.takeIf { it.isNotBlank() } ?: return@withContext null
                return@withContext AudioTrack(
                    id = UserUpload.trackIdFor(uploadId),
                    source = AudioSourceKind.MAIN,
                    title = track.uploadTitle ?: track.surahName,
                    subtitle = track.rewayahDisplayName.orEmpty(),
                    artist = track.reciterDisplayName,
                    url = File(path).toURI().toString(),
                    localPath = path,
                    artworkUrl = track.reciterImageUrl,
                    surah = track.uploadSurahNumber,
                    reciterId = track.uploadReciterId,
                    rewayahId = track.rewayatId,
                )
            }
            buildCatalogAudioTrack(
                engine = engine,
                surahNumber = track.surahNumber,
                surahName = track.surahName,
                reciterId = track.reciterId,
                reciterName = track.reciterDisplayName,
                reciterImageUrl = track.reciterImageUrl,
                rewayatId = track.rewayatId,
                rewayahLabel = track.rewayahDisplayName,
            )
        }

    // ── Internal Helpers ──────────────────────────────────────────────────────

    internal suspend fun refreshDownloadsOnly() = withContext(ioDispatcher) {
        reloads.withLock { reloadDownloads() }
    }

    private fun reloadDownloads() {
        val engine = engineProvider()
        val isArabic = arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
        val langCode = if (isArabic) FfiLanguageCode.AR else FfiLanguageCode.EN
        val current = _uiState.value
        val surahsMap = cachedSurahsById.ifEmpty {
            runCatching { engine.surahs().associateBy { it.id.toInt() } }.getOrDefault(emptyMap())
        }
        val recitersMap = current.catalogReciters.associateBy { it.id }
        val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())

        val downloadedRaw = runCatching { engine.listDownloadedSurahs() }.getOrDefault(emptyList())
        val resolvedDownloads = downloadedRaw.map { dl ->
            resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customReciters, isArabic, langCode)
        }
        val groupedRows = runCatching { engine.groupDownloadsForView() }.getOrDefault(emptyList()).map { row ->
            when (row) {
                is FfiDownloadsListRow.SingleTrack -> ResolvedDownloadsRow.SingleTrack(
                    track = resolveDownloadedSurah(
                        engine, row.download, surahsMap, recitersMap, customReciters, isArabic, langCode,
                    ),
                )
                is FfiDownloadsListRow.ReciterGroup -> {
                    val g = row.group
                    val reciter = recitersMap[g.reciterId] ?: runCatching { engine.getReciter(g.reciterId) }.getOrNull()
                    ResolvedDownloadsRow.ReciterGroup(
                        reciterId = g.reciterId,
                        reciterDisplayName = resolveReciterName(engine, g.reciterId, reciter, customReciters, isArabic),
                        reciterImageUrl = reciter?.imageUrl,
                        downloadCount = g.downloadCount.toInt(),
                        totalSizeBytes = g.totalSizeBytes.toLong(),
                        formattedTotalSize = formatSize(engine, g.totalSizeBytes, langCode),
                        downloads = g.downloads.map { dl ->
                            resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customReciters, isArabic, langCode)
                        },
                        reciterLookupName = reciter?.name,
                    )
                }
            }
        }
        val activeDownloads = loadActiveSurahDownloads(engine, surahsMap, recitersMap, customReciters, isArabic)
        val counts = runCatching { engine.collectionCounts() }.getOrNull()
        // Only the download fields: the executor publishes progress without waiting for a reload.
        _uiState.update {
            it.copy(
                counts = counts ?: it.counts,
                downloadedSurahs = resolvedDownloads,
                groupedDownloads = groupedRows,
                activeDownloads = liveActiveDownloads() ?: activeDownloads,
            )
        }
    }

    private fun updateActiveDownloadsFromExecutor(projections: Map<String, DownloadTaskProjection>) {
        val active = activeSurahTasks(projections)
        _uiState.update { it.copy(activeDownloads = active) }
    }

    /** The executor's surah tasks as they are now; null when it holds none. */
    private fun liveActiveDownloads(): List<ActiveSurahDownloadTask>? =
        downloadExecutor?.tasks?.value?.takeIf { it.isNotEmpty() }?.let(::activeSurahTasks)

    private fun activeSurahTasks(projections: Map<String, DownloadTaskProjection>): List<ActiveSurahDownloadTask> =
        projections.values
            .filter {
                it.kind == DownloadKind.SURAH_AUDIO &&
                    it.state != DownloadState.COMPLETED &&
                    it.state != DownloadState.CANCELLED
            }
            .sortedByDescending { it.updatedAtMs }
            .map { p ->
                val parsed = parseSurahTaskId(p.taskId)
                ActiveSurahDownloadTask(
                    taskId = p.taskId,
                    title = p.title,
                    subtitle = p.subtitle,
                    reciterId = parsed?.first,
                    surahNumber = parsed?.second,
                    state = p.state,
                    bytesDone = p.bytesDone,
                    bytesTotal = p.bytesTotal,
                    errorMessage = p.errorMessage,
                    rewayatId = parseSurahTaskRewayat(p.taskId),
                )
            }

    private fun loadActiveSurahDownloads(
        engine: BayaanEngine,
        surahsMap: Map<Int, FfiSurahMeta>,
        recitersMap: Map<String, FfiCatalogReciter>,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): List<ActiveSurahDownloadTask> {
        liveActiveDownloads()?.let { return it }
        return runCatching { engine.downloadListTasks() }
            .getOrDefault(emptyList())
            .filter {
                it.kind == DownloadKind.SURAH_AUDIO &&
                    it.state != DownloadState.COMPLETED &&
                    it.state != DownloadState.CANCELLED
            }
            .map { st ->
                val parsed = parseSurahTaskId(st.taskId)
                val reciterId = parsed?.first
                val surahNum = parsed?.second
                val reciter = reciterId?.let { recitersMap[it] ?: runCatching { engine.getReciter(it) }.getOrNull() }
                val title = if (surahNum != null) {
                    surahDisplayName(surahsMap[surahNum], surahNum, isArabic)
                } else {
                    st.taskId
                }
                val subtitle = if (reciterId != null) {
                    resolveReciterName(engine, reciterId, reciter, customReciters, isArabic)
                } else {
                    ""
                }
                ActiveSurahDownloadTask(
                    taskId = st.taskId,
                    title = title,
                    subtitle = subtitle,
                    reciterId = reciterId,
                    surahNumber = surahNum,
                    state = st.state,
                    bytesDone = st.bytesDone.toLong(),
                    bytesTotal = st.bytesTotal?.toLong(),
                    errorMessage = st.errorMessage,
                    rewayatId = parseSurahTaskRewayat(st.taskId),
                )
            }
    }

    private fun buildCatalogAudioTrack(
        engine: BayaanEngine,
        surahNumber: Int,
        surahName: String,
        reciterId: String,
        reciterName: String,
        reciterImageUrl: String?,
        rewayatId: String?,
        rewayahLabel: String?,
    ): AudioTrack? {
        val localFile = findDownloadedSurahFile(engine, documentsDir, reciterId, rewayatId, surahNumber)
        val remoteUrl = runCatching {
            engine.buildSurahAudioUrl(reciterId, rewayatId, surahNumber.toUShort())
        }.getOrNull()
        // The address stays the stream, so a queue still plays after its download is removed.
        val resolvedUrl = remoteUrl ?: localFile?.toURI()?.toString() ?: return null
        return AudioTrack(
            id = "$reciterId:$surahNumber:${rewayatId.orEmpty()}",
            source = AudioSourceKind.MAIN,
            title = surahName,
            subtitle = rewayahLabel.orEmpty(),
            artist = reciterName,
            url = resolvedUrl,
            localPath = localFile?.absolutePath,
            artworkUrl = reciterImageUrl,
            surah = surahNumber,
            reciterId = reciterId,
            rewayahId = rewayatId,
        )
    }

    private fun mapDownloadQueueItemsToAudioTracks(
        engine: BayaanEngine,
        items: List<FfiDownloadQueueItem>,
    ): List<AudioTrack> {
        val isArabic = resolveIsArabic(engine)
        val surahsMap = cachedSurahsById
        val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())
        val canonicalRewayat = loadCanonicalRewayat(engine)
        return items.map { item ->
            val surahNum = item.surahNumber.toInt()
            val reciter = runCatching { engine.getReciter(item.reciterId) }.getOrNull()
            val stream = reciter?.rewayat?.firstOrNull { it.id == item.rewayatId }
            val file = File(item.resolvedLocalPath)
            // A download saved without a rewayah holds the reciter's first one.
            val streamId = item.rewayatId.ifBlank { reciter?.rewayat?.firstOrNull()?.id }
            val remoteUrl = runCatching {
                engine.buildSurahAudioUrl(item.reciterId, streamId, item.surahNumber)
            }.getOrNull()
            AudioTrack(
                id = "${item.reciterId}:$surahNum:${item.rewayatId}",
                source = AudioSourceKind.MAIN,
                title = surahDisplayName(surahsMap[surahNum], surahNum, isArabic),
                subtitle = resolveLocalizedRewayahName(
                    engine = engine,
                    rewayatId = item.rewayatId,
                    fallbackDisplayName = stream?.displayName,
                    canonicalRewayat = canonicalRewayat,
                    isArabic = isArabic,
                ).orEmpty(),
                artist = resolveReciterName(engine, item.reciterId, reciter, customReciters, isArabic),
                url = remoteUrl ?: file.toURI().toString(),
                localPath = item.resolvedLocalPath,
                artworkUrl = reciter?.imageUrl,
                surah = surahNum,
                reciterId = item.reciterId,
                rewayahId = item.rewayatId,
            )
        }
    }

    private fun resolveDownloadedSurah(
        engine: BayaanEngine,
        dl: FfiDownloadedSurah,
        surahsMap: Map<Int, FfiSurahMeta>,
        recitersMap: Map<String, FfiCatalogReciter>,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
        langCode: FfiLanguageCode,
    ): ResolvedDownloadedSurah {
        val surahId = dl.surahNumber.toInt()
        val reciter = recitersMap[dl.reciterId] ?: runCatching { engine.getReciter(dl.reciterId) }.getOrNull()
        val stream = reciter?.rewayat?.firstOrNull { it.id == dl.rewayatId }
        val canonicalRewayat = loadCanonicalRewayat(engine)
        return ResolvedDownloadedSurah(
            reciterId = dl.reciterId,
            reciterDisplayName = resolveReciterName(engine, dl.reciterId, reciter, customReciters, isArabic),
            reciterImageUrl = reciter?.imageUrl,
            rewayatId = dl.rewayatId,
            rewayahDisplayName = resolveLocalizedRewayahName(
                engine = engine,
                rewayatId = dl.rewayatId,
                fallbackDisplayName = stream?.displayName,
                canonicalRewayat = canonicalRewayat,
                isArabic = isArabic,
            ),
            styleKey = styleKeyFor(stream),
            surahNumber = surahId,
            surahName = surahDisplayName(surahsMap[surahId], surahId, isArabic),
            localPath = dl.localPath,
            fileSizeBytes = dl.fileSizeBytes.toLong(),
            formattedSize = formatSize(engine, dl.fileSizeBytes, langCode),
            downloadedAtMs = dl.downloadedAtMs,
            reciterLookupName = reciter?.name,
        )
    }

    private fun styleKeyFor(stream: FfiCatalogRewayahStream?): String? = when (stream?.style) {
        FfiRecitationStyle.MURATTAL -> "common:styles.murattal"
        FfiRecitationStyle.MUJAWWAD -> "common:styles.mojawwad"
        FfiRecitationStyle.MUALLIM -> "common:styles.molim"
        else -> null
    }

    private fun isSurahUpload(upload: FfiUserUpload?): Boolean =
        upload?.uploadType == FfiUserUploadType.SURAH && upload.surahNumber != null

    /** The name the Uploads screen shows: an upload filed as a surah has the surah's name. */
    private fun uploadDisplayTitle(
        upload: FfiUserUpload?,
        surahsMap: Map<Int, FfiSurahMeta>,
        isArabic: Boolean,
    ): String? = upload?.let {
        UserUpload.fromFfi(it).displayTitle(
            it.surahNumber?.toInt()?.let { n -> surahDisplayName(surahsMap[n], n, isArabic) },
        )
    }

    private fun loadHighlightPalette(engine: BayaanEngine): List<HighlightColorChoice> {
        val specs: List<FfiVerseHighlightColorSpec> = runCatching {
            engine.verseHighlightPalette().filter { !it.isBookmarkTint }
        }.getOrDefault(emptyList())
        if (specs.isEmpty()) {
            return FfiHighlightColor.entries.map { color ->
                HighlightColorChoice(
                    color = color,
                    id = color.name.lowercase(),
                    rgbHex = defaultHighlightHex(color),
                    tintArgb = defaultHighlightArgb(color),
                )
            }
        }
        return specs.mapNotNull { spec ->
            val color = parseHighlightColorId(spec.id) ?: return@mapNotNull null
            HighlightColorChoice(
                color = color,
                id = spec.id,
                rgbHex = spec.rgbHex,
                tintArgb = spec.argb.toLong() and 0xFFFF_FFFFL,
            )
        }
    }

    private fun downloadedKeys(records: List<FfiDownloadedSurah>): Set<String> =
        records.map { "${it.reciterId}:${it.surahNumber.toInt()}:${it.rewayatId}" }.toSet()

    /**
     * The badge for the download that playback would use: the record of exactly this rewayah, or one
     * without a rewayah, which holds the reciter's first one (`downloadRewayatForPlayback`).
     */
    private fun isDownloadedForPlayback(
        keys: Set<String>,
        reciterId: String,
        reciter: FfiCatalogReciter?,
        surah: Int,
        rewayatId: String?,
    ): Boolean {
        val requested = rewayatId?.takeIf { it.isNotBlank() }
        val servedByUnkeyed = requested == null || requested == reciter?.rewayat?.firstOrNull()?.id
        // A merged reciter's row can carry the old id while its records carry the new one.
        return listOfNotNull(reciterId, reciter?.id).any { id ->
            (requested != null && "$id:$surah:$requested" in keys) ||
                (servedByUnkeyed && "$id:$surah:" in keys)
        }
    }

    private fun resolveUploadPath(rawPath: String): String {
        val f = File(rawPath)
        return if (f.isAbsolute) rawPath else File(File(documentsDir, "user-recitations"), rawPath).absolutePath
    }

    private fun fetchVerseText(engine: BayaanEngine, rewayah: FfiRewayahId, surah: Int, ayah: Int): String =
        runCatching {
            val raw = engine.getVerseArabicText(rewayah, FfiVerseKey(surah.toUShort(), ayah.toUShort()))
            sanitizeVersePreviewText(raw)
        }.getOrDefault("")

    private fun sanitizeVersePreviewText(raw: String): String =
        raw.replace(INLINE_AYAH_MEDALLION_REGEX, " ")
            .replace(MULTISPACE_REGEX, " ")
            .trim()

    private fun resolveIsArabic(engine: BayaanEngine): Boolean =
        arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)

    @Volatile
    private var cachedCanonicalRewayat: List<FfiCanonicalRewayahEntry> = emptyList()

    private fun loadCanonicalRewayat(engine: BayaanEngine): List<FfiCanonicalRewayahEntry> {
        val existing = cachedCanonicalRewayat
        if (existing.isNotEmpty()) return existing
        val loaded = runCatching { engine.canonicalRewayatRegistry() }.getOrDefault(emptyList())
        if (loaded.isNotEmpty()) cachedCanonicalRewayat = loaded
        return loaded
    }

    private fun resolveLocalizedRewayahName(
        engine: BayaanEngine,
        rewayatId: String?,
        fallbackDisplayName: String?,
        canonicalRewayat: List<FfiCanonicalRewayahEntry>,
        isArabic: Boolean,
    ): String? {
        val cleanFallback = fallbackDisplayName?.trim()?.takeIf { it.isNotEmpty() }
        if (!isArabic) return cleanFallback
        val normalizedId = rewayatId?.trim()?.takeIf { it.isNotEmpty() }
        val normalizedFallback = cleanFallback?.lowercase()
        val matched = canonicalRewayat.firstOrNull { entry ->
            (normalizedId != null && (entry.rewayatId == normalizedId || entry.slug.equals(normalizedId, ignoreCase = true))) ||
                (normalizedFallback != null && (
                    entry.displayName.equals(cleanFallback, ignoreCase = true) ||
                        entry.canonicalApiName.equals(cleanFallback, ignoreCase = true) ||
                        entry.slug.equals(normalizedFallback, ignoreCase = true) ||
                        entry.aliases.any { it.equals(cleanFallback, ignoreCase = true) }
                    ))
        }
        if (matched != null) {
            matched.mushafRewayah?.let { rid ->
                val shortAr = cachedRewayahMeta[rid]?.shortNameArabic?.takeIf { it.isNotBlank() }
                if (shortAr != null && (cleanFallback == null || cleanFallback.length <= 16)) {
                    return shortAr
                }
            }
            if (matched.displayNameAr.isNotBlank()) return matched.displayNameAr
        }
        if (normalizedId != null) {
            val key = "content:rewayat.entries.$normalizedId.displayName"
            val translated = runCatching { engine.translate(key) }.getOrNull()?.takeIf { it != key && it.isNotBlank() }
            if (translated != null) return translated
        }
        if (normalizedFallback != null) {
            val shortKey = "content:rewayah.short.$normalizedFallback"
            val translatedShort = runCatching { engine.translate(shortKey) }
                .getOrNull()
                ?.takeIf { it != shortKey && it.isNotBlank() }
            if (translatedShort != null) return translatedShort
        }
        return cleanFallback
    }

    private fun resolveReciterName(
        engine: BayaanEngine,
        reciterId: String,
        reciter: FfiCatalogReciter?,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): String {
        if (reciterId.isNotBlank()) {
            val rustName = runCatching { engine.reciterDisplayName(reciterId, isArabic) }.getOrNull()
            if (!rustName.isNullOrBlank()) return rustName
        }
        if (reciter != null) {
            return if (isArabic) reciter.nameArabic?.takeIf { it.isNotBlank() } ?: reciter.name else reciter.name
        }
        return customReciters[reciterId]?.name ?: reciterId
    }

    /** Who an upload is by, as its tags name them now: the Uploads screen's rule. */
    private class UploadReciter(val reciterId: String?, val name: String, val imageUrl: String?, val lookupName: String?)

    private fun uploadReciter(
        engine: BayaanEngine,
        upload: FfiUserUpload,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): UploadReciter {
        val custom = upload.customReciterId?.let { customReciters[it] }
        val catalog = upload.reciterId?.takeIf { custom == null && it.isNotBlank() }
            ?.let { runCatching { engine.getReciter(it) }.getOrNull() }
        return UploadReciter(
            reciterId = UserUpload.fromFfi(upload).effectiveReciterKey,
            name = custom?.name
                ?: catalog?.let { resolveReciterName(engine, it.id, it, customReciters, isArabic) }
                ?: unknownReciterName(engine),
            imageUrl = custom?.imageUri ?: catalog?.imageUrl,
            lookupName = catalog?.name,
        )
    }

    /** The reciter a saved row names. Uploads saved without one hold nothing, or the text "upload". */
    private fun storedReciterName(
        engine: BayaanEngine,
        reciterId: String?,
        reciter: FfiCatalogReciter?,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): String {
        val id = reciterId.orEmpty().takeUnless { it == NO_RECITER_PLACEHOLDER }.orEmpty()
        return resolveReciterName(engine, id, reciter, customReciters, isArabic)
            .ifBlank { unknownReciterName(engine) }
    }

    private fun unknownReciterName(engine: BayaanEngine): String =
        translated(engine, "content:uploads.unknownReciter", "Unknown")

    private fun translated(engine: BayaanEngine, key: String, fallback: String): String =
        runCatching { engine.translate(key) }.getOrNull()?.takeIf { it != key && it.isNotBlank() } ?: fallback

    /** Surah 0 is an upload saved without one: it has no surah to be named after. */
    private fun rowSurahName(
        engine: BayaanEngine,
        surahsMap: Map<Int, FfiSurahMeta>,
        surahId: Int,
        isArabic: Boolean,
    ): String = if (surahId in 1..114) {
        surahDisplayName(surahsMap[surahId], surahId, isArabic)
    } else {
        translated(engine, "content:uploads.categories.other", "Recitation")
    }

    private fun surahDisplayName(meta: FfiSurahMeta?, surahId: Int, isArabic: Boolean): String {
        if (meta == null) return surahId.toString()
        return if (isArabic) meta.nameArabic.ifBlank { meta.name } else meta.name
    }

    private fun rewayahShortLabel(
        metaMap: Map<FfiRewayahId, FfiRewayahMeta>,
        rewayahId: FfiRewayahId,
        isArabic: Boolean,
    ): String {
        val meta = metaMap[rewayahId]
        return when {
            meta != null && isArabic -> meta.shortNameArabic
            meta != null -> meta.shortNameEn
            else -> rewayahId.toAppRewayah().shortLabel
        }
    }

    private fun defaultRewayatIdForSurah(reciter: FfiCatalogReciter?, surahId: Int): String? {
        if (reciter == null) return null
        val target = surahId.toUShort()
        return reciter.rewayat.firstOrNull { target in it.surahList }?.id
            ?: reciter.rewayat.firstOrNull()?.id
    }

    private fun formatSize(engine: BayaanEngine, bytes: ULong, lang: FfiLanguageCode): String {
        if (bytes == 0uL) return ""
        val formatted = runCatching { engine.formatStorageBytes(bytes, lang) }.getOrNull() ?: return ""
        val interpolated = runCatching {
            engine.translateWith(
                formatted.unitI18nKey,
                listOf(FfiTranslationParam(key = "value", value = formatted.value)),
            )
        }.getOrNull()?.takeIf { it != formatted.unitI18nKey && !it.contains("{{") }
        return interpolated ?: "${formatted.value} ${formatted.unit.name}"
    }

    companion object {
        /** What the Uploads screen stores as the reciter of a playlist row when the upload has none. */
        private const val NO_RECITER_PLACEHOLDER = "upload"
        private val INLINE_AYAH_MEDALLION_REGEX = Regex("\\s*\\u06DD[\\u0660-\\u0669\\u06F0-\\u06F90-9]*\\s*")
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

        internal fun parseHighlightColorId(raw: String): FfiHighlightColor? = when (raw.trim().lowercase()) {
            "yellow" -> FfiHighlightColor.YELLOW
            "green" -> FfiHighlightColor.GREEN
            "blue" -> FfiHighlightColor.BLUE
            "orange" -> FfiHighlightColor.ORANGE
            "purple" -> FfiHighlightColor.PURPLE
            else -> null
        }

        internal fun defaultHighlightHex(color: FfiHighlightColor): String = when (color) {
            FfiHighlightColor.YELLOW -> "#FFF3B0"
            FfiHighlightColor.GREEN -> "#B8F0C0"
            FfiHighlightColor.BLUE -> "#B0D4FF"
            FfiHighlightColor.ORANGE -> "#FFD4B0"
            FfiHighlightColor.PURPLE -> "#D4B0FF"
        }

        internal fun defaultHighlightArgb(color: FfiHighlightColor): Long = when (color) {
            FfiHighlightColor.YELLOW -> 0x4DFFF3B0L
            FfiHighlightColor.GREEN -> 0x4DB8F0C0L
            FfiHighlightColor.BLUE -> 0x4DB0D4FFL
            FfiHighlightColor.ORANGE -> 0x4DFFD4B0L
            FfiHighlightColor.PURPLE -> 0x4DD4B0FFL
        }
    }
}

internal fun FfiRewayahId.toAppRewayah(): RewayahId = when (this) {
    FfiRewayahId.HAFS -> RewayahId.HAFS
    FfiRewayahId.WARSH -> RewayahId.WARSH
    FfiRewayahId.QALUN -> RewayahId.QALUN
    FfiRewayahId.DURI -> RewayahId.DURI
    FfiRewayahId.SUSI -> RewayahId.SUSI
    FfiRewayahId.SHUBAH -> RewayahId.SHUBAH
    FfiRewayahId.QUNBUL -> RewayahId.QUNBUL
    FfiRewayahId.BAZZI -> RewayahId.BAZZI
}

internal fun parseHexColor(hex: String, fallback: Color = Color(0xFF6366F1)): Color {
    val clean = hex.trim().removePrefix("#")
    val parsed = clean.toLongOrNull(16) ?: return fallback
    return when (clean.length) {
        6 -> Color(0xFF000000L or parsed)
        8 -> Color(parsed)
        else -> fallback
    }
}
