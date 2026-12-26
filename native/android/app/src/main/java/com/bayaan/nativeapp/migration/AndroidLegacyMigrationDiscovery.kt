package com.bayaan.nativeapp.migration

import android.content.Context
import android.content.SharedPreferences
import android.util.Xml
import androidx.core.os.ConfigurationCompat
import androidx.core.os.LocaleListCompat
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.ffi.FfiWidgetPrefsKeyClassification
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.widget.WidgetStorage
import java.io.File
import java.io.FileInputStream
import java.util.Locale
import java.util.TreeMap
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import org.xmlpull.v1.XmlPullParser

/** Metadata for a single discovered legacy RN v2 file on disk (strictly read-only snapshot). */
data class DiscoveredLegacyFile(
    val name: String,
    val file: File,
    val sizeBytes: Long,
)

/** Metadata for one discovered MMKVCore 2.4.0 Meta v4 store (`<id>` + companion `<id>.crc`). */
data class DiscoveredMmkvStore(
    val storeId: String,
    val dataFile: File,
    val crcFile: File?,
    val isDisposableCache: Boolean,
    val totalSizeBytes: Long,
)

/** Result of clearing verified transient widget queues while preserving pinned `config.<appWidgetId>` keys. */
data class AndroidWidgetDrainResult(
    val drainedKeys: List<String> = emptyList(),
    val preservedConfigKeys: List<String> = emptyList(),
)

/**
 * Complete read-only inventory of an Android `com.bayaan.app` RN v2.1.2–v2.4.0 sandbox
 * alongside the exact typed [FfiAndroidMigrationPaths] payload consumed by Rust
 * `BayaanEngine.hasAndroidRnV2LegacyData` / `migrateAndroidRnV2` / `verifyAndroidRnV2Migration`.
 */
data class AndroidLegacySandboxInventory(
    val paths: FfiAndroidMigrationPaths,
    val sqliteFiles: List<DiscoveredLegacyFile>,
    val skippedBundledOrRetiredSqliteFiles: List<DiscoveredLegacyFile>,
    val rkStorageFile: DiscoveredLegacyFile?,
    val mmkvStores: List<DiscoveredMmkvStore>,
    val widgetsPrefsFile: File?,
    val widgetsPrefsKeys: Set<String>,
    val i18nUtilPrefsFile: File?,
    val downloadedMp3Files: List<File>,
    val qcfV4FontFiles: List<File>,
    val legacyQcfV2FontFiles: List<File>,
    val userRecitationFiles: List<File>,
    val systemLocales: List<String>,
    val widgetsPrefsSnapshot: Map<String, Any?> = emptyMap(),
) {
    /** Total size in bytes of discovered migratable legacy data stores (SQLite + RKStorage + non-cache MMKV). */
    val totalMigratableStoreBytes: Long
        get() = sqliteFiles.sumOf { it.sizeBytes } +
            (rkStorageFile?.sizeBytes ?: 0L) +
            mmkvStores.filterNot { it.isDisposableCache }.sumOf { it.totalSizeBytes }
}

/**
 * Strictly read-only Android sandbox roots used by [AndroidLegacyMigrationDiscovery].
 *
 * Separating container resolution from discovery allows both production `Context`-backed
 * inspection of `/data/user/0/com.bayaan.app/` and isolated directory-based tests without
 * ever mutating or creating directories on disk.
 */
data class AndroidSandboxRoots(
    val filesDir: File,
    val databasesDir: File,
    val sharedPrefsDir: File?,
    val widgetsPrefsProvider: () -> SharedPreferences? = { null },
    val i18nUtilPrefsProvider: () -> SharedPreferences? = { null },
    val systemLocalesProvider: () -> List<String> = { AndroidLegacyMigrationDiscovery.defaultSystemLocales() },
) {
    companion object {
        /** Resolves live Android `com.bayaan.app` container roots without creating or modifying any file. */
        fun fromContext(
            context: Context,
            systemLocalesProvider: () -> List<String> = {
                AndroidLegacyMigrationDiscovery.resolveSystemLocales(context)
            },
        ): AndroidSandboxRoots {
            val appContext = context.applicationContext ?: context
            val filesDir = appContext.filesDir
            val dataDir = appContext.applicationInfo?.dataDir
                ?.takeIf { it.isNotBlank() }
                ?.let(::File)
                ?: filesDir.parentFile
            val databasesDir = appContext.getDatabasePath(AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME)
                .parentFile
                ?: File(dataDir ?: filesDir, "databases")
            val sharedPrefsDir = dataDir?.let { File(it, "shared_prefs") }

            return AndroidSandboxRoots(
                filesDir = filesDir,
                databasesDir = databasesDir,
                sharedPrefsDir = sharedPrefsDir,
                widgetsPrefsProvider = {
                    runCatching {
                        val bayaanApp = appContext as? BayaanApplication
                        if (bayaanApp != null) {
                            bayaanApp.getLegacySharedPreferences(
                                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                                Context.MODE_PRIVATE,
                            )
                        } else {
                            appContext.getSharedPreferences(
                                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                                Context.MODE_PRIVATE,
                            )
                        }
                    }.getOrNull()
                },
                i18nUtilPrefsProvider = {
                    runCatching {
                        val bayaanApp = appContext as? BayaanApplication
                        if (bayaanApp != null) {
                            bayaanApp.getLegacySharedPreferences(
                                AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME,
                                Context.MODE_PRIVATE,
                            )
                        } else {
                            appContext.getSharedPreferences(
                                AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME,
                                Context.MODE_PRIVATE,
                            )
                        }
                    }.getOrNull()
                },
                systemLocalesProvider = systemLocalesProvider,
            )
        }

        /** Builds strictly directory-backed roots (reads `shared_prefs` XML files directly without `SharedPreferences`). */
        fun fromDirectories(
            filesDir: File,
            databasesDir: File,
            sharedPrefsDir: File? = filesDir.parentFile?.let { File(it, "shared_prefs") },
            systemLocales: List<String> = listOf("en-US"),
        ): AndroidSandboxRoots = AndroidSandboxRoots(
            filesDir = filesDir,
            databasesDir = databasesDir,
            sharedPrefsDir = sharedPrefsDir,
            widgetsPrefsProvider = { null },
            i18nUtilPrefsProvider = { null },
            systemLocalesProvider = { systemLocales },
        )
    }
}

/**
 * Pure, strictly read-only inspector of an Android `com.bayaan.app` React Native v2.1.2–v2.4.0
 * sandbox (`ANDROID_SPEC.md` §4.6, `IR-AND-001`).
 *
 * Inspects without ever creating, modifying, renaming, or deleting any legacy file:
 * - All 8 legacy Expo SQLite DBs under `<filesDir>/SQLite/` (`.db` files)
 * - `<databasesDir>/RKStorage` (`catalystLocalStorage`)
 * - All 8 MMKVCore 2.4.0 Meta v4 stores (`<id>` + `<id>.crc`) under `<filesDir>/mmkv/`
 * - `shared_prefs/bayaan_widgets.xml` JSON (`pendingTasbeeh`, `adhkarSession`, `pendingEvents`, `config.<appWidgetId>`)
 * - `shared_prefs/com.facebook.react.modules.i18nmanager.I18nUtil.xml` JSON
 * - In-place media & fonts: `<filesDir>/<padded3>_*.mp3`, `<filesDir>/qcf-fonts/p*-v4.ttf`,
 *   `<filesDir>/user-recitations/`
 * - Active Android system BCP-47 locales
 *
 * All parsing, schema evolution, `RECITER_MERGES`, MMKV binary decoding, and verification live
 * exclusively in the shared Rust core (`BayaanEngine.migrateAndroidRnV2` / `verifyAndroidRnV2Migration`).
 */
class AndroidLegacyMigrationDiscovery(
    private val roots: AndroidSandboxRoots,
) {
    constructor(context: Context) : this(AndroidSandboxRoots.fromContext(context))

    /**
     * Performs a read-only scan of the Android app sandbox and constructs a typed
     * [AndroidLegacySandboxInventory] containing the exact [FfiAndroidMigrationPaths] for Rust.
     */
    fun discover(): AndroidLegacySandboxInventory {
        val filesDir = roots.filesDir
        val sqliteDir = File(filesDir, SQLITE_SUBDIR)
        val mmkvDir = File(filesDir, MMKV_SUBDIR)

        // 1. All 8 legacy Expo SQLite DBs under <filesDir>/SQLite/*.db (read-only stat)
        val sqliteFiles = LEGACY_USER_SQLITE_DBS.mapNotNull { dbName ->
            val file = File(sqliteDir, dbName)
            if (file.isFile) DiscoveredLegacyFile(dbName, file, file.length()) else null
        }

        val skippedBundledOrRetired = if (sqliteDir.isDirectory) {
            sqliteDir.listFiles()
                .orEmpty()
                .filter { it.isFile && it.name !in LEGACY_USER_SQLITE_DB_SET && isKnownBundledOrRetiredDb(it.name) }
                .sortedBy { it.name }
                .map { DiscoveredLegacyFile(it.name, it, it.length()) }
        } else {
            emptyList()
        }

        // 2. React Native AsyncStorage SQLite DB at <databasesDir>/RKStorage
        val rkCandidate = File(roots.databasesDir, RK_STORAGE_DB_NAME)
        val rkStorageFile = if (rkCandidate.isFile) {
            DiscoveredLegacyFile(RK_STORAGE_DB_NAME, rkCandidate, rkCandidate.length())
        } else {
            null
        }

        // 3. All 8 MMKVCore 2.4.0 Meta v4 stores (+ companion .crc) under <filesDir>/mmkv/
        val mmkvStores = if (mmkvDir.isDirectory) {
            ALL_MMKV_STORE_IDS.mapNotNull { storeId ->
                val dataFile = File(mmkvDir, storeId)
                if (!dataFile.isFile) return@mapNotNull null
                val crcCandidate = File(mmkvDir, "$storeId.crc")
                val crcFile = if (crcCandidate.isFile) crcCandidate else null
                DiscoveredMmkvStore(
                    storeId = storeId,
                    dataFile = dataFile,
                    crcFile = crcFile,
                    isDisposableCache = storeId in DISPOSABLE_MMKV_CACHE_STORE_IDS,
                    totalSizeBytes = dataFile.length() + (crcFile?.length() ?: 0L),
                )
            }
        } else {
            emptyList()
        }

        // 4. shared_prefs/bayaan_widgets.xml (read-only; NEVER edits or creates files)
        val widgetsPrefsFile = roots.sharedPrefsDir
            ?.let { File(it, "$WIDGETS_PREFS_NAME.xml") }
            ?.takeIf { it.isFile }
        val widgetsPrefsMap = readPrefsMapReadOnly(
            sharedPrefsProvider = roots.widgetsPrefsProvider,
            xmlFile = widgetsPrefsFile,
        )
        val widgetsPrefsJson = serializePrefsMapToJson(widgetsPrefsMap)

        // 5. shared_prefs/com.facebook.react.modules.i18nmanager.I18nUtil.xml (read-only fallback)
        val i18nUtilPrefsFile = roots.sharedPrefsDir
            ?.let { File(it, "$I18N_UTIL_PREFS_NAME.xml") }
            ?.takeIf { it.isFile }
        val i18nUtilPrefsMap = readPrefsMapReadOnly(
            sharedPrefsProvider = roots.i18nUtilPrefsProvider,
            xmlFile = i18nUtilPrefsFile,
        )
        val i18nUtilPrefsJson = serializePrefsMapToJson(i18nUtilPrefsMap)

        // 6. In-place media & QCF font continuity inventory (strictly read-only)
        val downloadedMp3Files = if (filesDir.isDirectory) {
            filesDir.listFiles()
                .orEmpty()
                .filter { it.isFile && SURAH_MP3_REGEX.matches(it.name) }
                .sortedBy { it.name }
        } else {
            emptyList()
        }

        val qcfDir = File(filesDir, QCF_FONTS_SUBDIR)
        val qcfV4FontFiles = if (qcfDir.isDirectory) {
            qcfDir.listFiles()
                .orEmpty()
                .filter { it.isFile && QCF_V4_FONT_REGEX.matches(it.name) }
                .sortedBy { it.name }
        } else {
            emptyList()
        }
        val legacyQcfV2FontFiles = if (qcfDir.isDirectory) {
            qcfDir.listFiles()
                .orEmpty()
                .filter { it.isFile && LEGACY_QCF_V2_FONT_REGEX.matches(it.name) }
                .sortedBy { it.name }
        } else {
            emptyList()
        }

        val uploadsDir = File(filesDir, USER_RECITATIONS_SUBDIR)
        val userRecitationFiles = if (uploadsDir.isDirectory) {
            uploadsDir.listFiles()
                .orEmpty()
                .filter { it.isFile }
                .sortedBy { it.name }
        } else {
            emptyList()
        }

        // 7. Ordered system BCP-47 locales
        val systemLocales = roots.systemLocalesProvider()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .distinct()
            .ifEmpty { listOf("en-US") }

        val paths = FfiAndroidMigrationPaths(
            filesDir = filesDir.absolutePath,
            sqliteDir = sqliteDir.absolutePath,
            rkStorageDbPath = rkStorageFile?.file?.absolutePath,
            mmkvDir = mmkvDir.takeIf { it.isDirectory }?.absolutePath,
            widgetsPrefsJson = widgetsPrefsJson,
            i18nUtilPrefsJson = i18nUtilPrefsJson,
            currentSystemLocales = systemLocales,
        )

        return AndroidLegacySandboxInventory(
            paths = paths,
            sqliteFiles = sqliteFiles,
            skippedBundledOrRetiredSqliteFiles = skippedBundledOrRetired,
            rkStorageFile = rkStorageFile,
            mmkvStores = mmkvStores,
            widgetsPrefsFile = widgetsPrefsFile,
            widgetsPrefsKeys = widgetsPrefsMap.keys.toSet(),
            i18nUtilPrefsFile = i18nUtilPrefsFile,
            downloadedMp3Files = downloadedMp3Files,
            qcfV4FontFiles = qcfV4FontFiles,
            legacyQcfV2FontFiles = legacyQcfV2FontFiles,
            userRecitationFiles = userRecitationFiles,
            systemLocales = systemLocales,
            widgetsPrefsSnapshot = widgetsPrefsMap,
        )
    }

    /** Convenience helper returning only the typed [FfiAndroidMigrationPaths] for Rust. */
    fun buildMigrationPaths(): FfiAndroidMigrationPaths = discover().paths

    /**
     * Post-verification live `bayaan_widgets` queue drain.
     *
     * Called STRICTLY AFTER Rust `verifyAndroidRnV2Migration` returns `passed == true` so
     * one-shot transient widget queues (`pendingTasbeeh`, `pendingEvents`, `bayaanShareKey`)
     * already durably committed into Rust `UserDb` are not double-counted by Glance widgets,
     * while EVERY `config.<appWidgetId>` key and live widget display key (`adhkarSession`,
     * `snapshot`, `catalog`, `content`, `artworkRequests`, `commandsHandledThrough`, etc.)
     * remains preserved verbatim.
     *
     * Safety invariants:
     * 1. When [report] is provided, only drains a transient queue key if Rust actually drained
     *    `> 0` records from that key (mirroring iOS `RnUpgradeCoordinator.swift`).
     * 2. When [snapshottedWidgetValues] is provided, compares the current live `SharedPreferences`
     *    value against the exact snapshotted value passed into Rust; if a concurrent widget tap
     *    mutated the queue while migration was running, the key is NOT cleared so no fresh tap
     *    is ever dropped. A tap increments the last `pendingTasbeeh` entry in place, so that queue
     *    keeps only the counts added since the snapshot (see [subtractImportedTasbeeh]).
     */
    internal fun drainVerifiedLiveWidgetQueues(
        classification: FfiWidgetPrefsKeyClassification,
        report: FfiRnV2FullMigrationReport? = null,
        snapshottedWidgetValues: Map<String, Any?>? = null,
        allowPriorCommittedStage9: Boolean = false,
        hasPersistedDrainedEvents: Boolean = false,
        hasPersistedShareHandoff: Boolean = false,
    ): AndroidWidgetDrainResult {
        val preserved = classification.preservedConfigKeys.sorted()
        val prefs = roots.widgetsPrefsProvider() ?: return AndroidWidgetDrainResult(
            drainedKeys = emptyList(),
            preservedConfigKeys = preserved,
        )

        val preservedSet = preserved.toSet()
        // Same monitor as the @Synchronized queue methods of WidgetStorage: a tap landing between
        // this read and the commit would otherwise be lost.
        return synchronized(WidgetStorage) {
            val liveValues = runCatching { prefs.all }.getOrNull().orEmpty()
            val editor = prefs.edit()
            val drainedKeys = mutableListOf<String>()
            var hasChanges = false
            for (key in classification.drainableKeys.sorted()) {
                if (key !in TRANSIENT_WIDGET_QUEUE_KEYS ||
                    key in preservedSet ||
                    key.startsWith(WIDGET_CONFIG_KEY_PREFIX) ||
                    !liveValues.containsKey(key)
                ) {
                    continue
                }
                if (report != null && !wasTransientKeyDrained(
                        key = key,
                        report = report,
                        allowPriorCommittedStage9 = allowPriorCommittedStage9,
                        hasPersistedDrainedEvents = hasPersistedDrainedEvents,
                        hasPersistedShareHandoff = hasPersistedShareHandoff,
                    )
                ) {
                    continue
                }
                if (snapshottedWidgetValues != null) {
                    if (!snapshottedWidgetValues.containsKey(key)) continue
                    val live = liveValues[key]
                    val imported = snapshottedWidgetValues[key]
                    if (live != imported) {
                        if (key !in TASBEEH_QUEUE_KEYS || live !is String || imported !is String) continue
                        val remaining = subtractImportedTasbeeh(snapshotJson = imported, liveJson = live)
                        if (remaining == live) continue
                        if (remaining != EMPTY_QUEUE_JSON) {
                            editor.putString(key, remaining)
                            hasChanges = true
                            continue
                        }
                    }
                }
                editor.remove(key)
                drainedKeys += key
                hasChanges = true
            }
            val committed = hasChanges && editor.commit()
            AndroidWidgetDrainResult(
                drainedKeys = if (committed) drainedKeys else emptyList(),
                preservedConfigKeys = preserved,
            )
        }
    }

    private fun wasTransientKeyDrained(
        key: String,
        report: FfiRnV2FullMigrationReport,
        allowPriorCommittedStage9: Boolean,
        hasPersistedDrainedEvents: Boolean,
        hasPersistedShareHandoff: Boolean,
    ): Boolean = when (key) {
        "pendingTasbeeh", "widgets.pendingTasbeeh" ->
            report.widgetPendingTasbeehDrained > 0u || allowPriorCommittedStage9
        "pendingEvents", "widgets.pendingEvents" ->
            report.widgetPendingEventsDrained > 0u ||
                (allowPriorCommittedStage9 && hasPersistedDrainedEvents)
        "bayaanShareKey" ->
            report.shareHandoffsImported > 0u ||
                (allowPriorCommittedStage9 && hasPersistedShareHandoff)
        else -> false
    }

    private fun readPrefsMapReadOnly(
        sharedPrefsProvider: () -> SharedPreferences?,
        xmlFile: File?,
    ): Map<String, Any?> {
        val liveMap = runCatching { sharedPrefsProvider()?.all }.getOrNull().orEmpty()
        if (liveMap.isNotEmpty()) {
            return liveMap
        }
        if (xmlFile != null && xmlFile.isFile) {
            return readAndroidSharedPrefsXml(xmlFile)
        }
        return emptyMap()
    }

    companion object {
        const val SQLITE_SUBDIR: String = "SQLite"
        const val MMKV_SUBDIR: String = "mmkv"
        const val QCF_FONTS_SUBDIR: String = "qcf-fonts"
        const val USER_RECITATIONS_SUBDIR: String = "user-recitations"
        const val RK_STORAGE_DB_NAME: String = "RKStorage"
        const val WIDGETS_PREFS_NAME: String = "bayaan_widgets"
        const val I18N_UTIL_PREFS_NAME: String = "com.facebook.react.modules.i18nmanager.I18nUtil"
        const val WIDGET_CONFIG_KEY_PREFIX: String = "config."

        /** All 8 legacy Expo SQLite user DBs under `<filesDir>/SQLite/`. */
        val LEGACY_USER_SQLITE_DBS: List<String> = listOf(
            "verse-annotations.db",
            "playlists.db",
            "adhkar.db",
            "uploads.db",
            "recitation-log.db",
            "timestamps_v5.db",
            "tafaseer.db",
            "translations.db",
        )
        private val LEGACY_USER_SQLITE_DB_SET: Set<String> = LEGACY_USER_SQLITE_DBS.toSet()

        /** All 6 migratable MMKVCore 2.4.0 Meta v4 stores under `<filesDir>/mmkv/`. */
        val MIGRATABLE_MMKV_STORE_IDS: List<String> = listOf(
            "i18n",
            "tablet-sidebar",
            "analytics",
            "analytics-aggregation",
            "mushaf-session",
            "timing-set-rewayah",
        )

        /** Disposable MMKV caches skipped by Rust migration. */
        val DISPOSABLE_MMKV_CACHE_STORE_IDS: Set<String> = setOf(
            "mushaf-layouts",
            "mushaf-line-fits",
        )

        /** Complete 8-store Android MMKV inventory. */
        val ALL_MMKV_STORE_IDS: List<String> = MIGRATABLE_MMKV_STORE_IDS + listOf(
            "mushaf-layouts",
            "mushaf-line-fits",
        )

        /**
         * One-shot additive/event widget queues that MUST be removed from live `bayaan_widgets`
         * SharedPreferences strictly after Rust verification passes (mirroring iOS
         * `RnUpgradeCoordinator.clearDrainedTransientAppGroupQueues` & Rust Stage 9 checksum set).
         * Live display state (`adhkarSession`, `snapshot`, `artworkRequests`, etc.) and every
         * `config.<appWidgetId>` key are NEVER cleared.
         */
        val TRANSIENT_WIDGET_QUEUE_KEYS: Set<String> = setOf(
            "pendingTasbeeh",
            "widgets.pendingTasbeeh",
            "pendingEvents",
            "widgets.pendingEvents",
            "bayaanShareKey",
        )

        /** The [TRANSIENT_WIDGET_QUEUE_KEYS] holding additive Tasbeeh counts. */
        internal val TASBEEH_QUEUE_KEYS: Set<String> = setOf("pendingTasbeeh", "widgets.pendingTasbeeh")

        private const val EMPTY_QUEUE_JSON = "[]"

        private val SURAH_MP3_REGEX = Regex("^\\d{3}_.+\\.mp3$", RegexOption.IGNORE_CASE)
        private val QCF_V4_FONT_REGEX = Regex("^p([1-9]|[1-9]\\d|[1-5]\\d{2}|60[0-4])-v4\\.ttf$")
        private val LEGACY_QCF_V2_FONT_REGEX = Regex("^QCF2\\d{3}\\.ttf(\\.download)?$")

        private val compactJson = Json {
            prettyPrint = false
            encodeDefaults = true
        }

        /**
         * Returns the part of the Tasbeeh queue [liveJson] that was added after [snapshotJson] was
         * imported. Returns [liveJson] unchanged when it is not a continuation of the snapshot (the
         * queue was drained and rebuilt meanwhile).
         */
        internal fun subtractImportedTasbeeh(snapshotJson: String, liveJson: String): String {
            val live = parseQueue(liveJson) ?: return liveJson
            // Appending a tap drops the entries of earlier days.
            val liveDays = live.map { it.queueText("day") }.toSet()
            val imported = parseQueue(snapshotJson)?.filter { it.queueText("day") in liveDays }
                ?: return liveJson
            if (imported.size > live.size) return liveJson

            val remaining = mutableListOf<JsonObject>()
            for ((index, entry) in live.withIndex()) {
                val base = imported.getOrNull(index)
                if (base == null) {
                    remaining += entry
                    continue
                }
                val added = entry.queueCount() - base.queueCount()
                if (entry.queueText("dhikrId") != base.queueText("dhikrId") ||
                    entry.queueText("day") != base.queueText("day") ||
                    entry.queueReset() != base.queueReset() ||
                    added < 0
                ) {
                    return liveJson
                }
                if (added > 0) {
                    remaining += JsonObject(
                        entry + mapOf("count" to JsonPrimitive(added), "reset" to JsonPrimitive(false)),
                    )
                }
            }
            return JsonArray(remaining).toString()
        }

        private fun parseQueue(json: String): List<JsonObject>? = runCatching {
            (Json.parseToJsonElement(json) as JsonArray).map { it as JsonObject }
        }.getOrNull()

        private fun JsonObject.queueText(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull

        private fun JsonObject.queueCount(): Long = (this["count"] as? JsonPrimitive)?.longOrNull ?: 0L

        private fun JsonObject.queueReset(): Boolean = (this["reset"] as? JsonPrimitive)?.booleanOrNull ?: false

        private fun isKnownBundledOrRetiredDb(name: String): Boolean {
            val lower = name.lowercase(Locale.ROOT)
            return lower.startsWith("timestamps_v3") ||
                lower.startsWith("timestamps_v4") ||
                lower.startsWith("quran-search") ||
                lower.startsWith("dk_words") ||
                lower.startsWith("dk_readings") ||
                lower.startsWith("irab-") ||
                lower.startsWith("gharib-") ||
                lower.startsWith("rasm-") ||
                lower.startsWith("matching-ayah") ||
                lower.startsWith("mutashabihat") ||
                lower.startsWith("ayah-themes") ||
                lower.startsWith("wbw") ||
                lower == "timestamps.db"
        }

        /** Resolves ordered BCP-47 device locale tags from an Android [Context]. */
        fun resolveSystemLocales(context: Context): List<String> {
            val fromConfig = runCatching {
                extractLocaleTags(ConfigurationCompat.getLocales(context.resources.configuration))
            }.getOrDefault(emptyList())
            return fromConfig.ifEmpty { defaultSystemLocales() }
        }

        /** Resolves ordered BCP-47 device locale tags from the process default [LocaleListCompat]. */
        fun defaultSystemLocales(): List<String> {
            val fromList = runCatching {
                extractLocaleTags(LocaleListCompat.getAdjustedDefault())
            }.getOrDefault(emptyList())
            if (fromList.isNotEmpty()) return fromList
            val fallback = Locale.getDefault().toLanguageTag().takeIf { it.isNotBlank() } ?: "en-US"
            return listOf(fallback)
        }

        private fun extractLocaleTags(list: LocaleListCompat): List<String> {
            val tags = LinkedHashSet<String>()
            for (i in 0 until list.size()) {
                val tag = list[i]?.toLanguageTag()?.trim()
                if (!tag.isNullOrEmpty() && tag != "und") {
                    tags.add(tag)
                }
            }
            return tags.toList()
        }

        /**
         * Deterministically serializes an Android `SharedPreferences` map into a sorted-key JSON
         * object string suitable for Rust `FfiAndroidMigrationPaths.widgetsPrefsJson` or
         * `i18nUtilPrefsJson`. Returns `null` when [prefsMap] has no serializable entries.
         */
        fun serializePrefsMapToJson(prefsMap: Map<String, *>): String? {
            if (prefsMap.isEmpty()) return null
            val sorted = TreeMap<String, JsonElement>()
            for ((rawKey, rawValue) in prefsMap) {
                val key = rawKey.takeIf { it.isNotEmpty() } ?: continue
                val encoded = encodePrefValue(rawValue) ?: continue
                sorted[key] = encoded
            }
            if (sorted.isEmpty()) return null
            return compactJson.encodeToString(JsonObject.serializer(), JsonObject(sorted))
        }

        private fun encodePrefValue(value: Any?): JsonElement? = when (value) {
            null -> null
            is String -> JsonPrimitive(value)
            is Boolean -> JsonPrimitive(value)
            is Int -> JsonPrimitive(value)
            is Long -> JsonPrimitive(value)
            is Float -> if (value.isFinite()) JsonPrimitive(value) else null
            is Double -> if (value.isFinite()) JsonPrimitive(value) else null
            is Set<*> -> JsonArray(
                value.filterIsInstance<String>().sorted().map(::JsonPrimitive),
            )
            else -> null
        }

        /**
         * Strictly read-only parser for standard Android `shared_prefs/<name>.xml` `<map>` files.
         * Never opens the file for writing and safely ignores malformed/unknown elements.
         */
        fun readAndroidSharedPrefsXml(xmlFile: File): Map<String, Any?> {
            if (!xmlFile.isFile || xmlFile.length() == 0L) return emptyMap()
            return runCatching {
                val result = LinkedHashMap<String, Any?>()
                FileInputStream(xmlFile).use { stream ->
                    val parser = Xml.newPullParser()
                    parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
                    parser.setInput(stream, Charsets.UTF_8.name())

                    var eventType = parser.eventType
                    while (eventType != XmlPullParser.END_DOCUMENT) {
                        if (eventType == XmlPullParser.START_TAG) {
                            val tag = parser.name
                            val name = parser.getAttributeValue(null, "name")
                            if (!name.isNullOrEmpty()) {
                                when (tag) {
                                    "string" -> result[name] = parser.nextText()
                                    "boolean" -> parser.getAttributeValue(null, "value")
                                        ?.toBooleanStrictOrNull()
                                        ?.let { result[name] = it }
                                    "int" -> parser.getAttributeValue(null, "value")
                                        ?.toIntOrNull()
                                        ?.let { result[name] = it }
                                    "long" -> parser.getAttributeValue(null, "value")
                                        ?.toLongOrNull()
                                        ?.let { result[name] = it }
                                    "float" -> parser.getAttributeValue(null, "value")
                                        ?.toFloatOrNull()
                                        ?.takeIf { it.isFinite() }
                                        ?.let { result[name] = it }
                                    "set" -> {
                                        val setValues = LinkedHashSet<String>()
                                        var inner = parser.next()
                                        while (!(inner == XmlPullParser.END_TAG && parser.name == "set") &&
                                            inner != XmlPullParser.END_DOCUMENT
                                        ) {
                                            if (inner == XmlPullParser.START_TAG && parser.name == "string") {
                                                setValues.add(parser.nextText())
                                            }
                                            inner = parser.next()
                                        }
                                        result[name] = setValues
                                    }
                                }
                            }
                        }
                        eventType = parser.next()
                    }
                }
                result
            }.getOrDefault(emptyMap())
        }
    }
}

/**
 * Read-only quarantine view over `bayaan_widgets` [SharedPreferences] for code that may run while
 * the RN v2 upgrade blocks startup. [BayaanApplication] does not install it: production widget
 * drains check `isBlockingUpgradeStartup()` themselves, and taps recorded during the import are
 * separated by [AndroidLegacyMigrationDiscovery.drainVerifiedLiveWidgetQueues].
 *
 * - Hides the one-shot transient queues (`pendingTasbeeh`, `pendingEvents`, `commandQueue`,
 *   `bayaanShareKey`) that Rust Stage 9 owns during the import.
 * - All `edit()` operations are no-ops (`commit() == false`), while display/config keys
 *   (`config.<appWidgetId>`, `snapshot`, `adhkarSession`) remain readable.
 */
internal class MigrationQuarantinedWidgetPrefs(
    private val delegate: SharedPreferences,
) : SharedPreferences {

    override fun getAll(): MutableMap<String, *> {
        val raw = runCatching { delegate.all }.getOrNull().orEmpty()
        val filtered = LinkedHashMap<String, Any?>(raw.size)
        for ((k, v) in raw) {
            if (k !in QUARANTINED_TRANSIENT_KEYS) {
                filtered[k] = v
            }
        }
        return filtered
    }

    override fun getString(key: String?, defValue: String?): String? =
        if (key != null && key in QUARANTINED_TRANSIENT_KEYS) defValue else delegate.getString(key, defValue)

    override fun getStringSet(key: String?, defValues: MutableSet<String>?): MutableSet<String>? =
        if (key != null && key in QUARANTINED_TRANSIENT_KEYS) defValues else delegate.getStringSet(key, defValues)

    override fun getInt(key: String?, defValue: Int): Int =
        if (key != null && key in QUARANTINED_TRANSIENT_KEYS) defValue else delegate.getInt(key, defValue)

    override fun getLong(key: String?, defValue: Long): Long =
        if (key != null && key in QUARANTINED_TRANSIENT_KEYS) defValue else delegate.getLong(key, defValue)

    override fun getFloat(key: String?, defValue: Float): Float =
        if (key != null && key in QUARANTINED_TRANSIENT_KEYS) defValue else delegate.getFloat(key, defValue)

    override fun getBoolean(key: String?, defValue: Boolean): Boolean =
        if (key != null && key in QUARANTINED_TRANSIENT_KEYS) defValue else delegate.getBoolean(key, defValue)

    override fun contains(key: String?): Boolean =
        if (key != null && key in QUARANTINED_TRANSIENT_KEYS) false else delegate.contains(key)

    override fun edit(): SharedPreferences.Editor = NoOpSharedPreferencesEditor

    override fun registerOnSharedPreferenceChangeListener(
        listener: SharedPreferences.OnSharedPreferenceChangeListener?,
    ) {
        delegate.registerOnSharedPreferenceChangeListener(listener)
    }

    override fun unregisterOnSharedPreferenceChangeListener(
        listener: SharedPreferences.OnSharedPreferenceChangeListener?,
    ) {
        delegate.unregisterOnSharedPreferenceChangeListener(listener)
    }

    private object NoOpSharedPreferencesEditor : SharedPreferences.Editor {
        override fun putString(key: String?, value: String?): SharedPreferences.Editor = this
        override fun putStringSet(key: String?, values: MutableSet<String>?): SharedPreferences.Editor = this
        override fun putInt(key: String?, value: Int): SharedPreferences.Editor = this
        override fun putLong(key: String?, value: Long): SharedPreferences.Editor = this
        override fun putFloat(key: String?, value: Float): SharedPreferences.Editor = this
        override fun putBoolean(key: String?, value: Boolean): SharedPreferences.Editor = this
        override fun remove(key: String?): SharedPreferences.Editor = this
        override fun clear(): SharedPreferences.Editor = this
        override fun commit(): Boolean = false
        override fun apply() = Unit
    }

    companion object {
        val QUARANTINED_TRANSIENT_KEYS: Set<String> =
            AndroidLegacyMigrationDiscovery.TRANSIENT_WIDGET_QUEUE_KEYS + setOf("commandQueue")
    }
}
