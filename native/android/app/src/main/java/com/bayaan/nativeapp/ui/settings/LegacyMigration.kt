package com.bayaan.nativeapp.ui.settings

import android.content.Context
import com.bayaan.core.ffi.BayaanEngineInterface
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiMigrationJournalEntry
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import com.bayaan.nativeapp.migration.AndroidLegacySandboxInventory
import com.bayaan.nativeapp.migration.AndroidSandboxRoots
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A legacy RN v2 store found on disk that can be migrated into Rust `UserDb`. */
data class LegacyStore(
    val label: String,
    val path: String,
    val sizeBytes: Long,
    val description: String,
    val descriptionArabic: String,
    val migratable: Boolean,
) {
    fun localizedDescription(isArabic: Boolean): String =
        if (isArabic) descriptionArabic else description
}

/**
 * Diagnostics & non-destructive full Android RN v2 -> Rust `UserDb` migration runner over
 * `BayaanEngine.migrateAndroidRnV2`, `verifyAndroidRnV2Migration`, `hasAndroidRnV2LegacyData`,
 * `isRnV2MigrationCompleted`, and `listMigrationJournal`.
 */
interface LegacyMigrationRunner {
    suspend fun hasLegacyData(paths: FfiAndroidMigrationPaths): Boolean = false

    suspend fun isCompleted(): Boolean = false

    suspend fun migrateFullAndroid(
        paths: FfiAndroidMigrationPaths,
        cancel: FfiCancellationToken? = null,
    ): Result<FfiRnV2FullMigrationReport> =
        Result.failure(UnsupportedOperationException("Full Android RN v2 migration requires Rust engine"))

    suspend fun verifyAndroidMigration(
        paths: FfiAndroidMigrationPaths,
    ): Result<FfiMigrationVerificationReport> =
        Result.failure(UnsupportedOperationException("Verification requires Rust engine"))

    suspend fun journal(): List<FfiMigrationJournalEntry> = emptyList()
}

class EngineLegacyMigrationRunner(
    private val engine: BayaanEngineInterface,
) : LegacyMigrationRunner {

    override suspend fun hasLegacyData(paths: FfiAndroidMigrationPaths): Boolean =
        withContext(Dispatchers.IO) {
            runCatching { engine.hasAndroidRnV2LegacyData(paths) }.getOrDefault(false)
        }

    override suspend fun isCompleted(): Boolean =
        withContext(Dispatchers.IO) {
            runCatching { engine.isRnV2MigrationCompleted() }.getOrDefault(false)
        }

    override suspend fun migrateFullAndroid(
        paths: FfiAndroidMigrationPaths,
        cancel: FfiCancellationToken?,
    ): Result<FfiRnV2FullMigrationReport> = withContext(Dispatchers.IO) {
        runCatching { engine.migrateAndroidRnV2(paths, cancel) }
    }

    override suspend fun verifyAndroidMigration(
        paths: FfiAndroidMigrationPaths,
    ): Result<FfiMigrationVerificationReport> = withContext(Dispatchers.IO) {
        runCatching { engine.verifyAndroidRnV2Migration(paths) }
    }

    override suspend fun journal(): List<FfiMigrationJournalEntry> =
        withContext(Dispatchers.IO) {
            runCatching { engine.listMigrationJournal() }.getOrDefault(emptyList())
        }
}

/**
 * Projects [AndroidLegacyMigrationDiscovery] (the single authoritative Android RN v2.1.2–v2.4.0
 * sandbox inspector covering all 8 SQLite DBs, `RKStorage`, non-cache MMKV stores,
 * `bayaan_widgets.xml`, and `I18nUtil.xml`) into UI-displayable [LegacyStore] items.
 */
object LegacyInventory {

    /** Converts a discovered [AndroidLegacySandboxInventory] into UI rows (all migratable). */
    fun fromInventory(inventory: AndroidLegacySandboxInventory): List<LegacyStore> {
        val stores = mutableListOf<LegacyStore>()

        inventory.sqliteFiles.forEach { file ->
            val (en, ar) = describeSqliteStore(file.name)
            stores += LegacyStore(
                label = file.name,
                path = file.file.absolutePath,
                sizeBytes = file.sizeBytes,
                description = en,
                descriptionArabic = ar,
                migratable = true,
            )
        }

        inventory.rkStorageFile?.let { rk ->
            stores += LegacyStore(
                label = rk.name,
                path = rk.file.absolutePath,
                sizeBytes = rk.sizeBytes,
                description = "App settings, preferences & player state (AsyncStorage)",
                descriptionArabic = "إعدادات التطبيق والتفضيلات وحالة المشغّل (AsyncStorage)",
                migratable = true,
            )
        }

        val migratableMmkv = inventory.mmkvStores.filterNot { it.isDisposableCache }
        if (migratableMmkv.isNotEmpty()) {
            migratableMmkv.forEach { store ->
                val (en, ar) = describeMmkvStore(store.storeId)
                stores += LegacyStore(
                    label = "MMKV (${store.storeId})",
                    path = store.dataFile.absolutePath,
                    sizeBytes = store.totalSizeBytes,
                    description = en,
                    descriptionArabic = ar,
                    migratable = true,
                )
            }
        }

        inventory.widgetsPrefsFile?.takeIf { it.isFile }?.let { file ->
            stores += LegacyStore(
                label = file.name,
                path = file.absolutePath,
                sizeBytes = file.length(),
                description = "Home screen widget state & pending Tasbeeh counts",
                descriptionArabic = "حالة أدوات الشاشة الرئيسية وعدادات التسبيح المعلّقة",
                migratable = true,
            )
        }

        inventory.i18nUtilPrefsFile?.takeIf { it.isFile }?.let { file ->
            stores += LegacyStore(
                label = file.name,
                path = file.absolutePath,
                sizeBytes = file.length(),
                description = "Legacy RTL layout & locale preferences",
                descriptionArabic = "تفضيلات اللغة والاتجاه السابقة",
                migratable = true,
            )
        }

        return stores
    }

    /** Directory-backed pure read-only discovery delegating strictly to [AndroidLegacyMigrationDiscovery]. */
    fun detect(
        filesDir: File,
        databasesDir: File,
        sharedPrefsDir: File? = filesDir.parentFile?.let { File(it, "shared_prefs") },
    ): List<LegacyStore> {
        val roots = AndroidSandboxRoots.fromDirectories(
            filesDir = filesDir,
            databasesDir = databasesDir,
            sharedPrefsDir = sharedPrefsDir,
        )
        return fromInventory(AndroidLegacyMigrationDiscovery(roots).discover())
    }

    /** Context-backed read-only discovery (invoke off main thread). */
    fun detect(context: Context): List<LegacyStore> =
        fromInventory(AndroidLegacyMigrationDiscovery(context).discover())

    /** Builds canonical [FfiAndroidMigrationPaths] for Rust's full RN v2 Android importer & verifier (invoke off main thread). */
    fun buildAndroidMigrationPaths(context: Context): FfiAndroidMigrationPaths =
        AndroidLegacyMigrationDiscovery(context).buildMigrationPaths()

    private fun describeSqliteStore(fileName: String): Pair<String, String> = when (fileName) {
        "verse-annotations.db" -> "Bookmarks, notes & verse highlights" to "العلامات المرجعية والملاحظات وتظليل الآيات"
        "playlists.db" -> "Custom playlists & saved surahs" to "قوائم التشغيل المخصصة والسور المحفوظة"
        "adhkar.db" -> "Adhkar favorites & Tasbih counters" to "الأذكار المفضلة وعدادات التسبيح"
        "uploads.db" -> "Uploaded personal recitations" to "الملفات المستوردة والتلاوات الشخصية"
        "recitation-log.db" -> "Recitation session history & takes" to "سجل جلسات التلاوة والتسجيلات"
        "translations.db" -> "Downloaded translations metadata" to "بيانات الترجمات المنزّلة"
        "tafaseer.db" -> "Downloaded tafaseer metadata" to "بيانات التفاسير المنزّلة"
        "timestamps_v5.db" -> "Cached verse audio timestamps" to "التوقيتات الصوتية المخزّنة للآيات"
        else -> "Legacy SQLite database" to "قاعدة بيانات SQLite سابقة"
    }

    private fun describeMmkvStore(storeId: String): Pair<String, String> = when (storeId) {
        "i18n" -> "App language & localization preference" to "تفضيلات لغة التطبيق والترجمة"
        "tablet-sidebar" -> "Tablet sidebar layout preference" to "تفضيلات الشريط الجانبي للجهاز اللوحي"
        "analytics" -> "Privacy & anonymous analytics opt-out" to "إعدادات الخصوصية والتحليلات المجهولة"
        "analytics-aggregation" -> "Usage summary counters" to "ملخص إحصاءات الاستخدام"
        "mushaf-session" -> "Last-read Mushaf page & reader preferences" to "آخر صفحة مقروءة وتفضيلات المصحف"
        "timing-set-rewayah" -> "Reciter timing & rewayah mapping" to "توقيتات القرّاء وربط الروايات"
        else -> "MMKV persisted preference store" to "مخزن تفضيلات MMKV محفوظ"
    }
}

/** Convenience total across all imported domains in [FfiRnV2FullMigrationReport]. */
fun FfiRnV2FullMigrationReport.totalRecordsImported(): Int = (
    bookmarksImported +
        notesImported +
        highlightsImported +
        playlistsImported +
        playlistItemsImported +
        readingProgressImported +
        listeningHistoryImported +
        favoriteRecitersImported +
        favoriteSurahsImported +
        favoriteAdhkarImported +
        tasbihCountsImported +
        khatmahPlansImported +
        customRecitersImported +
        userUploadsImported +
        downloadsImported +
        preferencesImported +
        recitationTakesImported +
        timestampsCachedSurahsImported +
        tafaseerEditionsImported +
        translationEditionsImported +
        searchHistoryImported +
        shareHandoffsImported
    ).toInt()
