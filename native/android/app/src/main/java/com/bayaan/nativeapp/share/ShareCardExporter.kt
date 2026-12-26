package com.bayaan.nativeapp.share

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.analytics.ShareContent
import com.bayaan.nativeapp.core.BayaanApplication
import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Outcome of [ShareCardExporter.saveToGallery]. */
sealed interface GallerySaveResult {
    data class Saved(val uri: Uri) : GallerySaveResult

    /** API < 29 cannot write to public Pictures without `WRITE_EXTERNAL_STORAGE`; use [ShareCardExporter.share]. */
    data object Unsupported : GallerySaveResult

    data class Failed(
        val reason: String,
        val reasonKey: String = "content:errors.unexpected",
    ) : GallerySaveResult
}

/** Outcome of [ShareCardExporter.share], [ShareCardExporter.shareText], and [ShareCardExporter.shareLink]. */
sealed interface ShareLaunchResult {
    data object Launched : ShareLaunchResult

    data class Failed(
        val reason: String,
        val reasonKey: String = "content:errors.unexpected",
    ) : ShareLaunchResult
}

/**
 * Exports rendered Share Cards as PNGs and hands images, text messages, and deep links to Android's
 * native `Intent.ACTION_SEND` chooser with **ZERO** external storage permissions.
 *
 * Uses `${applicationId}.shareprovider` backed by `@xml/file_paths`:
 * - `<cache-path name="share_cards" path="share_cards/" />`
 * - `<cache-path name="share_root" path="." />`
 */
class ShareCardExporter(context: Context, private val analytics: BayaanAnalyticsEvents? = null) {
    private val appContext: Context = context.applicationContext ?: context
    val authority: String = "${appContext.packageName}.shareprovider"

    /** Writes [bitmap] as a PNG into `cacheDir/share_cards/` and returns the file (null on I/O failure). */
    suspend fun savePngToCache(bitmap: Bitmap, baseName: String = defaultName()): File? =
        withContext(Dispatchers.IO) {
            try {
                val dir = File(appContext.cacheDir, CACHE_DIR)
                if (!dir.isDirectory && !dir.mkdirs()) return@withContext null
                pruneOld(dir)
                val file = File(dir, sanitize(baseName) + ".png")
                writePngAtomically(bitmap, file)
            } catch (_: IOException) {
                null
            } catch (_: SecurityException) {
                null
            }
        }

    /**
     * Writes [bitmap] as `cacheDir/bayaan-share.png` (matching `origin/develop/captureShareCard.ts`),
     * exposed via `<cache-path name="share_root" path="." />`.
     */
    suspend fun saveStudioPngToCache(bitmap: Bitmap): File? =
        withContext(Dispatchers.IO) {
            try {
                val file = File(appContext.cacheDir, STUDIO_SHARE_FILENAME)
                writePngAtomically(bitmap, file)
            } catch (_: IOException) {
                null
            } catch (_: SecurityException) {
                null
            }
        }

    /** Returns the `content://` [Uri] for a cached share file via [FileProvider]. */
    fun uriFor(file: File): Uri? =
        try {
            FileProvider.getUriForFile(appContext, authority, file)
        } catch (_: IllegalArgumentException) {
            null
        }

    /** Builds the `ACTION_SEND` (`image/png`) chooser granting temporary read access to receivers. */
    fun buildShareIntent(uri: Uri, chooserTitle: CharSequence?): Intent {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri("", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return Intent.createChooser(send, chooserTitle).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    /** Builds the `ACTION_SEND` (`text/plain`) chooser for Rust-formatted verse messages. */
    fun buildTextShareIntent(
        message: String,
        subject: String? = null,
        chooserTitle: CharSequence? = null,
    ): Intent {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, message)
            if (!subject.isNullOrBlank()) {
                putExtra(Intent.EXTRA_SUBJECT, subject)
            }
        }
        return Intent.createChooser(send, chooserTitle).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    }

    /**
     * Builds the `ACTION_SEND` (`text/plain`) chooser for a Bayaan deep link (`https://app.thebayaan.com/...`).
     * Exact Android parity with `origin/develop/utils/shareUtils.ts:133`: `"$citation\n$url"` when
     * [citation] is non-blank, otherwise just [url].
     */
    fun buildLinkShareIntent(
        url: String,
        citation: String? = null,
        chooserTitle: CharSequence? = null,
    ): Intent {
        val trimmedCitation = citation?.trim().orEmpty()
        val body = if (trimmedCitation.isNotEmpty()) "$trimmedCitation\n$url" else url
        return buildTextShareIntent(
            message = body,
            subject = trimmedCitation.ifEmpty { null },
            chooserTitle = chooserTitle,
        )
    }

    /** Saves [bitmap] into `cacheDir/share_cards/` and opens the system share sheet. */
    suspend fun share(bitmap: Bitmap, chooserTitle: CharSequence? = null): ShareLaunchResult {
        val file = savePngToCache(bitmap) ?: return ShareLaunchResult.Failed("Could not write the image")
        return shareFile(file, chooserTitle)
    }

    /** Saves [bitmap] as `cacheDir/bayaan-share.png` and opens the system share sheet. */
    suspend fun shareStudioImage(bitmap: Bitmap, chooserTitle: CharSequence? = null): ShareLaunchResult {
        val file = saveStudioPngToCache(bitmap)
            ?: savePngToCache(bitmap)
            ?: return ShareLaunchResult.Failed("Could not write the image")
        return shareFile(file, chooserTitle)
    }

    /** Launches `ACTION_SEND` (`text/plain`) for a Rust-formatted verse message. */
    fun shareText(
        message: String,
        subject: String? = null,
        chooserTitle: CharSequence? = null,
    ): ShareLaunchResult = launchIntent(
        buildTextShareIntent(message = message, subject = subject, chooserTitle = chooserTitle),
    )

    /** Launches `ACTION_SEND` (`text/plain`) for a Rust-generated Bayaan share URL. */
    fun shareLink(
        url: String,
        citation: String? = null,
        chooserTitle: CharSequence? = null,
    ): ShareLaunchResult {
        trackLinkShare(url)
        return launchIntent(
            buildLinkShareIntent(url = url, citation = citation, chooserTitle = chooserTitle),
        )
    }

    /** `share_created` for a link, told apart by its address as RN's `shareUrl` does. */
    private fun trackLinkShare(url: String) {
        val events = analytics
            ?: (appContext as? BayaanApplication)?.analyticsCoordinator?.events
            ?: return
        val content = when {
            VERSE_LINK.containsMatchIn(url) -> ShareContent.VERSE
            SURAH_LINK.containsMatchIn(url) -> ShareContent.SURAH
            "/mushaf/" in url -> ShareContent.MUSHAF
            "/adhkar/" in url -> ShareContent.ADHKAR
            else -> ShareContent.RECITER
        }
        events.shareCreated(content, LINK_SURAH.find(url)?.groupValues?.get(1)?.toIntOrNull())
    }

    /**
     * Saves [bitmap] to `Pictures/Bayaan` via scoped-storage MediaStore (`IS_PENDING` while writing).
     * API 29+ only (ZERO external storage permissions); older devices get [GallerySaveResult.Unsupported].
     */
    suspend fun saveToGallery(bitmap: Bitmap, baseName: String = defaultName()): GallerySaveResult {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return GallerySaveResult.Unsupported
        return withContext(Dispatchers.IO) {
            val resolver = appContext.contentResolver
            val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, sanitize(baseName) + ".png")
                put(MediaStore.MediaColumns.MIME_TYPE, "image/png")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/" + GALLERY_FOLDER)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            var inserted: Uri? = null
            try {
                val uri = resolver.insert(collection, values)
                    ?: return@withContext GallerySaveResult.Failed("Gallery refused the new image")
                inserted = uri
                val stream = resolver.openOutputStream(uri)
                    ?: throw IOException("No output stream for $uri")
                stream.use { out ->
                    if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                        throw IOException("PNG encode failed")
                    }
                }
                val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                resolver.update(uri, done, null, null)
                GallerySaveResult.Saved(uri)
            } catch (e: IOException) {
                inserted?.let { runCatching { resolver.delete(it, null, null) } }
                GallerySaveResult.Failed(e.message ?: "Could not save the image")
            } catch (_: SecurityException) {
                inserted?.let { runCatching { resolver.delete(it, null, null) } }
                GallerySaveResult.Failed("Storage access was denied")
            } catch (_: IllegalStateException) {
                inserted?.let { runCatching { resolver.delete(it, null, null) } }
                GallerySaveResult.Failed("Gallery is unavailable")
            }
        }
    }

    private fun shareFile(file: File, chooserTitle: CharSequence?): ShareLaunchResult {
        val uri = uriFor(file) ?: return ShareLaunchResult.Failed("Could not create a shareable link")
        return launchIntent(buildShareIntent(uri, chooserTitle))
    }

    private fun launchIntent(intent: Intent): ShareLaunchResult = try {
        appContext.startActivity(intent)
        ShareLaunchResult.Launched
    } catch (_: ActivityNotFoundException) {
        ShareLaunchResult.Failed("No app can handle sharing")
    } catch (_: SecurityException) {
        ShareLaunchResult.Failed("Sharing was blocked")
    }

    private fun writePngAtomically(bitmap: Bitmap, target: File): File? {
        val parent = target.parentFile ?: return null
        if (!parent.isDirectory && !parent.mkdirs()) return null
        val temp = File.createTempFile("bayaan-share-", ".tmp", parent)
        return try {
            temp.outputStream().use { out ->
                if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                    temp.delete()
                    return null
                }
            }
            if (!temp.renameTo(target)) {
                temp.copyTo(target, overwrite = true)
                temp.delete()
            }
            target
        } catch (e: IOException) {
            temp.delete()
            throw e
        }
    }

    private fun pruneOld(dir: File) {
        val cutoff = System.currentTimeMillis() - MAX_CACHE_AGE_MS
        dir.listFiles()?.forEach { f ->
            if (f.isFile && f.lastModified() < cutoff) f.delete()
        }
    }

    private fun sanitize(name: String): String {
        val cleaned = name.replace(Regex("[^A-Za-z0-9._-]"), "_").trim('_', '.')
        return if (cleaned.isEmpty()) "bayaan_card" else cleaned.take(80)
    }

    private fun defaultName(): String = "bayaan_card_" + System.currentTimeMillis()

    companion object {
        const val CACHE_DIR: String = "share_cards"
        const val STUDIO_SHARE_FILENAME: String = "bayaan-share.png"
        const val GALLERY_FOLDER: String = "Bayaan"
        private const val MAX_CACHE_AGE_MS: Long = 24L * 60L * 60L * 1000L
        private val VERSE_LINK = Regex("/quran/\\d+/\\d+")
        private val SURAH_LINK = Regex("/quran/\\d+")
        private val LINK_SURAH = Regex("(?:/quran/|/reciter/[^/]+/)(\\d+)")
    }
}
