package com.bayaan.nativeapp.ui.reciters

import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File
import java.io.InputStream
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Controls whether [ReciterPortrait] decodes local bundled portraits synchronously on first
 * composition (`true` strictly in deterministic Roborazzi snapshot tests; `false` in production
 * so directory indexing and `BitmapFactory` decoding run strictly off-main, `R2-m4`).
 */
internal val LocalReciterSyncImageLoad = staticCompositionLocalOf { false }

private const val PORTRAIT_TARGET_PX = 512
private const val PORTRAIT_CACHE_MAX_KB = 32L * 1024L

/** The largest power of two that leaves the shorter side of a portrait at least [target] pixels. */
internal fun portraitSampleSize(width: Int, height: Int, target: Int = PORTRAIT_TARGET_PX): Int {
    val shorter = minOf(width, height)
    var sample = 1
    while (shorter / (sample * 2) >= target) sample *= 2
    return sample
}

/** 32 MB, or an eighth of the heap on a small device. */
private fun portraitCacheBudgetKb(): Int =
    minOf(PORTRAIT_CACHE_MAX_KB, Runtime.getRuntime().maxMemory() / 1024L / 8L).toInt().coerceAtLeast(1)

/**
 * Bundled local reciter portrait resolver matching `develop-ref/utils/reciterImageKey.ts`,
 * `utils/reciterImageLookup.ts`, and `components/ReciterImage.tsx`.
 *
 * Indexes portraits staged under APK `assets/reciter-images/` and extracted
 * `filesDir/bayaan_data/reciter-images/` so portraits render immediately offline and in
 * Roborazzi snapshots with zero network dependency.
 */
object ReciterPortraitAssets {
    private val NON_ALNUM_DASH = Regex("[^a-z0-9-]")
    private val MULTI_DASH = Regex("-+")
    private val WHITESPACE = Regex("\\s+")

    /** Exact key aliases matching `develop-ref/utils/reciterImageKey.ts`. */
    private val RECITER_KEY_ALIASES: Map<String, String> = mapOf(
        "mahmood-alsheimy" to "mahmoud-el-sheimy",
    )

    private sealed interface LocalImageSource {
        data class DiskFile(val file: File) : LocalImageSource
        data class AssetPath(val assetPath: String) : LocalImageSource
    }

    @Volatile
    private var cachedRootKey: String? = null
    private val reciterIndex = ConcurrentHashMap<String, LocalImageSource>()
    private val bitmapCache = object : LruCache<String, ImageBitmap>(portraitCacheBudgetKb()) {
        override fun sizeOf(key: String, value: ImageBitmap): Int =
            (value.width * value.height * 4 / 1024).coerceAtLeast(1)
    }
    private var hasMemoryCallbacks = false

    /** Frees the decoded portraits when the app is hidden or the system runs out of memory. */
    internal val memoryCallbacks = object : ComponentCallbacks2 {
        override fun onTrimMemory(level: Int) {
            if (level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) trimMemory()
        }

        @Deprecated("Deprecated in Java")
        override fun onLowMemory() = trimMemory()

        override fun onConfigurationChanged(newConfig: Configuration) = Unit
    }

    /** Drops the decoded bitmaps and keeps the index, so they are decoded again when next shown. */
    fun trimMemory() {
        bitmapCache.evictAll()
    }

    /** Exact `reciterImageKey.ts` normalization. */
    fun normalizeReciterImageKey(name: String): String {
        val raw = name
            .trim()
            .lowercase(Locale.ROOT)
            .replace(WHITESPACE, "-")
            .replace(NON_ALNUM_DASH, "")
            .replace(MULTI_DASH, "-")
            .trim('-')
        return RECITER_KEY_ALIASES[raw] ?: raw
    }

    private fun ensureIndexed(context: Context) {
        registerMemoryCallbacks(context)
        val reciterDir = File(File(context.filesDir, "bayaan_data"), "reciter-images")
        // R2-m4: Avoid per-composition directory listing (`reciterDir.list()`); key solely on path + existence.
        val rootKey = "${reciterDir.absolutePath}:${reciterDir.exists()}"
        if (cachedRootKey == rootKey && reciterIndex.isNotEmpty()) {
            return
        }
        synchronized(this) {
            if (cachedRootKey == rootKey && reciterIndex.isNotEmpty()) {
                return
            }
            reciterIndex.clear()

            runCatching { context.assets.list("reciter-images") }.getOrNull()?.forEach { fileName ->
                val base = fileName.substringBeforeLast('.')
                val key = normalizeReciterImageKey(base)
                if (key.isNotEmpty()) {
                    reciterIndex[key] = LocalImageSource.AssetPath("reciter-images/$fileName")
                }
            }
            reciterDir.listFiles()?.forEach { file ->
                if (file.isFile && file.length() > 0L) {
                    val base = file.nameWithoutExtension
                    val key = normalizeReciterImageKey(base)
                    if (key.isNotEmpty()) {
                        reciterIndex[key] = LocalImageSource.DiskFile(file)
                    }
                }
            }

            cachedRootKey = rootKey
        }
    }

    @Synchronized
    private fun registerMemoryCallbacks(context: Context) {
        if (hasMemoryCallbacks) return
        val app = context.applicationContext ?: return
        app.registerComponentCallbacks(memoryCallbacks)
        hasMemoryCallbacks = true
    }

    /** Memory-only O(1) lookup that never performs disk I/O or `BitmapFactory` decoding on the calling thread (`R2-m4`). */
    fun cachedLocalBitmap(vararg candidates: String?): ImageBitmap? {
        val source = candidates
            .asSequence()
            .filterNotNull()
            .filter { it.isNotBlank() }
            .map(::normalizeReciterImageKey)
            .filter { it.isNotEmpty() }
            .firstNotNullOfOrNull { reciterIndex[it] }
            ?: return null
        return bitmapCache.get(sourceCacheKey(source))
    }

    /** Resolves and decodes a bundled local portrait bitmap if staged (call off-main in production). */
    fun loadLocalBitmap(
        context: Context,
        vararg candidates: String?,
    ): ImageBitmap? {
        ensureIndexed(context)
        val source = candidates
            .asSequence()
            .filterNotNull()
            .filter { it.isNotBlank() }
            .map(::normalizeReciterImageKey)
            .filter { it.isNotEmpty() }
            .firstNotNullOfOrNull { reciterIndex[it] }
            ?: return null
        return decodeSource(context, source)
    }

    private fun sourceCacheKey(source: LocalImageSource): String = when (source) {
        is LocalImageSource.DiskFile -> "file:${source.file.absolutePath}"
        is LocalImageSource.AssetPath -> "asset:${source.assetPath}"
    }

    private fun decodeSource(context: Context, source: LocalImageSource): ImageBitmap? {
        val cacheKey = sourceCacheKey(source)
        bitmapCache.get(cacheKey)?.let { return it }
        fun open(): InputStream = when (source) {
            is LocalImageSource.DiskFile -> source.file.inputStream()
            is LocalImageSource.AssetPath -> context.assets.open(source.assetPath)
        }
        val decoded = runCatching {
            // Read the size first: a portrait is never shown large enough to need every pixel.
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            open().use { BitmapFactory.decodeStream(it, null, bounds) }
            val options = BitmapFactory.Options().apply {
                inSampleSize = portraitSampleSize(bounds.outWidth, bounds.outHeight)
            }
            open().use { BitmapFactory.decodeStream(it, null, options) }?.asImageBitmap()
        }.getOrNull() ?: return null
        bitmapCache.put(cacheKey, decoded)
        return decoded
    }

    /** Clears in-memory indices and LRU bitmap cache (used by tests staging fresh assets). */
    fun clearCache() {
        synchronized(this) {
            cachedRootKey = null
            reciterIndex.clear()
            bitmapCache.evictAll()
        }
    }
}

/**
 * Authoritative reciter portrait matching `develop-ref/components/ReciterImage.tsx`:
 * - Immediately paints bundled local headshot (`reciter-images/`) when staged so offline mode and
 *   Roborazzi snapshots render crisp portraits with zero flash.
 * - Overlays remote `imageUrl` via Coil [AsyncImage] when reachable.
 * - Falls back to Bayaan's exact outlined [A5FeatherIcons.ProfileOutline] (`Icons.tsx:147-161`,
 *   `tint = colors.light`) over `colors.card` — NEVER Material `Icons.Filled.Person` or rainbow
 *   initial circles.
 */
@Composable
fun ReciterPortrait(
    imageUrl: String?,
    displayName: String,
    modifier: Modifier = Modifier,
    reciterName: String? = null,
    shape: Shape = RoundedCornerShape(12.dp),
    iconSize: Dp = 28.dp,
    // Null by default: the name is written beside the portrait, so a label would be read twice.
    contentDescription: String? = null,
) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val syncLoad = LocalReciterSyncImageLoad.current
    val validUrl = remember(imageUrl) {
        imageUrl?.trim()?.takeIf { url ->
            url.startsWith("https://", ignoreCase = true) || url.startsWith("http://", ignoreCase = true)
        }
    }
    val localBitmap: ImageBitmap? = if (syncLoad) {
        remember(context, reciterName, displayName) {
            ReciterPortraitAssets.loadLocalBitmap(context, reciterName, displayName)
        }
    } else {
        var asyncBitmap by remember(reciterName, displayName) {
            mutableStateOf(ReciterPortraitAssets.cachedLocalBitmap(reciterName, displayName))
        }
        LaunchedEffect(context, reciterName, displayName) {
            if (asyncBitmap == null && (!reciterName.isNullOrBlank() || displayName.isNotBlank())) {
                withContext(Dispatchers.Main.immediate) {
                    val loaded = withContext(Dispatchers.IO) {
                        ReciterPortraitAssets.loadLocalBitmap(context, reciterName, displayName)
                    }
                    asyncBitmap = loaded
                }
            }
        }
        asyncBitmap
    }

    Box(
        modifier = modifier
            .clip(shape)
            .background(colors.card),
        contentAlignment = Alignment.Center,
    ) {
        if (localBitmap != null) {
            Image(
                bitmap = localBitmap,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            ReciterPlaceholderIcon(tint = colors.light, size = iconSize)
        }
        if (validUrl != null) {
            AsyncImage(
                model = validUrl,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

@Composable
private fun ReciterPlaceholderIcon(tint: Color, size: Dp) {
    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Icon(
            imageVector = A5FeatherIcons.ProfileOutline,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
    }
}
