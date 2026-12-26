package com.bayaan.nativeapp.media.car

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.util.Log
import androidx.core.graphics.PathParser
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.data.download.BayaanOkHttpFactory
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt
import okhttp3.OkHttpClient
import okhttp3.Request

/**
 * Narrow HTTP byte-fetch seam for [CarArtworkProvider] so production uses OkHttp (`>= 4.12.1`)
 * with redirects disabled + 5 MB cap, and JVM/Robolectric tests substitute a deterministic fetcher.
 */
fun interface CarArtworkFetcher {
    fun fetchBytes(url: String): ByteArray?
}

/**
 * Production HTTPS-only artwork fetcher built atop [BayaanOkHttpFactory] (`okhttp >= 4.12.1`
 * security floor):
 * - Strictly refuses non-HTTPS URLs.
 * - Disables HTTP and SSL redirects (`followRedirects(false)`, `followSslRedirects(false)`).
 * - Enforces 10 s connect/read timeouts, 15 s call deadline, and 5 MB response byte cap.
 */
class OkHttpCarArtworkFetcher(
    baseClient: OkHttpClient = BayaanOkHttpFactory.createClient(),
) : CarArtworkFetcher {
    private val client: OkHttpClient = baseClient.newBuilder()
        .followRedirects(false)
        .followSslRedirects(false)
        .connectTimeout(TIMEOUT_MS, TimeUnit.MILLISECONDS)
        .readTimeout(TIMEOUT_MS, TimeUnit.MILLISECONDS)
        .callTimeout(DOWNLOAD_DEADLINE_MS, TimeUnit.MILLISECONDS)
        .build()

    override fun fetchBytes(url: String): ByteArray? {
        if (!CarArtworkKeys.isHttps(url)) return null
        return try {
            val request = Request.Builder().url(url).get().build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful || response.code != 200) return null
                val body = response.body ?: return null
                val declaredLength = body.contentLength()
                if (declaredLength > CarArtworkKeys.MAX_DOWNLOAD_BYTES) return null
                readCapped(body.byteStream())
            }
        } catch (err: Exception) {
            Log.d(TAG, "Artwork download failed for $url: ${err.message}")
            null
        }
    }

    private fun readCapped(input: java.io.InputStream): ByteArray? {
        val out = ByteArrayOutputStream()
        val deadline = SystemClock.elapsedRealtime() + DOWNLOAD_DEADLINE_MS
        val buf = ByteArray(16 * 1024)
        input.use { stream ->
            while (true) {
                val n = stream.read(buf)
                if (n < 0) break
                if (SystemClock.elapsedRealtime() > deadline) return null
                if (out.size() + n > CarArtworkKeys.MAX_DOWNLOAD_BYTES) return null
                out.write(buf, 0, n)
            }
        }
        return out.toByteArray()
    }

    private companion object {
        const val TAG: String = "CarArtworkFetcher"
        const val TIMEOUT_MS: Long = 10_000L
        const val DOWNLOAD_DEADLINE_MS: Long = 15_000L
    }
}

/**
 * Exported, strictly read-only [ContentProvider] serving crisp 256×256 PNG artwork to Android Auto.
 *
 * Security & parity contract (`ANDROID_SPEC.md` §4.3, `A-AU-09`, `VISUAL_SPEC_M8_M9_ANDROID.json`):
 * - Authority: `${applicationId}.bayaancar.artwork`.
 * - Read-only: rejects any `openFile` mode other than `"r"`; `query`/`insert`/`delete`/`update` are no-ops.
 * - Strict path-traversal rejection: rejects `..`, `/`, `\`, null bytes (`\u0000`), percent-encoded
 *   traversal (`%2e`, `%2f`, `%5c`, `%00`), multi-segment URIs, and any invalid key format before
 *   touching disk or network; cache files are always SHA-256 hex filenames verified to stay inside
 *   `<cacheDir>/bayaan-car/artwork/`.
 * - Supports both `.png` (dark/default) and `-light.png` (light) surah cards from `surahArtworkBase`
 *   (defaulting to `https://cdn.thebayaan.com/assets/car/surah/`).
 * - SSRF defense: `url-*` and remote `asset-*` keys are downloaded ONLY when HTTPS and present in
 *   the current snapshot or Now Playing allowlist.
 * - `reciter-<slug>` keys only select a portrait from the index of images shipped with the app.
 * - Bounded 256×256 PNG LRU disk cache (`1,000` files / `50 MB`) at `<cacheDir>/bayaan-car/artwork/`
 *   (protected from Clear Cache via Rust `storageProtectedCacheExclusions()`).
 */
class CarArtworkProvider : ContentProvider() {

    /** Where the files of [ArtworkKey.SharedFile] are: the unpacked bundle, and the cache for the app icon. */
    private class SharedRoots(private val dataDir: File, private val cacheDir: File) {
        private fun rootOf(path: String): File = if (path == CarArtworkKeys.APP_ICON_FILE) cacheDir else dataDir

        fun pathOf(file: File): String? = when (file.parentFile) {
            cacheDir -> file.name
            else -> file.relativeToOrNull(dataDir)?.invariantSeparatorsPath
        }?.takeIf(CarArtworkKeys::isSharedPath)

        /** The canonical check keeps a symbolic link from leading out of the folder. */
        fun fileFor(path: String): File? = runCatching {
            val expected = File(rootOf(path).canonicalFile, path)
            expected.canonicalFile.takeIf { it == expected && it.isFile }
        }.getOrNull()
    }

    override fun onCreate(): Boolean {
        val ctx = context ?: return false
        authority = "${ctx.packageName}$AUTHORITY_SUFFIX"
        reciterImages = CarReciterImages(ctx.assets, ctx.filesDir)
        sharedRoots = SharedRoots(File(ctx.filesDir, UniFfiBayaanNativeEngine.BAYAAN_DATA_DIR), ctx.cacheDir)
        return true
    }

    private fun artworkCacheDir(): File? {
        val ctx = context ?: return null
        return File(ctx.cacheDir, CACHE_SUBDIR).also { it.mkdirs() }
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor? {
        if (mode != "r") return null
        val (keyString, key) = CarArtworkKeys.parseUriKey(uri) ?: return null
        if (key is ArtworkKey.Tile || key is ArtworkKey.Icon) {
            return openTile(key)
        }
        if (key is ArtworkKey.SharedFile) {
            val picture = sharedRoots?.fileFor(key.path) ?: return null
            return runCatching { ParcelFileDescriptor.open(picture, ParcelFileDescriptor.MODE_READ_ONLY) }.getOrNull()
        }
        val ctx = context ?: return null
        val dir = artworkCacheDir() ?: return null

        // Surah files are keyed by resolved CDN URL too, so a new surahArtworkBase or dark/light
        // switch never serves stale cards.
        // Reciter files are keyed by app install and file version, so an update can replace a portrait.
        val cacheName = when (key) {
            is ArtworkKey.Surah -> {
                val resolvedUrl = resolveSurahUrl(ctx, key.surahId, key.isLight)
                CarArtworkKeys.fileNameFor("$keyString|$resolvedUrl")
            }
            is ArtworkKey.Reciter -> CarArtworkKeys.fileNameFor(
                "$keyString|${appUpdatedAtMs(ctx)}|${reciterImages?.versionOf(key.slug)}",
            )
            else -> CarArtworkKeys.fileNameFor(keyString)
        }

        val file = File(dir, cacheName)
        // Defense-in-depth canonical containment check.
        val canonicalDir = runCatching { dir.canonicalFile }.getOrNull() ?: return null
        val canonicalFile = runCatching { file.canonicalFile }.getOrNull() ?: return null
        if (canonicalFile.parentFile != canonicalDir) return null

        val lock = lockFor(cacheName)
        synchronized(lock) {
            if (!canonicalFile.isFile) {
                val bitmap = render(ctx, key) ?: return null
                if (!writeAtomically(canonicalDir, canonicalFile, bitmap)) return null
                evict(canonicalDir)
            } else {
                canonicalFile.setLastModified(System.currentTimeMillis())
            }
            return runCatching {
                ParcelFileDescriptor.open(canonicalFile, ParcelFileDescriptor.MODE_READ_ONLY)
            }.getOrNull()
        }
    }

    /** Tiles and icons are cheap to draw, so they stream over a pipe without polluting disk cache. */
    private fun openTile(key: ArtworkKey): ParcelFileDescriptor? {
        val ctx = context ?: return null
        val bitmap = render(ctx, key) ?: return null
        val pngBytes = ByteArrayOutputStream().use { out ->
            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) return null
            out.toByteArray()
        }
        val pipe = runCatching { ParcelFileDescriptor.createPipe() }.getOrNull() ?: return null
        // Small icon/monogram PNGs (typically 1-8 KB) fit comfortably inside the 64 KB Linux pipe
        // buffer, so writing & closing pipe[1] synchronously avoids any async pipe-EOF race on
        // Robolectric or under heavy Media3 binder load while still keeping disk cache clean.
        if (pngBytes.size <= SYNC_PIPE_WRITE_THRESHOLD_BYTES) {
            val wrote = runCatching {
                ParcelFileDescriptor.AutoCloseOutputStream(pipe[1]).use { out ->
                    out.write(pngBytes)
                    out.flush()
                }
            }
            if (wrote.isFailure) {
                runCatching { pipe[0].close() }
                runCatching { pipe[1].close() }
                return null
            }
            return pipe[0]
        }
        val submitted = runCatching {
            tileWriter.execute {
                runCatching {
                    ParcelFileDescriptor.AutoCloseOutputStream(pipe[1]).use { out ->
                        out.write(pngBytes)
                        out.flush()
                    }
                }
            }
        }
        if (submitted.isFailure) {
            runCatching { pipe[0].close() }
            runCatching { pipe[1].close() }
            return null
        }
        return pipe[0]
    }

    private fun writeAtomically(dir: File, target: File, bitmap: Bitmap): Boolean {
        val tmp = File(dir, "${UUID.randomUUID()}.tmp")
        return try {
            FileOutputStream(tmp).use { out ->
                if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) return false
            }
            if (!tmp.renameTo(target)) {
                tmp.copyTo(target, overwrite = true)
            }
            true
        } catch (err: Exception) {
            Log.d(TAG, "Artwork atomic write failed: ${err.message}")
            false
        } finally {
            tmp.delete()
        }
    }

    private fun evict(dir: File) {
        val all = dir.listFiles() ?: return
        val now = System.currentTimeMillis()
        all.filter { it.name.endsWith(".tmp") && now - it.lastModified() > STALE_TMP_MS }
            .forEach { it.delete() }
        val pngs = all.filter { it.name.endsWith(".png") }
        val doomed = CarArtworkKeys.evictionOrder(
            pngs.map { it.name to (it.lastModified() to it.length()) },
        )
        doomed.forEach { File(dir, it).delete() }
    }

    private fun render(ctx: Context, key: ArtworkKey): Bitmap? = when (key) {
        is ArtworkKey.Surah -> download(resolveSurahUrl(ctx, key.surahId, key.isLight))
        is ArtworkKey.Url -> CarArtworkKeys.decodeBase64Url(key.encoded)?.let { fetchIfAllowed(ctx, it) }
        is ArtworkKey.Asset -> CarArtworkKeys.decodeBase64Url(key.encoded)?.let { decodeAsset(ctx, it) }
        is ArtworkKey.Tile -> CarArtworkKeys.decodeBase64Url(key.encoded)?.let { decoded ->
            val (label, hex) = CarArtworkKeys.parseTile(decoded)
            renderTileBitmap(label, hex)
        }
        is ArtworkKey.Icon -> renderIconBitmap(ctx, key)
        is ArtworkKey.Reciter -> reciterImages?.readBytes(key.slug)?.let(::decodeSquare)
        is ArtworkKey.SharedFile -> null
    }

    private fun appUpdatedAtMs(ctx: Context): Long =
        runCatching { ctx.packageManager.getPackageInfo(ctx.packageName, 0).lastUpdateTime }.getOrDefault(0L)

    private fun fetchIfAllowed(ctx: Context, url: String): Bitmap? {
        if (!CarArtworkKeys.isHttps(url)) return null
        if (url !in allowedUrls(ctx)) return null
        return download(url)
    }

    private fun download(url: String): Bitmap? {
        val bytes = activeFetcher().fetchBytes(url) ?: return null
        if (bytes.size > CarArtworkKeys.MAX_DOWNLOAD_BYTES) return null
        return decodeSquare(bytes)
    }

    private fun decodeSquare(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (!CarArtworkKeys.isDecodable(bounds.outWidth, bounds.outHeight)) return null
        val opts = BitmapFactory.Options().apply {
            inSampleSize = CarArtworkKeys.sampleSize(bounds.outWidth, bounds.outHeight)
        }
        return try {
            val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
            squareScaled(decoded)
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    private fun squareScaled(src: Bitmap): Bitmap {
        val (left, top, side) = CarArtworkKeys.centerSquare(src.width, src.height)
        val square = if (side == src.width && side == src.height) {
            src
        } else {
            Bitmap.createBitmap(src, left, top, side, side)
        }
        return if (side == CarArtworkKeys.SIZE) {
            square
        } else {
            Bitmap.createScaledBitmap(square, CarArtworkKeys.SIZE, CarArtworkKeys.SIZE, true)
        }
    }

    private fun decodeAsset(ctx: Context, uri: String): Bitmap? {
        if (uri.startsWith("http://", ignoreCase = true) ||
            uri.startsWith("https://", ignoreCase = true)
        ) {
            return fetchIfAllowed(ctx, uri)
        }
        if (!CarArtworkKeys.isValidDrawableName(uri)) return null
        val resId = ctx.resources.getIdentifier(uri, "drawable", ctx.packageName)
        if (resId == 0) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeResource(ctx.resources, resId, bounds)
        if (!CarArtworkKeys.isDecodable(bounds.outWidth, bounds.outHeight)) return null
        val sample = CarArtworkKeys.sampleSize(bounds.outWidth, bounds.outHeight)
        val decoded = BitmapFactory.decodeResource(
            ctx.resources,
            resId,
            BitmapFactory.Options().apply { inSampleSize = sample },
        ) ?: return null
        return squareScaled(decoded)
    }

    /**
     * Renders one of the 7 canonical Android Auto icon tiles (`256×256` PNG, `12/46` corner radius).
     * Prefers staged `car_icon_<name>[_light]` / `car_icon_playlist_glyph` drawables when present
     * and falls back cleanly to crisp Canvas vector tiles matching `generate-car-icon-tiles.ts`.
     */
    private fun renderIconBitmap(ctx: Context, key: ArtworkKey.Icon): Bitmap {
        val size = CarArtworkKeys.SIZE
        val drawableName = when (key.name) {
            CarArtworkKeys.PLAYLIST -> "car_icon_playlist_glyph"
            else -> if (key.isLight) "car_icon_${key.name}_light" else "car_icon_${key.name}"
        }
        val resId = ctx.resources.getIdentifier(drawableName, "drawable", ctx.packageName)
        if (resId != 0) {
            val decoded = BitmapFactory.decodeResource(ctx.resources, resId)
            if (decoded != null) {
                val scaled = if (decoded.width == size && decoded.height == size) {
                    decoded
                } else {
                    Bitmap.createScaledBitmap(decoded, size, size, true)
                }
                if (key.name != CarArtworkKeys.PLAYLIST) return scaled
                val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bitmap)
                val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = parseColorOrDefault("#${key.hex ?: CarArtworkKeys.DEFAULT_PLAYLIST_HEX}", Color.parseColor("#6366F1"))
                }
                val radius = size * CarArtworkKeys.ICON_CORNER_RATIO
                canvas.drawRoundRect(RectF(0f, 0f, size.toFloat(), size.toFloat()), radius, radius, bgPaint)
                canvas.drawBitmap(scaled, 0f, 0f, null)
                return bitmap
            }
        }
        return drawVectorIconTile(key)
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun getType(uri: Uri): String? =
        when (val key = CarArtworkKeys.parseUriKey(uri)?.second) {
            null -> null
            is ArtworkKey.SharedFile -> when (key.path.substringAfterLast('.').lowercase(Locale.ROOT)) {
                "jpg", "jpeg" -> "image/jpeg"
                "webp" -> "image/webp"
                else -> "image/png"
            }
            else -> "image/png"
        }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0

    companion object {
        private const val TAG: String = "CarArtworkProvider"
        const val AUTHORITY_SUFFIX: String = ".bayaancar.artwork"
        const val CACHE_SUBDIR: String = "bayaan-car/artwork"
        private const val STALE_TMP_MS: Long = 10L * 60L * 1_000L
        private const val LOCK_STRIPES: Int = 64
        private const val SYNC_PIPE_WRITE_THRESHOLD_BYTES: Int = 32 * 1024

        @Volatile
        private var authority: String? = null

        @Volatile
        private var reciterImages: CarReciterImages? = null

        @Volatile
        private var sharedRoots: SharedRoots? = null

        @Volatile
        private var fetcherOverride: CarArtworkFetcher? = null

        private val defaultFetcher: CarArtworkFetcher by lazy { OkHttpCarArtworkFetcher() }

        private val locks = Array(LOCK_STRIPES) { Any() }

        private val tileWriter: ExecutorService = Executors.newFixedThreadPool(2) { r ->
            Thread(r, "bayaan-car-tile").apply { isDaemon = true }
        }

        private class CachedAllowlist(
            val snapshot: FfiCarSnapshot?,
            val nowPlaying: FfiCarArtwork?,
            val urls: Set<String>,
        )

        @Volatile
        private var cachedAllowlist: CachedAllowlist? = null

        private fun lockFor(name: String): Any =
            locks[(name.hashCode() and Int.MAX_VALUE) % LOCK_STRIPES]

        private fun activeFetcher(): CarArtworkFetcher = fetcherOverride ?: defaultFetcher

        /** Sets the authority explicitly (used by tests or before [onCreate] runs). */
        fun configureAuthority(packageName: String) {
            if (packageName.isNotBlank()) {
                authority = "$packageName$AUTHORITY_SUFFIX"
            }
        }

        internal fun setFetcherForTest(fetcher: CarArtworkFetcher?) {
            fetcherOverride = fetcher
        }

        internal fun resetForTest() {
            fetcherOverride = null
            cachedAllowlist = null
            authority = null
            reciterImages = null
            sharedRoots = null
        }

        /**
         * Builds the `content://<authority>/<key>` URI for a Rust [FfiCarArtwork] descriptor.
         * Returns `null` if authority is not initialized or the key fails strict validation.
         */
        fun uriFor(artwork: FfiCarArtwork, isLight: Boolean = false): Uri? {
            val auth = authority ?: return null
            val key = CarArtworkKeys.keyFor(artwork, isLight = isLight) ?: return null
            return Uri.parse("content://$auth/$key")
        }

        /**
         * `content://` URI under which other processes can read [file], a picture shipped with the app;
         * `null` for any other file.
         */
        fun sharedUriFor(file: File): Uri? {
            val auth = authority ?: return null
            val key = sharedRoots?.pathOf(file)?.let(CarArtworkKeys::sharedFileKey) ?: return null
            return Uri.parse("content://$auth/$key")
        }

        fun isSharedFileUri(uri: Uri): Boolean =
            uri.authority == authority && CarArtworkKeys.parseUriKey(uri)?.second is ArtworkKey.SharedFile

        /** `content://` URI of the bundled portrait of the reciter called [name]; `null` when there is none. */
        fun reciterUriFor(name: String): Uri? {
            val auth = authority ?: return null
            val slug = reciterImages?.slugForReciter(name) ?: return null
            val key = CarArtworkKeys.reciterKey(slug) ?: return null
            return Uri.parse("content://$auth/$key")
        }

        /** Builds the `content://<authority>/<key>` URI using an explicit [explicitAuthority]. */
        fun uriFor(
            artwork: FfiCarArtwork,
            explicitAuthority: String,
            isLight: Boolean = false,
        ): Uri? {
            if (explicitAuthority.isBlank()) return null
            val key = CarArtworkKeys.keyFor(artwork, isLight = isLight) ?: return null
            return Uri.parse("content://$explicitAuthority/$key")
        }

        internal fun resolveSurahUrl(ctx: Context, surahId: Int, isLight: Boolean): String {
            val activeSnapshot = CarSnapshotStore.active?.latestSnapshot
            val base = activeSnapshot?.surahArtworkBase
                ?: CarSnapshotStore.loadDiskMetadataBlocking(ctx)?.surahArtworkBase
            return CarArtworkKeys.surahUrl(base, surahId, isLight = isLight)
        }

        private fun allowedUrls(ctx: Context): Set<String> {
            val store = CarSnapshotStore.active
            val snapshot = store?.latestSnapshot
            val nowPlaying = store?.nowPlayingArtwork
            if (snapshot != null || nowPlaying != null) {
                val cached = cachedAllowlist
                if (cached != null && cached.snapshot === snapshot && cached.nowPlaying === nowPlaying) {
                    return cached.urls
                }
                val urls = CarArtworkKeys.allowedUrls(snapshot, nowPlaying)
                cachedAllowlist = CachedAllowlist(snapshot, nowPlaying, urls)
                return urls
            }
            return CarSnapshotStore.loadDiskMetadataBlocking(ctx)?.allowedUrls.orEmpty()
        }

        /** Renders a 256×256 solid color + centered 3-grapheme monogram tile. */
        internal fun renderTileBitmap(label: String, hex: String): Bitmap {
            val size = CarArtworkKeys.SIZE
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(
                parseColorOrDefault(hex, Color.parseColor(CarArtworkKeys.DEFAULT_TILE_HEX)),
            )
            val text = CarArtworkKeys.tileText(label)
            if (text.isEmpty()) return bitmap
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = size * 0.3f
                textAlign = Paint.Align.CENTER
                isFakeBoldText = true
            }
            val y = size / 2f - (paint.descent() + paint.ascent()) / 2f
            canvas.drawText(text, size / 2f, y, paint)
            return bitmap
        }

        /**
         * Pure Canvas renderer for the 7 canonical Android Auto icon tiles executing the exact
         * verbatim SVG paths, viewBoxes, corner radii (`Math.round(256 * 12 / 46) = 67px`),
         * `15%` tint compositing (`round`), and multi-stop ribbon gradients from
         * `develop-ref/scripts/generate-car-icon-tiles.ts` (`A9-V05`, SSIM >= 0.99).
         */
        internal fun drawVectorIconTile(key: ArtworkKey.Icon): Bitmap {
            val size = CarArtworkKeys.SIZE
            val fSize = size.toFloat()
            val radius = (fSize * CarArtworkKeys.ICON_CORNER_RATIO).roundToInt().toFloat()
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val tileRect = RectF(0f, 0f, fSize, fSize)

            if (key.name == "random") {
                drawRandomRibbonTile(canvas = canvas, tileRect = tileRect, fSize = fSize, radius = radius, isLight = key.isLight)
                return bitmap
            }

            val isPlaylist = key.name == CarArtworkKeys.PLAYLIST
            val accentColor = when (key.name) {
                "loved" -> Color.parseColor("#FF6B6B")
                "playlists" -> Color.parseColor("#6366F1")
                "downloads" -> Color.parseColor("#10AC84")
                "uploads" -> Color.parseColor("#8B5CF6")
                "reciters" -> Color.parseColor("#3B82F6")
                CarArtworkKeys.PLAYLIST -> parseColorOrDefault(
                    "#${key.hex ?: CarArtworkKeys.DEFAULT_PLAYLIST_HEX}",
                    Color.parseColor("#6366F1"),
                )
                else -> Color.parseColor("#6366F1")
            }

            val bgColor = if (isPlaylist) {
                accentColor
            } else {
                val backdrop = if (key.isLight) Color.WHITE else Color.BLACK
                compositeColor(accentColor, 0.15f, backdrop)
            }
            val fgColor = if (isPlaylist) Color.WHITE else accentColor

            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = bgColor
            }
            canvas.drawRoundRect(tileRect, radius, radius, bgPaint)

            val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = fgColor
            }
            val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 2f
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                color = fgColor
            }

            // Exact `generate-car-icon-tiles.ts`: 128×128 glyph box centered inside 256×256 tile,
            // viewBox="0 0 24 24".
            val glyphBox = (fSize * 0.5f).roundToInt().toFloat()
            val offset = (fSize - glyphBox) / 2f
            val scale = glyphBox / 24f

            canvas.save()
            canvas.translate(offset, offset)
            canvas.scale(scale, scale)

            when (key.name) {
                "loved" -> {
                    canvas.drawPath(SVG_HEART_PATH, fillPaint)
                }
                "reciters" -> {
                    canvas.drawPath(SVG_PROFILE_BODY_PATH, fillPaint)
                    canvas.drawCircle(12f, 6.99997f, 3f, fillPaint)
                }
                "downloads" -> {
                    canvas.drawPath(SVG_DOWNLOAD_PATH, strokePaint)
                }
                "uploads" -> {
                    SVG_MICROPHONE_PATHS.forEach { path ->
                        canvas.drawPath(path, strokePaint)
                    }
                }
                else -> {
                    canvas.drawPath(SVG_PLAYLIST_PATH, fillPaint)
                }
            }
            canvas.restore()
            return bitmap
        }

        private fun drawRandomRibbonTile(
            canvas: Canvas,
            tileRect: RectF,
            fSize: Float,
            radius: Float,
            isLight: Boolean,
        ) {
            val bgColor = if (isLight) Color.parseColor("#F0EFF5") else Color.parseColor("#111118")
            val dark = !isLight

            canvas.save()
            val clipPath = Path().apply { addRoundRect(tileRect, radius, radius, Path.Direction.CW) }
            canvas.clipPath(clipPath)
            canvas.drawColor(bgColor)

            // Exact SVG `viewBox="45 0 80 80"` mapped onto `256×256`.
            canvas.scale(fSize / 80f, fSize / 80f)
            canvas.translate(-45f, 0f)

            val rib1BaseOpacities = if (dark) {
                floatArrayOf(0.8f, 0.7f, 0.6f, 0.7f, 0.6f)
            } else {
                floatArrayOf(0.4f, 0.3f, 0.3f, 0.3f, 0.3f)
            }
            val rib1Rgb = intArrayOf(
                Color.parseColor("#8B5CF6"),
                Color.parseColor("#EC4899"),
                Color.parseColor("#38BDF8"),
                Color.parseColor("#34D399"),
                Color.parseColor("#FBBF24"),
            )
            val rib1Positions = floatArrayOf(0f, 0.25f, 0.5f, 0.75f, 1f)

            val rib2BaseOpacities = if (dark) {
                floatArrayOf(0.4f, 0.5f, 0.4f)
            } else {
                floatArrayOf(0.2f, 0.24f, 0.2f)
            }
            val rib2Rgb = intArrayOf(
                Color.parseColor("#34D399"),
                Color.parseColor("#8B5CF6"),
                Color.parseColor("#EC4899"),
            )
            val rib2Positions = floatArrayOf(0f, 0.5f, 1f)

            fun ribbonPaint(
                rgbColors: IntArray,
                baseOpacities: FloatArray,
                positions: FloatArray,
                pathOpacity: Float,
                strokeWidth: Float,
            ): Paint {
                val argbStops = IntArray(rgbColors.size) { i ->
                    val alpha = (baseOpacities[i] * pathOpacity).coerceIn(0f, 1f)
                    Color.argb(
                        (alpha * 255f).roundToInt().coerceIn(0, 255),
                        Color.red(rgbColors[i]),
                        Color.green(rgbColors[i]),
                        Color.blue(rgbColors[i]),
                    )
                }
                return Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeCap = Paint.Cap.ROUND
                    this.strokeWidth = strokeWidth
                    shader = LinearGradient(
                        45f,
                        0f,
                        125f,
                        0f,
                        argbStops,
                        positions,
                        Shader.TileMode.CLAMP,
                    )
                }
            }

            // M0 55 Q50 20, 100 40 T200 35 T300 50 T400 30
            val p1 = Path().apply {
                moveTo(0f, 55f)
                quadTo(50f, 20f, 100f, 40f)
                quadTo(150f, 60f, 200f, 35f)
                quadTo(250f, 10f, 300f, 50f)
                quadTo(350f, 90f, 400f, 30f)
            }
            // M0 65 Q80 30, 150 50 T280 45 T400 60
            val p2 = Path().apply {
                moveTo(0f, 65f)
                quadTo(80f, 30f, 150f, 50f)
                quadTo(220f, 70f, 280f, 45f)
                quadTo(340f, 20f, 400f, 60f)
            }
            // M0 45 Q60 70, 120 45 T240 55 T360 40 T400 50
            val p3 = Path().apply {
                moveTo(0f, 45f)
                quadTo(60f, 70f, 120f, 45f)
                quadTo(180f, 20f, 240f, 55f)
                quadTo(300f, 90f, 360f, 40f)
                quadTo(420f, -10f, 400f, 50f)
            }

            canvas.drawPath(p1, ribbonPaint(rib1Rgb, rib1BaseOpacities, rib1Positions, 0.9f, 9f))
            canvas.drawPath(p2, ribbonPaint(rib2Rgb, rib2BaseOpacities, rib2Positions, 0.75f, 6f))
            canvas.drawPath(p3, ribbonPaint(rib1Rgb, rib1BaseOpacities, rib1Positions, 0.5f, 4f))
            canvas.restore()
        }

        private val SVG_PLAYLIST_PATH: Path by lazy {
            PathParser.createPathFromPathData(
                "M9.94358 3.25H14.0564C15.8942 3.24998 17.3498 3.24997 18.489 3.40314C19.6614 3.56076 20.6104 3.89288 21.3588 4.64124C22.1071 5.38961 22.4392 6.33856 22.5969 7.51098C22.75 8.65019 22.75 10.1058 22.75 11.9436V12.0564C22.75 13.8942 22.75 15.3498 22.5969 16.489C22.4392 17.6614 22.1071 18.6104 21.3588 19.3588C20.6104 20.1071 19.6614 20.4392 18.489 20.5969C17.3498 20.75 15.8942 20.75 14.0564 20.75H9.94359C8.10583 20.75 6.65019 20.75 5.51098 20.5969C4.33856 20.4392 3.38961 20.1071 2.64124 19.3588C1.89288 18.6104 1.56076 17.6614 1.40314 16.489C1.24997 15.3498 1.24998 13.8942 1.25 12.0564V11.9436C1.24998 10.1058 1.24997 8.65019 1.40314 7.51098C1.56076 6.33856 1.89288 5.38961 2.64124 4.64124C3.38961 3.89288 4.33856 3.56076 5.51098 3.40314C6.65019 3.24997 8.10582 3.24998 9.94358 3.25ZM5.71085 4.88976C4.70476 5.02502 4.12511 5.27869 3.7019 5.7019C3.27869 6.12511 3.02502 6.70476 2.88976 7.71085C2.75159 8.73851 2.75 10.0932 2.75 12C2.75 13.9068 2.75159 15.2615 2.88976 16.2892C3.02502 17.2952 3.27869 17.8749 3.7019 18.2981C4.12511 18.7213 4.70476 18.975 5.71085 19.1102C6.73851 19.2484 8.09318 19.25 10 19.25H14C15.9068 19.25 17.2615 19.2484 18.2892 19.1102C19.2952 18.975 19.8749 18.7213 20.2981 18.2981C20.7213 17.8749 20.975 17.2952 21.1102 16.2892C21.2484 15.2615 21.25 13.9068 21.25 12C21.25 10.0932 21.2484 8.73851 21.1102 7.71085C20.975 6.70476 20.7213 6.12511 20.2981 5.7019C19.8749 5.27869 19.2952 5.02502 18.2892 4.88976C18.247 4.88409 18.2043 4.87865 18.161 4.87343L17.6614 6.2056C17.4381 6.80114 17.2492 7.30505 17.0482 7.70092C16.8345 8.12192 16.5764 8.48586 16.1804 8.7603C15.7844 9.03473 15.353 9.14857 14.8838 9.20087C14.4425 9.25004 13.9044 9.25002 13.2684 9.25H10.7316C10.0956 9.25002 9.55747 9.25004 9.11624 9.20087C8.647 9.14857 8.21562 9.03473 7.81962 8.7603C7.42361 8.48586 7.16555 8.12192 6.95182 7.70092C6.75085 7.30506 6.56191 6.80116 6.33862 6.20565L5.83904 4.87343C5.79575 4.87865 5.75302 4.88409 5.71085 4.88976ZM7.40276 4.77136L7.72893 5.64115C7.97023 6.28461 8.13066 6.70936 8.28934 7.02191C8.43949 7.31769 8.55609 7.44569 8.67401 7.52741C8.79193 7.60912 8.95272 7.67336 9.28238 7.7101C9.63075 7.74892 10.0848 7.75 10.772 7.75H13.228C13.9152 7.75 14.3692 7.74892 14.7176 7.7101C15.0473 7.67336 15.2081 7.60912 15.326 7.52741C15.4439 7.44569 15.5605 7.31769 15.7107 7.02191C15.8693 6.70936 16.0298 6.28461 16.2711 5.64115L16.5972 4.77136C15.8639 4.75045 15.0093 4.75 14 4.75H10C8.99068 4.75 8.13606 4.75045 7.40276 4.77136ZM5.25 13.75C5.25 12.0931 6.59315 10.75 8.25 10.75C8.30598 10.75 8.3616 10.7515 8.41682 10.7546C8.44413 10.7515 8.47189 10.75 8.5 10.75H16C16.0852 10.75 16.1671 10.7642 16.2434 10.7904C17.6655 11.0257 18.75 12.2612 18.75 13.75C18.75 15.2388 17.6655 16.4743 16.2434 16.7096C16.1671 16.7358 16.0852 16.75 16 16.75H8.5C8.47189 16.75 8.44413 16.7485 8.41682 16.7454C8.3616 16.7485 8.30598 16.75 8.25 16.75C6.59315 16.75 5.25 15.4069 5.25 13.75ZM10.8487 15.25H13.1513C12.8961 14.8087 12.75 14.2964 12.75 13.75C12.75 13.2036 12.8961 12.6913 13.1513 12.25H10.8487C11.1039 12.6913 11.25 13.2036 11.25 13.75C11.25 14.2964 11.1039 14.8087 10.8487 15.25ZM15.75 15.25C16.5784 15.25 17.25 14.5784 17.25 13.75C17.25 12.9216 16.5784 12.25 15.75 12.25C14.9216 12.25 14.25 12.9216 14.25 13.75C14.25 14.5784 14.9216 15.25 15.75 15.25ZM8.25 12.25C7.42157 12.25 6.75 12.9216 6.75 13.75C6.75 14.5784 7.42157 15.25 8.25 15.25C9.07843 15.25 9.75 14.5784 9.75 13.75C9.75 12.9216 9.07843 12.25 8.25 12.25Z",
            ).apply {
                fillType = Path.FillType.EVEN_ODD
            }
        }

        private val SVG_PROFILE_BODY_PATH: Path by lazy {
            PathParser.createPathFromPathData(
                "M4 18C4 15.7908 5.79086 14 8 14H16C18.2091 14 20 15.7908 20 18V18C20 19.1045 19.1046 20 18 20H6C4.89543 20 4 19.1045 4 18V18Z",
            )
        }

        private val SVG_DOWNLOAD_PATH: Path by lazy {
            PathParser.createPathFromPathData(
                "M8 12L12 16M12 16L16 12M12 16V8M22 12C22 17.5228 17.5228 22 12 22C6.47715 22 2 17.5228 2 12C2 6.47715 6.47715 2 12 2C17.5228 2 22 6.47715 22 12Z",
            )
        }

        private val SVG_MICROPHONE_PATHS: List<Path> by lazy {
            listOf(
                PathParser.createPathFromPathData("M12 1C10.34 1 9 2.34 9 4V12C9 13.66 10.34 15 12 15C13.66 15 15 13.66 15 12V4C15 2.34 13.66 1 12 1Z"),
                PathParser.createPathFromPathData("M19 10V12C19 15.866 15.866 19 12 19C8.13401 19 5 15.866 5 12V10"),
                PathParser.createPathFromPathData("M12 19V23M8 23H16"),
            )
        }

        private val SVG_HEART_PATH: Path by lazy {
            PathParser.createPathFromPathData(
                "M12 5.95q0.06 0 0.07-0.01c1.75-2.18 5.25-3.94 7.46-1.13 0.97 1.24 0.83 2.98 0.3 4.42-1.19 3.24-4.22 6.13-7.34 7.52q-0.17 0.08-0.48 0.08t-0.48-0.08c-3.12-1.38-6.15-4.28-7.34-7.52c-0.53-1.44-0.67-3.18 0.3-4.42 2.21-2.81 5.71-1.05 7.46 1.13q0.01 0.01 0.07 0.01z",
            )
        }

        private fun compositeColor(top: Int, alpha: Float, backdrop: Int): Int {
            val inv = 1f - alpha
            val r = (Color.red(top) * alpha + Color.red(backdrop) * inv).roundToInt().coerceIn(0, 255)
            val g = (Color.green(top) * alpha + Color.green(backdrop) * inv).roundToInt().coerceIn(0, 255)
            val b = (Color.blue(top) * alpha + Color.blue(backdrop) * inv).roundToInt().coerceIn(0, 255)
            return Color.rgb(r, g, b)
        }

        private fun parseColorOrDefault(hex: String, fallback: Int): Int =
            runCatching { Color.parseColor(hex) }.getOrDefault(fallback)
    }
}
