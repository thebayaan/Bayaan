package com.bayaan.nativeapp.ui.uploads

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiShareExtensionPostImportAction
import com.bayaan.core.ffi.FfiUploadDeletionCascadeReport
import com.bayaan.core.ffi.FfiUploadOrphanReport
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import java.io.File
import java.util.UUID

/** Outcome of cascade upload deletion from Rust `UserDb` + app-private disk cleanup. */
data class UploadDeletionReport(
    val uploadsDeleted: Int,
    val lovedRemoved: Int,
    val playlistItemsRemoved: Int,
    val listeningHistoryRemoved: Int,
    val filesDeletedFromDisk: Int,
) {
    companion object {
        fun fromFfi(
            ffi: FfiUploadDeletionCascadeReport,
            filesDeletedFromDisk: Int,
        ): UploadDeletionReport = UploadDeletionReport(
            uploadsDeleted = ffi.uploadsDeleted.toInt(),
            lovedRemoved = ffi.lovedRemoved.toInt(),
            playlistItemsRemoved = ffi.playlistItemsRemoved.toInt(),
            listeningHistoryRemoved = ffi.listeningHistoryRemoved.toInt(),
            filesDeletedFromDisk = filesDeletedFromDisk,
        )
    }
}

/** Result of the 7-day Rust upload orphan check + safe disk cleanup. */
data class UploadOrphanSweepResult(
    val ran: Boolean,
    val orphanFilesRemoved: Int = 0,
    val orphanBytesFreed: Long = 0L,
    val trackedFileCount: Int = 0,
    val missingTrackedIds: List<String> = emptyList(),
)

/**
 * Typed repository boundary for Uploads & Custom Reciters.
 * Production uses [RustUploadsRepository] backed strictly by Rust `UserDb` (ZERO `SharedPreferences`).
 */
interface UploadsRepository {
    val filesDir: File

    fun listUploads(): List<UserUpload>
    fun getUpload(id: String): UserUpload?
    fun upsertUpload(upload: UserUpload)
    fun organizeUpload(
        uploadId: String,
        draft: UploadOrganizeDraft,
        nowMs: Long = System.currentTimeMillis(),
    ): UserUpload?

    fun deleteUploadsCascade(uploadIds: List<String>): UploadDeletionReport
    fun deleteAllUploadsCascade(): UploadDeletionReport

    fun listCustomReciters(): List<CustomReciter>
    fun createCustomReciter(
        name: String,
        imageUri: String? = null,
        nowMs: Long = System.currentTimeMillis(),
    ): CustomReciter

    fun deleteCustomReciter(id: String): Boolean

    fun runOrphanCheckIfDue(nowMs: Long = System.currentTimeMillis()): UploadOrphanSweepResult
    fun computeStorageBytes(): Long
    fun requiresLargeFileWarning(fileSizeBytes: Long): Boolean
    fun postImportAction(importedUploadIds: List<String>): FfiShareExtensionPostImportAction

    fun isLovedUpload(upload: UserUpload): Boolean
    fun lovedUploadIds(): Set<String> = listUploads().filter { isLovedUpload(it) }.map { it.id }.toSet()
    fun toggleLovedUpload(upload: UserUpload, nowMs: Long = System.currentTimeMillis()): Boolean
    fun listPlaylists(): List<UploadPlaylistSummary> = emptyList()

    /**
     * Returns true when [upload] is in the playlist afterwards, also if it already was there, and
     * false when the call failed.
     */
    fun addUploadToPlaylist(
        playlistId: String,
        upload: UserUpload,
        nowMs: Long = System.currentTimeMillis(),
    ): Boolean = false

    fun createPlaylist(
        name: String,
        nowMs: Long = System.currentTimeMillis(),
    ): UploadPlaylistSummary? = null

    fun recordUploadPlayback(
        upload: UserUpload,
        resolvedTitle: String,
        resolvedArtist: String,
        nowMs: Long = System.currentTimeMillis(),
    )

    fun allSurahs(): List<SurahMeta>
    fun surahById(surahNumber: Int): SurahMeta?
    fun searchSurahs(query: String): List<SurahMeta>

    fun listCatalogReciters(arabic: Boolean): List<CatalogReciterSummary>
    fun searchCatalogReciters(query: String, arabic: Boolean): List<CatalogReciterSummary>
    fun catalogReciterById(reciterId: String): CatalogReciterSummary?

    fun canonicalRewayatOptions(): List<UploadRewayahOption>
}

/**
 * Production [UploadsRepository] backed 100% by Rust [BayaanEngine] (`UserDb` + catalog search).
 *
 * - Persists all user uploads, custom reciters, loved links, and listening history in WAL `UserDb`.
 * - Resolves surah/reciter search & ranking strictly via Rust `searchSurahs` / `rankReciters`.
 * - Enforces SQLite FK ordering (persists new custom reciter BEFORE `organizeUserUpload`).
 * - Safely removes deleted/orphan audio files strictly from `<filesDir>/user-recitations/`.
 */
class RustUploadsRepository(
    internal val engine: BayaanEngine,
    override val filesDir: File,
) : UploadsRepository {

    override fun listUploads(): List<UserUpload> =
        engine.listUserUploads().map(UserUpload::fromFfi)

    override fun getUpload(id: String): UserUpload? =
        engine.getUserUpload(id)?.let(UserUpload::fromFfi)

    override fun upsertUpload(upload: UserUpload) {
        engine.upsertUserUpload(upload.toFfi())
    }

    override fun organizeUpload(
        uploadId: String,
        draft: UploadOrganizeDraft,
        nowMs: Long,
    ): UserUpload? {
        // SQLite FK guardrail: persist any newly typed custom reciter BEFORE linking via organizeUserUpload.
        val resolvedCustomReciterId = if (!draft.newCustomReciterName.isNullOrBlank()) {
            val trimmed = draft.newCustomReciterName.trim()
            val existing = engine.listCustomReciters().firstOrNull {
                it.name.equals(trimmed, ignoreCase = true)
            }
            existing?.id ?: createCustomReciter(name = trimmed, nowMs = nowMs).id
        } else {
            draft.customReciterId?.takeIf { it.isNotBlank() }
        }

        val patch = draft.toFfiUpdate(resolvedCustomReciterId = resolvedCustomReciterId)
        return engine.organizeUserUpload(
            uploadId = uploadId,
            update = patch,
            nowMs = nowMs,
        )?.let(UserUpload::fromFfi)
    }

    override fun deleteUploadsCascade(uploadIds: List<String>): UploadDeletionReport {
        if (uploadIds.isEmpty()) {
            return UploadDeletionReport(0, 0, 0, 0, 0)
        }
        val report = engine.deleteUserUploadsCascade(uploadIds)
        val deletedFiles = deleteDiskPaths(report.filePathsToDelete)
        return UploadDeletionReport.fromFfi(report, deletedFiles)
    }

    override fun deleteAllUploadsCascade(): UploadDeletionReport {
        val report = engine.deleteAllUserUploadsCascade()
        val deletedFiles = deleteDiskPaths(report.filePathsToDelete)
        return UploadDeletionReport.fromFfi(report, deletedFiles)
    }

    override fun listCustomReciters(): List<CustomReciter> =
        engine.listCustomReciters().map(CustomReciter::fromFfi)

    override fun createCustomReciter(
        name: String,
        imageUri: String?,
        nowMs: Long,
    ): CustomReciter {
        val cleanName = name.trim()
        require(cleanName.isNotEmpty()) { "Custom reciter name cannot be blank" }
        val reciter = CustomReciter(
            id = "custom-${UUID.randomUUID()}",
            name = cleanName,
            imageUri = imageUri?.trim()?.takeIf { it.isNotEmpty() },
            createdAtMs = nowMs,
        )
        engine.upsertCustomReciter(reciter.toFfi())
        return reciter
    }

    override fun deleteCustomReciter(id: String): Boolean =
        engine.deleteCustomReciter(id)

    /**
     * The sweep deletes every recording without a `user_uploads` row, so it runs only when the rows can
     * be trusted: not while the import of the RN data is pending or was skipped, and never once an empty
     * table was found next to recordings.
     */
    override fun runOrphanCheckIfDue(nowMs: Long): UploadOrphanSweepResult {
        if (!engine.shouldRunUploadOrphanCheck(nowMs) || isRnImportUnverified()) {
            return UploadOrphanSweepResult(ran = false)
        }
        val report: FfiUploadOrphanReport = engine.detectOrphanUploadFiles(filesDir.absolutePath)
        val hasNoRows = report.trackedFileCount.toInt() == 0 && report.missingTrackedIds.isEmpty()
        // A `.part` file is an unfinished copy, not a recording.
        if (hasNoRows && report.orphanPaths.any { !it.endsWith(".part") }) {
            // The rows were lost or never imported. Held for good: one new import would otherwise
            // make the table look sound and the next check would delete the older recordings.
            engine.markUploadOrphanCheckRan(Long.MAX_VALUE)
            return UploadOrphanSweepResult(ran = false)
        }
        val canonicalUploadsRoot = userRecitationsDir(filesDir).canonicalFile
        var removedCount = 0
        for (rawPath in report.orphanPaths) {
            val candidate = File(rawPath).canonicalFile
            // Defense-in-depth: strictly delete orphan files INSIDE `<filesDir>/user-recitations/`.
            val parent = candidate.parentFile
            if (parent != null && parent == canonicalUploadsRoot && candidate.isFile) {
                if (runCatching { candidate.delete() }.getOrDefault(false)) {
                    removedCount += 1
                }
            }
        }
        engine.markUploadOrphanCheckRan(nowMs)
        return UploadOrphanSweepResult(
            ran = true,
            orphanFilesRemoved = removedCount,
            orphanBytesFreed = report.orphanBytes.toLong(),
            trackedFileCount = report.trackedFileCount.toInt(),
            missingTrackedIds = report.missingTrackedIds,
        )
    }

    private fun isRnImportUnverified(): Boolean {
        val state = engine.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE)?.trim()
        return state == AndroidUpgradeMigrator.VERIFICATION_STATE_PENDING ||
            state == AndroidUpgradeMigrator.VERIFICATION_STATE_SKIPPED
    }

    override fun computeStorageBytes(): Long =
        engine.computeUploadsStorageBytes(filesDir.absolutePath).toLong()

    override fun requiresLargeFileWarning(fileSizeBytes: Long): Boolean =
        engine.uploadRequiresLargeFileWarning(fileSizeBytes.coerceAtLeast(0L).toULong())

    override fun postImportAction(importedUploadIds: List<String>): FfiShareExtensionPostImportAction =
        engine.shareExtensionPostImportAction(importedUploadIds)

    override fun isLovedUpload(upload: UserUpload): Boolean {
        return runCatching {
            engine.isLovedRecitation(
                surahNumber = upload.surahNumberOrZero(),
                reciterId = upload.reciterId ?: upload.customReciterId,
                rewayatId = upload.rewayah,
                userRecitationId = upload.id,
            )
        }.getOrDefault(false)
    }

    override fun lovedUploadIds(): Set<String> = runCatching {
        engine.listFavoriteSurahs()
            .mapNotNull { it.userRecitationId }
            .toSet()
    }.getOrDefault(emptySet())

    override fun toggleLovedUpload(upload: UserUpload, nowMs: Long): Boolean {
        return engine.toggleLovedRecitation(
            surahNumber = upload.surahNumberOrZero(),
            reciterId = upload.reciterId ?: upload.customReciterId,
            rewayatId = upload.rewayah,
            userRecitationId = upload.id,
            nowMs = nowMs,
        )
    }

    override fun listPlaylists(): List<UploadPlaylistSummary> = runCatching {
        engine.listPlaylists().map { pl ->
            UploadPlaylistSummary(
                id = pl.id,
                name = pl.name,
                colorHex = pl.color.ifBlank { "#6366F1" },
                itemCount = pl.itemCount.toInt(),
            )
        }
    }.getOrDefault(emptyList())

    override fun addUploadToPlaylist(
        playlistId: String,
        upload: UserUpload,
        nowMs: Long,
    ): Boolean = runCatching {
        val existingCount = runCatching { engine.listPlaylistTracks(playlistId).size }.getOrDefault(0)
        val track = FfiPlaylistTrack(
            id = "plitem_${nowMs}_${UUID.randomUUID().toString().take(8)}",
            playlistId = playlistId,
            surahNumber = upload.surahNumberOrZero(),
            reciterId = upload.reciterId ?: upload.customReciterId ?: "upload",
            rewayatId = upload.rewayah,
            userRecitationId = upload.id,
            orderIndex = existingCount.toUInt(),
            addedAtMs = nowMs,
        )
        engine.addPlaylistTrackDedup(track, nowMs)
        true
    }.getOrDefault(false)

    override fun createPlaylist(
        name: String,
        nowMs: Long,
    ): UploadPlaylistSummary? = runCatching {
        val validated = engine.validatePlaylistName(name)
        val existingColors = runCatching { engine.listPlaylists().map { it.color } }.getOrDefault(emptyList())
        val color = runCatching { engine.pickNextPlaylistColor(existingColors) }.getOrDefault("#6366F1")
        val id = "playlist_${nowMs}_${UUID.randomUUID().toString().take(8)}"
        engine.createPlaylist(
            FfiUserPlaylist(
                id = id,
                name = validated,
                description = null,
                color = color,
                createdAtMs = nowMs,
                updatedAtMs = nowMs,
                itemCount = 0u,
            ),
        )
        UploadPlaylistSummary(id = id, name = validated, colorHex = color, itemCount = 0)
    }.getOrNull()

    override fun recordUploadPlayback(
        upload: UserUpload,
        resolvedTitle: String,
        resolvedArtist: String,
        nowMs: Long,
    ) {
        val entry = FfiListeningHistoryEntry(
            id = UserUpload.trackIdFor(upload.id),
            reciterId = upload.reciterId ?: upload.customReciterId ?: "upload",
            rewayatId = upload.rewayah,
            surahNumber = upload.surahNumber?.coerceIn(1, TOTAL_SURAHS)?.toUShort(),
            positionMs = 0uL,
            durationMs = (upload.durationMs ?: 0L).coerceAtLeast(0L).toULong(),
            isUserUpload = true,
            userRecitationId = upload.id,
            titleOverride = resolvedTitle,
            artistOverride = resolvedArtist,
            playCount = 1u,
            updatedAtMs = nowMs,
        )
        runCatching { engine.recordListeningHistory(entry = entry, incrementPlays = true) }
    }

    override fun allSurahs(): List<SurahMeta> =
        (1..TOTAL_SURAHS).mapNotNull { id -> surahById(id) }

    override fun surahById(surahNumber: Int): SurahMeta? {
        if (surahNumber !in 1..TOTAL_SURAHS) return null
        return runCatching { engine.surah(surahNumber.toUShort()).toAppSurahMeta() }.getOrNull()
    }

    override fun searchSurahs(query: String): List<SurahMeta> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return allSurahs()
        return runCatching {
            engine.searchSurahs(query = trimmed, limit = TOTAL_SURAHS.toUInt(), cancel = null)
                .mapNotNull { hit -> surahById(hit.surahId.toInt()) }
        }.getOrDefault(emptyList())
    }

    override fun listCatalogReciters(arabic: Boolean): List<CatalogReciterSummary> =
        runCatching {
            engine.listRecitersSortedByName(arabic = arabic).map(CatalogReciterSummary::fromFfi)
        }.getOrDefault(emptyList())

    override fun searchCatalogReciters(query: String, arabic: Boolean): List<CatalogReciterSummary> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return listCatalogReciters(arabic)
        return runCatching {
            engine.rankReciters(query = trimmed, limit = 60u, cancel = null)
                .mapNotNull { hit -> catalogReciterById(hit.reciterId) }
        }.getOrDefault(emptyList())
    }

    override fun catalogReciterById(reciterId: String): CatalogReciterSummary? =
        runCatching {
            engine.getReciter(reciterId)?.let(CatalogReciterSummary::fromFfi)
        }.getOrNull()

    override fun canonicalRewayatOptions(): List<UploadRewayahOption> =
        runCatching {
            engine.canonicalRewayatRegistry().map(UploadRewayahOption::fromFfi)
        }.getOrDefault(emptyList())

    /** Surah stored for loved and playlist rows; 0 when the upload has none, so it never reads as Al-Fatihah. */
    private fun UserUpload.surahNumberOrZero(): UShort =
        (surahNumber?.takeIf { it in 1..TOTAL_SURAHS } ?: 0).toUShort()

    private fun deleteDiskPaths(paths: List<String>): Int {
        var deleted = 0
        for (path in paths) {
            val file = resolveUploadAudioFile(filesDir, path)
            if (file.isFile && runCatching { file.delete() }.getOrDefault(false)) {
                deleted += 1
            }
        }
        return deleted
    }

    private fun com.bayaan.core.models.SurahMeta.toAppSurahMeta(): SurahMeta = SurahMeta(
        id = id.toInt(),
        name = name,
        nameArabic = nameArabic,
        translatedNameEnglish = translatedNameEnglish,
        revelationPlace = when (revelationPlace) {
            com.bayaan.core.models.RevelationPlace.MAKKAH -> RevelationPlace.MAKKAH
            com.bayaan.core.models.RevelationPlace.MADINAH -> RevelationPlace.MADINAH
        },
        revelationOrder = revelationOrder.toInt(),
        bismillahPre = bismillahPre,
        versesCount = versesCount.toInt(),
        startPage = startPage.toInt(),
        endPage = endPage.toInt(),
    )
}
