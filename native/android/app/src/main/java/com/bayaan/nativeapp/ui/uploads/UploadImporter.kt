package com.bayaan.nativeapp.ui.uploads

import android.content.Context
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.io.File
import java.io.IOException
import java.util.UUID

sealed interface ImportResult {
    data class Success(
        val upload: UserUpload,
        val largeFileWarning: Boolean = false,
    ) : ImportResult

    data class Failure(
        val reason: String,
        val reasonKey: String = "content:errors.unexpected",
    ) : ImportResult
}

data class BatchImportResult(
    val imported: List<ImportResult.Success>,
    val failures: List<ImportResult.Failure>,
) {
    val hasLargeFileWarning: Boolean get() = imported.any { it.largeFileWarning }
}

/**
 * Copies user-selected audio files from SAF (`ActivityResultContracts.OpenDocument`) or Android
 * Share-In (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`) into `<filesDir>/user-recitations/`, probes
 * duration, cleans up temporary cache copies safely, and persists strictly in Rust `UserDb`.
 */
class UploadImporter(
    private val context: Context,
    private val repository: UploadsRepository,
    private val durationProber: (File) -> Long? = ::probeAudioDurationMs,
) {
    private val appContext: Context = context.applicationContext ?: context

    private val uploadsDir: File
        get() = userRecitationsDir(repository.filesDir).also { it.mkdirs() }

    /**
     * Imports a single content or file [uri] into `<filesDir>/user-recitations/` and persists a
     * new `FfiUserUpload` row in Rust `UserDb`.
     *
     * Any temporary source file residing strictly inside `context.cacheDir` is deleted in `finally`
     * so repeated imports never leak temporary cache copies.
     */
    fun importUri(
        uri: Uri,
        title: String? = null,
        reciterId: String? = null,
        customReciterId: String? = null,
        surahNumber: Int? = null,
        tempCacheCopy: File? = null,
    ): ImportResult {
        val cacheCandidateToClean: File? = tempCacheCopy ?: cacheFileForUriOrNull(uri)
        try {
            val resolver = appContext.contentResolver
            var displayName = ""
            var reportedSize = -1L

            if (uri.scheme.equals("file", ignoreCase = true)) {
                val rawFile = uri.path?.let(::File)
                if (rawFile != null) {
                    displayName = rawFile.name
                    if (rawFile.isFile) reportedSize = rawFile.length()
                }
            } else {
                try {
                    resolver.query(uri, null, null, null, null)?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                            if (nameIdx >= 0) displayName = cursor.getString(nameIdx) ?: ""
                            if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) reportedSize = cursor.getLong(sizeIdx)
                        }
                    }
                } catch (_: SecurityException) {
                    return ImportResult.Failure("Cannot read the selected file")
                }
            }

            if (displayName.isBlank()) {
                displayName = uri.lastPathSegment?.substringAfterLast('/') ?: "audio"
            }
            // If SAF returned a display name without extension, derive extension from MIME type.
            if (UploadValidator.extensionOf(displayName).isEmpty()) {
                val mime = runCatching { resolver.getType(uri) }.getOrNull()
                val mimeExt = mime?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
                    ?.lowercase()
                if (!mimeExt.isNullOrBlank()) {
                    displayName = "$displayName.$mimeExt"
                }
            }

            val cleanTitle = title?.trim()?.takeIf { it.isNotEmpty() }
            val validationTitle = cleanTitle ?: displayName.substringBeforeLast('.').ifBlank { displayName }

            val early = UploadValidator.validate(
                title = validationTitle,
                fileName = displayName,
                sizeBytes = if (reportedSize > 0L) reportedSize else 1L,
            )
            if (early is UploadValidation.Invalid) {
                return ImportResult.Failure(reason = early.reason, reasonKey = early.reasonKey)
            }
            if (reportedSize > UploadValidator.MAX_SIZE_BYTES) {
                return ImportResult.Failure(
                    reason = "File is larger than 500 MB",
                    reasonKey = "content:errors.unexpected",
                )
            }

            val id = UUID.randomUUID().toString()
            val ext = UploadValidator.extensionOf(displayName)
            val relativeFilename = "$id.$ext"
            val dir = uploadsDir
            val partFile = File(dir, "$relativeFilename.part")
            val finalFile = File(dir, relativeFilename)

            val copiedBytes: Long = try {
                val input = openStreamForUri(uri)
                    ?: return ImportResult.Failure("Cannot open the selected file")
                input.use { source ->
                    partFile.outputStream().use { sink ->
                        copyBounded(source, sink, UploadValidator.MAX_SIZE_BYTES + 1L)
                    }
                }
            } catch (e: IOException) {
                partFile.delete()
                return ImportResult.Failure("Failed to copy file: ${e.message ?: "I/O error"}")
            } catch (_: SecurityException) {
                partFile.delete()
                return ImportResult.Failure("Cannot read the selected file")
            }

            val finalCheck = UploadValidator.validate(
                title = validationTitle,
                fileName = displayName,
                sizeBytes = copiedBytes,
            )
            if (finalCheck is UploadValidation.Invalid) {
                partFile.delete()
                return ImportResult.Failure(reason = finalCheck.reason, reasonKey = finalCheck.reasonKey)
            }

            if (!partFile.renameTo(finalFile)) {
                try {
                    partFile.copyTo(finalFile, overwrite = true)
                    partFile.delete()
                } catch (e: IOException) {
                    partFile.delete()
                    finalFile.delete()
                    return ImportResult.Failure("Failed to finalize file: ${e.message ?: "I/O error"}")
                }
            }

            val durationMs = runCatching { durationProber(finalFile) }.getOrNull()
            val nowMs = System.currentTimeMillis()
            val uploadType = when {
                surahNumber != null -> UploadType.SURAH
                cleanTitle != null -> UploadType.OTHER
                else -> null
            }

            val upload = UserUpload(
                id = id,
                localPath = relativeFilename,
                originalFilename = displayName,
                title = cleanTitle,
                reciterId = reciterId?.trim()?.takeIf { it.isNotEmpty() },
                customReciterId = customReciterId?.trim()?.takeIf { it.isNotEmpty() },
                surahNumber = surahNumber?.takeIf { it in 1..114 },
                durationMs = durationMs,
                uploadType = uploadType,
                isPersonal = true,
                createdAtMs = nowMs,
                updatedAtMs = nowMs,
            )

            try {
                repository.upsertUpload(upload)
            } catch (err: Throwable) {
                finalFile.delete()
                return ImportResult.Failure(err.message ?: "Could not save upload metadata")
            }

            val largeWarning = repository.requiresLargeFileWarning(copiedBytes)
            return ImportResult.Success(upload = upload, largeFileWarning = largeWarning)
        } finally {
            cleanupTempCacheFileSafely(cacheCandidateToClean)
        }
    }

    /** Imports up to [MAX_BATCH_IMPORT_COUNT] audio URIs (matching Rust ShareExtension handoff cap). */
    fun importUris(uris: List<Uri>): BatchImportResult {
        val imported = mutableListOf<ImportResult.Success>()
        val failures = mutableListOf<ImportResult.Failure>()
        for (uri in uris.take(MAX_BATCH_IMPORT_COUNT)) {
            when (val result = importUri(uri)) {
                is ImportResult.Success -> imported.add(result)
                is ImportResult.Failure -> failures.add(result)
            }
        }
        return BatchImportResult(imported = imported, failures = failures)
    }

    /** Cascade-deletes one upload from Rust `UserDb` (incl. loved/playlists/history) & removes its disk file. */
    fun delete(id: String): UploadDeletionReport =
        repository.deleteUploadsCascade(listOf(id))

    /** Cascade-deletes all user uploads from Rust `UserDb` & removes all copied disk files. */
    fun deleteAll(): UploadDeletionReport =
        repository.deleteAllUploadsCascade()

    private fun openStreamForUri(uri: Uri) =
        if (uri.scheme.equals("file", ignoreCase = true)) {
            uri.path?.let(::File)?.takeIf { it.isFile }?.inputStream()
        } else {
            appContext.contentResolver.openInputStream(uri)
        }

    private fun cacheFileForUriOrNull(uri: Uri): File? {
        if (!uri.scheme.equals("file", ignoreCase = true)) return null
        val file = uri.path?.let(::File) ?: return null
        return file.takeIf { isStrictlyInsideCacheDir(it) }
    }

    private fun cleanupTempCacheFileSafely(candidate: File?) {
        if (candidate == null) return
        if (isStrictlyInsideCacheDir(candidate) && candidate.isFile) {
            runCatching { candidate.delete() }
        }
    }

    internal fun isStrictlyInsideCacheDir(file: File): Boolean = runCatching {
        val cacheRoot = appContext.cacheDir.canonicalFile
        val canonicalTarget = file.canonicalFile
        canonicalTarget != cacheRoot && canonicalTarget.path.startsWith(cacheRoot.path + File.separator)
    }.getOrDefault(false)

    private fun copyBounded(
        source: java.io.InputStream,
        sink: java.io.OutputStream,
        maxBytes: Long,
    ): Long {
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        var total = 0L
        while (true) {
            val read = source.read(buffer)
            if (read <= 0) break
            total += read
            if (total > maxBytes) {
                return total
            }
            sink.write(buffer, 0, read)
        }
        return total
    }

    companion object {
        const val MAX_BATCH_IMPORT_COUNT: Int = 10

        /** Extracts audio [Uri]s from Android `ACTION_SEND` / `ACTION_SEND_MULTIPLE` Share-In intents. */
        @Suppress("DEPRECATION")
        fun extractAudioUrisFromIntent(intent: Intent?): List<Uri> {
            if (intent == null) return emptyList()
            return when (intent.action) {
                Intent.ACTION_SEND -> {
                    val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                    } else {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                    }
                    listOfNotNull(uri)
                }
                Intent.ACTION_SEND_MULTIPLE -> {
                    val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                    } else {
                        intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                    }
                    list.orEmpty().take(MAX_BATCH_IMPORT_COUNT)
                }
                else -> emptyList()
            }
        }

        private fun probeAudioDurationMs(file: File): Long? {
            if (!file.isFile || file.length() <= 0L) return null
            val retriever = MediaMetadataRetriever()
            return try {
                retriever.setDataSource(file.absolutePath)
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                    ?.toLongOrNull()
                    ?.takeIf { it > 0L }
            } catch (_: Throwable) {
                null
            } finally {
                runCatching { retriever.release() }
            }
        }
    }
}
