package com.bayaan.nativeapp.ui.settings

import android.content.Context
import android.os.StatFs
import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiClearCacheReport
import com.bayaan.core.ffi.FfiDownloadDeleteReport
import com.bayaan.core.ffi.FfiFormattedStorageBytes
import com.bayaan.core.ffi.FfiStorageCategoryId
import com.bayaan.core.ffi.FfiStorageCategorySpec
import com.bayaan.core.ffi.FfiStoragePaths
import com.bayaan.core.ffi.FfiStorageUsageSummary
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import java.io.File
import java.util.Locale

/**
 * Download task classification used by [DownloadTask] and `BayaanDownloadsBridge`.
 * Kept source-compatible with the data/download layer.
 */
enum class StorageCategory(val label: String) {
    AUDIO("Audio"),
    MUSHAF("Mushaf databases & fonts"),
    TRANSLATIONS("Translations & Tafaseer"),
    STUDY("Study databases"),
    HIFZ("Hifz models"),
    CACHE("Cache"),
    OTHER("Other"),
}

data class FileEntry(val path: String, val sizeBytes: Long, val isCache: Boolean = false)

data class StorageBreakdown(val bytesByCategory: Map<StorageCategory, Long>) {
    val totalBytes: Long get() = bytesByCategory.values.sum()
    fun bytes(c: StorageCategory): Long = bytesByCategory[c] ?: 0L
    fun fraction(c: StorageCategory): Float = if (totalBytes == 0L) 0f else bytes(c).toFloat() / totalBytes

    /** Categories with non-zero usage, largest first. */
    val ranked: List<Pair<StorageCategory, Long>>
        get() = bytesByCategory.filterValues { it > 0 }.toList().sortedByDescending { it.second }
}

/**
 * Pure file classification & byte formatting utilities.
 * Live device storage measurement and safe cache/download cleanup live exclusively in
 * [SafeStorageManager] backed by Rust `IR-AND-002` (`BayaanEngine.storageUsageBreakdown`,
 * `storageUsageSummaryForDevice`, `clearCacheDirectoryResilient`, and
 * `downloadPlanOrphanSweepWithBundledAssets`).
 */
object StorageCalculator {
    fun categorize(entry: FileEntry): StorageCategory {
        val p = entry.path.lowercase(Locale.ROOT)
        val name = p.substringAfterLast('/')
        return when {
            entry.isCache -> StorageCategory.CACHE
            "hifz" in p || name.endsWith(".onnx") || name.endsWith(".tflite") || "/models/" in p -> StorageCategory.HIFZ
            name.endsWith(".mp3") || name.endsWith(".m4a") || name.endsWith(".ogg") || name.endsWith(".opus") || "/audio/" in p -> StorageCategory.AUDIO
            "translation" in p || "tafaseer" in p || "tafseer" in p -> StorageCategory.TRANSLATIONS
            "timestamps" in p || "wbw" in p || "irab" in p || "gharib" in p || "study" in p || "rasm" in p -> StorageCategory.STUDY
            "qcf" in p || name.endsWith(".ttf") || name.endsWith(".otf") || "mushaf" in p || name.startsWith("dk_") || "digital-khatt" in p -> StorageCategory.MUSHAF
            else -> StorageCategory.OTHER
        }
    }

    fun breakdown(files: List<FileEntry>): StorageBreakdown {
        val map = StorageCategory.entries.associateWith { 0L }.toMutableMap()
        files.forEach { f ->
            val c = categorize(f)
            map[c] = (map[c] ?: 0L) + f.sizeBytes.coerceAtLeast(0)
        }
        return StorageBreakdown(map)
    }

    fun formatBytes(bytes: Long): String {
        val safe = bytes.coerceAtLeast(0L)
        if (safe < 1024L) return "$safe B"
        val units = arrayOf("KB", "MB", "GB", "TB")
        var v = safe.toDouble() / 1024.0
        var i = 0
        while (v >= 1024.0 && i < units.lastIndex) {
            v /= 1024.0
            i++
        }
        return String.format(Locale.US, if (v >= 100 || i == 0 && v >= 10) "%.0f %s" else "%.1f %s", v, units[i])
    }

    /** Formats bytes strictly via Rust `BayaanEngine.formatStorageBytes` + localized unit template. */
    fun formatBytesLocalized(
        bytes: ULong,
        engine: BayaanEngine?,
        strings: BayaanStrings,
    ): String {
        if (engine != null) {
            val ffiLang = if (strings.language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN
            val formatted: FfiFormattedStorageBytes? = runCatching {
                engine.formatStorageBytes(bytes, ffiLang)
            }.getOrNull()
            if (formatted != null) {
                val fallbackUnit = when {
                    formatted.unitI18nKey.endsWith(".bytes") || formatted.unitI18nKey.endsWith("bytes") -> "B"
                    formatted.unitI18nKey.endsWith(".kb") || formatted.unitI18nKey.endsWith("kilobytes") -> "KB"
                    formatted.unitI18nKey.endsWith(".mb") || formatted.unitI18nKey.endsWith("megabytes") -> "MB"
                    formatted.unitI18nKey.endsWith(".gb") || formatted.unitI18nKey.endsWith("gigabytes") -> "GB"
                    formatted.unitI18nKey.endsWith(".tb") || formatted.unitI18nKey.endsWith("terabytes") -> "TB"
                    else -> "B"
                }
                val resolved = strings.format(
                    key = formatted.unitI18nKey,
                    params = mapOf("value" to formatted.value),
                    fallback = "${formatted.value} $fallbackUnit",
                )
                return if ("{{value}}" in resolved) {
                    resolved.replace("{{value}}", formatted.value)
                } else {
                    resolved
                }
            }
        }
        return formatBytes(bytes.toLong())
    }
}

/** Complete 5-segment storage view snapshot hydrated strictly from Rust (`IR-AND-002`). */
data class SafeStorageSnapshot(
    val summary: FfiStorageUsageSummary,
    val categories: List<FfiStorageCategorySpec>,
    val protectedCacheExclusions: List<String>,
) {
    fun bytesFor(categoryId: FfiStorageCategoryId): ULong = when (categoryId) {
        FfiStorageCategoryId.OTHER_APPS -> summary.usage.otherAppsBytes
        FfiStorageCategoryId.DOWNLOADS -> summary.usage.downloadsBytes
        FfiStorageCategoryId.UPLOADS -> summary.usage.uploadsBytes
        FfiStorageCategoryId.CACHE -> summary.usage.cacheBytes
        FfiStorageCategoryId.FREE -> summary.usage.deviceFreeBytes
    }

    fun percentFor(categoryId: FfiStorageCategoryId): Float = when (categoryId) {
        FfiStorageCategoryId.OTHER_APPS -> summary.segments.otherAppsPct.toFloat()
        FfiStorageCategoryId.DOWNLOADS -> summary.segments.downloadsPct.toFloat()
        FfiStorageCategoryId.UPLOADS -> summary.segments.uploadsPct.toFloat()
        FfiStorageCategoryId.CACHE -> summary.segments.cachePct.toFloat()
        FfiStorageCategoryId.FREE -> summary.segments.freePct.toFloat()
    }
}

/** Audit result of a Rust-governed safe cache clear + `.part` orphan sweep (`IR-AND-002`). */
data class SafeClearCacheResult(
    val cacheReport: FfiClearCacheReport,
    val orphanFilesDeleted: Int,
    val orphanBytesReclaimed: Long,
    val clearedPlayerCacheKeys: Int,
    val clearedHistoryEntries: Int,
) {
    val totalReclaimedBytes: Long
        get() = cacheReport.reclaimedBytes.toLong() + orphanBytesReclaimed
}

/** Audit result of removing all offline downloads via Rust (`deleteAllDownloadsAndFiles` + orphan sweep). */
data class SafeRemoveDownloadsResult(
    val deleteReport: FfiDownloadDeleteReport,
    val orphanFilesDeleted: Int,
)

/**
 * Android `IR-AND-002` Safe Storage manager delegating 100% of storage scanning, 5-segment bar
 * math, protected cache exclusions, cache clearing, `.part` orphan sweeping, and download deletion
 * to Rust [BayaanEngine].
 *
 * Protected directories that are NEVER deleted by [safeClearCache]:
 * - `<filesDir>/bayaan_data/` (`bundledAssetsDir` — bundled Mushaf DBs, fonts, locales)
 * - `<filesDir>/user-recitations/` (user uploaded audio recitations)
 * - `<cacheDir>/sentry`, `<cacheDir>/io.sentry`, `<cacheDir>/bayaan-car`, `<cacheDir>/code_cache`,
 *   `<cacheDir>/androidx.work`, `<cacheDir>/com.apple.nsurlsessiond` (from Rust `storageProtectedCacheExclusions()`)
 */
object SafeStorageManager {
    private const val TAG = "SafeStorageManager"
    const val BUNDLED_ASSETS_DIR_NAME = "bayaan_data"
    const val SQLITE_DIR_NAME = "SQLite"

    /** Builds canonical [FfiStoragePaths] always passing `bundledAssetsDir = <filesDir>/bayaan_data`. */
    fun buildPaths(context: Context): FfiStoragePaths = buildPaths(
        filesDir = context.filesDir,
        cacheDir = context.cacheDir,
    )

    /** Pure path constructor for deterministic tests and custom directories. */
    fun buildPaths(
        filesDir: File,
        cacheDir: File,
        sqliteDir: File = File(filesDir, SQLITE_DIR_NAME),
        bundledAssetsDir: File = File(filesDir, BUNDLED_ASSETS_DIR_NAME),
    ): FfiStoragePaths = FfiStoragePaths(
        documentsDir = filesDir.absolutePath,
        cachesDir = cacheDir.absolutePath,
        sqliteDir = sqliteDir.absolutePath,
        bundledAssetsDir = bundledAssetsDir.absolutePath,
    )

    /** Queries the authoritative protected cache directory exclusion list from Rust (`IR-AND-002`). */
    fun protectedCacheExclusions(engine: BayaanEngine): List<String> =
        engine.storageProtectedCacheExclusions()

    /** Computes full 5-segment device & app storage breakdown strictly via Rust. */
    fun loadUsageSummary(
        paths: FfiStoragePaths,
        engine: BayaanEngine,
        statFsDir: File = File(paths.documentsDir),
    ): SafeStorageSnapshot {
        val (deviceTotal, deviceFree) = readDeviceDiskBytes(statFsDir)
        val summary = engine.storageUsageSummaryForDevice(
            paths = paths,
            deviceTotalBytes = deviceTotal.toULong(),
            deviceFreeBytes = deviceFree.toULong(),
        )
        val categories = engine.storageCategories()
        val exclusions = engine.storageProtectedCacheExclusions()
        return SafeStorageSnapshot(
            summary = summary,
            categories = categories,
            protectedCacheExclusions = exclusions,
        )
    }

    /**
     * Executes `origin/develop`'s Safe Clear Cache workflow (`IR-AND-002`):
     * 1. Stops/resets the audio player via [onStopAndResetPlayer].
     * 2. Clears persisted player cache keys returned by Rust `storageClearPlayerCacheKeys()` and
     *    clears listening history (`clearListeningHistory()`).
     * 3. Clears `<cacheDir>` via Rust `clearCacheDirectoryResilient(cachesDir, bundledAssetsDir)`
     *    strictly preserving all Rust-protected cache entries (`sentry`, `io.sentry`, `bayaan-car`,
     *    `code_cache`, `androidx.work`, `com.apple.nsurlsessiond`) and never touching `bayaan_data/`
     *    or `user-recitations/`.
     * 4. Executes Rust `downloadPlanOrphanSweepWithBundledAssets(...)` to clean stale `.part` orphans.
     */
    suspend fun safeClearCache(
        paths: FfiStoragePaths,
        engine: BayaanEngine,
        onStopAndResetPlayer: suspend () -> Unit = {},
    ): SafeClearCacheResult {
        runCatching { onStopAndResetPlayer() }
            .onFailure { err -> Log.w(TAG, "Player reset hook failed during clear cache", err) }

        var clearedKeys = 0
        for (key in engine.storageClearPlayerCacheKeys()) {
            if (runCatching { engine.deletePreference(key) }.getOrDefault(false)) {
                clearedKeys += 1
            }
        }
        val clearedHistory = runCatching { engine.clearListeningHistory().toInt() }.getOrDefault(0)

        val cachesDir = paths.cachesDir
        val cacheReport = if (!cachesDir.isNullOrBlank()) {
            engine.clearCacheDirectoryResilient(
                cachesDir = cachesDir,
                bundledAssetsDir = paths.bundledAssetsDir,
            )
        } else {
            FfiClearCacheReport(deletedEntries = 0u, reclaimedBytes = 0UL, errors = emptyList())
        }

        val (orphanCount, orphanBytes) = sweepOrphans(paths, engine)
        return SafeClearCacheResult(
            cacheReport = cacheReport,
            orphanFilesDeleted = orphanCount,
            orphanBytesReclaimed = orphanBytes,
            clearedPlayerCacheKeys = clearedKeys,
            clearedHistoryEntries = clearedHistory,
        )
    }

    /**
     * Cancels active downloads, stops/resets audio playback, and removes all offline downloaded
     * Quran content via Rust `deleteAllDownloadsAndFiles` + `.part` orphan sweep, preserving
     * `bayaan_data/`, `user-recitations/`, `qcf-fonts/`, and `bayaan_user.db`.
     */
    suspend fun safeRemoveAllDownloads(
        paths: FfiStoragePaths,
        engine: BayaanEngine,
        onCancelActiveDownloads: suspend () -> Unit = {},
        onStopAndResetPlayer: suspend () -> Unit = {},
    ): SafeRemoveDownloadsResult {
        runCatching { onCancelActiveDownloads() }
            .onFailure { err -> Log.w(TAG, "Cancel active downloads hook failed", err) }
        runCatching { onStopAndResetPlayer() }
            .onFailure { err -> Log.w(TAG, "Player reset hook failed during remove downloads", err) }
        return removeAllDownloads(paths, engine)
    }

    /**
     * Removes all offline downloaded Quran content via Rust `deleteAllDownloadsAndFiles`
     * followed by Rust's `.part` orphan sweep, leaving `bayaan_data/` and `user-recitations/` intact.
     */
    fun removeAllDownloads(
        paths: FfiStoragePaths,
        engine: BayaanEngine,
    ): SafeRemoveDownloadsResult {
        val deleteReport = engine.deleteAllDownloadsAndFiles(paths.documentsDir)
        val (orphanCount, _) = sweepOrphans(paths, engine)
        return SafeRemoveDownloadsResult(
            deleteReport = deleteReport,
            orphanFilesDeleted = orphanCount,
        )
    }

    /** Executes Rust `downloadPlanOrphanSweepWithBundledAssets` and deletes ONLY approved orphan paths. */
    fun sweepOrphans(
        paths: FfiStoragePaths,
        engine: BayaanEngine,
    ): Pair<Int, Long> {
        val plan = engine.downloadPlanOrphanSweepWithBundledAssets(
            docsDir = paths.documentsDir,
            cachesDir = paths.cachesDir,
            bundledAssetsDir = paths.bundledAssetsDir,
        )
        val protectedNames = plan.protectedCacheEntries.toSet()
        val bundledCanonical = paths.bundledAssetsDir?.let { runCatching { File(it).canonicalPath }.getOrNull() }
        var deletedCount = 0
        var reclaimedBytes = 0L

        for (rawPath in plan.pathsToDelete) {
            val file = File(rawPath)
            if (!file.exists()) continue
            val canonical = runCatching { file.canonicalPath }.getOrNull() ?: file.absolutePath
            if (bundledCanonical != null && (canonical == bundledCanonical || canonical.startsWith("$bundledCanonical/"))) {
                continue
            }
            if (file.name in protectedNames) continue
            val size = if (file.isFile) file.length() else 0L
            val deleted = if (file.isDirectory) file.deleteRecursively() else file.delete()
            if (deleted) {
                deletedCount += 1
                reclaimedBytes += size
            }
        }
        return deletedCount to reclaimedBytes
    }

    private fun readDeviceDiskBytes(dir: File): Pair<Long, Long> = runCatching {
        val target = if (dir.exists()) dir else dir.parentFile ?: File("/")
        val stat = StatFs(target.absolutePath)
        stat.totalBytes.coerceAtLeast(0L) to stat.availableBytes.coerceAtLeast(0L)
    }.getOrDefault(0L to 0L)
}
