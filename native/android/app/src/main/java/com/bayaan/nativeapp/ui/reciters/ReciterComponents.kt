package com.bayaan.nativeapp.ui.reciters

import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import coil.compose.AsyncImage
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAvailableRewayatChip
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.core.models.RecitationStyle
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File
import java.io.InputStream
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Controls whether [ReciterPortrait] decodes local bundled portraits synchronously on first
 * composition (`true` strictly in deterministic Roborazzi snapshot tests; `false` in production
 * so directory indexing and `BitmapFactory` decoding run strictly off-main, `R2-m4`).
 */
internal val LocalReciterSyncImageLoad = staticCompositionLocalOf { false }

/** Authoritative favorite gold star tint (`#FFD700` from `VISUAL_SPEC_M5_M6_M7.json`). */
val FavoriteGoldColor: Color = Color(0xFFFFD700)

/** Returns locale-appropriate reciter display name (`nameArabic` in Arabic RTL when present). */
fun reciterLocalizedName(reciter: FfiCatalogReciter, isRtl: Boolean): String =
    if (isRtl && !reciter.nameArabic.isNullOrBlank()) reciter.nameArabic!! else reciter.name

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
 * Resolves a localized short Rewayah label via Rust `BayaanEngine` (`resolveRewayatInput` /
 * `resolveRewayahSlug`) and verified `content:rewayah.short.<id>` i18n keys (`B-01`, `A5B-V04`),
 * preventing untranslated English `"Hafs"` / `"Warsh"` leaks in Arabic RTL.
 */
fun localizedRewayahShortName(
    rawName: String?,
    slug: String?,
    fallbackDisplayName: String,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String {
    if (engine != null) {
        val candidates = listOfNotNull(
            rawName?.takeIf { it.isNotBlank() },
            slug?.takeIf { it.isNotBlank() },
            fallbackDisplayName.takeIf { it.isNotBlank() },
        )
        for (candidate in candidates) {
            val canonical = runCatching { engine.resolveRewayatInput(candidate) }.getOrNull()
            if (canonical != null) {
                val cid = canonical.canonicalRewayahId?.takeIf { it.isNotBlank() }
                if (cid != null) {
                    val i18nKey = "content:rewayah.short.$cid"
                    val translated = strings.get(i18nKey)
                    if (translated != i18nKey && translated.isNotBlank()) {
                        return translated
                    }
                }
                val entryLabel = if (strings.isRtl && canonical.displayNameAr.isNotBlank()) {
                    canonical.displayNameAr
                } else {
                    canonical.displayName
                }
                if (entryLabel.isNotBlank()) return entryLabel
            }
        }
        for (candidate in candidates) {
            val tax = runCatching { engine.resolveRewayahSlug(candidate) }.getOrNull()
            if (tax != null) {
                val taxLabel = if (strings.isRtl && tax.shortNameArabic.isNotBlank()) {
                    tax.shortNameArabic
                } else {
                    tax.shortNameEn
                }
                if (taxLabel.isNotBlank()) return taxLabel
            }
        }
    }
    return fallbackDisplayName
}

fun localizedRewayahShortName(
    stream: FfiCatalogRewayahStream,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String = localizedRewayahShortName(
    rawName = stream.rawName,
    slug = stream.slug,
    fallbackDisplayName = stream.displayName,
    engine = engine,
    strings = strings,
)

private val NUMBERED_STYLE = Regex("^([a-z]+)\\s*(\\d+)$", RegexOption.IGNORE_CASE)

/**
 * Resolves the localized recitation style label (`Murattal` / `مرتل`, `Mojawwad` / `مجوّد`, etc.)
 * via verified `content:recitation.styles.*` keys (`ReciterProfile.tsx:1027-1034`). A numbered
 * style ("murattal 2") keeps its number, which is all that tells two recordings apart.
 */
fun localizedRecitationStyle(
    style: RecitationStyle,
    rawStyle: String?,
    strings: BayaanStrings,
): String? {
    val numbered = NUMBERED_STYLE.matchEntire(rawStyle?.trim().orEmpty())
    val key = when (style) {
        RecitationStyle.MURATTAL -> "content:recitation.styles.murattal"
        RecitationStyle.MUJAWWAD -> "content:recitation.styles.mojawwad"
        RecitationStyle.MUALLIM -> "content:recitation.styles.molim"
        RecitationStyle.HADR -> "content:recitation.styles.hadr"
        RecitationStyle.UNKNOWN -> {
            val norm = (numbered?.groupValues?.get(1) ?: rawStyle?.trim()).orEmpty().lowercase(Locale.ROOT)
            when {
                norm.startsWith("murattal") -> "content:recitation.styles.murattal"
                norm == "mojawwad" || norm == "mujawwad" -> "content:recitation.styles.mojawwad"
                norm == "molim" || norm == "muallim" -> "content:recitation.styles.molim"
                norm == "hadr" -> "content:recitation.styles.hadr"
                else -> null
            }
        }
    } ?: return null
    val resolved = strings.get(key).takeIf { it != key && it.isNotBlank() } ?: return null
    val number = numbered?.groupValues?.get(2)?.toIntOrNull() ?: return resolved
    return "$resolved ${strings.formatNumber(number)}"
}

/**
 * Formats a Rewayah tab label matching `ReciterProfile.tsx:1022-1038`:
 * `"<LocalizedShortRewayah> · <LocalizedStyle>"` (e.g. `"Warsh · Murattal"` / `"حفص · مرتل"`).
 */
fun localizedRewayahTabLabel(
    stream: FfiCatalogRewayahStream,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String {
    val shortName = localizedRewayahShortName(stream, engine, strings)
    val styleLabel = localizedRecitationStyle(stream.style, stream.rawStyle, strings)
    return if (!styleLabel.isNullOrBlank()) "$shortName · $styleLabel" else shortName
}

/**
 * Formats a reciter browse card subtitle matching `BrowseReciterCard.tsx:162-165, 194-198`:
 * pluralized `"N rewayat available"` when multiple distinct rewayat exist, or the localized single
 * Rewayah short name when one rewayah exists.
 */
fun localizedBrowseRewayatSubtitle(
    reciter: FfiCatalogReciter,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String {
    val uniqueNames = reciter.rewayat
        .map { it.rawName.ifBlank { it.displayName } }
        .filter { it.isNotBlank() }
        .toSet()
    return when {
        uniqueNames.size > 1 -> strings.plural(
            key = "home:reciterCard.rewayatAvailable",
            count = uniqueNames.size.toLong(),
        )
        reciter.rewayat.isNotEmpty() -> localizedRewayahShortName(
            stream = reciter.rewayat.first(),
            engine = engine,
            strings = strings,
        )
        else -> ""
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
                contentDescription = displayName,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            ReciterPlaceholderIcon(tint = colors.light, size = iconSize)
        }
        if (validUrl != null) {
            AsyncImage(
                model = validUrl,
                contentDescription = displayName,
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

/**
 * Authoritative Reciter Browse Card matching `develop-ref/components/browse/BrowseReciterCard.tsx`:
 * - Clean two-part vertical card (`borderRadius = 14dp`, `text@4%` fill, `1dp text@6%` border):
 *   unscrimmed [ReciterPortrait] above a dedicated caption band showing 1-line localized reciter
 *   name + 1-line localized Rewayat subtitle (NO dark gradient scrim or overlaid white text!).
 * - Phone: `1 : 1.2` total card aspect ratio, `11sp SemiBold` name + `9sp Regular` subtitle.
 * - Tablet: square portrait art over a `52dp` caption band (`14sp SemiBold` + `12sp Regular`).
 */
@Composable
fun BrowseReciterCard(
    reciter: FfiCatalogReciter,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    isTablet: Boolean = false,
    @Suppress("UNUSED_PARAMETER") isFavorite: Boolean = false,
    showPlayBadge: Boolean = false,
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val displayName = reciterLocalizedName(reciter, strings.isRtl)
    val rewayatSubtitle = remember(reciter.rewayat, resolvedEngine, strings) {
        localizedBrowseRewayatSubtitle(reciter, resolvedEngine, strings)
    }
    val cardShape = RoundedCornerShape(14.dp)

    val containerModifier = if (isTablet) {
        modifier.fillMaxWidth()
    } else {
        modifier
            .fillMaxWidth()
            .aspectRatio(1f / 1.2f)
    }

    Column(
        modifier = containerModifier
            .clip(cardShape)
            .background(colors.text(0.04f))
            .border(1.dp, colors.text(0.06f), cardShape)
            .clickable(onClick = onClick),
    ) {
        Box(
            modifier = if (isTablet) {
                Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f)
            } else {
                Modifier
                    .fillMaxWidth()
                    .weight(1f)
            },
        ) {
            ReciterPortrait(
                imageUrl = reciter.imageUrl,
                reciterName = reciter.name,
                displayName = displayName,
                shape = RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp),
                iconSize = 40.dp,
                modifier = Modifier.fillMaxSize(),
            )
            if (showPlayBadge) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(8.dp)
                        .size(32.dp)
                        .clip(CircleShape)
                        .background(colors.text),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Play,
                        contentDescription = bayaanString("common:actions.play"),
                        tint = colors.background,
                        modifier = Modifier.size(13.dp),
                    )
                }
            }
        }

        Column(
            modifier = if (isTablet) {
                Modifier
                    .fillMaxWidth()
                    .height(52.dp)
                    .padding(horizontal = 10.dp, vertical = 8.dp)
            } else {
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 6.dp)
            },
            verticalArrangement = Arrangement.spacedBy(if (isTablet) 2.dp else 1.dp),
        ) {
            Text(
                text = displayName,
                style = type.style(
                    size = if (isTablet) 14f else 11f,
                    weight = FontWeight.SemiBold,
                    lineHeight = if (isTablet) 18f else 14f,
                    letterSpacing = if (isTablet) 0.sp else (-0.2).sp,
                ),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (rewayatSubtitle.isNotBlank()) {
                Text(
                    text = rewayatSubtitle,
                    style = type.style(
                        size = if (isTablet) 12f else 9f,
                        weight = FontWeight.Normal,
                        lineHeight = if (isTablet) 16f else 12f,
                    ),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/**
 * Horizontal Rewayat tab bar strictly matching `develop-ref/components/reciter-profile/components/RewayatTabBar.tsx`:
 * - Forced LTR layout direction (`forceLTR`) so tab order and swipe physics stay deterministic.
 * - Tab 0 = `player:reciterProfile.myUploads`, Tabs `1..N` = localized `"<Rewayah> · <Style>"`
 *   labels from Rust-sorted Rewayat streams (`B-01`, `A5B-V04`).
 * - NO bottom hairline divider; `13sp` typography, `12dp` tab horizontal padding, `4dp` gap,
 *   and active indicator width dynamically sized to `80%` of each tab's measured width.
 */
@Composable
fun RewayatTabBar(
    rewayat: List<FfiCatalogRewayahStream>,
    selectedTabIndex: Int,
    onSelectTab: (Int) -> Unit,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val strings = LocalBayaanStrings.current
    val scrollState = rememberScrollState()
    val myUploadsLabel = bayaanString("player:reciterProfile.myUploads")

    // Left edge and width of each tab inside the padded row, in pixels.
    val tabBounds = remember { mutableStateMapOf<Int, Pair<Int, Int>>() }
    var hasCentered by remember { mutableStateOf(false) }
    val selectedBounds = tabBounds[selectedTabIndex]
    val paddingPx = with(LocalDensity.current) { horizontalPadding.roundToPx() }
    fun measured(index: Int) = Modifier.onPlaced { coordinates ->
        val bounds = coordinates.positionInParent().x.roundToInt() to coordinates.size.width
        if (tabBounds[index] != bounds) tabBounds[index] = bounds
    }

    // The selected tab is brought to the middle (`RewayatTabBar.tsx` "Auto-center active tab").
    LaunchedEffect(selectedTabIndex, selectedBounds, scrollState.viewportSize) {
        val (left, width) = selectedBounds ?: return@LaunchedEffect
        val viewport = scrollState.viewportSize
        if (viewport <= 0) return@LaunchedEffect
        val target = (paddingPx + left + width / 2 - viewport / 2).coerceIn(0, scrollState.maxValue)
        if (hasCentered) {
            scrollState.animateScrollTo(target)
        } else {
            hasCentered = true
            scrollState.scrollTo(target)
        }
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row(
            modifier = modifier
                .fillMaxWidth()
                .horizontalScroll(scrollState)
                .padding(horizontal = horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.Bottom,
        ) {
            // Tab 0: My Uploads
            RewayatTabItem(
                label = myUploadsLabel,
                selected = selectedTabIndex == 0,
                onClick = { onSelectTab(0) },
                modifier = measured(0),
            )
            // Tabs 1..N: Rewayat streams from Rust sortReciterRewayatForProfile
            rewayat.forEachIndexed { idx, stream ->
                val tabIndex = idx + 1
                val label = remember(stream.id, stream.rawName, stream.style, resolvedEngine, strings) {
                    localizedRewayahTabLabel(stream, resolvedEngine, strings)
                }
                RewayatTabItem(
                    label = label,
                    selected = selectedTabIndex == tabIndex,
                    onClick = { onSelectTab(tabIndex) },
                    modifier = measured(tabIndex),
                )
            }
        }
    }
}

@Composable
private fun RewayatTabItem(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val indicatorColor = colors.text

    // A5B-R2-V01: Draw the 80%-width underline in drawBehind so tab layout width stays strictly
    // `textWidth + 24dp` with zero measurement/recomposition feedback loop (RewayatTabBar.tsx:78-80,214-245).
    Box(
        modifier = modifier
            .clickable(onClick = onClick)
            .drawBehind {
                if (selected) {
                    val indicatorWidth = size.width * 0.8f
                    val indicatorHeight = 2.5.dp.toPx()
                    val bottomInset = 2.dp.toPx()
                    val cornerRadius = 2.dp.toPx()
                    drawRoundRect(
                        color = indicatorColor,
                        topLeft = Offset(
                            x = (size.width - indicatorWidth) / 2f,
                            y = size.height - bottomInset - indicatorHeight,
                        ),
                        size = Size(indicatorWidth, indicatorHeight),
                        cornerRadius = CornerRadius(cornerRadius, cornerRadius),
                    )
                }
            }
            .padding(horizontal = 12.dp)
            .padding(top = 10.dp, bottom = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = type.style(13f, if (selected) FontWeight.Bold else FontWeight.Medium),
            color = if (selected) colors.text else colors.textSecondary,
            maxLines = 1,
        )
    }
}

/** Filter state passed into [ReciterFilterModal] and mapped directly to Rust `FfiBrowseRecitersFilter`. */
@Immutable
data class ReciterAdvancedFilters(
    val styles: Set<String> = emptySet(),
    val rewayatKeys: Set<String> = emptySet(),
    val sortBy: FfiReciterBrowseSortMode = FfiReciterBrowseSortMode.ALPHABETICAL,
) {
    val activeCount: Int
        get() = styles.size + rewayatKeys.size + if (sortBy == FfiReciterBrowseSortMode.FAVORITES) 1 else 0
}

private data class StyleOption(val value: String, val labelKey: String)

private val RECITATION_STYLE_OPTIONS = listOf(
    StyleOption("mojawwad", "common:styles.mojawwad"),
    StyleOption("molim", "common:styles.molim"),
    StyleOption("murattal", "common:styles.murattal"),
)

/**
 * Filter Modal matching `develop-ref/components/browse/FilterModal.tsx`:
 * - Bottom sheet on phone; centered rounded dialog card on tablets (`width >= 600dp`).
 * - Recitation Styles + Rust `availableRewayatChips()` + pinned Reset / Apply footer.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ReciterFilterModal(
    isTablet: Boolean,
    initialFilters: ReciterAdvancedFilters,
    availableRewayat: List<FfiAvailableRewayatChip>,
    onApply: (ReciterAdvancedFilters) -> Unit,
    onDismiss: () -> Unit,
) {
    var draft by remember(initialFilters) { mutableStateOf(initialFilters) }

    val panelContent: @Composable () -> Unit = {
        FilterModalInner(
            draft = draft,
            availableRewayat = availableRewayat,
            onToggleStyle = { style ->
                draft = draft.copy(
                    styles = if (style in draft.styles) draft.styles - style else draft.styles + style,
                )
            },
            onToggleRewayah = { key ->
                draft = draft.copy(
                    rewayatKeys = if (key in draft.rewayatKeys) {
                        draft.rewayatKeys - key
                    } else {
                        draft.rewayatKeys + key
                    },
                )
            },
            onReset = {
                draft = ReciterAdvancedFilters(sortBy = FfiReciterBrowseSortMode.ALPHABETICAL)
            },
            onApply = {
                onApply(draft)
                onDismiss()
            },
            onClose = onDismiss,
        )
    }

    if (isTablet) {
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(
                shape = RoundedCornerShape(20.dp),
                color = Bayaan.colors.background,
                border = BorderStroke(1.dp, Bayaan.colors.hairline),
                modifier = Modifier
                    .widthIn(min = 420.dp, max = 560.dp)
                    .heightIn(max = 640.dp)
                    .padding(24.dp),
            ) {
                panelContent()
            }
        }
    } else {
        BayaanModalSheet(onDismiss = onDismiss) {
            Box(modifier = Modifier.heightIn(max = 560.dp)) {
                panelContent()
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FilterModalInner(
    draft: ReciterAdvancedFilters,
    availableRewayat: List<FfiAvailableRewayatChip>,
    onToggleStyle: (String) -> Unit,
    onToggleRewayah: (String) -> Unit,
    onReset: () -> Unit,
    onApply: () -> Unit,
    onClose: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current

    Column(modifier = Modifier.fillMaxWidth()) {
        // Header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = bayaanString("home:filters.title"),
                style = type.style(18f, FontWeight.SemiBold),
                color = colors.text,
            )
            IconButton(onClick = onClose) {
                Icon(
                    imageVector = A5FeatherIcons.Close,
                    contentDescription = bayaanString("common:actions.close"),
                    tint = colors.text,
                    modifier = Modifier.size(20.dp),
                )
            }
        }

        HorizontalDivider(color = colors.hairline)

        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            // Section 1: Recitation Styles
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = bayaanString("home:filters.recitationStyles"),
                    style = type.style(15.5f, FontWeight.Medium),
                    color = colors.text,
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    RECITATION_STYLE_OPTIONS.forEach { option ->
                        val selected = option.value in draft.styles
                        FilterOptionChip(
                            label = bayaanString(option.labelKey),
                            selected = selected,
                            onClick = { onToggleStyle(option.value) },
                        )
                    }
                }
            }

            // Section 2: Rewayat Types strictly from Rust availableRewayatChips()
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = bayaanString("home:filters.rewayatTypes"),
                    style = type.style(15.5f, FontWeight.Medium),
                    color = colors.text,
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    availableRewayat.forEach { chip ->
                        val selected = chip.key in draft.rewayatKeys
                        val label = if (strings.isRtl) chip.labelAr else chip.labelEn
                        FilterOptionChip(
                            label = label,
                            selected = selected,
                            onClick = { onToggleRewayah(chip.key) },
                        )
                    }
                }
            }
        }

        HorizontalDivider(color = colors.hairline)

        // Pinned Reset / Apply Footer
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(top = 14.dp, bottom = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Surface(
                onClick = onReset,
                shape = RoundedCornerShape(12.dp),
                color = Color.Transparent,
                border = BorderStroke(1.dp, colors.border.copy(alpha = 0.25f)),
                modifier = Modifier.weight(1f),
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = bayaanString("common:actions.reset"),
                        style = type.style(15f, FontWeight.Medium),
                        color = colors.text,
                    )
                }
            }
            Surface(
                onClick = onApply,
                shape = RoundedCornerShape(12.dp),
                color = colors.text(0.92f),
                modifier = Modifier.weight(2f),
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = bayaanString("common:actions.apply"),
                        style = type.style(15f, FontWeight.SemiBold),
                        color = colors.background,
                    )
                }
            }
        }
    }
}

@Composable
private fun FilterOptionChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(16.dp),
        color = if (selected) colors.text(0.10f) else colors.text(0.04f),
        border = BorderStroke(
            width = 1.dp,
            color = if (selected) colors.text(0.20f) else colors.text(0.06f),
        ),
    ) {
        Text(
            text = label,
            style = type.style(13.5f, if (selected) FontWeight.SemiBold else FontWeight.Normal),
            color = if (selected) colors.text else colors.textSecondary,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
        )
    }
}
