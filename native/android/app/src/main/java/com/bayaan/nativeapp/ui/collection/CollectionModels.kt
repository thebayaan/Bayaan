package com.bayaan.nativeapp.ui.collection

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCollectionCounts
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.model.VerseKey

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
