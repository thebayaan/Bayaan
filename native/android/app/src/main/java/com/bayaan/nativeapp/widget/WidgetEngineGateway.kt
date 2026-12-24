package com.bayaan.nativeapp.widget

import android.content.Context
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiTasbeehReconciliationReport
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionAction
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionState
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionStep
import com.bayaan.core.ffi.FfiWidgetArtworkRequests
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.core.ffi.FfiWidgetCommandDrainPlan
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.core.ffi.FfiWidgetPendingEvent
import com.bayaan.core.ffi.FfiWidgetPrefsKeyClassification
import com.bayaan.core.ffi.FfiWidgetReloadCascadePlan
import com.bayaan.core.ffi.FfiWidgetSnapshot
import com.bayaan.core.ffi.FfiWidgetSnapshotOptions
import com.bayaan.core.ffi.FfiWidgetTasbeehEntry
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.core.models.AdhkarTimeWindow
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.data.sync.CatalogSyncService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap

/**
 * Decoupled process-wide locator for Rust [BayaanEngine] inside the widget package.
 * Avoids modifying `core/` while giving Glance widgets, receivers, config activities,
 * and live-JNI Robolectric tests deterministic access to the live Rust engine.
 */
object WidgetEngineLocator {
    @Volatile
    private var testEngineProvider: ((Context) -> BayaanEngine?)? = null

    fun engineOrNull(context: Context): BayaanEngine? {
        testEngineProvider?.let { return it(context) }
        val app = context.applicationContext as? BayaanApplication ?: return null
        return runCatching { app.nativeEngine.engine }.getOrNull()
    }

    /** Injects a live-JNI test [BayaanEngine] (pass `null` in `finally` to restore production lookup). */
    fun setEngineProviderForTesting(provider: ((Context) -> BayaanEngine?)?) {
        testEngineProvider = provider
    }
}

/**
 * Single Rust FFI gateway for all 12 Android Glance AppWidgets and all 5 configuration activities.
 *
 * Every snapshot document, situational calculation (Ayah of the Day, Spotlight Reciter,
 * Morning/Evening Adhkar period, Bayaan Now mode, Bedtime defaults), Tasbeeh tap append/display/drain,
 * Adhkar interactive session transition, command parsing, and reload cascade is executed in Rust.
 */
object WidgetEngineGateway {
    private const val MEDIUM_DHIKR_MAX_CHARS = 120
    private const val LARGE_DHIKR_MAX_CHARS = 420

    /** A sync redraws every widget it touches; their sessions reuse the data it has just written. */
    private const val FRESH_SNAPSHOT_MS = 60_000L

    /** Marks a reciter taken over from the React Native app's catalogue. */
    private const val FROM_PREVIOUS_APP = "fromPreviousApp"

    private val staleRefreshMutex = Mutex()

    private val surahCache = ConcurrentHashMap<Int, WidgetSurahInfo>()

    fun clearCaches() {
        surahCache.clear()
    }

    private fun isBlockingUpgradeStartup(context: Context): Boolean =
        (context.applicationContext as? BayaanApplication)?.isBlockingUpgradeStartup() == true

    /**
     * Calls Rust `buildWidgetSnapshotWithOptions` and persists the resulting `snapshotJson`,
     * `contentJson`, `catalogJson`, situational bundle, and Morning/Evening Adhkar period caches
     * into [WidgetStorage].
     */
    fun refreshSnapshotFromEngine(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
        adhkarFeatureEnabled: Boolean? = null,
        bedtimeFeatureEnabled: Boolean? = null,
    ): FfiWidgetSnapshot? {
        if (isBlockingUpgradeStartup(context)) return null
        val eng = engine ?: return null
        val (cachedSurahIds, cachedReciterIds) = WidgetStorage.scanCachedArtwork(context)
        val options = FfiWidgetSnapshotOptions(
            cachedSurahArtworkIds = cachedSurahIds,
            cachedReciterArtworkIds = cachedReciterIds,
            configuredPlaySurahControlId = null,
            adhkarFeatureEnabled = adhkarFeatureEnabled,
            bedtimeFeatureEnabled = bedtimeFeatureEnabled,
            lastReadOpeningTextOverride = null,
        )
        val time = WidgetClock.localTimeContext(nowMs, tz)
        val snapshot = runCatching {
            eng.buildWidgetSnapshotWithOptions(time, options)
        }.getOrNull() ?: return null

        persistRustSnapshot(context, eng, snapshot)
        return snapshot
    }

    /**
     * Rebuilds the stored widget data for a Glance session unless a sync has just done so. Glance
     * renders on the main thread, so the database and engine work leaves it here.
     */
    suspend fun refreshSnapshotIfStale(
        context: Context,
        nowMs: Long = System.currentTimeMillis(),
    ) {
        withContext(Dispatchers.IO) {
            // Every placed widget starts its session at the same time; one rebuild serves them all.
            staleRefreshMutex.withLock {
                // Slightly negative when the rebuild was made while this session waited for it.
                val ageMs = WidgetStorage.readSnapshot(context)?.let { nowMs - it.generatedAt }
                val isFresh = ageMs != null && ageMs in -FRESH_SNAPSHOT_MS..FRESH_SNAPSHOT_MS
                // Data left by the React Native app has a snapshot, but no situational part.
                if (!isFresh || WidgetStorage.readSituationalJson(context) == null) {
                    refreshSnapshotFromEngine(context, nowMs = nowMs)
                }
            }
        }
    }

    /** Persists an already-built [FfiWidgetSnapshot] into [WidgetStorage] for Glance consumption. */
    fun persistRustSnapshot(
        context: Context,
        engine: BayaanEngine,
        snapshot: FfiWidgetSnapshot,
    ) {
        if (snapshot.snapshotJson.isNotBlank()) {
            WidgetStorage.writeSnapshot(context, snapshot.snapshotJson)
        }
        if (snapshot.contentJson.isNotBlank()) {
            WidgetStorage.writeContent(context, snapshot.contentJson)
        }
        if (snapshot.catalogJson.isNotBlank()) {
            WidgetStorage.writeCatalog(context, withConfiguredReciters(context, snapshot.catalogJson))
        }
        snapshot.bundle?.situational?.let { sit ->
            val ayahView = sit.ayahOfTheDay?.let { a ->
                WidgetAyahView(
                    key = a.ayah.key,
                    surahId = a.ayah.surahId.toInt(),
                    ayah = a.ayah.ayah.toInt(),
                    surahName = a.ayah.surahName,
                    arabic = a.ayah.arabic,
                    translation = a.ayah.translation,
                    reference = a.reference,
                    deepLink = a.deepLink,
                )
            }
            val spotlight = sit.spotlightReciter?.let { r ->
                WidgetSpotlightReciter(
                    id = r.id,
                    name = r.name,
                    artworkFile = r.artworkFile,
                    surahIds = r.surahIds.map { it.toInt() },
                )
            }
            val recentTracks = sit.recentlyPlayed.tracks.map { t ->
                WidgetTrack(
                    surahId = t.surahId.toInt(),
                    surahName = t.surahName,
                    reciterId = t.reciterId,
                    reciterName = t.reciterName,
                    rewayatId = t.rewayatId,
                    artworkFile = t.artworkFile,
                    isUserUpload = t.isUserUpload,
                )
            }
            val situationalCache = WidgetSituationalCache(
                localYmd = sit.localYmd,
                surahOfTheDay = sit.surahOfTheDay.toInt(),
                ayahOfTheDay = ayahView,
                spotlightReciter = spotlight,
                adhkarPeriod = sit.adhkar.period,
                adhkarSuperId = sit.adhkar.superId,
                adhkarSessionDay = sit.adhkar.sessionDay,
                bayaanNowMode = sit.bayaanNow.mode,
                recentTracks = recentTracks,
                recentIsSuggestion = sit.recentlyPlayed.isSuggestion,
                quickSurahDefaults = sit.quickSurahIds.map { it.toInt() },
                bedtimeDefaultSurahId = sit.bedtime.config.surahId.toInt(),
                bedtimeDefaultMinutes = sit.bedtime.config.sleepMinutes.toInt(),
                bedtimeSleepActive = sit.bedtime.sleepTimerActive,
                bedtimeSleepEndsAtMs = sit.bedtime.sleepTimerEndsAtMs,
            )
            WidgetStorage.writeSituational(context, WidgetWireModels.encodeSituational(situationalCache))
        }
        // Keep Morning & Evening Adhkar period caches warm from Rust so AdhkarWidget renders instantly.
        refreshAdhkarPeriodCache(context, engine, FfiWidgetAdhkarPeriodKind.MORNING)
        refreshAdhkarPeriodCache(context, engine, FfiWidgetAdhkarPeriodKind.EVENING)
    }

    /**
     * Keeps the reciters chosen on placed widgets that only the React Native app's catalogue has,
     * until the live catalogue has been downloaded once and decides whether they still exist.
     */
    private fun withConfiguredReciters(context: Context, catalogJson: String): String {
        val liveCatalogue = File(
            context.filesDir,
            "${UniFfiBayaanNativeEngine.BAYAAN_DATA_DIR}/data/${CatalogSyncService.CACHE_FILE_NAME}",
        )
        if (liveCatalogue.exists()) return catalogJson
        // Entries this app wrote itself are not kept: the killswitch removes the live catalogue on
        // purpose. Checked before the catalogue is read, as another refresh writes it first.
        val isFromPreviousApp = WidgetStorage.readSituationalJson(context) == null
        return runCatching {
            val stored = JSONObject(WidgetStorage.readCatalogJson(context) ?: return catalogJson)
                .optJSONArray("reciters") ?: return catalogJson
            val catalog = JSONObject(catalogJson)
            val reciters = catalog.getJSONArray("reciters")
            val missingIds = WidgetStorage.configuredReciterIds(context).toMutableSet()
            for (i in 0 until reciters.length()) missingIds -= reciters.getJSONObject(i).getString("id")
            for (i in 0 until stored.length()) {
                val reciter = stored.optJSONObject(i) ?: continue
                if (!isFromPreviousApp && !reciter.optBoolean(FROM_PREVIOUS_APP)) continue
                if (missingIds.remove(reciter.optString("id"))) {
                    reciters.put(reciter.put(FROM_PREVIOUS_APP, true))
                }
            }
            catalog.toString()
        }.getOrDefault(catalogJson)
    }

    /**
     * Appends one Tasbeeh tap or reset via Rust `widgetAppendPendingTasbeeh` and persists
     * the canonical JSON under `bayaan_widgets` `pendingTasbeeh`.
     */
    fun appendPendingTasbeeh(
        context: Context,
        dhikrId: String,
        todayYmd: String,
        reset: Boolean,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): String {
        return WidgetStorage.updatePendingTasbeeh(context) { existing ->
            engine?.let { eng ->
                runCatching {
                    eng.widgetAppendPendingTasbeeh(existing, dhikrId, todayYmd, reset)
                }.getOrNull()
            } ?: appendPendingTasbeehOfflineWire(existing, dhikrId, todayYmd, reset)
        }
    }

    /** Computes the optimistic Tasbeeh count displayed by `TasbeehWidget` via Rust `widgetTasbeehDisplayCount`. */
    fun tasbeehDisplayCount(
        context: Context,
        snapshotEntry: WidgetTasbeehEntry?,
        pendingJson: String,
        dhikrId: String,
        todayYmd: String,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): Int {
        val ffiEntry: FfiWidgetTasbeehEntry? = snapshotEntry?.toFfi()
        engine?.let { eng ->
            runCatching {
                return eng.widgetTasbeehDisplayCount(ffiEntry, pendingJson, dhikrId, todayYmd).toInt()
            }
        }
        // Read-only wire fallback strictly when engine is unavailable during cold render.
        var count = if (snapshotEntry != null && snapshotEntry.day == todayYmd) snapshotEntry.count else 0
        val arr = runCatching { JSONArray(pendingJson) }.getOrNull() ?: return count
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (o.optString("dhikrId") != dhikrId || o.optString("day") != todayYmd) continue
            count = if (o.optBoolean("reset", false)) 0 else count + maxOf(0, o.optInt("count", 0))
        }
        return count
    }

    /**
     * Atomically drains `pendingTasbeeh` into Rust `UserDb` via `drainPendingWidgetTasbeehDetailed`.
     * Restores the pending JSON safely if Rust throws so concurrent widget taps are never lost.
     */
    fun drainPendingTasbeehDetailed(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): FfiTasbeehReconciliationReport? {
        if (isBlockingUpgradeStartup(context)) return null
        val eng = engine ?: return null
        val pendingJson = WidgetStorage.takePendingTasbeeh(context) ?: return null
        val time = WidgetClock.localTimeContext(nowMs, tz)
        val report = runCatching {
            eng.drainPendingWidgetTasbeehDetailed(pendingJson, time)
        }.getOrNull()
        if (report == null) {
            WidgetStorage.restorePendingTasbeeh(context, pendingJson)
            return null
        }
        return report
    }

    /** Simple count-returning wrapper calling Rust `drainPendingWidgetTasbeeh`. */
    fun drainPendingTasbeeh(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): Int {
        if (isBlockingUpgradeStartup(context)) return 0
        val eng = engine ?: return 0
        val pendingJson = WidgetStorage.takePendingTasbeeh(context) ?: return 0
        val time = WidgetClock.localTimeContext(nowMs, tz)
        val applied = runCatching {
            eng.drainPendingWidgetTasbeeh(pendingJson, time).toInt()
        }.getOrNull()
        if (applied == null) {
            WidgetStorage.restorePendingTasbeeh(context, pendingJson)
            return 0
        }
        return applied
    }

    /** Applies one interactive `AdhkarWidget` session button strictly via Rust `widgetAdhkarSessionReduce`. */
    fun reduceAdhkarSession(
        context: Context,
        current: FfiWidgetAdhkarSessionState?,
        action: FfiWidgetAdhkarSessionAction,
        period: FfiWidgetAdhkarPeriodKind,
        sessionDay: String,
        itemTargets: List<Int>,
        nowMs: Long = System.currentTimeMillis(),
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): FfiWidgetAdhkarSessionStep? {
        val eng = engine ?: return null
        return runCatching {
            eng.widgetAdhkarSessionReduce(
                current = current,
                action = action,
                period = period,
                sessionDay = sessionDay,
                itemTargets = itemTargets.map { it.coerceAtLeast(1).toUInt() },
                nowMs = nowMs,
            )
        }.getOrNull()
    }

    /** Loads a single Surah's metadata, QCF calligraphy glyph, and artwork filename from Rust. */
    fun surahInfo(
        context: Context,
        surahId: Int,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): WidgetSurahInfo? {
        if (surahId !in 1..114) return null
        surahCache[surahId]?.let { return it }
        val eng = engine ?: return null
        val meta = runCatching { eng.surah(surahId.toUShort()) }.getOrNull() ?: return null
        val glyph = runCatching { studioQcfSurahNameChar(surahId.toUShort()).orEmpty() }.getOrDefault("")
        val artwork = runCatching { eng.widgetSurahArtworkFilename(surahId.toUShort()) }
            .getOrDefault("surah-$surahId.jpg")
        val info = WidgetSurahInfo(
            id = meta.id.toInt(),
            name = meta.name,
            nameArabic = meta.nameArabic,
            translatedName = meta.translatedNameEnglish,
            qcfGlyph = glyph,
            artworkFile = artwork,
        )
        surahCache[surahId] = info
        return info
    }

    /**
     * Returns in-memory cached surahs without invoking SQLite/JNI I/O on the main thread.
     * Falls back to Phase-1 pre-hydrated [RustQuranMetadata.surahs] when [surahCache] is cold.
     */
    fun cachedSurahs(): List<WidgetSurahInfo> {
        if (surahCache.size >= 114) return surahCache.values.sortedBy { it.id }
        val metaList = runCatching { RustQuranMetadata.surahs }.getOrDefault(emptyList())
        if (metaList.isEmpty()) return surahCache.values.sortedBy { it.id }
        return metaList.map { meta ->
            surahCache.getOrPut(meta.id) {
                WidgetSurahInfo(
                    id = meta.id,
                    name = meta.name,
                    nameArabic = meta.nameArabic,
                    translatedName = meta.translatedNameEnglish,
                    qcfGlyph = runCatching { studioQcfSurahNameChar(meta.id.toUShort()).orEmpty() }.getOrDefault(""),
                    artworkFile = "surah-${meta.id}.jpg",
                )
            }
        }
    }

    /** Loads all 114 surahs strictly from Rust `BayaanEngine.surahs()`. Call off the main thread. */
    fun allSurahs(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): List<WidgetSurahInfo> {
        val eng = engine ?: return cachedSurahs()
        val metas = runCatching { eng.surahs() }.getOrDefault(emptyList())
        return metas.map { meta ->
            val id = meta.id.toInt()
            surahCache.getOrPut(id) {
                WidgetSurahInfo(
                    id = id,
                    name = meta.name,
                    nameArabic = meta.nameArabic,
                    translatedName = meta.translatedNameEnglish,
                    qcfGlyph = runCatching { studioQcfSurahNameChar(meta.id).orEmpty() }.getOrDefault(""),
                    artworkFile = runCatching { eng.widgetSurahArtworkFilename(meta.id) }
                        .getOrDefault("surah-$id.jpg"),
                )
            }
        }
    }

    /** Loads Morning or Evening Adhkar items from Rust `getAdhkarForSuperCategory`, falling back to disk cache. */
    fun adhkarPeriodData(
        context: Context,
        period: FfiWidgetAdhkarPeriodKind,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): WidgetAdhkarPeriodView? {
        if (engine != null) {
            refreshAdhkarPeriodCache(context, engine, period)?.let { return it }
        }
        return storedAdhkarPeriodData(context, period)
    }

    /** The Morning or Evening Adhkar items of the last refresh. Safe during composition. */
    fun storedAdhkarPeriodData(context: Context, period: FfiWidgetAdhkarPeriodKind): WidgetAdhkarPeriodView? =
        WidgetWireModels.decodeAdhkarPeriod(
            WidgetStorage.readAdhkarPeriodCacheJson(
                context,
                if (period == FfiWidgetAdhkarPeriodKind.MORNING) "morning" else "evening",
            ),
        )

    private fun refreshAdhkarPeriodCache(
        context: Context,
        engine: BayaanEngine,
        period: FfiWidgetAdhkarPeriodKind,
    ): WidgetAdhkarPeriodView? {
        val superId = if (period == FfiWidgetAdhkarPeriodKind.MORNING) "morning-adhkar" else "evening-adhkar"
        val wire = if (period == FfiWidgetAdhkarPeriodKind.MORNING) "morning" else "evening"
        val superData = runCatching { engine.getAdhkarForSuperCategory(superId) }.getOrNull() ?: return null
        val entries = superData.categoryGroups.flatMap { it.adhkar }
        if (entries.isEmpty()) return null
        val items = entries.map { d ->
            val arabic = WidgetDhikrText.sessionDhikrText(d.arabic)
            val (mediumText, mediumCut) = truncateAtWord(arabic, MEDIUM_DHIKR_MAX_CHARS)
            val (largeText, largeCut) = truncateAtWord(arabic, LARGE_DHIKR_MAX_CHARS)
            WidgetSessionDhikrItem(
                id = d.id,
                arabic = arabic,
                translation = WidgetDhikrText.tasbeehTranslation(d.translation),
                repeatCount = d.repeatCount.toInt().coerceAtLeast(1),
                audioFile = d.audioFile,
                mediumText = mediumText,
                mediumCut = mediumCut,
                largeText = largeText,
                largeCut = largeCut,
            )
        }
        val rawTitle = superData.superCategory.title.trim()
        val widgetTitle = when {
            rawTitle.contains("Adhkar", ignoreCase = true) -> rawTitle
            rawTitle.isNotEmpty() -> "$rawTitle Adhkar"
            period == FfiWidgetAdhkarPeriodKind.MORNING -> "Morning Adhkar"
            else -> "Evening Adhkar"
        }
        val view = WidgetAdhkarPeriodView(
            period = period,
            superId = superData.superCategory.id,
            title = widgetTitle,
            arabicTitle = superData.superCategory.arabicTitle,
            items = items,
            featuredIds = runCatching {
                engine.adhkarPeriodSpec(
                    if (period == FfiWidgetAdhkarPeriodKind.MORNING) AdhkarTimeWindow.MORNING else AdhkarTimeWindow.EVENING,
                ).featuredDhikrIds
            }.getOrDefault(emptyList()),
        )
        WidgetStorage.writeAdhkarPeriodCache(context, wire, WidgetWireModels.encodeAdhkarPeriod(view))
        return view
    }

    fun parseWidgetCommand(
        context: Context,
        raw: String,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): FfiWidgetCommand? = engine?.let { eng ->
        runCatching { eng.parseWidgetCommand(raw) }.getOrNull()
    }

    fun planCommandDrain(
        context: Context,
        commandsJson: String,
        nowMs: Long = System.currentTimeMillis(),
        maxAgeMs: Long = PlaybackOverrideState.OVERRIDE_TTL_MS,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): FfiWidgetCommandDrainPlan? = engine?.let { eng ->
        runCatching { eng.planWidgetCommandDrain(commandsJson, nowMs, maxAgeMs) }.getOrNull()
    }

    fun expandReloadCascades(
        context: Context,
        kinds: List<FfiWidgetKind>,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): FfiWidgetReloadCascadePlan? = engine?.let { eng ->
        runCatching { eng.widgetExpandReloadCascades(kinds) }.getOrNull()
    }

    fun parseArtworkRequests(
        context: Context,
        rawJson: String = WidgetStorage.readArtworkRequestsJson(context),
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): FfiWidgetArtworkRequests? = engine?.let { eng ->
        runCatching { eng.widgetParseArtworkRequests(rawJson) }.getOrNull()
    }

    fun defaultArtworkSurahIds(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): List<Int> = engine?.let { eng ->
        runCatching { eng.widgetDefaultArtworkSurahIds().map { it.toInt() } }.getOrNull()
    } ?: listOf(1, 18, 36, 56, 67)

    fun parsePendingEvents(
        context: Context,
        rawJson: String,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): List<FfiWidgetPendingEvent> = engine?.let { eng ->
        runCatching { eng.widgetParsePendingEvents(rawJson) }.getOrNull()
    }.orEmpty()

    fun classifyPrefsKeys(
        context: Context,
        rawJson: String = WidgetStorage.dumpKeysJson(context),
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): FfiWidgetPrefsKeyClassification? = engine?.let { eng ->
        runCatching { eng.classifyWidgetPrefsKeys(rawJson) }.getOrNull()
    }

    private fun truncateAtWord(text: String, maxChars: Int): Pair<String, Boolean> {
        if (text.length <= maxChars) return text to false
        // The ellipsis counts too, like cutToBudget in services/widgets/widgetStaticData.ts.
        val head = text.substring(0, maxChars - 1)
        val space = head.lastIndexOf(' ')
        return "${(if (space > 0) head.substring(0, space) else head).trim()}…" to true
    }

    private fun appendPendingTasbeehOfflineWire(
        existingJson: String,
        dhikrId: String,
        todayYmd: String,
        reset: Boolean,
    ): String {
        val arr = runCatching { JSONArray(existingJson) }.getOrDefault(JSONArray())
        val filtered = mutableListOf<JSONObject>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (o.optString("day") == todayYmd) filtered.add(o)
        }
        val last = filtered.lastOrNull()
        if (!reset && last != null && last.optString("dhikrId") == dhikrId && !last.optBoolean("reset", false)) {
            last.put("count", last.optInt("count", 0) + 1)
        } else {
            val entry = JSONObject()
                .put("dhikrId", dhikrId)
                .put("count", if (reset) 0 else 1)
                .put("day", todayYmd)
            if (reset) entry.put("reset", true)
            filtered.add(entry)
        }
        val out = JSONArray()
        filtered.forEach { out.put(it) }
        return out.toString()
    }
}
