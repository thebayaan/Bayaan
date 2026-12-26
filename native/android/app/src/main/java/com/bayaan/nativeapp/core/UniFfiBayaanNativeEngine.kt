package com.bayaan.nativeapp.core

import android.app.ActivityManager
import android.content.Context
import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.BayaanEngineObserver
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiAssetLoadReport
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiDivisionMarkerKind
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiLanguageConfig
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiNavigationCommand
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.core.ffi.coreVersion as ffiCoreVersion
import com.bayaan.core.ffi.validateMushafPage as ffiValidateMushafPage
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseKey
import java.io.Closeable
import java.io.File
import java.lang.ref.WeakReference
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Concrete Android runtime implementation of [BayaanNativeEngine] calling directly into
 * the compiled Rust UniFFI [BayaanEngine] (`libbayaan_ffi.so`).
 *
 * Lifecycle & cold-boot architecture:
 * - **Phase 1 (Non-Blocking Cold Launch):** [openFast] opens ONLY `UserDb` (WAL mode) and
 *   embedded `en`/`ar` `LocaleStore` in `< 15 ms` without blocking UI startup.
 * - **Observer Binding:** Registers a weak-forwarding [BayaanEngineObserver] via `setObserver`
 *   emitting typed [FfiEngineEvent] push notifications onto [engineEvents]. Always detaches
 *   via `clearObserver()` before closing so Rust drops its `Arc` handle immediately.
 * - **Phase 2 (Background Hydration):** [hydrateBackground] / [reloadAssetsDir] open Mushaf,
 *   fonts, QCF pages JSON, locales, timestamps, reciters, adhkar, search, study DBs, and
 *   bundled translations/tafaseer off-main with cooperative [FfiCancellationToken] support.
 */
class UniFfiBayaanNativeEngine(
    initialEngine: BayaanEngine,
    private val assetsRootDir: File? = null,
) : BayaanNativeEngine,
    NativeUserDataStore by UniFfiUserDataStore(initialEngine),
    NativeMushafStore by UniFfiMushafStore(initialEngine),
    NativeStudyStore by UniFfiStudyStore(initialEngine),
    NativeContentStore by UniFfiContentStore(initialEngine),
    NativeAudioStore by UniFfiAudioStore(initialEngine),
    NativeTimingStore by UniFfiTimingStore(initialEngine),
    NativeListeningStore by UniFfiListeningStore(initialEngine),
    Closeable {

    val engine: BayaanEngine = initialEngine

    private val reloadLock = Any()
    private val closed = AtomicBoolean(false)

    private val _engineEvents = MutableSharedFlow<FfiEngineEvent>(
        extraBufferCapacity = 64,
        onBufferOverflow = BufferOverflow.DROP_OLDEST,
    )
    override val engineEvents: SharedFlow<FfiEngineEvent> = _engineEvents.asSharedFlow()

    private val _isHydrated = MutableStateFlow(runCatching { engine.isHydrated() }.getOrDefault(false))
    override val isHydrated: StateFlow<Boolean> = _isHydrated.asStateFlow()

    /**
     * Weak-forwarding observer registered into Rust via `setObserver` so cross-language handles
     * never retain [UniFfiBayaanNativeEngine] beyond [close].
     */
    private val observerBridge = WeakEngineObserver(WeakReference(this))

    init {
        runCatching { engine.setObserver(observerBridge) }
            .onFailure { err -> Log.w(TAG, "Failed to register BayaanEngineObserver", err) }
    }

    internal fun dispatchEngineEvent(event: FfiEngineEvent) {
        if (event is FfiEngineEvent.AssetsHydrated) {
            _isHydrated.value = true
        }
        _engineEvents.tryEmit(event)
    }

    // ── Phased Hydration & Observer Lifecycle ─────────────────────────────────

    /**
     * Executes Phase 2 background hydration off the main thread, emitting
     * [FfiEngineEvent.AssetsHydrated] upon completion.
     */
    override fun hydrateBackground(cancel: FfiCancellationToken?): FfiAssetLoadReport {
        val report = engine.hydrateBackground(cancel)
        _isHydrated.value = engine.isHydrated()
        return report
    }

    override fun assetStatus(): FfiAssetLoadReport = engine.assetStatus()

    /**
     * Hot-reloads newly extracted or downloaded databases, catalogs, and fonts inside
     * `filesDir/bayaan_data/` in-place via Rust `BayaanEngine.reloadAssetsDir` (preserving
     * live `UserDb`, `DownloadCoordinator`, `UnifiedAudioState`, and registered observer).
     */
    override fun reloadAssetsDir(cancel: FfiCancellationToken?): FfiAssetLoadReport? {
        val dataRoot = assetsRootDir ?: return null
        if (!dataRoot.isDirectory) return null
        return synchronized(reloadLock) {
            val report = engine.reloadAssetsDir(dataRoot.absolutePath, cancel)
            _isHydrated.value = engine.isHydrated()
            Log.i(
                TAG,
                "Hot-reloaded Rust BayaanEngine assets (mushaf=${report.mushafLoaded}, " +
                    "fonts=${report.fontsLoadedCount}, adhkar=${report.adhkarLoaded}, " +
                    "reciters=${report.recitersLoaded})",
            )
            report
        }
    }

    override fun reloadEngine(): Boolean =
        runCatching { reloadAssetsDir(null) != null }.getOrDefault(false)

    /** Detaches the Rust observer immediately to release cross-language references. */
    fun clearObserver() {
        runCatching { engine.clearObserver() }
    }

    // ── Canonical Settings, 14 Reading Themes & What's New ────────────────────

    override fun getAppSettings(): FfiAppSettingsSnapshot = engine.getAppSettings()

    override fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot =
        engine.updateAppSettings(patch)

    override fun getReadingThemes(): List<ReadingThemeDef> = engine.getReadingThemes()

    override fun whatsNewShouldShow(currentVersion: String): Boolean =
        engine.whatsNewShouldShow(currentVersion)

    override fun whatsNewMarkSeen(version: String) {
        engine.whatsNewMarkSeen(version)
    }

    override fun coreVersion(): String = ffiCoreVersion()

    override fun storageProtectedCacheExclusions(): List<String> =
        engine.storageProtectedCacheExclusions()

    // ── Quran Catalog, Rewayat & Navigation ───────────────────────────────────

    override fun getSurahs(): List<SurahMeta> =
        engine.surahs().map { it.toAppModel() }

    override fun getSurah(surahId: Int): SurahMeta? =
        if (surahId !in 1..TOTAL_SURAHS) {
            null
        } else {
            runCatching { engine.surah(surahId.toUShort()).toAppModel() }.getOrNull()
        }

    override fun searchSurahs(query: String): List<SurahMeta> =
        runCatching {
            engine.searchSurahs(query, null, null).mapNotNull { getSurah(it.surahId.toInt()) }
        }.onFailure { err -> Log.w(TAG, "searchSurahs failed", err) }
            .getOrDefault(emptyList())

    override fun rankReciterIds(query: String): List<String> =
        runCatching { engine.rankReciters(query, null, null).map { it.reciterId } }
            .onFailure { err -> Log.w(TAG, "rankReciters failed", err) }
            .getOrDefault(emptyList())

    override fun getPageForVerse(verseKey: VerseKey, script: MushafScript): Int =
        engine.pageForVerse(script.toFfi(), verseKey.toFfi()).toInt()

    override fun getPageForJuz(juzNumber: Int, script: MushafScript): Int =
        engine.pageForJuz(juzNumber.coerceIn(1, 30).toUByte(), script.toFfi()).toInt()

    override fun getSupportedRewayat(): List<RewayahId> =
        engine.rewayat().map { it.id.toAppModel() }

    override fun isValidMushafPage(script: MushafScript, pageNumber: Int): Boolean {
        if (pageNumber !in 1..TOTAL_MUSHAF_PAGES) return false
        return try {
            ffiValidateMushafPage(script.toFfi(), pageNumber.toUShort())
            true
        } catch (_: BayaanException) {
            false
        }
    }

    override fun parseSearchJump(rawQuery: String, script: MushafScript, rewayah: RewayahId): SearchJumpTarget? {
        val parsed = engine.parseNavigationCommandForRewayah(rawQuery, script.toFfi(), rewayah.toFfi()) ?: return null
        return when (val cmd = parsed.command) {
            is FfiNavigationCommand.Page -> SearchJumpTarget.Page(cmd.page.toInt())
            is FfiNavigationCommand.Verse -> {
                val vk = cmd.verseKey.toAppModel()
                val page = getPageForVerse(vk, script)
                val here = parsed.rewayahVerse?.let { VerseKey(it.surah.toInt(), it.ayah.toInt()) }
                SearchJumpTarget.Verse(vk, page, rewayahVerse = here ?: vk)
            }
            is FfiNavigationCommand.Surah -> {
                val meta = getSurah(cmd.surah.toInt())
                meta?.let { SearchJumpTarget.Surah(it) }
            }
            is FfiNavigationCommand.Juz -> {
                val juz = cmd.juz.toInt()
                val page = getPageForJuz(juz, script)
                SearchJumpTarget.Juz(juz, page)
            }
            is FfiNavigationCommand.Hizb -> {
                val hizb = cmd.hizb.toInt().coerceIn(1, 60)
                val exactPage = resolveExactHizbStartPage(hizb, script)
                SearchJumpTarget.Page(exactPage)
            }
            is FfiNavigationCommand.AyahInCurrentSurah -> null
        }
    }

    private fun resolveExactHizbStartPage(hizb: Int, script: MushafScript): Int {
        val juz = ((hizb + 1) / 2).coerceIn(1, 30)
        val juzStart = getPageForJuz(juz, script).coerceIn(1, TOTAL_MUSHAF_PAGES)
        if (hizb % 2 == 1) return juzStart
        val upperBound = if (juz < 30) {
            getPageForJuz(juz + 1, script).coerceIn(juzStart, TOTAL_MUSHAF_PAGES)
        } else {
            TOTAL_MUSHAF_PAGES
        }
        // The page that carries the hizb's marker; a page's own hizb number is that of its first verse.
        for (page in juzStart..upperBound) {
            val decorations = getPageDecorations(
                script = script,
                rewayah = RewayahId.HAFS,
                pageNumber = page,
                numbering = NumberingSystem.LATN,
            ) ?: break
            val startsHere = decorations.divisionMarkers.any {
                it.kind == FfiDivisionMarkerKind.HIZB && it.hizbNumber.toInt() == hizb
            }
            if (startsHere) return page
        }
        return ((juzStart + upperBound) / 2).coerceIn(1, TOTAL_MUSHAF_PAGES)
    }

    // ── Localization (bayaan-i18n) ────────────────────────────────────────────

    override fun getSupportedLanguages(): List<LanguageCode> =
        engine.supportedLanguages().map { it.toAppModel() }

    override fun languageConfigs(): List<FfiLanguageConfig> = engine.languageConfigs()

    override fun currentLanguage(): LanguageCode = engine.currentLanguage().toAppModel()

    override fun setLanguage(language: LanguageCode) {
        engine.setLanguage(language.toFfi())
    }

    override fun formatNumber(value: Long): String = engine.formatNumber(value)

    override fun translate(key: String): String = engine.translate(key)

    override fun translateWith(key: String, params: Map<String, String>): String =
        engine.translateWith(
            key = key,
            params = params.entries.map { FfiTranslationParam(key = it.key, value = it.value) },
        )

    override fun translatePlural(key: String, count: Long, params: Map<String, String>): String =
        engine.translatePlural(
            key = key,
            count = count,
            params = params.entries.map { FfiTranslationParam(key = it.key, value = it.value) },
        )

    override fun localizedString(namespace: String, key: String, fallback: String): String {
        val lookupKey = "$namespace:$key"
        val translated = engine.translate(lookupKey)
        return if (translated == lookupKey) fallback else translated
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) {
            clearObserver()
            engine.close()
        }
    }

    private class WeakEngineObserver(
        private val ownerRef: WeakReference<UniFfiBayaanNativeEngine>,
    ) : BayaanEngineObserver {
        override fun onEngineEvent(event: FfiEngineEvent) {
            ownerRef.get()?.dispatchEngineEvent(event)
        }
    }

    companion object {
        private const val TAG = "UniFfiBayaanEngine"
        const val BAYAAN_DATA_DIR: String = "bayaan_data"
        const val USER_DB_FILENAME: String = "bayaan_user.db"

        /**
         * **Phase 1 Non-Blocking Cold Launch (`FFI_SPEC.md` §1.1):**
         * Ensures `filesDir/bayaan_data/` exists, opens ONLY `UserDb` (WAL mode) + embedded
         * `en`/`ar` `LocaleStore` via `BayaanEngine.openFast` in `< 15 ms`, and attaches the
         * typed [BayaanEngineObserver].
         *
         * Follow immediately with off-main [hydrateBackground] (or [reloadAssetsDir] after
         * first-launch APK asset extraction).
         */
        fun openFast(
            context: Context,
            initialLanguage: LanguageCode = LanguageCode.EN,
        ): UniFfiBayaanNativeEngine {
            val appCtx = context.applicationContext ?: context
            val dataRoot = File(appCtx.filesDir, BAYAAN_DATA_DIR).apply { mkdirs() }
            val userDbPath = File(appCtx.filesDir, USER_DB_FILENAME).absolutePath
            val rustEngine = BayaanEngine.openFast(
                assetsDir = dataRoot.absolutePath,
                userDbPath = userDbPath,
                initialLanguage = initialLanguage.toFfi(),
                memoryTier = detectMemoryTier(appCtx),
            )
            // Wire RN v2 SQLite directory if present so local timestamps_v5.db reads offline immediately.
            val rnSqliteDir = File(appCtx.filesDir, "SQLite")
            if (rnSqliteDir.isDirectory) {
                runCatching { rustEngine.configureRnSqliteDir(rnSqliteDir.absolutePath) }
            }
            Log.i(TAG, "Opened Rust BayaanEngine via openFast (assets=${dataRoot.absolutePath}, userDb=$userDbPath)")
            return UniFfiBayaanNativeEngine(
                initialEngine = rustEngine,
                assetsRootDir = dataRoot,
            )
        }

        /**
         * Creates an in-memory Rust [BayaanEngine] requiring zero external files on disk
         * (for host-JNI unit tests, Robolectric, and Compose previews).
         */
        fun inMemory(): UniFfiBayaanNativeEngine =
            UniFfiBayaanNativeEngine(
                initialEngine = BayaanEngine.inMemory(),
                assetsRootDir = null,
            )

        private fun detectMemoryTier(context: Context): FfiMemoryTier {
            val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                ?: return FfiMemoryTier.STANDARD4_GB
            val info = ActivityManager.MemoryInfo()
            activityManager.getMemoryInfo(info)
            val totalRamMb = info.totalMem / (1024L * 1024L)
            return when {
                totalRamMb <= 2560L -> FfiMemoryTier.LOW_RAM2_GB
                totalRamMb <= 5120L -> FfiMemoryTier.STANDARD4_GB
                else -> FfiMemoryTier.TABLET
            }
        }
    }
}

internal inline fun <T> optionalDbCall(block: () -> T): T? = try {
    block()
} catch (_: BayaanException.DatabaseNotOpen) {
    null
} catch (_: BayaanException.NotFound) {
    // The layout database is not unpacked yet, or unpacking it failed.
    null
}
