package com.bayaan.nativeapp.ui.adhkar

import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Typeface as AndroidTypeface
import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.Typeface
import com.bayaan.nativeapp.core.BayaanApplication
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Bundled image & Arabic/Quran font loader for Adhkar surfaces.
 *
 * Resolves the **58 dark/light Bento PNGs** (`adhkar-images/<key>.png`) and real bundled
 * `ScheherazadeNew-Regular.ttf` / `DigitalKhattQuranicV1.otf` fonts directly from the staged
 * `bayaan_data/` directory or APK assets — never Roboto fallback and zero network fetches.
 */
object AdhkarAssets {
    private val bitmapCache = LruCache<String, ImageBitmap>(64)
    private val fontCache = ConcurrentHashMap<String, FontFamily>()

    fun clearCaches() {
        bitmapCache.evictAll()
        fontCache.clear()
    }

    /** Resolves the active `bayaan_data` root directory from explicit override, [BayaanApplication], or `filesDir`. */
    fun resolveAssetsRootDir(context: Context, override: File? = null): File {
        if (override != null && override.isDirectory) return override
        val appDir = (context.applicationContext as? BayaanApplication)?.assetBootstrapManager?.paths?.rootDir
        if (appDir != null && appDir.isDirectory) return appDir
        return File(context.filesDir, "bayaan_data")
    }

    /** Returns a previously cached bitmap without performing any disk/asset I/O. */
    fun cachedIllustrationBitmap(
        context: Context,
        key: String,
        assetsRootDir: File? = null,
    ): ImageBitmap? {
        if (key.isBlank()) return null
        val root = resolveAssetsRootDir(context, assetsRootDir)
        return bitmapCache.get("${root.absolutePath}::$key")
    }

    /**
     * Synchronously decodes a bundled Adhkar Bento PNG (`<superId>-dark` / `<superId>-light`)
     * from `<assetsRootDir>/adhkar-images/<key>.png` or APK `assets/adhkar-images/<key>.png`.
     */
    fun loadIllustrationBitmapSync(
        context: Context,
        key: String,
        assetsRootDir: File? = null,
    ): ImageBitmap? {
        if (key.isBlank()) return null
        val root = resolveAssetsRootDir(context, assetsRootDir)
        val cacheKey = "${root.absolutePath}::$key"
        bitmapCache.get(cacheKey)?.let { return it }

        val fileName = if (key.endsWith(".png")) key else "$key.png"
        val diskCandidates = listOf(
            File(root, "adhkar-images/$fileName"),
            File(context.filesDir, "bayaan_data/adhkar-images/$fileName"),
        )
        for (file in diskCandidates) {
            if (file.isFile && file.length() > 0L) {
                val decoded = runCatching { BitmapFactory.decodeFile(file.absolutePath) }.getOrNull()
                if (decoded != null) {
                    val img = decoded.asImageBitmap()
                    bitmapCache.put(cacheKey, img)
                    return img
                }
            }
        }

        val assetBitmap = runCatching {
            context.assets.open("adhkar-images/$fileName").use { stream ->
                BitmapFactory.decodeStream(stream)?.asImageBitmap()
            }
        }.getOrNull()
        if (assetBitmap != null) {
            bitmapCache.put(cacheKey, assetBitmap)
        }
        return assetBitmap
    }

    /** Loads the canonical `ScheherazadeNew-Regular.ttf` font family for Adhkar Arabic prose. */
    fun scheherazadeFontFamily(
        context: Context,
        assetsRootDir: File? = null,
    ): FontFamily = loadFontFamily(
        context = context,
        assetsRootDir = assetsRootDir,
        cacheTag = "scheherazade-regular",
        candidates = listOf(
            "ScheherazadeNew-Regular.ttf",
            "ScheherazadeNew-Medium.ttf",
            "IBMPlexSansArabic-Regular.ttf",
        ),
    )

    /**
     * Loads the canonical Hafs Digital Khatt Quran font (`DigitalKhattQuranicV1.otf` ->
     * `DigitalKhattFont.otf` -> `Uthmani.otf`) for Quranic passages embedded inside Adhkar.
     */
    fun digitalKhattFontFamily(
        context: Context,
        assetsRootDir: File? = null,
    ): FontFamily = loadFontFamily(
        context = context,
        assetsRootDir = assetsRootDir,
        cacheTag = "digital-khatt-adhkar",
        candidates = listOf(
            "DigitalKhattQuranicV1.otf",
            "DigitalKhattFont.otf",
            "Uthmani.otf",
            "UthmanicHafs1Ver18.ttf",
            "ScheherazadeNew-Regular.ttf",
        ),
    )

    /**
     * Loads the canonical `Uthmani.otf` font family for `AdhkarLayoutSheet`'s Arabic font-size
     * preview (`develop-ref/components/sheets/AdhkarLayoutSheet.tsx:171`).
     */
    fun uthmaniFontFamily(
        context: Context,
        assetsRootDir: File? = null,
    ): FontFamily = loadFontFamily(
        context = context,
        assetsRootDir = assetsRootDir,
        cacheTag = "uthmani-adhkar-preview",
        candidates = listOf(
            "Uthmani.otf",
            "UthmanicHafs1Ver18.ttf",
            "DigitalKhattQuranicV1.otf",
            "ScheherazadeNew-Regular.ttf",
        ),
    )

    private fun loadFontFamily(
        context: Context,
        assetsRootDir: File?,
        cacheTag: String,
        candidates: List<String>,
    ): FontFamily {
        val root = resolveAssetsRootDir(context, assetsRootDir)
        val cacheKey = "${root.absolutePath}::$cacheTag"
        fontCache[cacheKey]?.let { return it }

        val fontDirs = listOf(
            File(root, "fonts"),
            File(context.filesDir, "bayaan_data/fonts"),
        )
        for (name in candidates) {
            for (dir in fontDirs) {
                val file = File(dir, name)
                if (file.isFile && file.length() > 0L) {
                    val tf = runCatching { AndroidTypeface.createFromFile(file) }.getOrNull()
                    if (tf != null) {
                        val ff = FontFamily(Typeface(tf))
                        fontCache[cacheKey] = ff
                        return ff
                    }
                }
            }
            val assetTf = runCatching { AndroidTypeface.createFromAsset(context.assets, "fonts/$name") }.getOrNull()
            if (assetTf != null) {
                val ff = FontFamily(Typeface(assetTf))
                fontCache[cacheKey] = ff
                return ff
            }
        }
        return FontFamily.Serif
    }
}

/**
 * Test/snapshot CompositionLocal allowing Roborazzi suites to decode bundled Adhkar PNGs
 * synchronously on frame 1 while production Android decodes asynchronously on `Dispatchers.IO`.
 */
val LocalAdhkarSyncImageLoad = androidx.compose.runtime.staticCompositionLocalOf { false }

/**
 * Remembers and loads a bundled Adhkar Bento PNG. Returns cache hits immediately, decodes
 * synchronously when [LocalAdhkarSyncImageLoad] or [loadSynchronously] is true, and decodes
 * off-main on `Dispatchers.IO` in production.
 */
@Composable
fun rememberAdhkarIllustration(
    key: String?,
    assetsRootDir: File? = null,
    loadSynchronously: Boolean = LocalAdhkarSyncImageLoad.current,
): ImageBitmap? {
    val context = LocalContext.current
    if (key.isNullOrBlank()) return null
    val initial = remember(key, assetsRootDir, loadSynchronously) {
        if (loadSynchronously) {
            AdhkarAssets.loadIllustrationBitmapSync(context, key, assetsRootDir)
        } else {
            AdhkarAssets.cachedIllustrationBitmap(context, key, assetsRootDir)
        }
    }
    var bitmap by remember(key, assetsRootDir, loadSynchronously) { mutableStateOf(initial) }
    LaunchedEffect(key, assetsRootDir, loadSynchronously) {
        if (bitmap == null) {
            val loaded = withContext(Dispatchers.IO) {
                AdhkarAssets.loadIllustrationBitmapSync(context, key, assetsRootDir)
            }
            withContext(Dispatchers.Main.immediate) {
                bitmap = loaded
            }
        }
    }
    return bitmap
}

/** Parses `#RRGGBB` or `#AARRGGBB` hex colors from Rust models cleanly without crashing. */
internal fun parseHexColor(hex: String?, fallback: Color): Color {
    val clean = hex?.trim()?.removePrefix("#") ?: return fallback
    val value = clean.toLongOrNull(16) ?: return fallback
    return when (clean.length) {
        6 -> Color(0xFF000000L or value)
        8 -> Color(value)
        else -> fallback
    }
}
