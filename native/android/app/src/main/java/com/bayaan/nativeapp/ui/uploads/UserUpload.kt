package com.bayaan.nativeapp.ui.uploads

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiCanonicalRewayahEntry
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiStringPatch
import com.bayaan.core.ffi.FfiU16Patch
import com.bayaan.core.ffi.FfiU64Patch
import com.bayaan.core.ffi.FfiUploadCategoryPatch
import com.bayaan.core.ffi.FfiUploadRecordingType
import com.bayaan.core.ffi.FfiUploadRecordingTypePatch
import com.bayaan.core.ffi.FfiUploadTypePatch
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.ffi.FfiUserUploadOrganizeUpdate
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.i18n.BayaanStrings
import java.io.File

/** Subdirectory inside `context.filesDir` where imported user audio files live (exact Rust `UPLOADS_SUBDIR`). */
const val USER_RECITATIONS_SUBDIR: String = "user-recitations"

/** Default rewayah stored when a user saves an upload without changing More Options (`origin/develop` parity). */
const val DEFAULT_UPLOAD_REWAYAH: String = "Hafs A'n Assem"

/** Default recitation style stored when organizing an upload (`origin/develop` parity). */
const val DEFAULT_UPLOAD_STYLE: String = "murattal"

/** Longest custom upload title accepted by Rust `organizeUserUpload` (RN title input `maxLength`). */
const val UPLOAD_TITLE_MAX_LEN: Int = 100

/**
 * Caps [raw] at [UPLOAD_TITLE_MAX_LEN] UTF-16 units without splitting a surrogate pair. Rust counts
 * Unicode scalars, so a capped title is always within its limit.
 */
internal fun capUploadTitle(raw: String): String {
    val capped = raw.take(UPLOAD_TITLE_MAX_LEN)
    return if (capped.length < raw.length && capped.last().isHighSurrogate()) capped.dropLast(1) else capped
}

/** Resolves `<filesDir>/user-recitations/`. */
fun userRecitationsDir(filesDir: File): File = File(filesDir, USER_RECITATIONS_SUBDIR)

/**
 * Resolves a Rust `FfiUserUpload.localPath` into an actual [File] on disk.
 *
 * Canonical entries store just the basename (`"<id>.<ext>"`) inside `<filesDir>/user-recitations/`.
 * Legacy absolute paths (`"/.../user-recitations/<id>.<ext>"`) or `"user-recitations/<id>.<ext>"`
 * are normalized safely onto `<filesDir>/user-recitations/<basename>` when present so Android
 * backup/restore or path migrations never break playback or cleanup.
 */
fun resolveUploadAudioFile(filesDir: File, localPath: String): File {
    val trimmed = localPath.trim()
    val canonicalDir = userRecitationsDir(filesDir)
    if (trimmed.isEmpty()) return canonicalDir

    val basename = File(trimmed).name
    val canonicalFile = File(canonicalDir, basename)
    if (canonicalFile.exists()) return canonicalFile

    val rawFile = File(trimmed)
    return if (rawFile.isAbsolute) rawFile else canonicalFile
}

@Immutable
enum class UploadType {
    SURAH,
    OTHER;

    fun toFfi(): FfiUserUploadType = when (this) {
        SURAH -> FfiUserUploadType.SURAH
        OTHER -> FfiUserUploadType.OTHER
    }

    companion object {
        fun fromFfi(value: FfiUserUploadType): UploadType = when (value) {
            FfiUserUploadType.SURAH -> SURAH
            FfiUserUploadType.OTHER -> OTHER
        }
    }
}

@Immutable
enum class UploadCategory(
    val uploadsChipKey: String,
    val sheetLabelKey: String,
) {
    DUA(
        uploadsChipKey = "collection:uploadsScreen.category.dua",
        sheetLabelKey = "sheets:uploads.categories.dua",
    ),
    LECTURE(
        uploadsChipKey = "collection:uploadsScreen.category.lecture",
        sheetLabelKey = "sheets:uploads.categories.lecture",
    ),
    TAFSIR(
        uploadsChipKey = "collection:uploadsScreen.category.tafsir",
        sheetLabelKey = "sheets:uploads.categories.tafsir",
    ),
    OTHER(
        uploadsChipKey = "collection:uploadsScreen.category.other",
        sheetLabelKey = "sheets:uploads.categories.other",
    );

    fun toFfi(): FfiUserUploadCategory = when (this) {
        DUA -> FfiUserUploadCategory.DUA
        LECTURE -> FfiUserUploadCategory.LECTURE
        TAFSIR -> FfiUserUploadCategory.TAFSIR
        OTHER -> FfiUserUploadCategory.OTHER
    }

    companion object {
        fun fromFfi(value: FfiUserUploadCategory): UploadCategory = when (value) {
            FfiUserUploadCategory.DUA -> DUA
            FfiUserUploadCategory.LECTURE -> LECTURE
            FfiUserUploadCategory.TAFSIR -> TAFSIR
            FfiUserUploadCategory.OTHER -> OTHER
        }
    }
}

@Immutable
enum class UploadRecordingType(
    val badgeKey: String,
    val optionKey: String,
) {
    STUDIO(
        badgeKey = "collection:uploadsScreen.recordingType.studio",
        optionKey = "content:recitation.recordingTypes.studio",
    ),
    SALAH(
        badgeKey = "collection:uploadsScreen.recordingType.salah",
        optionKey = "content:recitation.recordingTypes.salah",
    );

    fun toFfi(): FfiUploadRecordingType = when (this) {
        STUDIO -> FfiUploadRecordingType.STUDIO
        SALAH -> FfiUploadRecordingType.SALAH
    }

    companion object {
        fun fromFfi(value: FfiUploadRecordingType): UploadRecordingType = when (value) {
            FfiUploadRecordingType.STUDIO -> STUDIO
            FfiUploadRecordingType.SALAH -> SALAH
        }
    }
}

@Immutable
enum class UploadRecitationStyle(val id: String, val i18nKey: String) {
    MURATTAL("murattal", "content:recitation.styles.murattal"),
    MOJAWWAD("mojawwad", "content:recitation.styles.mojawwad"),
    MOLIM("molim", "content:recitation.styles.molim"),
    HADR("hadr", "content:recitation.styles.hadr");

    companion object {
        fun fromId(id: String?): UploadRecitationStyle? =
            entries.firstOrNull { it.id.equals(id?.trim(), ignoreCase = true) }
    }
}

/** Custom reciter persisted in Rust `UserDb` (`custom_reciters` table). */
@Immutable
data class CustomReciter(
    val id: String,
    val name: String,
    val imageUri: String? = null,
    val createdAtMs: Long,
) {
    fun toFfi(): FfiCustomReciter = FfiCustomReciter(
        id = id,
        name = name,
        imageUri = imageUri,
        createdAtMs = createdAtMs,
    )

    companion object {
        fun fromFfi(ffi: FfiCustomReciter): CustomReciter = CustomReciter(
            id = ffi.id,
            name = ffi.name,
            imageUri = ffi.imageUri,
            createdAtMs = ffi.createdAtMs,
        )
    }
}

/** Lightweight catalog reciter projection hydrated from Rust `BayaanEngine`. */
@Immutable
data class CatalogReciterSummary(
    val id: String,
    val name: String,
    val nameArabic: String?,
    val slug: String,
    val imageUrl: String?,
) {
    fun localizedName(isArabic: Boolean): String =
        if (isArabic && !nameArabic.isNullOrBlank()) nameArabic else name

    companion object {
        fun fromFfi(ffi: FfiCatalogReciter): CatalogReciterSummary = CatalogReciterSummary(
            id = ffi.id,
            name = ffi.name,
            nameArabic = ffi.nameArabic,
            slug = ffi.slug,
            imageUrl = ffi.imageUrl,
        )
    }
}

/** Rewayah picker entry hydrated strictly from Rust `canonicalRewayatRegistry()`. */
@Immutable
data class UploadRewayahOption(
    val id: String,
    val canonicalApiName: String,
    val displayNameEn: String,
    val displayNameAr: String,
) {
    fun localizedLabel(isArabic: Boolean): String =
        if (isArabic && displayNameAr.isNotBlank()) displayNameAr else displayNameEn

    companion object {
        fun fromFfi(entry: FfiCanonicalRewayahEntry): UploadRewayahOption = UploadRewayahOption(
            id = entry.rewayatId,
            canonicalApiName = entry.canonicalApiName,
            displayNameEn = entry.displayName,
            displayNameAr = entry.displayNameAr,
        )
    }
}

/** User-imported local audio recitation projected 1:1 from Rust `FfiUserUpload` (`UserDb`). */
@Immutable
data class UserUpload(
    val id: String,
    val localPath: String,
    val originalFilename: String,
    val title: String? = null,
    val reciterId: String? = null,
    val customReciterId: String? = null,
    val surahNumber: Int? = null,
    val startVerse: Int? = null,
    val endVerse: Int? = null,
    val durationMs: Long? = null,
    val uploadType: UploadType? = null,
    val category: UploadCategory? = null,
    val rewayah: String? = null,
    val style: String? = null,
    val recordingType: UploadRecordingType? = null,
    val isPersonal: Boolean = true,
    val createdAtMs: Long,
    val updatedAtMs: Long,
) {
    /** True when the upload has not yet been organized with a surah or custom title. */
    val isUntagged: Boolean
        get() = uploadType == null && surahNumber == null && title.isNullOrBlank()

    /** Effective reciter identifier (catalog or custom reciter). */
    val effectiveReciterKey: String?
        get() = reciterId?.takeIf { it.isNotBlank() } ?: customReciterId?.takeIf { it.isNotBlank() }

    /** Resolves the primary display title for rows, player, and delete confirmation dialogs. */
    fun displayTitle(surahName: String? = null): String = when {
        uploadType == UploadType.SURAH && surahNumber != null -> {
            surahName?.takeIf { it.isNotBlank() } ?: "Surah $surahNumber"
        }
        !title.isNullOrBlank() -> title.trim()
        surahNumber != null && !surahName.isNullOrBlank() -> surahName
        else -> originalFilename.substringBeforeLast('.').ifBlank { originalFilename }
    }

    /** Resolves the audio file under `<filesDir>/user-recitations/`. */
    fun resolveAudioFile(filesDir: File): File = resolveUploadAudioFile(filesDir, localPath)

    /**
     * Builds a Media3-playable [AudioTrack] referencing the app-private local file URI. [rewayahId] is
     * the catalogue id (`resolveUploadRewayahId`), which verse timings are looked up by.
     */
    fun toAudioTrack(
        filesDir: File,
        resolvedTitle: String,
        resolvedSubtitle: String,
        resolvedArtist: String,
        rewayahId: String?,
        artworkUrl: String? = null,
    ): AudioTrack {
        val file = resolveAudioFile(filesDir)
        return AudioTrack(
            id = trackIdFor(id),
            source = AudioSourceKind.MAIN,
            title = resolvedTitle,
            subtitle = resolvedSubtitle,
            artist = resolvedArtist,
            url = file.toURI().toString(),
            localPath = file.absolutePath,
            artworkUrl = artworkUrl,
            durationMs = durationMs,
            surah = surahNumber,
            reciterId = reciterId ?: customReciterId,
            rewayahId = rewayahId,
        )
    }

    fun toFfi(): FfiUserUpload = FfiUserUpload(
        id = id,
        localPath = localPath,
        originalFilename = originalFilename,
        title = title,
        reciterId = reciterId,
        customReciterId = customReciterId,
        surahNumber = surahNumber?.coerceIn(1, 114)?.toUShort(),
        startVerse = startVerse?.coerceAtLeast(1)?.toUShort(),
        endVerse = endVerse?.coerceAtLeast(1)?.toUShort(),
        durationMs = durationMs?.takeIf { it > 0L }?.toULong(),
        uploadType = uploadType?.toFfi(),
        category = category?.toFfi(),
        rewayah = rewayah,
        style = style,
        recordingType = recordingType?.toFfi(),
        isPersonal = isPersonal,
        createdAtMs = createdAtMs,
        updatedAtMs = updatedAtMs,
    )

    companion object {
        fun trackIdFor(uploadId: String): String = "upload-$uploadId"

        private fun legacyTrackIdFor(uploadId: String): String = "upload:$uploadId"

        /** Every player track id that can refer to [uploadId]: canonical and legacy `upload:<id>`. */
        internal fun trackIdsFor(uploadId: String): Set<String> =
            setOf(trackIdFor(uploadId), legacyTrackIdFor(uploadId))

        /** True when the player track [trackId] plays the upload [uploadId]. */
        fun isTrackFor(trackId: String?, uploadId: String): Boolean =
            trackId != null && trackId in trackIdsFor(uploadId)

        fun fromFfi(ffi: FfiUserUpload): UserUpload = UserUpload(
            id = ffi.id,
            localPath = ffi.localPath,
            originalFilename = ffi.originalFilename,
            title = ffi.title,
            reciterId = ffi.reciterId,
            customReciterId = ffi.customReciterId,
            surahNumber = ffi.surahNumber?.toInt(),
            startVerse = ffi.startVerse?.toInt(),
            endVerse = ffi.endVerse?.toInt(),
            durationMs = ffi.durationMs?.toLong(),
            uploadType = ffi.uploadType?.let(UploadType::fromFfi),
            category = ffi.category?.let(UploadCategory::fromFfi),
            rewayah = ffi.rewayah,
            style = ffi.style,
            recordingType = ffi.recordingType?.let(UploadRecordingType::fromFfi),
            isPersonal = ffi.isPersonal,
            createdAtMs = ffi.createdAtMs,
            updatedAtMs = ffi.updatedAtMs,
        )
    }
}

/**
 * Queue indices to remove, in order, so that no track of [uploadIds] stays in [queue]. Each index is
 * valid once the ones before it are removed. The current track goes last, so that the player moves on
 * at most once and only to a track that stays.
 */
internal fun queueIndicesToRemove(
    queue: List<AudioTrack>,
    currentIndex: Int,
    uploadIds: Set<String>,
): List<Int> {
    val trackIds = uploadIds.flatMapTo(HashSet(), UserUpload::trackIdsFor)
    val matches = queue.indices.filter { queue[it].id in trackIds }
    val others = matches.filter { it != currentIndex }.sortedDescending()
    return if (currentIndex in matches) {
        others + (currentIndex - others.count { it < currentIndex })
    } else {
        others
    }
}

/** Editable form state produced by `OrganizeRecitationSheet` and committed via Rust `organizeUserUpload`. */
@Immutable
data class UploadOrganizeDraft(
    val uploadType: UploadType? = null,
    val surahNumber: Int? = null,
    val startVerse: Int? = null,
    val endVerse: Int? = null,
    val title: String = "",
    val category: UploadCategory? = null,
    val reciterId: String? = null,
    val customReciterId: String? = null,
    val newCustomReciterName: String? = null,
    val rewayah: String? = DEFAULT_UPLOAD_REWAYAH,
    val style: String? = DEFAULT_UPLOAD_STYLE,
    val recordingType: UploadRecordingType? = null,
) {
    /**
     * Converts this form draft into a Rust [FfiUserUploadOrganizeUpdate] patch.
     * Callers MUST persist any newly created custom reciter via `upsertCustomReciter` BEFORE
     * passing its ID into [resolvedCustomReciterId] (SQLite FK constraint).
     */
    fun toFfiUpdate(resolvedCustomReciterId: String? = customReciterId): FfiUserUploadOrganizeUpdate {
        val isSurah = uploadType == UploadType.SURAH
        val isOther = uploadType == UploadType.OTHER
        val cleanTitle = capUploadTitle(title.trim()).trim()
        val cleanRewayah = rewayah?.trim()?.takeIf { it.isNotEmpty() }
        val cleanStyle = style?.trim()?.takeIf { it.isNotEmpty() }

        val effectiveStart = if (isSurah && surahNumber != null) startVerse?.takeIf { it >= 1 } else null
        val effectiveEnd = if (isSurah && surahNumber != null) {
            endVerse?.takeIf { it >= 1 && (effectiveStart == null || it >= effectiveStart) }
        } else {
            null
        }

        val finalCatalogReciter = if (resolvedCustomReciterId != null) null else reciterId?.takeIf { it.isNotBlank() }

        return FfiUserUploadOrganizeUpdate(
            uploadType = if (uploadType != null) {
                FfiUploadTypePatch.Set(uploadType.toFfi())
            } else {
                FfiUploadTypePatch.Clear
            },
            title = if (isOther && cleanTitle.isNotEmpty()) {
                FfiStringPatch.Set(cleanTitle)
            } else {
                FfiStringPatch.Clear
            },
            category = if (isOther && category != null) {
                FfiUploadCategoryPatch.Set(category.toFfi())
            } else {
                FfiUploadCategoryPatch.Clear
            },
            reciterId = if (finalCatalogReciter != null) {
                FfiStringPatch.Set(finalCatalogReciter)
            } else {
                FfiStringPatch.Clear
            },
            customReciterId = if (resolvedCustomReciterId != null) {
                FfiStringPatch.Set(resolvedCustomReciterId)
            } else {
                FfiStringPatch.Clear
            },
            surahNumber = if (isSurah && surahNumber != null && surahNumber in 1..114) {
                FfiU16Patch.Set(surahNumber.toUShort())
            } else {
                FfiU16Patch.Clear
            },
            startVerse = if (effectiveStart != null) {
                FfiU16Patch.Set(effectiveStart.toUShort())
            } else {
                FfiU16Patch.Clear
            },
            endVerse = if (effectiveEnd != null) {
                FfiU16Patch.Set(effectiveEnd.toUShort())
            } else {
                FfiU16Patch.Clear
            },
            rewayah = if (cleanRewayah != null) {
                FfiStringPatch.Set(cleanRewayah)
            } else {
                FfiStringPatch.Clear
            },
            style = if (cleanStyle != null) {
                FfiStringPatch.Set(cleanStyle)
            } else {
                FfiStringPatch.Clear
            },
            recordingType = if (recordingType != null) {
                FfiUploadRecordingTypePatch.Set(recordingType.toFfi())
            } else {
                FfiUploadRecordingTypePatch.Clear
            },
            durationMs = FfiU64Patch.Keep,
            isPersonal = null,
        )
    }

    companion object {
        fun fromUpload(upload: UserUpload): UploadOrganizeDraft {
            val type = upload.uploadType
            val isSurah = type == UploadType.SURAH
            val isOther = type == UploadType.OTHER
            return UploadOrganizeDraft(
                uploadType = type,
                surahNumber = if (isSurah) upload.surahNumber else null,
                startVerse = if (isSurah) upload.startVerse else null,
                endVerse = if (isSurah) upload.endVerse else null,
                title = if (isOther) capUploadTitle(upload.title.orEmpty().trim()).trim() else "",
                category = upload.category.takeIf { isOther },
                reciterId = upload.reciterId,
                customReciterId = upload.customReciterId,
                newCustomReciterName = null,
                rewayah = upload.rewayah ?: DEFAULT_UPLOAD_REWAYAH.takeIf { isSurah },
                style = upload.style ?: DEFAULT_UPLOAD_STYLE.takeIf { isSurah },
                recordingType = upload.recordingType,
            )
        }
    }
}

/** Formats duration (`mm:ss` or `h:mm:ss`) using localized digits from Rust `bayaan-i18n`. */
fun formatUploadDuration(durationMs: Long?, strings: BayaanStrings): String {
    if (durationMs == null || durationMs <= 0L) {
        return strings.get("sheets:organize.unknownDuration", "--:--")
    }
    val totalSeconds = durationMs / 1000L
    val hours = totalSeconds / 3600L
    val minutes = (totalSeconds % 3600L) / 60L
    val seconds = totalSeconds % 60L
    val padSec = if (seconds < 10L) "${strings.formatNumber(0)}${strings.formatNumber(seconds)}" else strings.formatNumber(seconds)
    return if (hours > 0L) {
        val padMin = if (minutes < 10L) "${strings.formatNumber(0)}${strings.formatNumber(minutes)}" else strings.formatNumber(minutes)
        "${strings.formatNumber(hours)}:$padMin:$padSec"
    } else {
        "${strings.formatNumber(minutes)}:$padSec"
    }
}

/** Lightweight playlist summary used by the Uploads "Add to Collection" picker. */
@Immutable
data class UploadPlaylistSummary(
    val id: String,
    val name: String,
    val colorHex: String,
    val itemCount: Int,
)

sealed interface UploadValidation {
    data object Valid : UploadValidation
    data class Invalid(
        val reason: String,
        val reasonKey: String = "content:errors.unexpected",
    ) : UploadValidation
}

/** Validates user audio file names and sizes prior to copying into `<filesDir>/user-recitations/`. */
object UploadValidator {
    val ALLOWED_EXTENSIONS: Set<String> = setOf(
        "mp3",
        "m4a",
        "wav",
        "aac",
        "ogg",
        "flac",
        "opus",
        "mp4",
        "caf",
        "aiff",
        "aif",
        "amr",
        "3gp",
        "3ga",
        "m4b",
        "oga",
        "mka",
        "weba",
    )

    fun extensionOf(fileName: String): String =
        fileName.substringAfterLast('.', "").trim().lowercase()

    fun validate(title: String, fileName: String, sizeBytes: Long): UploadValidation {
        if (title.isBlank()) return UploadValidation.Invalid("Title is required")
        if (extensionOf(fileName) !in ALLOWED_EXTENSIONS) {
            return UploadValidation.Invalid("Unsupported file type. Use mp3, m4a, wav, aac, ogg or flac")
        }
        if (sizeBytes <= 0L) return UploadValidation.Invalid("File is empty")
        return UploadValidation.Valid
    }
}
