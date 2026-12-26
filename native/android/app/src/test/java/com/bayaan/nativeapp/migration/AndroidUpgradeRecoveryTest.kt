// @ai-generated
package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.VerseKey
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Checks that the RN v2 upgrade can never lock a user out and carries their reader choices over. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class AndroidUpgradeRecoveryTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var context: Context
    private lateinit var discovery: AndroidLegacyMigrationDiscovery

    private val widgetPrefs
        get() = context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)

    private val verificationStateKey = AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        widgetPrefs.edit().clear().commit()
        discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromContext(context, systemLocalesProvider = { listOf("en-US") }),
        )
    }

    @Test
    fun verifiedImportStaysUnlockedAfterTheUserDeletesAnImportedBookmark() = runBlocking {
        seedBookmarks()
        withEngine("deleted") { engine ->
            val migrator = migrator(UniFfiAndroidMigrationBridge(engine))
            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Completed)
            assertTrue(engine.removeBookmark(VerseKey(2u, 255u)))

            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.runMigration(discovery.discover()))
            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.rerunMigration())

            assertFalse(migrator.isBlockingAppStartup())
            assertEquals(AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED, engine.getPreference(verificationStateKey))
            val relaunched = migrator(UniFfiAndroidMigrationBridge(engine))
            assertEquals(AndroidMigrationRequirement.NotNeeded, relaunched.probeAndPrepareOnColdLaunch())
            assertEquals(1, engine.listBookmarks().size)
        }
    }

    @Test
    fun retryAfterAProbeErrorOpensAnAlreadyVerifiedLibrary() = runBlocking {
        seedBookmarks()
        withEngine("probe_error") { engine ->
            assertTrue(migrator(UniFfiAndroidMigrationBridge(engine)).migrateIfNeeded() is AndroidUpgradeResult.Completed)
            assertTrue(engine.removeBookmark(VerseKey(2u, 255u)))

            val unblocked = AtomicInteger(0)
            val relaunched = migrator(UniFfiAndroidMigrationBridge(engine), onStartupUnblocked = { unblocked.incrementAndGet() })
            relaunched.markColdLaunchProbeFailed(IllegalStateException("database is locked"))
            assertTrue(relaunched.isBlockingAppStartup())

            assertEquals(AndroidUpgradeResult.NotNeeded, relaunched.retryMigration())
            assertFalse(relaunched.isBlockingAppStartup())
            assertEquals(1, unblocked.get())
        }
    }

    @Test
    fun continueWithoutImportOpensTheAppForGoodAndKeepsALaterImportPossible() = runBlocking {
        seedBookmarks()
        withEngine("skip") { engine ->
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val failingBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun migrateAndroidRnV2(
                    paths: FfiAndroidMigrationPaths,
                    cancel: FfiCancellationToken?,
                ): FfiRnV2FullMigrationReport = throw IllegalStateException("database disk image is malformed")
            }
            val unblocked = AtomicInteger(0)
            val refreshed = AtomicInteger(0)
            val migrator = migrator(
                failingBridge,
                onStartupUnblocked = { unblocked.incrementAndGet() },
                onWidgetsRefreshRequested = { refreshed.incrementAndGet() },
            )
            migrator.continueWithoutImport()
            assertEquals("Only a failed upgrade can be skipped", 0, unblocked.get())
            assertNull(engine.getPreference(verificationStateKey))

            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Failed)
            assertTrue(migrator.isBlockingAppStartup())
            migrator.continueWithoutImport()
            assertEquals(AndroidUpgradeState.NotNeeded, migrator.state.value)
            assertEquals(1, unblocked.get())
            assertEquals(1, refreshed.get())

            // A failed import from Settings reports the failure but never covers the app again.
            assertTrue(migrator.runMigration(discovery.discover()) is AndroidUpgradeResult.Failed)
            assertFalse(migrator.isBlockingAppStartup())

            val relaunched = migrator(realBridge)
            assertEquals(AndroidMigrationRequirement.NotNeeded, relaunched.probeAndPrepareOnColdLaunch())
            assertEquals(AndroidUpgradeResult.NotNeeded, relaunched.migrateIfNeeded())
            assertTrue(engine.listBookmarks().isEmpty())

            assertTrue(relaunched.runMigration(discovery.discover()) is AndroidUpgradeResult.Completed)
            assertEquals(2, engine.listBookmarks().size)
            assertEquals(AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED, engine.getPreference(verificationStateKey))
        }
    }

    @Test
    fun recordingsThatWereNotImportedAreKeptUntilALaterImportIsVerified() = runBlocking {
        seedBookmarks()
        val recording = File(context.filesDir, "user-recitations/taraweeh.m4a").apply {
            parentFile?.mkdirs()
            writeText("audio")
        }
        withEngine("orphan_hold") { engine ->
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val migrator = migrator(
                object : AndroidMigrationEngineBridge by realBridge {
                    override fun migrateAndroidRnV2(
                        paths: FfiAndroidMigrationPaths,
                        cancel: FfiCancellationToken?,
                    ): FfiRnV2FullMigrationReport = throw IllegalStateException("database disk image is malformed")
                },
            )
            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Failed)
            migrator.continueWithoutImport()
            assertFalse(migrator.isBlockingAppStartup())

            val now = System.currentTimeMillis()
            val uploads = RustUploadsRepository(engine, context.filesDir)
            assertFalse(uploads.runOrphanCheckIfDue(now).ran)
            assertFalse(uploads.runOrphanCheckIfDue(now + 365 * DAY_MS).ran)
            assertTrue(recording.isFile)

            // A failed import from Settings must not release the hold.
            assertTrue(migrator.runMigration(discovery.discover()) is AndroidUpgradeResult.Failed)
            assertFalse(engine.shouldRunUploadOrphanCheck(now + 365 * DAY_MS))

            assertTrue(migrator(realBridge).runMigration(discovery.discover()) is AndroidUpgradeResult.Completed)
            assertFalse(engine.shouldRunUploadOrphanCheck(now + 6 * DAY_MS))
            assertTrue(engine.shouldRunUploadOrphanCheck(System.currentTimeMillis() + 7 * DAY_MS + 1))
        }
    }

    @Test
    fun appStaysBlockedWhenTheRecordingsCannotBeProtected() = runBlocking {
        seedBookmarks()
        withEngine("orphan_hold_fails") { engine ->
            val unblocked = AtomicInteger(0)
            val migrator = migrator(
                object : AndroidMigrationEngineBridge by UniFfiAndroidMigrationBridge(engine) {
                    override fun migrateAndroidRnV2(
                        paths: FfiAndroidMigrationPaths,
                        cancel: FfiCancellationToken?,
                    ): FfiRnV2FullMigrationReport = throw IllegalStateException("database or disk is full")

                    override fun markUploadOrphanCheckRan(nowMs: Long): Unit =
                        throw IllegalStateException("database or disk is full")
                },
                onStartupUnblocked = { unblocked.incrementAndGet() },
            )
            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Failed)

            migrator.continueWithoutImport()

            assertTrue(migrator.state.value is AndroidUpgradeState.Failed)
            assertEquals(0, unblocked.get())
            assertEquals(AndroidUpgradeMigrator.VERIFICATION_STATE_PENDING, engine.getPreference(verificationStateKey))
        }
    }

    @Test
    fun continueAfterFailedVerificationLeavesOnlyTasbeehTapsThatWereNotImported() = runBlocking {
        seedBookmarks()
        widgetPrefs.edit().putString("pendingTasbeeh", tasbeehQueue(count = 5)).commit()
        withEngine("skip_widget") { engine ->
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val migrator = migrator(
                object : AndroidMigrationEngineBridge by realBridge {
                    override fun verifyAndroidRnV2Migration(
                        paths: FfiAndroidMigrationPaths,
                    ): FfiMigrationVerificationReport =
                        realBridge.verifyAndroidRnV2Migration(paths).copy(passed = false, mismatches = listOf("bookmarks"))
                },
            )
            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Failed)
            widgetPrefs.edit().putString("pendingTasbeeh", tasbeehQueue(count = 6)).commit()

            migrator.continueWithoutImport()

            assertEquals(tasbeehQueue(count = 1), widgetPrefs.getString("pendingTasbeeh", null))
        }
    }

    @Test
    fun retryAfterFailedVerificationCountsATapInBetweenOnce() = runBlocking {
        seedBookmarks()
        widgetPrefs.edit().putString("pendingTasbeeh", tasbeehQueue(count = 5)).commit()
        withEngine("retry_widget") { engine ->
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val importedCounts = mutableListOf<String?>()
            var verifyPasses = false
            val migrator = migrator(
                object : AndroidMigrationEngineBridge by realBridge {
                    override fun migrateAndroidRnV2(
                        paths: FfiAndroidMigrationPaths,
                        cancel: FfiCancellationToken?,
                    ): FfiRnV2FullMigrationReport {
                        importedCounts += widgetPrefs.getString("pendingTasbeeh", null)
                        return realBridge.migrateAndroidRnV2(paths, cancel)
                    }

                    override fun verifyAndroidRnV2Migration(
                        paths: FfiAndroidMigrationPaths,
                    ): FfiMigrationVerificationReport {
                        val report = realBridge.verifyAndroidRnV2Migration(paths)
                        return if (verifyPasses) report else report.copy(passed = false, mismatches = listOf("bookmarks"))
                    }
                },
            )
            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Failed)
            widgetPrefs.edit().putString("pendingTasbeeh", tasbeehQueue(count = 6)).commit()

            verifyPasses = true
            assertTrue(migrator.retryMigration() is AndroidUpgradeResult.Completed)

            assertEquals(listOf(tasbeehQueue(count = 5), tasbeehQueue(count = 1)), importedCounts)
            assertFalse(widgetPrefs.contains("pendingTasbeeh"))
        }
    }

    @Test
    fun importStartedWhileTheAppIsInUseNeverBlocksIt() = runBlocking {
        withEngine("in_use") { engine ->
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val blockedDuringImport = mutableListOf<Boolean>()
            lateinit var migrator: AndroidUpgradeMigrator
            migrator = migrator(
                object : AndroidMigrationEngineBridge by realBridge {
                    override fun migrateAndroidRnV2(
                        paths: FfiAndroidMigrationPaths,
                        cancel: FfiCancellationToken?,
                    ): FfiRnV2FullMigrationReport {
                        blockedDuringImport += migrator.isBlockingAppStartup()
                        throw IllegalStateException("database is locked")
                    }
                },
            )
            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.probeAndPrepareOnColdLaunch())

            assertTrue(migrator.runMigration(discovery.discover()) is AndroidUpgradeResult.Failed)

            assertEquals(listOf(false), blockedDuringImport)
            assertFalse(migrator.isBlockingAppStartup())
            assertNull(engine.getPreference(verificationStateKey))
        }
    }

    @Test
    fun tasbeehTapDuringTheImportIsKeptWithoutTheImportedCounts() = runBlocking {
        seedBookmarks()
        widgetPrefs.edit().putString("pendingTasbeeh", tasbeehQueue(count = 5)).commit()
        withEngine("tap") { engine ->
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val migrator = migrator(
                object : AndroidMigrationEngineBridge by realBridge {
                    override fun migrateAndroidRnV2(
                        paths: FfiAndroidMigrationPaths,
                        cancel: FfiCancellationToken?,
                    ): FfiRnV2FullMigrationReport {
                        widgetPrefs.edit().putString("pendingTasbeeh", tasbeehQueue(count = 6)).commit()
                        return realBridge.migrateAndroidRnV2(paths, cancel)
                    }
                },
            )
            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Completed)
            assertEquals(tasbeehQueue(count = 1), widgetPrefs.getString("pendingTasbeeh", null))
        }
    }

    @Test
    fun subtractImportedTasbeehHandlesNewEntriesNewDaysAndRebuiltQueues() {
        fun subtract(snapshot: String, live: String) =
            AndroidLegacyMigrationDiscovery.subtractImportedTasbeeh(snapshotJson = snapshot, liveJson = live)

        val other = """{"dhikrId":"7","count":2,"day":"2026-12-24","reset":false}"""
        val base = tasbeehQueue(count = 5)
        assertEquals("[]", subtract(base, base))
        assertEquals("[$other]", subtract(base, base.dropLast(1) + ",$other]"))
        // The first tap of a new day drops the imported entries of the day before.
        assertEquals("[$other]", subtract(tasbeehQueue(count = 5, day = "2026-12-23"), "[$other]"))
        // Drained and rebuilt: nothing in it was imported.
        assertEquals(tasbeehQueue(count = 1), subtract(base, tasbeehQueue(count = 1)))
        assertEquals("not json", subtract(base, "not json"))
    }

    @Test
    fun widgetQueuesAloneAreNotAnUpgrade() = runBlocking {
        widgetPrefs.edit().putString("pendingTasbeeh", tasbeehQueue(count = 5)).commit()
        withEngine("widget_only") { engine ->
            val migrator = migrator(UniFfiAndroidMigrationBridge(engine))
            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.evaluateRequirement())
            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.probeAndPrepareOnColdLaunch())
            assertFalse(migrator.isBlockingAppStartup())
            assertEquals(tasbeehQueue(count = 5), widgetPrefs.getString("pendingTasbeeh", null))

            writeRkStorage(mapOf("app-language" to "en"))
            assertTrue(migrator.evaluateRequirement() is AndroidMigrationRequirement.Required)
        }
    }

    @Test
    fun readerSettingsAndReciterRewayahsReachTheKeysTheScreensRead() = runBlocking {
        writeRkStorage(
            mapOf(
                "app-language" to "en",
                "mushaf-settings" to """
                    {"state":{"viewMode":"list","scrollDirection":"vertical","pageLayout":"fullscreen",
                    "arabicTextWeight":"bold","showThemes":true,"showWBW":true,"readingAidsByLanguage":{"en":
                    {"showTranslation":false,"showTransliteration":false,"wbwShowTranslation":true,
                    "wbwShowTransliteration":false}}},"version":22}
                """.trimIndent(),
                "settings-storage" to
                    """{"state":{"reciterPreferences":{"r1":"rw1","r2":"rw2"}},"version":0}""",
            ),
        )
        withEngine("prefs") { engine ->
            engine.setPreference("reciterPreferences:r2", "chosen-later", 1L)

            val migrator = migrator(UniFfiAndroidMigrationBridge(engine))
            assertTrue(migrator.migrateIfNeeded() is AndroidUpgradeResult.Completed)

            // The reader reads these straight from the settings and the reading aids.
            val settings = engine.getAppSettings()
            assertEquals("list", settings.viewMode)
            assertEquals("vertical", settings.scrollDirection)
            assertEquals("fullscreen", settings.pageDesign)
            assertEquals("bold", settings.arabicTextWeight)
            assertTrue(settings.showThemes)
            assertTrue(settings.showWbw)
            val aids = engine.getReadingAidsForLanguage(FfiLanguageCode.EN)
            assertFalse(aids.showTranslation)
            assertTrue(aids.wbwShowTranslation)
            assertFalse(aids.wbwShowTransliteration)
            assertEquals("rw1", engine.getPreference("reciterPreferences:r1"))
            assertEquals("chosen-later", engine.getPreference("reciterPreferences:r2"))
            // The reciter page would take this older key for a newer choice.
            assertNull(engine.getPreference("reciter_pref:r1"))
            assertNull(engine.getPreference("reciter_pref:r2"))
        }
    }

    private fun migrator(
        bridge: AndroidMigrationEngineBridge,
        onStartupUnblocked: suspend () -> Unit = {},
        onWidgetsRefreshRequested: () -> Unit = {},
    ) = AndroidUpgradeMigrator(
        engine = bridge,
        discovery = discovery,
        ioDispatcher = Dispatchers.Unconfined,
        mainDispatcher = Dispatchers.Unconfined,
        localeApplier = {},
        onWidgetsRefreshRequested = onWidgetsRefreshRequested,
        onStartupUnblocked = onStartupUnblocked,
    )

    private fun tasbeehQueue(count: Int, day: String = "2026-12-24"): String =
        """[{"dhikrId":"91","count":$count,"day":"$day","reset":false}]"""

    private inline fun withEngine(name: String, block: (BayaanEngine) -> Unit) {
        val engine = BayaanEngine.openFast(
            assetsDir = tempFolder.newFolder("assets_$name").absolutePath,
            userDbPath = File(tempFolder.newFolder("db_$name"), "bayaan_user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        try {
            block(engine)
        } finally {
            engine.close()
        }
    }

    private fun seedBookmarks() = writeDb(
        File(context.filesDir, "SQLite/verse-annotations.db"),
    ) { db ->
        db.execSQL(
            "CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, " +
                "ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL)",
        )
        db.execSQL(
            "CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, " +
                "ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)",
        )
        db.execSQL(
            "CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, " +
                "ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL)",
        )
        db.execSQL("INSERT INTO bookmarks VALUES ('bm-1', '2:255', 2, 255, 1730000000000)")
        db.execSQL("INSERT INTO bookmarks VALUES ('bm-2', '18:10', 18, 10, 1730000001000)")
    }

    private fun writeRkStorage(entries: Map<String, String>) = writeDb(
        context.getDatabasePath(AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME),
    ) { db ->
        db.execSQL("CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
        for ((key, value) in entries) {
            db.execSQL("INSERT INTO catalystLocalStorage (key, value) VALUES (?, ?)", arrayOf<Any>(key, value))
        }
    }

    private fun writeDb(file: File, write: (SQLiteDatabase) -> Unit) {
        file.parentFile?.mkdirs()
        val db = SQLiteDatabase.openDatabase(
            file.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            write(db)
        } finally {
            db.close()
        }
    }

    private companion object {
        const val DAY_MS: Long = 24L * 60 * 60 * 1_000
    }
}
