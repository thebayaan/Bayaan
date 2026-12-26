package com.bayaan.nativeapp.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.deeplink.BayaanDeepLinkRouter
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.TimeUnit

/** User-visible application name for widget empty states. */
object AppBrand {
    const val FALLBACK_NAME = "Bayaan"

    fun name(raw: CharSequence?): String =
        raw?.toString()?.trim()?.takeIf { it.isNotEmpty() } ?: FALLBACK_NAME

    fun name(context: Context): String = runCatching {
        name(context.applicationInfo.loadLabel(context.packageManager))
    }.getOrDefault(FALLBACK_NAME)
}

/** Deep links into the app under the canonical `bayaan://` scheme. */
object AppLinks {
    const val SCHEME: String = BayaanDeepLinkRouter.SCHEME

    /** Builds `bayaan://<path>` where [path] has no leading slash (e.g. `"player"`, `"mushaf/42"`). */
    fun url(path: String): String = "$SCHEME://${path.trimStart('/')}"
}

/** Compact typography-fitting helpers mirroring `develop-ref` `WidgetText.kt`. */
object WidgetText {
    fun initials(name: String): String =
        name.split(' ').filter { it.isNotBlank() }.take(2).joinToString("") { it.first().uppercase() }

    fun reference(surahName: String, key: String): String = "$surahName $key"

    /** Drops leading words until [name] fits [maxChars], avoiding mid-word truncation in Glance. */
    fun fitName(name: String, maxChars: Int): String {
        var words = name.split(' ').filter { it.isNotBlank() }
        while (words.size > 1 && words.joinToString(" ").length > maxChars) {
            words = words.drop(1)
        }
        return words.joinToString(" ").ifEmpty { name }
    }

    /** Shortens `"Morning Adhkar"` -> `"Morning"` when the cell is narrow. */
    fun fitTitle(title: String, maxChars: Int): String =
        if (title.length <= maxChars) title else title.substringBefore(' ')

    /** Drops leading transliterated article (`"Al-Baqarah"` -> `"Baqarah"`) on 110dp cells. */
    fun shortSurahName(name: String, maxChars: Int): String =
        if (name.length <= maxChars) name else name.replaceFirst(Regex("^[A-Za-z]{1,3}-"), "")

    fun surahCount(count: Int): String = if (count == 1) "1 surah" else "$count surahs"
}

/**
 * Downloads or copies reciter/surah artwork, center-crops to 300×300 JPEG (`85%`), and stores
 * under `<filesDir>/widgets/artwork/` using OkHttp (`>= 4.12.1` security floor).
 */
object ArtworkStore {
    private const val SIDE_PX = 300
    private const val TIMEOUT_SEC = 10L

    @Volatile
    private var testClient: OkHttpClient? = null

    internal fun setClientForTest(client: OkHttpClient?) {
        testClient = client
    }

    internal fun resolveClient(context: Context): OkHttpClient {
        val base = testClient ?: (context.applicationContext as? BayaanApplication)?.okHttpClient
        return (base?.newBuilder() ?: OkHttpClient.Builder())
            .followRedirects(true)
            .followSslRedirects(false)
            .connectTimeout(TIMEOUT_SEC, TimeUnit.SECONDS)
            .readTimeout(TIMEOUT_SEC, TimeUnit.SECONDS)
            .build()
    }

    /**
     * Validates that [fileName] is a single safe filename strictly contained inside
     * [WidgetStorage.artworkDir] (rejecting path separators, `..`, and NUL bytes).
     */
    internal fun resolveSafeDestination(context: Context, fileName: String): File? {
        if (fileName.isBlank()) return null
        if (fileName.contains('/') || fileName.contains('\\') || fileName.contains("..") || fileName.contains('\u0000')) {
            return null
        }
        val baseDir = WidgetStorage.artworkDir(context).canonicalFile
        val dst = File(baseDir, fileName).canonicalFile
        return dst.takeIf { it.parentFile == baseDir }
    }

    /**
     * Caches [sourceUrl] into `<filesDir>/widgets/artwork/[fileName]`. Call off the main thread.
     *
     * Security invariants:
     * - Remote downloads allow `https://` strictly (`http://` cleartext is rejected).
     * - Local sources allow `file://` and `content://` only.
     * - [fileName] is validated against directory traversal before writing.
     */
    fun cache(context: Context, sourceUrl: String, fileName: String): Boolean = try {
        val dst = resolveSafeDestination(context, fileName) ?: return false
        val uri = Uri.parse(sourceUrl)
        val src: Bitmap = when (uri.scheme?.lowercase()) {
            "https" -> download(resolveClient(context), sourceUrl)
            "file" -> File(requireNotNull(uri.path)).inputStream().use { BitmapFactory.decodeStream(it) }
            "content" -> context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it) }
            else -> null
        } ?: return false
        store(src, dst)
    } catch (_: Exception) {
        false
    }

    /** [cache] for a picture that is already decoded, such as a bundled portrait. */
    fun cacheBitmap(context: Context, source: Bitmap, fileName: String): Boolean = try {
        resolveSafeDestination(context, fileName)?.let { store(source, it) } ?: false
    } catch (_: Exception) {
        false
    }

    private fun store(src: Bitmap, dst: File): Boolean {
        val side = minOf(src.width, src.height).coerceAtLeast(1)
        val cropped = Bitmap.createBitmap(src, (src.width - side) / 2, (src.height - side) / 2, side, side)
        val scaled = Bitmap.createScaledBitmap(cropped, SIDE_PX, SIDE_PX, true)
        val tmp = File(dst.parentFile, "${dst.name}.part")
        FileOutputStream(tmp).use { out ->
            scaled.compress(Bitmap.CompressFormat.JPEG, 85, out)
        }
        if (dst.exists()) dst.delete()
        return tmp.renameTo(dst)
    }

    private fun download(client: OkHttpClient, sourceUrl: String): Bitmap? {
        val request = Request.Builder().url(sourceUrl).build()
        return client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) return null
            if (!response.request.url.scheme.equals("https", ignoreCase = true)) return null
            val bytes = response.body?.bytes() ?: return null
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        }
    }
}
