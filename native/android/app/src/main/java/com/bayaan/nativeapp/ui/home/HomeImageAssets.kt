package com.bayaan.nativeapp.ui.home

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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File
import java.io.InputStream
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Controls whether [rememberHomeReciterBitmap] and [rememberHomeAdhkarBitmap] decode synchronously
 * on first composition (`true` strictly for deterministic Roborazzi snapshot tests; `false` in
 * production so disk/asset directory scans and `BitmapFactory` decoding strictly run off-main).
 */
internal val LocalHomeSyncImageLoad = staticCompositionLocalOf { false }

/**
 * Thin Android local image resolver matching `develop-ref/utils/reciterImageKey.ts`,
 * `utils/reciterImageLookup.ts`, `components/ReciterImage.tsx`, and bundled `adhkar-images/`.
 *
 * Provides the bundled reciter portraits staged under `filesDir/bayaan_data/reciter-images/` or APK
 * `assets/reciter-images/`. [HomeReciterPortrait] shows them until the catalogue photo has loaded.
 */
internal object HomeImageAssets {

    private const val BITMAP_CACHE_BYTES = 32 * 1024 * 1024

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
    private val adhkarIndex = ConcurrentHashMap<String, LocalImageSource>()
    private val bitmapCache = object : LruCache<String, ImageBitmap>(BITMAP_CACHE_BYTES) {
        override fun sizeOf(key: String, value: ImageBitmap): Int = value.width * value.height * 4
    }
    private var memoryCallbacksRegistered = false

    /** Frees the decoded photos when the app goes to the background or the system runs out of memory. */
    internal val memoryCallbacks = object : ComponentCallbacks2 {
        override fun onTrimMemory(level: Int) {
            if (level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) bitmapCache.evictAll()
        }

        @Deprecated("Deprecated in Java")
        override fun onLowMemory() = bitmapCache.evictAll()

        override fun onConfigurationChanged(newConfig: Configuration) = Unit
    }

    /** Exact `reciterImageKey.ts` normalization. */
    fun normalizeReciterImageKey(name: String): String {
        val raw = name
            .trim()
            .lowercase()
            .replace(WHITESPACE, "-")
            .replace(NON_ALNUM_DASH, "")
            .replace(MULTI_DASH, "-")
            .trim('-')
        return RECITER_KEY_ALIASES[raw] ?: raw
    }

    private fun ensureIndexed(context: Context) {
        val root = File(context.filesDir, "bayaan_data")
        val rootKey = "${root.absolutePath}:${root.exists()}"
        if (cachedRootKey == rootKey && (reciterIndex.isNotEmpty() || adhkarIndex.isNotEmpty())) {
            return
        }
        synchronized(this) {
            if (cachedRootKey == rootKey && (reciterIndex.isNotEmpty() || adhkarIndex.isNotEmpty())) {
                return
            }
            if (!memoryCallbacksRegistered) {
                context.applicationContext.registerComponentCallbacks(memoryCallbacks)
                memoryCallbacksRegistered = true
            }
            reciterIndex.clear()
            adhkarIndex.clear()

            // Index APK assets first, then let extracted filesDir/bayaan_data override if present.
            runCatching { context.assets.list("reciter-images") }.getOrNull()?.forEach { fileName ->
                val base = fileName.substringBeforeLast('.')
                val key = normalizeReciterImageKey(base)
                if (key.isNotEmpty()) {
                    reciterIndex[key] = LocalImageSource.AssetPath("reciter-images/$fileName")
                }
            }
            File(root, "reciter-images").listFiles()?.forEach { file ->
                if (file.isFile && file.length() > 0L) {
                    val base = file.nameWithoutExtension
                    val key = normalizeReciterImageKey(base)
                    if (key.isNotEmpty()) {
                        reciterIndex[key] = LocalImageSource.DiskFile(file)
                    }
                }
            }

            runCatching { context.assets.list("adhkar-images") }.getOrNull()?.forEach { fileName ->
                val base = fileName.substringBeforeLast('.').lowercase()
                if (base.isNotEmpty()) {
                    adhkarIndex[base] = LocalImageSource.AssetPath("adhkar-images/$fileName")
                }
            }
            File(root, "adhkar-images").listFiles()?.forEach { file ->
                if (file.isFile && file.length() > 0L) {
                    val base = file.nameWithoutExtension.lowercase()
                    if (base.isNotEmpty()) {
                        adhkarIndex[base] = LocalImageSource.DiskFile(file)
                    }
                }
            }

            cachedRootKey = rootKey
        }
    }

    /** Cache-only lookup that never triggers disk I/O or `BitmapFactory` on the calling thread. */
    fun cachedReciterLocalBitmap(
        reciterName: String?,
        reciterSlug: String? = null,
    ): ImageBitmap? {
        val candidates = listOfNotNull(
            reciterName?.takeIf { it.isNotBlank() }?.let(::normalizeReciterImageKey),
            reciterSlug?.takeIf { it.isNotBlank() }?.let(::normalizeReciterImageKey),
        )
        val source = candidates.firstNotNullOfOrNull { reciterIndex[it] } ?: return null
        return bitmapCache[sourceCacheKey(source)]
    }

    /** Cache-only lookup for bundled Adhkar illustrations (zero disk/asset I/O). */
    fun cachedAdhkarIllustrationBitmap(illustrationKey: String?): ImageBitmap? {
        if (illustrationKey.isNullOrBlank()) return null
        val source = adhkarIndex[illustrationKey.lowercase()] ?: return null
        return bitmapCache[sourceCacheKey(source)]
    }

    /** Resolves a local bundled bitmap for [reciterName] / [reciterSlug] (call off-main in production). */
    fun loadReciterLocalBitmap(
        context: Context,
        reciterName: String?,
        reciterSlug: String? = null,
    ): ImageBitmap? {
        ensureIndexed(context)
        val candidates = listOfNotNull(
            reciterName?.takeIf { it.isNotBlank() }?.let(::normalizeReciterImageKey),
            reciterSlug?.takeIf { it.isNotBlank() }?.let(::normalizeReciterImageKey),
        )
        val source = candidates.firstNotNullOfOrNull { reciterIndex[it] } ?: return null
        return decodeSource(context, source)
    }

    /**
     * Resolves a local bundled Adhkar illustration bitmap using the Rust-provided key
     * (`FfiAdhkarIllustrationSet.darkKey` / `lightKey`, e.g. `"morning-adhkar-dark"`).
     */
    fun loadAdhkarIllustrationBitmap(
        context: Context,
        illustrationKey: String?,
    ): ImageBitmap? {
        if (illustrationKey.isNullOrBlank()) return null
        ensureIndexed(context)
        val source = adhkarIndex[illustrationKey.lowercase()] ?: return null
        return decodeSource(context, source)
    }

    private fun sourceCacheKey(source: LocalImageSource): String = when (source) {
        is LocalImageSource.DiskFile -> "file:${source.file.absolutePath}"
        is LocalImageSource.AssetPath -> "asset:${source.assetPath}"
    }

    /** Largest power of two that keeps the shorter side of a [width] x [height] photo at [target] px or more. */
    internal fun sampleSizeFor(width: Int, height: Int, target: Int = 512): Int {
        var sample = 1
        while (minOf(width, height) / (sample * 2) >= target) sample *= 2
        return sample
    }

    private fun decodeSource(context: Context, source: LocalImageSource): ImageBitmap? {
        val cacheKey = sourceCacheKey(source)
        bitmapCache[cacheKey]?.let { return it }
        val decoded = runCatching {
            fun open(): InputStream = when (source) {
                is LocalImageSource.DiskFile -> source.file.inputStream()
                is LocalImageSource.AssetPath -> context.assets.open(source.assetPath)
            }
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            open().use { BitmapFactory.decodeStream(it, null, options) }
            options.inSampleSize = sampleSizeFor(options.outWidth, options.outHeight)
            options.inJustDecodeBounds = false
            open().use { BitmapFactory.decodeStream(it, null, options) }?.asImageBitmap()
        }.getOrNull() ?: return null
        bitmapCache.put(cacheKey, decoded)
        return decoded
    }

    /** Clears in-memory asset indices & decoded bitmaps (used by tests staging fresh assets). */
    fun clearCache() {
        synchronized(this) {
            cachedRootKey = null
            reciterIndex.clear()
            adhkarIndex.clear()
            bitmapCache.evictAll()
        }
    }
}

/**
 * Parses a `#RGB`, `#RRGGBB`, or `#AARRGGBB` hex string safely into a Compose [Color].
 */
internal fun parseHexColor(hex: String?, fallback: Color = Color(0xFF4F46E5)): Color {
    val clean = hex?.trim()?.removePrefix("#").orEmpty()
    val parsed = when (clean.length) {
        3 -> {
            val r = "${clean[0]}${clean[0]}"
            val g = "${clean[1]}${clean[1]}"
            val b = "${clean[2]}${clean[2]}"
            "FF$r$g$b".toLongOrNull(16)
        }
        6 -> "FF$clean".toLongOrNull(16)
        8 -> clean.toLongOrNull(16)
        else -> null
    }
    return parsed?.let { Color(it) } ?: fallback
}

/**
 * Off-main bundled reciter portrait loader (falls back to synchronous decode strictly when
 * [LocalHomeSyncImageLoad] is enabled in Roborazzi visual snapshot tests).
 */
@Composable
internal fun rememberHomeReciterBitmap(
    reciterName: String?,
    reciterSlug: String? = null,
): ImageBitmap? {
    val context = LocalContext.current
    val syncLoad = LocalHomeSyncImageLoad.current
    if (syncLoad) {
        return remember(reciterName, reciterSlug, context) {
            HomeImageAssets.loadReciterLocalBitmap(
                context = context,
                reciterName = reciterName,
                reciterSlug = reciterSlug,
            )
        }
    }
    var bitmap by remember(reciterName, reciterSlug) {
        mutableStateOf(
            HomeImageAssets.cachedReciterLocalBitmap(
                reciterName = reciterName,
                reciterSlug = reciterSlug,
            ),
        )
    }
    LaunchedEffect(reciterName, reciterSlug, context) {
        if (bitmap == null && (!reciterName.isNullOrBlank() || !reciterSlug.isNullOrBlank())) {
            val loaded = withContext(Dispatchers.IO) {
                HomeImageAssets.loadReciterLocalBitmap(
                    context = context,
                    reciterName = reciterName,
                    reciterSlug = reciterSlug,
                )
            }
            withContext(Dispatchers.Main.immediate) {
                bitmap = loaded
            }
        }
    }
    return bitmap
}

/**
 * Off-main bundled Adhkar illustration loader (synchronous strictly under [LocalHomeSyncImageLoad]
 * in deterministic Roborazzi visual snapshot tests).
 */
@Composable
internal fun rememberHomeAdhkarBitmap(illustrationKey: String?): ImageBitmap? {
    val context = LocalContext.current
    val syncLoad = LocalHomeSyncImageLoad.current
    if (illustrationKey.isNullOrBlank()) return null
    if (syncLoad) {
        return remember(illustrationKey, context) {
            HomeImageAssets.loadAdhkarIllustrationBitmap(context, illustrationKey)
        }
    }
    var bitmap by remember(illustrationKey) {
        mutableStateOf(HomeImageAssets.cachedAdhkarIllustrationBitmap(illustrationKey))
    }
    LaunchedEffect(illustrationKey, context) {
        if (bitmap == null) {
            val loaded = withContext(Dispatchers.IO) {
                HomeImageAssets.loadAdhkarIllustrationBitmap(context, illustrationKey)
            }
            withContext(Dispatchers.Main.immediate) {
                bitmap = loaded
            }
        }
    }
    return bitmap
}

/**
 * Production reciter portrait composable matching `develop-ref/components/ReciterImage.tsx`:
 * the catalogue photo at `imageUrl` (Coil [AsyncImage]) covers a base layer, so the base shows while
 * the photo loads and when it cannot be loaded. The base is the bundled portrait, decoded off-main,
 * or the outlined profile icon over `colors.card` when none is bundled.
 */
@Composable
internal fun HomeReciterPortrait(
    reciterName: String?,
    reciterSlug: String? = null,
    imageUrl: String? = null,
    modifier: Modifier = Modifier,
    placeholderIconSize: Dp = 28.dp,
    contentDescription: String? = null,
) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val localBitmap = rememberHomeReciterBitmap(
        reciterName = reciterName,
        reciterSlug = reciterSlug,
    )
    val remoteUrl = remember(imageUrl) {
        imageUrl?.trim()?.takeIf { url ->
            url.startsWith("https://", ignoreCase = true) || url.startsWith("http://", ignoreCase = true)
        }
    }

    Box(
        modifier = modifier.background(colors.card),
        contentAlignment = Alignment.Center,
    ) {
        if (localBitmap != null) {
            Image(
                bitmap = localBitmap,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("home_portrait_local"),
            )
        } else {
            Icon(
                imageVector = ProfileOutlineVector,
                contentDescription = contentDescription,
                tint = colors.light,
                modifier = Modifier
                    .size(placeholderIconSize)
                    .testTag("home_portrait_placeholder"),
            )
        }
        if (remoteUrl != null) {
            // The base layer carries the description, so TalkBack does not read it twice.
            AsyncImage(
                model = ImageRequest.Builder(context)
                    .data(remoteUrl)
                    .crossfade(true)
                    .build(),
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("home_portrait_remote"),
            )
        }
    }
}
