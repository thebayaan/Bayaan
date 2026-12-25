package com.bayaan.nativeapp.ui.mushaf

import android.content.Context
import android.graphics.Typeface as AndroidTypeface
import android.graphics.fonts.Font as PlatformFont
import android.graphics.fonts.FontFamily as PlatformFontFamily
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.Font as ComposeFont
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.Typeface
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.QcfFontVariant
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.data.download.ResumableFileDownloader
import com.bayaan.nativeapp.data.download.TransferResult
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient

/**
 * Native Android font handle for Digital Khatt Mushaf Canvas rendering:
 * - [typeface] supports all minSdk 24+ devices (`Canvas.drawTextRun` fallback on API 24–30).
 * - [platformFont] (API 29+) enables exact Rust-shaped glyph-ID rendering via `Canvas.drawGlyphs`
 *   on API 31+ (`Build.VERSION_CODES.S`).
 */
@Immutable
data class DkNativeFontHandle(
    val typeface: AndroidTypeface,
    val platformFont: Any?,
    val sourceKey: String,
    /** The font with a character for each glyph, below Android 12. */
    val glyphTypeface: AndroidTypeface? = null,
) {
    /** The glyphs Rust shaped can be drawn as they are; else the text is shaped again. */
    val drawsGlyphs: Boolean
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) platformFont is PlatformFont else glyphTypeface != null
}

/** Loaded QCF V4 per-page typeface handle ready for COLR/CPAL Canvas drawing. */
@Immutable
data class QcfTypefaceHandle(
    val pageNumber: Int,
    val variant: QcfFontVariant,
    val typeface: AndroidTypeface,
    val localFontPath: String,
    val byteSize: Long,
)

/** Outcome of off-main QCF V4 font resolution/download for a single page. */
@Immutable
sealed interface QcfFontLoadResult {
    @Immutable
    data class Ready(
        val primary: QcfTypefaceHandle,
        val mono: QcfTypefaceHandle? = null,
    ) : QcfFontLoadResult

    @Immutable
    data class OfflineOrFailed(
        val pageNumber: Int,
        val reason: String,
    ) : QcfFontLoadResult
}

/**
 * Loads Bayaan Mushaf OpenType/TrueType fonts (Digital Khatt V1/V2/IndoPak, Surah ornament &
 * calligraphy fonts, Uthmani reading fonts, and QCF 1440 v4 COLR/CPAL per-page fonts) from
 * `filesDir/bayaan_data/`, `<filesDir>/qcf-fonts/p{page}-v4.ttf` (exact RN continuity), or
 * bundled APK `assets/`.
 *
 * QCF V4 lifecycle:
 * - Sweeps legacy `QCF2\d{3}\.ttf(\.download)?` files once via Rust `qcfSweepLegacyFonts`.
 * - Downloads missing pages through Rust `planQcfPageDownload` -> [ResumableFileDownloader] ->
 *   Rust `qcfCommitStagedFont`.
 * - Patches `v4` / `v4-dark` / `v4-mono` variants in pure Rust via `patchQcfFontVariant`.
 * - Enforces the strict 24-typeface LRU cache synchronized with Rust `qcfRecordTypefaceLoaded`.
 */
object MushafFontLoader {

    private const val TAG = "MushafFontLoader"
    private const val MAX_COMPOSE_FONTS = 24
    private const val MAX_QCF_TYPEFACES = 24
    private val QCF_PREFETCH_OFFSETS = intArrayOf(1, -1, 2, -2, 3, -3)

    private val cacheLock = Any()
    private val composeFontCache = LinkedHashMap<String, FontFamily>(16, 0.75f, true)
    private val dkHandleCache = LinkedHashMap<String, DkNativeFontHandle>(8, 0.75f, true)
    private val ornamentTypefaceCache = LinkedHashMap<String, AndroidTypeface?>(8, 0.75f, true)
    private val qcfTypefaceCache = LinkedHashMap<String, QcfTypefaceHandle>(32, 0.75f, true)

    private val legacySweepMutex = Mutex()
    private var legacySweepDone = false
    private val inFlightDownloads = ConcurrentHashMap<Int, Deferred<File?>>()
    private val prefetchScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    @Volatile
    private var fallbackOkHttp: OkHttpClient? = null

    // ── Digital Khatt & Ornament Native Handles (Canvas Rendering) ────────────

    /**
     * Resolves the native Android [DkNativeFontHandle] (both [AndroidTypeface] and API 29+
     * `android.graphics.fonts.Font`) for a Digital Khatt renderer or explicit Rust `fontFamily` hint.
     */
    fun loadDkNativeFont(
        context: Context,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        fontFamilyHint: String? = null,
    ): DkNativeFontHandle {
        val effectiveRenderer = renderer.effectiveFor(rewayah)
        val cacheKey = "${effectiveRenderer.id}:${fontFamilyHint.orEmpty()}"
        synchronized(cacheLock) {
            dkHandleCache[cacheKey]?.let { return it }
        }

        val candidates = dkCandidatePaths(effectiveRenderer, fontFamilyHint)
        val loaded = loadFirstAvailableNativeHandle(context, candidates, cacheKey)
            ?: DkNativeFontHandle(
                typeface = AndroidTypeface.SERIF,
                platformFont = null,
                sourceKey = "system_serif",
            )

        synchronized(cacheLock) {
            dkHandleCache[cacheKey] = loaded
        }
        return loaded
    }

    /** Loads `quran-common.ttf` containing Surah header ornamental frame (`U+E000`). */
    fun loadSurahOrnamentTypeface(context: Context): AndroidTypeface? =
        loadCachedOrnament(
            context = context,
            cacheKey = "ornament_quran_common",
            candidates = listOf(
                "fonts/quran-common.ttf",
                "mushaf/quran-common.ttf",
            ),
        )

    /**
     * Loads `surah-name-qcf.ttf` strictly for calligraphic Surah names mapped via Rust
     * `FfiSurahBannerDescriptor.qcfCalligraphyChar` (PUA codepoints). Never falls back to
     * ligature-based `surah-name-v4.ttf` or legacy `surah_names.ttf` which use incompatible tables.
     */
    fun loadSurahCalligraphyTypeface(context: Context): AndroidTypeface? =
        loadCachedOrnament(
            context = context.applicationContext ?: context,
            cacheKey = "ornament_surah_calligraphy",
            candidates = listOf(
                "fonts/surah-name-qcf.ttf",
                "mushaf/surah-name-qcf.ttf",
            ),
        )

    /** Loads `DigitalKhattFont.otf` for QCF authentic Basmala rendering with OpenType `'basm' 1`. */
    fun loadBasmalaTypeface(context: Context): AndroidTypeface? =
        loadCachedOrnament(
            context = context,
            cacheKey = "ornament_dk_basmala",
            candidates = listOf(
                "fonts/DigitalKhattFont.otf",
                "mushaf/digitalkhatt/DigitalKhattFont.otf",
                "fonts/UthmanicHafs1Ver18.ttf",
            ),
        )

    // ── QCF V4 COLR/CPAL Off-Main Loader, Patcher & 24-Typeface LRU ───────────

    /**
     * Sweeps legacy `QCF2\d{3}\.ttf(\.download)?` files once per app session via Rust
     * `BayaanEngine.qcfSweepLegacyFonts`. Safe to call repeatedly: later callers wait for the first
     * sweep, which deletes `.part` files, so it never meets a download of its own session.
     */
    suspend fun sweepLegacyQcfFontsOnce(
        context: Context,
        repository: BayaanRepository,
    ): Unit = legacySweepMutex.withLock {
        if (legacySweepDone) return@withLock
        val appContext = context.applicationContext ?: context
        withContext(Dispatchers.IO) {
            try {
                val report = repository.qcfSweepLegacyFonts(appContext.filesDir.absolutePath)
                val removedTotal = report.removedLegacyFiles + report.removedStaleParts
                if (removedTotal > 0u) {
                    Log.i(
                        TAG,
                        "Swept $removedTotal legacy QCF2 font files (${report.freedBytes} bytes)",
                    )
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                Log.w(TAG, "Legacy QCF sweep skipped/failed", err)
            }
        }
        legacySweepDone = true
    }

    /**
     * Resolves (downloading if needed) and patches a QCF 1440 v4 page typeface off the main thread.
     *
     * When [needMonoOverlay] is true (e.g. Allah/Rabb divine-name tint override on a Tajweed page),
     * also returns the `v4-mono` variant handle so divine-name words tint cleanly without losing
     * COLR Tajweed on surrounding words.
     */
    suspend fun loadQcfPageTypefaces(
        context: Context,
        repository: BayaanRepository,
        pageNumber: Int,
        primaryVariant: QcfFontVariant,
        needMonoOverlay: Boolean,
    ): QcfFontLoadResult = withContext(Dispatchers.IO) {
        val appContext = context.applicationContext ?: context
        val clampedPage = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        sweepLegacyQcfFontsOnce(appContext, repository)

        val primaryKey = qcfCacheKey(clampedPage, primaryVariant)
        val monoKey = qcfCacheKey(clampedPage, QcfFontVariant.V4_MONO)
        val cachedPrimary = synchronized(cacheLock) { qcfTypefaceCache[primaryKey] }
        val cachedMono = if (needMonoOverlay && primaryVariant != QcfFontVariant.V4_MONO) {
            synchronized(cacheLock) { qcfTypefaceCache[monoKey] }
        } else {
            null
        }
        if (cachedPrimary != null && (!needMonoOverlay || primaryVariant == QcfFontVariant.V4_MONO || cachedMono != null)) {
            recordQcfTypeface(repository, cachedPrimary)
            cachedMono?.let { recordQcfTypeface(repository, it) }
            return@withContext QcfFontLoadResult.Ready(
                primary = cachedPrimary,
                mono = if (primaryVariant == QcfFontVariant.V4_MONO) cachedPrimary else cachedMono,
            )
        }

        val fontFile = ensureLocalQcfFontFile(appContext, repository, clampedPage)
            ?: return@withContext QcfFontLoadResult.OfflineOrFailed(
                pageNumber = clampedPage,
                reason = "Unable to download QCF page $clampedPage font",
            )

        val rawBytes = try {
            fontFile.readBytes()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            null
        }
        if (rawBytes == null || rawBytes.size < 128) {
            runCatching { fontFile.delete() }
            return@withContext QcfFontLoadResult.OfflineOrFailed(
                pageNumber = clampedPage,
                reason = "Corrupt or empty QCF font file for page $clampedPage",
            )
        }

        val primaryHandle = buildAndCacheQcfHandle(
            context = appContext,
            repository = repository,
            pageNumber = clampedPage,
            variant = primaryVariant,
            rawBytes = rawBytes,
            localFontFile = fontFile,
        ) ?: return@withContext QcfFontLoadResult.OfflineOrFailed(
            pageNumber = clampedPage,
            reason = "Failed to decode QCF typeface for page $clampedPage",
        )

        val monoHandle = when {
            !needMonoOverlay -> null
            primaryVariant == QcfFontVariant.V4_MONO -> primaryHandle
            else -> buildAndCacheQcfHandle(
                context = appContext,
                repository = repository,
                pageNumber = clampedPage,
                variant = QcfFontVariant.V4_MONO,
                rawBytes = rawBytes,
                localFontFile = fontFile,
            )
        }

        QcfFontLoadResult.Ready(primary = primaryHandle, mono = monoHandle)
    }

    /**
     * Background-prefetches QCF V4 font files at offsets `[+1, -1, +2, -2, +3, -3]` around
     * [currentPage] without blocking UI rendering.
     */
    fun prefetchQcfNeighbors(
        context: Context,
        repository: BayaanRepository,
        currentPage: Int,
    ) {
        val appContext = context.applicationContext ?: context
        prefetchScope.launch {
            for (offset in QCF_PREFETCH_OFFSETS) {
                val target = currentPage + offset
                if (target !in 1..TOTAL_MUSHAF_PAGES) continue
                try {
                    val localPath = repository.qcfFontPathForPage(appContext.filesDir.absolutePath, target)
                    val file = File(localPath)
                    if (!file.isFile || file.length() < 128L) {
                        ensureLocalQcfFontFile(appContext, repository, target)
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Throwable) {
                    // Best-effort neighbor prefetch
                }
            }
        }
    }

    // ── Compose FontFamily Helpers (Reading List, Study & Existing Callers) ───

    /**
     * Resolves the best available Compose [FontFamily] for a Mushaf page's [script],
     * [rewayah], and [pageNumber]. Never throws; falls back cleanly to `FontFamily.Serif`.
     */
    fun loadMushafFontFamily(
        context: Context,
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int = 1,
    ): FontFamily {
        // The IndoPak font lacks marks every other rewayah needs (`getDkFontFamily`).
        val drawnScript =
            if (script == MushafScript.INDO_PAK && rewayah != RewayahId.HAFS) MushafScript.MADANI_1421 else script
        val cacheKey = when (drawnScript) {
            MushafScript.QCF_V1, MushafScript.QCF_V2 -> "${drawnScript.name}:p$pageNumber"
            else -> drawnScript.name
        }
        synchronized(cacheLock) {
            composeFontCache[cacheKey]?.let { return it }
        }

        val candidates = candidatePathsFor(drawnScript, pageNumber)
        val loaded = loadFirstAvailableTypeface(context, candidates)
        val family = if (loaded != null) FontFamily(Typeface(loaded)) else FontFamily.Serif

        synchronized(cacheLock) {
            if (composeFontCache.size >= MAX_COMPOSE_FONTS) {
                val eldest = composeFontCache.entries.firstOrNull()?.key
                if (eldest != null) composeFontCache.remove(eldest)
            }
            composeFontCache[cacheKey] = family
        }
        return family
    }

    /**
     * Loads the KFGQPC Uthmani font for root and lemma chips. Never for verse text: it lacks the
     * open tanween marks (U+08F0..U+08F2) of the mushaf's words.
     */
    fun loadArabicReadingFontFamily(context: Context): FontFamily {
        val appContext = context.applicationContext ?: context
        val cacheKey = "arabic_reading_body"
        synchronized(cacheLock) {
            composeFontCache[cacheKey]?.let { return it }
        }
        val candidates = listOf(
            "fonts/UthmanicHafs1Ver18.ttf",
            "fonts/Uthmani.otf",
            "fonts/ScheherazadeNew-Regular.ttf",
            "fonts/DigitalKhattFont.otf",
        )
        val loaded = loadFirstAvailableTypeface(appContext, candidates)
        val family = if (loaded != null) FontFamily(Typeface(loaded)) else FontFamily.Serif
        synchronized(cacheLock) {
            composeFontCache[cacheKey] = family
        }
        return family
    }

    /** Loads `surah_names.ttf` calligraphic Surah glyph font for `SurahItem` (`MushafSearchView`). */
    fun loadSurahNamesGlyphFontFamily(context: Context): FontFamily {
        val appContext = context.applicationContext ?: context
        val cacheKey = "surah_names_glyph"
        synchronized(cacheLock) {
            composeFontCache[cacheKey]?.let { return it }
        }
        val loaded = loadFirstAvailableTypeface(
            appContext,
            listOf("fonts/surah_names.ttf", "fonts/surah_names_2.ttf"),
        )
        val family = if (loaded != null) FontFamily(Typeface(loaded)) else FontFamily.Serif
        synchronized(cacheLock) {
            composeFontCache[cacheKey] = family
        }
        return family
    }

    /** Loads `ScheherazadeNew-Regular.ttf` for Reading Theme preview `"ب"` glyphs (`ReadingThemeContent`). */
    fun loadScheherazadeFontFamily(context: Context): FontFamily {
        val appContext = context.applicationContext ?: context
        val cacheKey = "scheherazade_new"
        synchronized(cacheLock) {
            composeFontCache[cacheKey]?.let { return it }
        }
        val loaded = loadFirstAvailableTypeface(
            appContext,
            listOf("fonts/ScheherazadeNew-Regular.ttf", "fonts/UthmanicHafs1Ver18.ttf"),
        )
        val family = if (loaded != null) FontFamily(Typeface(loaded)) else FontFamily.Serif
        synchronized(cacheLock) {
            composeFontCache[cacheKey] = family
        }
        return family
    }

    /**
     * Loads multi-weight `IBM Plex Sans Arabic` Compose [FontFamily] for Arabic UI prose
     * (I'rab grammatical analysis, Gharib definitions, Arabic Tafseer prose) even when the active
     * UI language is English (Manrope).
     */
    fun loadArabicUiFontFamily(context: Context): FontFamily {
        val appContext = context.applicationContext ?: context
        val cacheKey = "arabic_ui_plex"
        synchronized(cacheLock) {
            composeFontCache[cacheKey]?.let { return it }
        }
        val specs = listOf(
            "IBMPlexSansArabic-ExtraLight.ttf" to FontWeight.ExtraLight,
            "IBMPlexSansArabic-Light.ttf" to FontWeight.Light,
            "IBMPlexSansArabic-Regular.ttf" to FontWeight.Normal,
            "IBMPlexSansArabic-Medium.ttf" to FontWeight.Medium,
            "IBMPlexSansArabic-SemiBold.ttf" to FontWeight.SemiBold,
            "IBMPlexSansArabic-Bold.ttf" to FontWeight.Bold,
            "IBMPlexSansArabic-Bold.ttf" to FontWeight.ExtraBold,
        )
        val fontsDir = File(appContext.filesDir, "bayaan_data/fonts")
        val loadedFonts = specs.mapNotNull { (filename, weight) ->
            val extracted = File(fontsDir, filename)
            if (extracted.isFile && extracted.length() > 0L) {
                runCatching { ComposeFont(file = extracted, weight = weight) }.getOrNull()
            } else {
                runCatching {
                    appContext.assets.open("fonts/$filename").close()
                    ComposeFont(path = "fonts/$filename", assetManager = appContext.assets, weight = weight)
                }.getOrNull()
            }
        }
        val family = if (loadedFonts.isNotEmpty()) FontFamily(loadedFonts) else FontFamily.SansSerif
        synchronized(cacheLock) {
            composeFontCache[cacheKey] = family
        }
        return family
    }

    /** Clears all in-memory font caches under low-memory pressure or after QCF pack installs. */
    fun clearCache() {
        synchronized(cacheLock) {
            composeFontCache.clear()
            dkHandleCache.clear()
            ornamentTypefaceCache.clear()
            qcfTypefaceCache.clear()
        }
    }

    /** Candidate relative font paths preserved for host tests and Compose font resolution. */
    internal fun candidatePathsFor(script: MushafScript, pageNumber: Int): List<String> = when (script) {
        MushafScript.INDO_PAK -> listOf(
            "fonts/DigitalKhattIndoPak.otf",
            "mushaf/indopak/DigitalKhattIndoPak.otf",
            "fonts/Uthmani.otf",
            "fonts/ScheherazadeNew-Regular.ttf",
        )
        MushafScript.QCF_V2 -> listOf(
            "qcf-fonts/p$pageNumber-v4.ttf",
            "fonts/qcf_v2/p$pageNumber.ttf",
            "fonts/DigitalKhattFont.otf",
            "fonts/UthmanicHafs1Ver18.ttf",
        )
        MushafScript.QCF_V1 -> listOf(
            "qcf-fonts/p$pageNumber-v4.ttf",
            "fonts/qcf_v1/p$pageNumber.ttf",
            "fonts/DigitalKhattFont.otf",
            "fonts/UthmanicHafs1Ver18.ttf",
        )
        MushafScript.MADANI_1405 -> listOf(
            "fonts/DigitalKhattQuranicV1.otf",
            "mushaf/digitalkhatt/DigitalKhattQuranicV1.otf",
            "fonts/DigitalKhattFont.otf",
            "fonts/UthmanicHafs1Ver18.ttf",
            "fonts/Uthmani.otf",
            "fonts/ScheherazadeNew-Regular.ttf",
        )
        MushafScript.MADANI_1421,
        MushafScript.MADANI_1441,
        -> listOf(
            "fonts/DigitalKhattFont.otf",
            "mushaf/digitalkhatt/DigitalKhattFont.otf",
            "fonts/UthmanicHafs1Ver18.ttf",
            "fonts/Uthmani.otf",
            "fonts/ScheherazadeNew-Regular.ttf",
        )
    }

    // ── Private Helpers ───────────────────────────────────────────────────────

    private suspend fun ensureLocalQcfFontFile(
        context: Context,
        repository: BayaanRepository,
        pageNumber: Int,
    ): File? {
        val appContext = context.applicationContext ?: context
        val docsDir = appContext.filesDir.absolutePath
        val expectedPath = repository.qcfFontPathForPage(docsDir, pageNumber)
        val expectedFile = File(expectedPath)
        if (expectedFile.isFile && expectedFile.length() >= 128L) {
            return expectedFile
        }

        // Check bundled extracted bayaan_data fallback if present
        val bundledFile = File(File(appContext.filesDir, "bayaan_data/qcf-fonts"), "p$pageNumber-v4.ttf")
        if (bundledFile.isFile && bundledFile.length() >= 128L) {
            return bundledFile
        }

        // Deduplicate concurrent network downloads for the same page; clean up strictly when the
        // owner download job completes (never when a swiping awaiter cancels) to prevent concurrent
        // ResumableFileDownloader writes to the same .part file.
        var created: Deferred<File?>? = null
        val deferred = inFlightDownloads.computeIfAbsent(pageNumber) {
            prefetchScope.async {
                downloadQcfPageFont(appContext, repository, docsDir, pageNumber)
            }.also { created = it }
        }
        created?.let { owned ->
            owned.invokeOnCompletion {
                inFlightDownloads.remove(pageNumber, owned)
            }
        }
        return deferred.await()
    }

    private suspend fun downloadQcfPageFont(
        context: Context,
        repository: BayaanRepository,
        docsDir: String,
        pageNumber: Int,
    ): File? {
        val plan = try {
            repository.planQcfPageDownload(docsDir, pageNumber)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            Log.w(TAG, "planQcfPageDownload failed for p$pageNumber", err)
            return null
        }
        val spec = plan.specs.firstOrNull() ?: return null
        val finalFile = File(spec.finalPath)
        if (finalFile.isFile && finalFile.length() >= 128L) {
            return finalFile
        }

        val okHttp = resolveOkHttpClient(context)
        val downloader = ResumableFileDownloader(okHttpClient = okHttp)
        val result = downloader.downloadToPart(
            url = spec.url,
            partFile = File(spec.partPath),
        )
        return when (result) {
            is TransferResult.Staged -> {
                val committedPath = repository.qcfCommitStagedFont(docsDir, pageNumber)
                val committedFile = committedPath?.let(::File) ?: finalFile
                committedFile.takeIf { it.isFile && it.length() >= 128L }
            }
            is TransferResult.Paused,
            is TransferResult.Failed,
            -> {
                Log.w(TAG, "QCF p$pageNumber download failed: $result")
                null
            }
        }
    }

    private suspend fun buildAndCacheQcfHandle(
        context: Context,
        repository: BayaanRepository,
        pageNumber: Int,
        variant: QcfFontVariant,
        rawBytes: ByteArray,
        localFontFile: File,
    ): QcfTypefaceHandle? {
        val patchedBytes = try {
            repository.patchQcfFontVariant(rawBytes, variant.id)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            Log.w(TAG, "patchQcfFontVariant failed for p$pageNumber (${variant.id})", err)
            // Never cache unpatched light-mode rawBytes under v4-dark or v4-mono keys!
            if (variant != QcfFontVariant.V4) return null
            rawBytes
        }

        val typeface = createTypefaceFromBytes(
            context = context,
            bytes = patchedBytes,
            cacheFilename = "p$pageNumber-${variant.id}.ttf",
        )
        if (typeface == null) {
            // Delete corrupt source font so Retry fetches a clean copy
            Log.w(TAG, "Corrupt QCF font detected at ${localFontFile.absolutePath}; deleting")
            runCatching { localFontFile.delete() }
            return null
        }

        val handle = QcfTypefaceHandle(
            pageNumber = pageNumber,
            variant = variant,
            typeface = typeface,
            localFontPath = localFontFile.absolutePath,
            byteSize = patchedBytes.size.toLong(),
        )

        recordQcfTypeface(repository, handle)
        val key = qcfCacheKey(pageNumber, variant)
        synchronized(cacheLock) {
            while (qcfTypefaceCache.size >= MAX_QCF_TYPEFACES) {
                val eldest = qcfTypefaceCache.entries.firstOrNull()?.key ?: break
                qcfTypefaceCache.remove(eldest)
            }
            qcfTypefaceCache[key] = handle
        }
        return handle
    }

    /**
     * Tells Rust's LRU that [handle] was loaded or used again, so that the entry it evicts is the
     * least recently used one, and drops that entry here.
     */
    private fun recordQcfTypeface(repository: BayaanRepository, handle: QcfTypefaceHandle) {
        val outcome = try {
            repository.qcfRecordTypefaceLoaded(
                pageNumber = handle.pageNumber,
                variant = handle.variant.id,
                byteSize = handle.byteSize,
            )
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            return
        }
        val evictedPage = outcome.evictedPage ?: return
        val evictedVariant = outcome.evictedVariant ?: return
        synchronized(cacheLock) {
            qcfTypefaceCache.remove("p${evictedPage.toInt()}-$evictedVariant")
        }
    }

    private fun createTypefaceFromBytes(
        context: Context,
        bytes: ByteArray,
        cacheFilename: String,
    ): AndroidTypeface? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            createTypefaceFromDirectBufferApi29(bytes)?.let { return it }
        }
        return runCatching {
            val dir = File(context.cacheDir, "qcf-patched").apply { mkdirs() }
            val destFile = File(dir, cacheFilename)
            val tempFile = File.createTempFile(
                "qcf-${cacheFilename.removeSuffix(".ttf")}-",
                ".tmp",
                dir,
            )
            try {
                tempFile.writeBytes(bytes)
                if (!tempFile.renameTo(destFile)) {
                    destFile.writeBytes(bytes)
                }
            } finally {
                if (tempFile.exists()) {
                    tempFile.delete()
                }
            }
            AndroidTypeface.createFromFile(destFile)
        }.onFailure { err ->
            Log.w(TAG, "File-backed Typeface load failed for $cacheFilename", err)
        }.getOrNull()
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun createTypefaceFromDirectBufferApi29(bytes: ByteArray): AndroidTypeface? =
        runCatching {
            val directBuf = ByteBuffer.allocateDirect(bytes.size)
            directBuf.put(bytes)
            directBuf.rewind()
            val font = PlatformFont.Builder(directBuf).build()
            val family = PlatformFontFamily.Builder(font).build()
            AndroidTypeface.CustomFallbackBuilder(family).build()
        }.onFailure { err ->
            Log.w(TAG, "Direct-buffer PlatformFont decode failed", err)
        }.getOrNull()

    private fun dkCandidatePaths(
        renderer: MushafRenderer,
        fontFamilyHint: String?,
    ): List<String> {
        val hintLower = fontFamilyHint.orEmpty().lowercase()
        return when {
            "indopak" in hintLower || renderer == MushafRenderer.DK_INDOPAK -> listOf(
                "fonts/DigitalKhattIndoPak.otf",
                "mushaf/indopak/DigitalKhattIndoPak.otf",
                "fonts/DigitalKhattFont.otf",
                "fonts/UthmanicHafs1Ver18.ttf",
            )
            "v1" in hintLower || "quranic" in hintLower || renderer == MushafRenderer.DK_V1 -> listOf(
                "fonts/DigitalKhattQuranicV1.otf",
                "mushaf/digitalkhatt/DigitalKhattQuranicV1.otf",
                "fonts/DigitalKhattFont.otf",
                "fonts/UthmanicHafs1Ver18.ttf",
            )
            else -> listOf(
                "fonts/DigitalKhattFont.otf",
                "mushaf/digitalkhatt/DigitalKhattFont.otf",
                "fonts/DigitalKhattQuranicV1.otf",
                "fonts/UthmanicHafs1Ver18.ttf",
            )
        }
    }

    private fun loadCachedOrnament(
        context: Context,
        cacheKey: String,
        candidates: List<String>,
    ): AndroidTypeface? {
        synchronized(cacheLock) {
            if (ornamentTypefaceCache.containsKey(cacheKey)) {
                return ornamentTypefaceCache[cacheKey]
            }
        }
        val tf = loadFirstAvailableTypeface(context, candidates)
        synchronized(cacheLock) {
            ornamentTypefaceCache[cacheKey] = tf
        }
        return tf
    }

    private fun loadFirstAvailableNativeHandle(
        context: Context,
        relativePaths: List<String>,
        sourceKey: String,
    ): DkNativeFontHandle? {
        val dataRoot = File(context.filesDir, "bayaan_data")
        for (rel in relativePaths) {
            val extractedFile = File(dataRoot, rel)
            if (extractedFile.isFile && extractedFile.length() > 0L) {
                val tf = readableTypeface(extractedFile)
                if (tf != null) {
                    val pf = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        buildPlatformFontFromFileApi29(extractedFile)
                    } else {
                        null
                    }
                    return DkNativeFontHandle(tf, pf, "$sourceKey:$rel", glyphTypeface(context, rel) { extractedFile.readBytes() })
                }
            }
            val directFile = File(context.filesDir, rel)
            if (directFile.isFile && directFile.length() > 0L) {
                val tf = readableTypeface(directFile)
                if (tf != null) {
                    val pf = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        buildPlatformFontFromFileApi29(directFile)
                    } else {
                        null
                    }
                    return DkNativeFontHandle(tf, pf, "$sourceKey:$rel", glyphTypeface(context, rel) { directFile.readBytes() })
                }
            }
            val assetTf = runCatching { AndroidTypeface.createFromAsset(context.assets, rel) }.getOrNull()
            if (assetTf != null) {
                val pf = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    buildPlatformFontFromAssetApi29(context, rel)
                } else {
                    null
                }
                return DkNativeFontHandle(
                    assetTf,
                    pf,
                    "$sourceKey:asset:$rel",
                    glyphTypeface(context, rel) { context.assets.open(rel).use { it.readBytes() } },
                )
            }
        }
        return null
    }

    private fun glyphTypeface(context: Context, path: String, bytes: () -> ByteArray?): AndroidTypeface? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            null
        } else {
            GlyphFont.load(context, path.substringAfterLast('/'), bytes)
        }

    /** Android 7 cannot read every font and then answers with its own, so the next candidate is taken. */
    private fun readableTypeface(file: File): AndroidTypeface? =
        runCatching { AndroidTypeface.createFromFile(file) }.getOrNull()?.takeIf { it != AndroidTypeface.DEFAULT }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun buildPlatformFontFromFileApi29(file: File): PlatformFont? =
        runCatching { PlatformFont.Builder(file).build() }.getOrNull()

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun buildPlatformFontFromAssetApi29(context: Context, assetPath: String): PlatformFont? =
        runCatching { PlatformFont.Builder(context.assets, assetPath).build() }.getOrNull()

    private fun loadFirstAvailableTypeface(
        context: Context,
        relativePaths: List<String>,
    ): AndroidTypeface? {
        val dataRoot = File(context.filesDir, "bayaan_data")
        for (rel in relativePaths) {
            val extractedFile = File(dataRoot, rel)
            if (extractedFile.isFile && extractedFile.length() > 0L) {
                val tf = runCatching { AndroidTypeface.createFromFile(extractedFile) }.getOrNull()
                if (tf != null) return tf
            }
            val directFile = File(context.filesDir, rel)
            if (directFile.isFile && directFile.length() > 0L) {
                val tf = runCatching { AndroidTypeface.createFromFile(directFile) }.getOrNull()
                if (tf != null) return tf
            }
            val assetTf = runCatching { AndroidTypeface.createFromAsset(context.assets, rel) }.getOrNull()
            if (assetTf != null) return assetTf
        }
        return null
    }

    private fun resolveOkHttpClient(context: Context): OkHttpClient {
        val appClient = (context.applicationContext as? BayaanApplication)?.okHttpClient
        if (appClient != null) return appClient
        return fallbackOkHttp ?: synchronized(cacheLock) {
            fallbackOkHttp ?: OkHttpClient().also { fallbackOkHttp = it }
        }
    }

    private fun qcfCacheKey(pageNumber: Int, variant: QcfFontVariant): String =
        "p$pageNumber-${variant.id}"
}

@Composable
fun rememberMushafFontFamily(
    script: MushafScript,
    rewayah: RewayahId,
    pageNumber: Int = 1,
): FontFamily {
    val context = LocalContext.current
    val keyPage = if (script == MushafScript.QCF_V1 || script == MushafScript.QCF_V2) pageNumber else 0
    return remember(script, rewayah, keyPage) {
        MushafFontLoader.loadMushafFontFamily(
            context = context,
            script = script,
            rewayah = rewayah,
            pageNumber = pageNumber,
        )
    }
}

@Composable
fun rememberSurahNamesGlyphFontFamily(): FontFamily {
    val context = LocalContext.current
    return remember { MushafFontLoader.loadSurahNamesGlyphFontFamily(context) }
}

@Composable
fun rememberScheherazadeFontFamily(): FontFamily {
    val context = LocalContext.current
    return remember { MushafFontLoader.loadScheherazadeFontFamily(context) }
}

@Composable
fun rememberArabicUiFontFamily(): FontFamily {
    val context = LocalContext.current
    return remember { MushafFontLoader.loadArabicUiFontFamily(context) }
}
