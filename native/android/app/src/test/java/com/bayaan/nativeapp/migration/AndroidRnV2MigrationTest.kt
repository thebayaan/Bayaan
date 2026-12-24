package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.BayaanEngineObserver
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiAppLifecycleState
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiMediaContinuityReport
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.analytics.AnalyticsHttpTransport
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.zip.CRC32
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Comprehensive live-JNI + Robolectric A10 Android RN v2.1.2–v2.4.0 transactional upgrade
 * migration test suite exercising [AndroidLegacyMigrationDiscovery] and [AndroidUpgradeMigrator]
 * against the real compiled Rust `libbayaan_ffi.so` (`IR-AND-001`).
 *
 * Verifies:
 * 1. Zero row loss across all 8 legacy `<filesDir>/SQLite/` databases, `<databasesDir>/RKStorage`
 *    (all 17 persisted Zustand stores including all 5 fixed keys + all 14 raw/legacy keys, opened
 *    strictly `SQLITE_OPEN_READ_ONLY`), all 8 MMKVCore 2.4.0 Meta v4 binary stores (`.crc[28..32]`,
 *    tombstones, CRC-truncated tail recovery, disposable cache skipping), `RECITER_MERGES`
 *    normalization, and `<filesDir>/001_*.mp3` `fileSize: 0` disk-stat repair without file renames.
 * 2. `bayaan_widgets.xml` `pendingTasbeeh` & `pendingEvents` drained durably into Rust `UserDb`
 *    and removed from live `SharedPreferences` strictly after verification passes, while pinned
 *    `config.42` / `config.101` and live `adhkarSession` remain preserved verbatim.
 * 3. Idempotent double-run (with post-upgrade edit protection) & mid-stage crash-interrupted resume
 *    produce identical verified state & verification checksum.
 * 4. 100% of original legacy RN files remain untouched with identical SHA-256 hashes.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class AndroidRnV2MigrationTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var context: Context

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit().clear().commit()
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME, Context.MODE_PRIVATE)
            .edit().clear().commit()
    }

    // ── 1. Full Authentic Android RN v2.3.0 Sandbox Migration ────────────────

    @Test
    fun fullAndroidRnV2SandboxMigrationZeroRowLossReciterMergesWidgetDrainAndByteExactPreservation() = runBlocking {
        val sandbox = seedFullAndroidSandbox(context)
        val hashesBefore = computeSha256Map(sandbox.allImmutableLegacyFiles)

        // Ensure RKStorage is strictly read-only at the OS level to prove SQLITE_OPEN_READ_ONLY.
        assertTrue("chmod 0444 RKStorage", sandbox.rkStorageFile.setWritable(false))

        val assetsDir = tempFolder.newFolder("bayaan_data_full")
        val userDbFile = File(tempFolder.newFolder("v4_db_full"), "bayaan_user.db")

        val rawEngine = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val nativeEngine = UniFfiBayaanNativeEngine(
            initialEngine = rawEngine,
            assetsRootDir = assetsDir,
        )

        try {
            val discovery = AndroidLegacyMigrationDiscovery(
                AndroidSandboxRoots.fromContext(
                    context = context,
                    systemLocalesProvider = { listOf("en-US") },
                ),
            )

            // Discovery itself is strictly read-only and inventories every legacy artifact.
            val inventory = discovery.discover()
            assertEquals(8, inventory.sqliteFiles.size)
            assertTrue(inventory.skippedBundledOrRetiredSqliteFiles.size >= 4)
            assertNotNull(inventory.rkStorageFile)
            assertEquals(8, inventory.mmkvStores.size)
            assertEquals(6, inventory.mmkvStores.count { !it.isDisposableCache })
            assertEquals(2, inventory.mmkvStores.count { it.isDisposableCache })
            assertEquals(2, inventory.downloadedMp3Files.size)
            assertEquals(2, inventory.qcfV4FontFiles.size)
            assertEquals(1, inventory.legacyQcfV2FontFiles.size)
            assertEquals(1, inventory.userRecitationFiles.size)
            assertTrue(inventory.widgetsPrefsKeys.contains("pendingTasbeeh"))
            assertTrue(inventory.widgetsPrefsKeys.contains("config.42"))
            assertNotNull(inventory.paths.widgetsPrefsJson)
            assertNotNull(inventory.paths.i18nUtilPrefsJson)
            assertEquals(hashesBefore, computeSha256Map(sandbox.allImmutableLegacyFiles))

            val progressUpdates = CopyOnWriteArrayList<Triple<String, Int, Int>>()
            val appliedLocales = CopyOnWriteArrayList<AndroidMigrationLocaleSync>()
            val syncedLocales = CopyOnWriteArrayList<AndroidMigrationLocaleSync>()
            val widgetRefreshCalls = AtomicInteger(0)

            val migrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge { nativeEngine.engine },
                discovery = discovery,
                engineEvents = nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = { sync ->
                    appliedLocales += sync
                    AndroidUpgradeMigrator.applyAppCompatLocalesSafely(sync)
                },
                onLocaleSynced = { sync -> syncedLocales += sync },
                onWidgetsRefreshRequested = { widgetRefreshCalls.incrementAndGet() },
                onProgressChanged = { stage, done, total ->
                    progressUpdates += Triple(stage, done, total)
                },
            )

            assertTrue(rawEngine.hasAndroidRnV2LegacyData(inventory.paths))
            assertFalse(rawEngine.isRnV2MigrationCompleted())

            val result = migrator.migrateIfNeeded()
            assertTrue("Expected Completed, got $result", result is AndroidUpgradeResult.Completed)
            val outcome = (result as AndroidUpgradeResult.Completed).outcome
            val report = outcome.report
            val verification = outcome.verification

            // 1. Zero row loss across all 8 SQLite DBs + RKStorage + MMKV + widgets
            assertEquals(2u, report.bookmarksImported)
            assertEquals(2u, report.notesImported) // notes + recovered orphan notes_new
            assertEquals(2u, report.highlightsImported)
            assertEquals(1u, report.playlistsImported)
            assertEquals(2u, report.playlistItemsImported)
            assertEquals(1u, report.favoriteAdhkarImported)
            assertEquals(1u, report.customRecitersImported)
            assertEquals(1u, report.userUploadsImported)
            assertEquals(1u, report.recitationTakesImported)
            assertEquals(1u, report.recitationTakeAyatImported)
            assertEquals(2u, report.recitationWordResultsImported)
            assertEquals(1u, report.recitationDismissedFlagsImported)
            assertEquals(1u, report.timestampsCachedSurahsImported)
            assertEquals(2u, report.timestampsAyahsImported) // ayah 0 + ayah 1, orphan surah 2 excluded
            assertEquals(1u, report.tafaseerEditionsImported)
            assertEquals(2u, report.tafaseerVersesImported)
            assertEquals(1u, report.translationEditionsImported)
            assertEquals(1u, report.translationVersesImported)
            assertEquals(2u, report.favoriteRecitersImported)
            assertEquals(1u, report.favoriteSurahsImported)
            assertEquals(1u, report.listeningHistoryImported)
            assertEquals(2u, report.downloadsImported)
            assertEquals(2u, report.downloadSizesRecomputed)
            assertEquals(1u, report.khatmahPlansImported)
            assertEquals(1u, report.widgetPendingTasbeehDrained)
            // The widget sync sends these; the import leaves them queued.
            assertEquals(0u, report.widgetPendingEventsDrained)
            assertTrue("RECITER_MERGES must be applied", report.reciterMergesApplied > 0u)
            assertTrue("Search history entries must migrate", report.searchHistoryImported >= 4u)

            // Verification & journal completeness
            assertTrue("Verification failed: ${verification.mismatches}", verification.passed)
            assertTrue(verification.migrationCompleted)
            assertEquals(10u, verification.journalStagesCompleted)
            assertEquals(10u, verification.journalStagesTotal)
            assertEquals(10, outcome.journal.size)
            assertTrue(outcome.journal.all { it.status == "completed" })
            assertTrue(rawEngine.isRnV2MigrationCompleted())

            // Media continuity audit (in-place, zero renames)
            assertEquals(2u, verification.mediaContinuity.downloadedMp3FilesFound)
            assertEquals(4096uL + 8192uL, verification.mediaContinuity.downloadedMp3TotalBytes)
            assertEquals(2u, verification.mediaContinuity.qcfV4FontsPreserved)
            assertEquals(1u, verification.mediaContinuity.legacyQcfV2FontsDetected)
            assertEquals(1u, verification.mediaContinuity.userRecitationFilesFound)
            assertTrue(verification.mediaContinuity.missingTrackedUploadFiles.isEmpty())

            // Monotonic Rust MigrationProgress observer updates
            assertTrue("Expected MigrationProgress updates", progressUpdates.isNotEmpty())
            assertEquals(10, progressUpdates.last().second)
            assertEquals(10, progressUpdates.last().third)
            for (i in 1 until progressUpdates.size) {
                assertTrue("Progress must be monotonic", progressUpdates[i - 1].second <= progressUpdates[i].second)
            }

            // RECITER_MERGES normalization verified across every migrated UserDb collection!
            val playlists = rawEngine.listPlaylists()
            assertEquals(1, playlists.size)
            val tracks = rawEngine.listPlaylistTracks(playlists.first().id)
            assertEquals(2, tracks.size)
            assertTrue(tracks.none { it.reciterId == MERGED_FROM_ID })
            assertTrue(tracks.any { it.reciterId == MERGED_TO_ID && it.surahNumber == 18.toUShort() })

            val favReciters = rawEngine.listFavoriteReciters()
            assertEquals(2, favReciters.size)
            assertTrue(favReciters.none { it.reciterId == MERGED_FROM_ID })
            assertTrue(favReciters.any { it.reciterId == MERGED_TO_ID })

            val loved = rawEngine.listFavoriteSurahs()
            assertEquals(1, loved.size)
            assertEquals(MERGED_TO_ID, loved.first().reciterId)

            val history = rawEngine.listListeningHistory(10u)
            assertEquals(1, history.size)
            assertEquals(MERGED_TO_ID, history.first().reciterId)
            assertEquals(200_000uL, history.first().durationMs)
            assertEquals(100_000uL, history.first().positionMs) // fraction 0.5 * 200s!

            val uploads = rawEngine.listUserUploads()
            assertEquals(1, uploads.size)
            assertEquals(MERGED_TO_ID, uploads.first().reciterId)

            // Downloaded surah fileSize: 0 repaired from disk while original MP3 filename is untouched!
            assertTrue("Merged MP3 file must NEVER be renamed", sandbox.mergedMp3File.isFile)
            val downloads = rawEngine.listDownloadedSurahs()
            assertEquals(2, downloads.size)
            val mergedDl = downloads.first { it.reciterId == MERGED_TO_ID && it.surahNumber == 1.toUShort() }
            assertEquals(4096uL, mergedDl.fileSizeBytes)
            val alafasyDl = downloads.first { it.reciterId == "rec-alafasy" && it.surahNumber == 18.toUShort() }
            assertEquals(8192uL, alafasyDl.fileSizeBytes)

            // Canonical settings & MMKV v4 hydration (authoritative MMKV `i18n` = "ar" beat RKStorage & I18nUtil!)
            val settings = rawEngine.getAppSettings()
            assertEquals(FfiLanguageCode.AR, settings.language)
            assertEquals(FfiLanguageCode.AR, rawEngine.currentLanguage())
            assertEquals(FfiRewayahId.WARSH, settings.rewayah)
            assertEquals(FfiMushafScript.MADANI1421, settings.mushafScript)
            assertTrue(settings.tajweedEnabled)
            assertEquals("sand", settings.readingThemeId)
            assertEquals("dark-amber", settings.darkReadingThemeId)
            assertEquals("dark", settings.appearanceMode)
            assertEquals("list", settings.viewMode)
            assertEquals("vertical", settings.scrollDirection)
            assertEquals("fullscreen", settings.pageDesign)
            assertEquals("169", settings.activeTafseerId)
            assertEquals(MERGED_TO_ID, settings.defaultReciterId)
            assertEquals(1.25f, settings.playbackSpeed, 1e-4f)
            assertTrue(settings.lastScreenWasMushaf)

            val session = rawEngine.getMushafSessionState()
            assertNotNull(session)
            assertEquals(293.toUShort(), session?.page)
            assertEquals(FfiRewayahId.WARSH, session?.rewayah)

            // MMKV truncated-tail recovery, tombstones, timing-set-rewayah, tablet-sidebar, skipped caches,
            // and post-verification preference normalization for Android consumers (`R1-MAJOR-1`).
            assertEquals("dev-uuid-android-m10", rawEngine.getPreference("analytics.device_id"))
            assertEquals("ar", rawEngine.getPreference("i18n.language_preference"))
            assertEquals("Teal", rawEngine.getPreference("android.ui.accent"))
            assertEquals("false", rawEngine.getPreference("settings.askEveryTime"))
            assertEquals("true", rawEngine.getPreference("tablet-sidebar.collapsed"))
            assertEquals(
                AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED,
                rawEngine.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE),
            )
            assertEquals("shubah", rawEngine.timingGetRememberedRewayah("rw-shubah-reciter"))
            assertNull(rawEngine.getPreference("bayaan_reciters"))
            assertNull(rawEngine.getPreference("mmkv.mushaf-layouts.cached_layout_p1"))
            assertNull(rawEngine.getPreference("mmkv.i18n.obsolete_key"))
            assertFalse(rawEngine.whatsNewShouldShow("2.3.0"))

            // Live TafseerEngine, TranslationEngine & LocalTimestampCacheDb immediately serve migrated data!
            val tafseers = rawEngine.getVerseTafaseer(1u, 1u, listOf("169"))
            assertEquals(1, tafseers.size)
            assertTrue(tafseers.first().plainText.contains("Bismillah commentary"))

            val translations = rawEngine.getVerseTranslations(1u, 1u, listOf("en.pickthall"))
            assertEquals(1, translations.size)
            assertTrue(translations.first().text.contains("Beneficent"))

            assertTrue(rawEngine.timestampsIsSurahCachedLocally("rw-alafasy", 1u))
            assertFalse(rawEngine.timestampsIsSurahCachedLocally("rw-alafasy", 2u))
            val rawTs = rawEngine.timestampsRawForSurah("rw-alafasy", 1u)
            assertEquals(2, rawTs.size)
            assertEquals(0.toUShort(), rawTs[0].ayah)
            assertEquals(1.toUShort(), rawTs[1].ayah)

            // 2. bayaan_widgets.xml pendingTasbeeh & pendingEvents drained & config.42 preserved verbatim!
            assertEquals(listOf("pendingTasbeeh"), outcome.widgetDrain.drainedKeys)
            assertEquals(listOf("config.101", "config.42"), outcome.widgetDrain.preservedConfigKeys)

            val liveWidgetsPrefs = context.getSharedPreferences(
                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            assertFalse("pendingTasbeeh must be drained from live prefs", liveWidgetsPrefs.contains("pendingTasbeeh"))
            assertTrue("pendingEvents stay queued for the widget sync", liveWidgetsPrefs.contains("pendingEvents"))
            assertEquals(
                CONFIG_42_JSON,
                liveWidgetsPrefs.getString("config.42", null),
            )
            assertEquals(
                CONFIG_101_JSON,
                liveWidgetsPrefs.getString("config.101", null),
            )
            assertEquals(
                ADHKAR_SESSION_JSON,
                liveWidgetsPrefs.getString("adhkarSession", null),
            )
            assertNull("config.42 must not be hijacked into UserDb prefs", rawEngine.getPreference("config.42"))
            assertTrue(rawEngine.getTasbihStats("2026-11-18").todayTotalTaps >= 33u)
            assertFalse(rawEngine.getPreference("widgets.drained_pending_events").orEmpty().contains("glance_tap"))

            // Post-migration locale (AppCompatDelegate) & widget refresh callbacks fired!
            assertEquals(1, appliedLocales.size)
            assertEquals(AppLanguageChoice.AR, appliedLocales.first().choice)
            assertEquals(LanguageCode.AR, appliedLocales.first().resolvedLanguage)
            assertEquals("ar", appliedLocales.first().appCompatLocales.toLanguageTags())
            assertEquals(1, syncedLocales.size)
            assertEquals(1, widgetRefreshCalls.get())

            // 4. 100% of original legacy RN files remain untouched with IDENTICAL SHA-256 hashes!
            val hashesAfter = computeSha256Map(sandbox.allImmutableLegacyFiles)
            assertEquals(hashesBefore, hashesAfter)
        } finally {
            sandbox.rkStorageFile.setWritable(true)
            nativeEngine.close()
        }
    }

    // ── 2. Idempotent Double-Run & Post-Upgrade Edit Protection ──────────────

    @Test
    fun idempotentDoubleRunAndPostUpgradeEditProtection() = runBlocking {
        val sandbox = seedFullAndroidSandbox(context)
        val hashesBefore = computeSha256Map(sandbox.allImmutableLegacyFiles)

        val assetsDir = tempFolder.newFolder("bayaan_data_idem")
        val userDbFile = File(tempFolder.newFolder("v4_db_idem"), "bayaan_user.db")

        val rawEngine = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )

        try {
            val discovery = AndroidLegacyMigrationDiscovery(
                AndroidSandboxRoots.fromContext(context, systemLocalesProvider = { listOf("en-US") }),
            )
            val refreshCalls = AtomicInteger(0)
            val migrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(rawEngine),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
                onWidgetsRefreshRequested = { refreshCalls.incrementAndGet() },
            )

            // First run completes and verifies
            val firstResult = migrator.migrateIfNeeded()
            assertTrue(firstResult is AndroidUpgradeResult.Completed)
            val firstOutcome = (firstResult as AndroidUpgradeResult.Completed).outcome
            assertTrue(firstOutcome.verification.passed)
            assertEquals(1, refreshCalls.get())
            assertEquals(FfiLanguageCode.AR, rawEngine.getAppSettings().language)

            // User edits language AFTER upgrade (AR -> EN)
            rawEngine.updateAppSettings(
                sparseLanguagePatch(FfiLanguageCode.EN),
            )
            assertEquals(FfiLanguageCode.EN, rawEngine.getAppSettings().language)

            // Second run via migrator takes sub-millisecond fast-path NotNeeded!
            val secondResult = migrator.migrateIfNeeded()
            assertEquals(AndroidUpgradeResult.NotNeeded, secondResult)
            assertEquals(AndroidUpgradeState.NotNeeded, migrator.state.value)
            assertEquals(1, refreshCalls.get())
            assertEquals(FfiLanguageCode.EN, rawEngine.getAppSettings().language)

            // Even forcing Rust migrateAndroidRnV2 directly with the original pre-drain paths
            // imports 0 duplicate rows, preserves user's post-upgrade edit, and yields identical checksum!
            val forcedRerunReport = rawEngine.migrateAndroidRnV2(firstOutcome.paths, null)
            assertEquals(0u, forcedRerunReport.bookmarksImported)
            assertEquals(0u, forcedRerunReport.notesImported)
            assertEquals(0u, forcedRerunReport.playlistsImported)
            assertEquals(0u, forcedRerunReport.downloadsImported)
            assertEquals(0u, forcedRerunReport.preferencesImported)
            assertEquals(0u, forcedRerunReport.widgetPendingTasbeehDrained)
            assertEquals(FfiLanguageCode.EN, rawEngine.getAppSettings().language)

            val verifyAfterForcedRerun = rawEngine.verifyAndroidRnV2Migration(firstOutcome.paths)
            assertTrue(verifyAfterForcedRerun.passed)
            assertEquals(firstOutcome.verification.verificationChecksum, verifyAfterForcedRerun.verificationChecksum)

            // All original legacy RN files remain byte-identical!
            assertEquals(hashesBefore, computeSha256Map(sandbox.allImmutableLegacyFiles))
        } finally {
            rawEngine.close()
        }
    }

    // ── 3. Crash-Interrupted Mid-Stage Cancellation & Seamless Resume ────────

    @Test
    fun crashInterruptedMidStageCancellationAndSeamlessResumeProducesIdenticalChecksum() = runBlocking {
        val sandbox = seedFullAndroidSandbox(context)
        val hashesBefore = computeSha256Map(sandbox.allImmutableLegacyFiles)
        val assetsDir = tempFolder.newFolder("bayaan_data_crash")

        val discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromContext(context, systemLocalesProvider = { listOf("en-US") }),
        )
        val preDrainInventory = discovery.discover()

        // Baseline uninterrupted run (with drainLiveWidgetQueues = false so live prefs stay intact for crash run)
        val baselineDb = File(tempFolder.newFolder("v4_db_baseline"), "bayaan_user.db")
        val baselineChecksum = withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = baselineDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { baselineEngine ->
            val baselineMigrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(baselineEngine),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )
            val res = baselineMigrator.migrateIfNeeded()
            assertTrue(res is AndroidUpgradeResult.Completed)
            (res as AndroidUpgradeResult.Completed).outcome.verification.verificationChecksum
        }

        val resumedDb = File(tempFolder.newFolder("v4_db_resumed"), "bayaan_user.db")

        // Pass 1: Cancel mid-flight right after stage 5 commits via BayaanEngineObserver + FfiCancellationToken
        val widgetRefreshOnCancel = AtomicInteger(0)
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = resumedDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine1 ->
            val cancelToken = FfiCancellationToken()
            engine1.setObserver(
                object : BayaanEngineObserver {
                    override fun onEngineEvent(event: FfiEngineEvent) {
                        if (event is FfiEngineEvent.MigrationProgress && event.completedStages == 5u) {
                            cancelToken.cancel()
                        }
                    }
                },
            )
            try {
                val migrator1 = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge(engine1),
                    discovery = discovery,
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                    onWidgetsRefreshRequested = { widgetRefreshOnCancel.incrementAndGet() },
                )

                val cancelledResult = migrator1.migrateIfNeeded(cancelToken = cancelToken)
                assertTrue("Expected Failed(Cancelled), got $cancelledResult", cancelledResult is AndroidUpgradeResult.Failed)
                val failure = (cancelledResult as AndroidUpgradeResult.Failed).failure
                assertTrue("Expected Cancelled failure, got $failure", failure is AndroidUpgradeFailure.Cancelled)
                assertEquals(5, (failure as AndroidUpgradeFailure.Cancelled).completedStages)

                assertFalse(engine1.isRnV2MigrationCompleted())
                assertEquals(5, engine1.listMigrationJournal().size)
                assertFalse(engine1.verifyAndroidRnV2Migration(preDrainInventory.paths).passed)

                // CRITICAL: Pending widget queue MUST NOT be cleared on failed/cancelled migration!
                val livePrefs = context.getSharedPreferences(
                    AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                    Context.MODE_PRIVATE,
                )
                assertTrue("pendingTasbeeh must survive crash/cancel", livePrefs.contains("pendingTasbeeh"))
                assertEquals(CONFIG_42_JSON, livePrefs.getString("config.42", null))
                assertEquals(0, widgetRefreshOnCancel.get())
            } finally {
                engine1.clearObserver()
            }
        }

        // Pass 2: Simulate cold process relaunch on the SAME WAL UserDb and resume seamlessly!
        val widgetRefreshOnResume = AtomicInteger(0)
        val localeSyncedOnResume = CopyOnWriteArrayList<AndroidMigrationLocaleSync>()
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = resumedDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine2 ->
            val migrator2 = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine2),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
                onLocaleSynced = { localeSyncedOnResume += it },
                onWidgetsRefreshRequested = { widgetRefreshOnResume.incrementAndGet() },
            )

            val resumedResult = migrator2.migrateIfNeeded()
            assertTrue("Expected Completed on resume, got $resumedResult", resumedResult is AndroidUpgradeResult.Completed)
            val resumedOutcome = (resumedResult as AndroidUpgradeResult.Completed).outcome

            // Already-committed stages 1..=5 report 0 duplicate imports!
            assertEquals(0u, resumedOutcome.report.bookmarksImported)
            assertEquals(0u, resumedOutcome.report.playlistsImported)
            assertEquals(0u, resumedOutcome.report.favoriteAdhkarImported)
            assertEquals(0u, resumedOutcome.report.userUploadsImported)
            assertEquals(0u, resumedOutcome.report.recitationTakesImported)

            // Remaining stages 6..=10 imported cleanly!
            assertEquals(1u, resumedOutcome.report.timestampsCachedSurahsImported)
            assertEquals(1u, resumedOutcome.report.tafaseerEditionsImported)
            assertEquals(2u, resumedOutcome.report.downloadsImported)
            assertEquals(1u, resumedOutcome.report.widgetPendingTasbeehDrained)

            // Verified state & checksum are 100% IDENTICAL to uninterrupted baseline!
            assertTrue(resumedOutcome.verification.passed)
            assertEquals(10u, resumedOutcome.verification.journalStagesCompleted)
            assertEquals(baselineChecksum, resumedOutcome.verification.verificationChecksum)

            // Post-verification widget drain, config preservation, locale sync & widget refresh all ran!
            val livePrefs = context.getSharedPreferences(
                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            assertFalse(livePrefs.contains("pendingTasbeeh"))
            assertEquals(CONFIG_42_JSON, livePrefs.getString("config.42", null))
            assertEquals(1, widgetRefreshOnResume.get())
            assertEquals(AppLanguageChoice.AR, localeSyncedOnResume.single().choice)

            // 100% of original legacy RN files remain byte-identical!
            assertEquals(hashesBefore, computeSha256Map(sandbox.allImmutableLegacyFiles))
        }
    }

    // ── 4. Fresh-Install Probe Ignores Bundled/Retired DBs, Caches & Pinned Configs ─

    @Test
    fun freshInstallDetectionIgnoresBundledRetiredDbsDisposableMmkvCachesAndPinnedWidgetConfigs() = runBlocking {
        val sqliteDir = File(context.filesDir, "SQLite").apply { mkdirs() }
        val mmkvDir = File(context.filesDir, "mmkv").apply { mkdirs() }

        for (ignored in listOf("quran-search-v1.db", "timestamps_v3.db", "timestamps_v4.db", "dk_words.v2.db", "irab-v1.db")) {
            executeSqlite(File(sqliteDir, ignored), "CREATE TABLE dummy (id INTEGER PRIMARY KEY);")
        }
        MmkvV4TestFixtureWriter().putString("k", "v").writeToDir(mmkvDir, "mushaf-layouts")
        MmkvV4TestFixtureWriter().putString("k", "v").writeToDir(mmkvDir, "mushaf-line-fits")

        // Only pinned config.42 in bayaan_widgets (no pendingTasbeeh/pendingEvents)
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString("config.42", CONFIG_42_JSON)
            .commit()

        val assetsDir = tempFolder.newFolder("bayaan_data_fresh")
        val userDbFile = File(tempFolder.newFolder("v4_db_fresh"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val discovery = AndroidLegacyMigrationDiscovery(context)
            val migrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
            )

            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.evaluateRequirement())
            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.probeAndPrepareOnColdLaunch())
            assertEquals(AndroidUpgradeState.NotNeeded, migrator.state.value)
            assertFalse(migrator.isBlockingAppStartup())
            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.migrateIfNeeded())
            assertEquals(AndroidUpgradeState.NotNeeded, migrator.state.value)
            // Pinned config.42 untouched!
            assertEquals(
                CONFIG_42_JSON,
                context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
                    .getString("config.42", null),
            )
        }
    }

    // ── 5. Legacy v2.1.2 Minimal Schema + I18nUtil Fallback + Directory XML Discovery ─

    @Test
    fun v212MinimalSchemaAndDirectoryXmlDiscoveryPreserveEveryLegacyFileHash() = runBlocking {
        val sandboxRoot = tempFolder.newFolder("android_v212_sandbox")
        val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
        val sqliteDir = File(filesDir, "SQLite").apply { mkdirs() }
        val databasesDir = File(sandboxRoot, "databases").apply { mkdirs() }
        val sharedPrefsDir = File(sandboxRoot, "shared_prefs").apply { mkdirs() }

        // v2.1.2-era minimal schemas (no rewayah_id column, no user_recitation_id column)
        val annotationsDb = File(sqliteDir, "verse-annotations.db")
        executeSqlite(
            annotationsDb,
            """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);
            INSERT INTO bookmarks VALUES ('v212-bm-1', '1:1', 1, 1, 1700000000);
            INSERT INTO notes VALUES ('v212-note-1', '2:255', 2, 255, 'v2.1.2 note', 1700000100, 1700000200);
            INSERT INTO highlights VALUES ('v212-hl-1', '18:1', 18, 1, 'green', 1700000300);
            """.trimIndent(),
        )

        val playlistsDb = File(sqliteDir, "playlists.db")
        executeSqlite(
            playlistsDb,
            """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL);
            INSERT INTO user_playlists VALUES ('v212-pl-1', 'Classic', NULL, '#4CAF50', 1700000400, 1700000400);
            INSERT INTO playlist_items VALUES ('v212-pi-1', 'v212-pl-1', '36', '$MERGED_FROM_ID', 'hafs', 0, 1700000500);
            """.trimIndent(),
        )

        // Raw Android shared_prefs XML files on disk (testing read-only XmlPullParser fallback!)
        val widgetsXml = File(sharedPrefsDir, "${AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME}.xml")
        widgetsXml.writeText(
            """
            <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
            <map>
                <string name="pendingTasbeeh">[{&quot;dhikrId&quot;:&quot;91&quot;,&quot;count&quot;:11,&quot;day&quot;:&quot;2026-11-19&quot;,&quot;reset&quot;:false}]</string>
                <string name="config.42">{&quot;dhikrId&quot;:&quot;91&quot;}</string>
                <long name="commandsHandledThrough" value="1730019000000" />
            </map>
            """.trimIndent(),
        )

        // Authentic RN I18nUtil.xml containing ONLY real React Native RCTI18nUtil_* boolean keys
        // (matching `develop-ref/modules/bayaan-restart/.../BayaanRestartModule.kt:49-60`), paired
        // with legacy RKStorage `app-language` = "ar" to verify real v2.1.2 language precedence!
        val i18nXml = File(sharedPrefsDir, "${AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME}.xml")
        i18nXml.writeText(
            """
            <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
            <map>
                <boolean name="RCTI18nUtil_allowRTL" value="true" />
                <boolean name="RCTI18nUtil_forceRTL" value="true" />
                <boolean name="RCTI18nUtil_makeRTLFlipLeftAndRightStyles" value="true" />
            </map>
            """.trimIndent(),
        )

        val rkFile = File(databasesDir, AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME)
        writeAndroidRkStorage(rkFile, mapOf("app-language" to "ar"))

        val allFiles = listOf(annotationsDb, playlistsDb, rkFile, widgetsXml, i18nXml)
        val hashesBefore = computeSha256Map(allFiles)

        val discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromDirectories(
                filesDir = filesDir,
                databasesDir = databasesDir,
                sharedPrefsDir = sharedPrefsDir,
                systemLocales = listOf("en-US"),
            ),
        )

        val assetsDir = tempFolder.newFolder("bayaan_data_v212")
        val userDbFile = File(tempFolder.newFolder("v4_db_v212"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val migrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
            )

            val result = migrator.migrateIfNeeded()
            assertTrue("Expected Completed for v2.1.2, got $result", result is AndroidUpgradeResult.Completed)
            val outcome = (result as AndroidUpgradeResult.Completed).outcome
            assertTrue(outcome.verification.passed)
            assertEquals(1u, outcome.report.bookmarksImported)
            assertEquals(1u, outcome.report.notesImported)
            assertEquals(1u, outcome.report.highlightsImported)
            assertEquals(1u, outcome.report.playlistsImported)
            assertEquals(1u, outcome.report.playlistItemsImported)
            assertEquals(1u, outcome.report.widgetPendingTasbeehDrained)
            assertEquals(listOf("config.42"), outcome.widgetDrain.preservedConfigKeys)

            // Authentic RKStorage `app-language` = "ar" + authentic RCTI18nUtil_* XML resolved Arabic!
            assertEquals(FfiLanguageCode.AR, engine.getAppSettings().language)
            assertEquals(AppLanguageChoice.AR, outcome.localeSync.choice)
            assertEquals("ar", engine.getPreference(AndroidUpgradeMigrator.PREF_I18N_LANGUAGE_PREFERENCE))

            // RECITER_MERGES applied on v2.1.2 playlist_items
            val tracks = engine.listPlaylistTracks("v212-pl-1")
            assertEquals(1, tracks.size)
            assertEquals(MERGED_TO_ID, tracks.first().reciterId)

            // Every single file including raw XML files remained 100% byte-identical!
            assertEquals(hashesBefore, computeSha256Map(allFiles))
        }
    }

    // ── 6. Authentic `develop-ref/test-fixtures/golden/{v2.1.2..v2.3.0}` DBs ──

    @Test
    fun goldenReleaseFixturesV212ThroughV230MigrateLosslesslyWithByteImmutabilityAndIdempotency() = runBlocking {
        val variants = listOf("v2.1.2", "v2.2.1-first-launch", "v2.2.1", "v2.3.0")
        for (variant in variants) {
            val sandboxRoot = tempFolder.newFolder("golden_sandbox_${variant.replace('.', '_')}")
            val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
            val sqliteDir = File(filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR).apply { mkdirs() }
            val databasesDir = File(sandboxRoot, "databases").apply { mkdirs() }
            val sharedPrefsDir = File(sandboxRoot, "shared_prefs").apply { mkdirs() }

            val goldenDbFiles = stageGoldenFixtureSqliteDbs(variant = variant, targetSqliteDir = sqliteDir)
            assertEquals("Expected all 6 golden SQLite DBs for $variant", 6, goldenDbFiles.size)
            val hashesBefore = computeSha256Map(goldenDbFiles)

            val assetsDir = tempFolder.newFolder("golden_assets_${variant.replace('.', '_')}")
            val userDbFile = File(tempFolder.newFolder("golden_v4_${variant.replace('.', '_')}"), "bayaan_user.db")

            withEngine(
                BayaanEngine.openFast(
                    assetsDir = assetsDir.absolutePath,
                    userDbPath = userDbFile.absolutePath,
                    initialLanguage = FfiLanguageCode.EN,
                    memoryTier = FfiMemoryTier.STANDARD4_GB,
                ),
            ) { engine ->
                val discovery = AndroidLegacyMigrationDiscovery(
                    AndroidSandboxRoots.fromDirectories(
                        filesDir = filesDir,
                        databasesDir = databasesDir,
                        sharedPrefsDir = sharedPrefsDir,
                        systemLocales = listOf("en-US"),
                    ),
                )
                val migrator = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge(engine),
                    discovery = discovery,
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                )

                val first = migrator.migrateIfNeeded()
                assertTrue("[$variant] expected Completed, got $first", first is AndroidUpgradeResult.Completed)
                val outcome = (first as AndroidUpgradeResult.Completed).outcome
                val report = outcome.report
                val ver = outcome.verification

                // Exact row parity against `develop-ref/test-fixtures/golden/<variant>/manifest.json`
                assertEquals("[$variant] bookmarks", 15u, report.bookmarksImported)
                assertEquals("[$variant] highlights", 5u, report.highlightsImported)
                assertEquals("[$variant] notes", 6u, report.notesImported)
                assertEquals("[$variant] playlists", 2u, report.playlistsImported)
                assertEquals("[$variant] playlist_items", 6u, report.playlistItemsImported)
                assertEquals("[$variant] custom_reciters", 1u, report.customRecitersImported)
                assertEquals("[$variant] uploaded_recitations", 3u, report.userUploadsImported)
                assertEquals("[$variant] tafseer_editions", 2u, report.tafaseerEditionsImported)
                assertEquals("[$variant] tafaseer_verses", 12u, report.tafaseerVersesImported)
                assertEquals("[$variant] translation_editions", 1u, report.translationEditionsImported)
                assertEquals("[$variant] translation_verses", 10u, report.translationVersesImported)
                assertEquals("[$variant] favorite_adhkar", 2u, report.favoriteAdhkarImported)
                assertEquals("[$variant] tasbih_counts", 2u, report.tasbihCountsImported)

                assertTrue("[$variant] verification mismatches: ${ver.mismatches}", ver.passed)
                assertEquals("[$variant] journal stages", 10u, ver.journalStagesCompleted)
                assertEquals("[$variant] journal total", 10u, ver.journalStagesTotal)

                // Verify long 5000-char note, Arabic + emoji note, and multi-verse note survived losslessly
                val notes = engine.listNotes()
                assertEquals("[$variant] live UserDb notes count", 6, notes.size)
                assertTrue("[$variant] 5000-char note", notes.any { it.body.length == 5000 })
                assertTrue(
                    "[$variant] Arabic+emoji note",
                    notes.any { it.body.contains("قُلْ أَعُوذُ بِرَبِّ") && it.body.contains("🕋") },
                )
                assertTrue(
                    "[$variant] multi-verse note",
                    notes.any { it.body == "Multi verse note" },
                )

                // Verify live Tafseer (including grouped 2:1-3) and Translation engines serve migrated rows
                val taf22 = engine.getVerseTafaseer(2u, 2u, listOf("169"))
                assertEquals("[$variant] grouped tafseer 2:2", 1, taf22.size)
                assertTrue(taf22.first().plainText.contains("synthetic group 2:1-3"))
                val tr11 = engine.getVerseTranslations(1u, 1u, listOf("en.itani"))
                assertEquals("[$variant] translation 1:1", 1, tr11.size)
                assertTrue(tr11.first().text.contains("synthetic translation 1:1"))

                // @ai-start
                // A verified import is final: neither entry point runs it again. Rust itself stays
                // idempotent when called directly.
                assertEquals(AndroidUpgradeResult.NotNeeded, migrator.migrateIfNeeded())
                assertEquals("[$variant] rerun", AndroidUpgradeResult.NotNeeded, migrator.rerunMigration())
                val rerunReport = engine.migrateAndroidRnV2(outcome.paths, null)
                assertEquals("[$variant] rerun duplicate bookmarks", 0u, rerunReport.bookmarksImported)
                assertEquals("[$variant] rerun duplicate notes", 0u, rerunReport.notesImported)
                assertEquals("[$variant] rerun duplicate playlists", 0u, rerunReport.playlistsImported)
                assertEquals(
                    "[$variant] checksum stability",
                    ver.verificationChecksum,
                    engine.verifyAndroidRnV2Migration(outcome.paths).verificationChecksum,
                )
                // @ai-end

                // 100% SHA-256 byte-exact immutability of every golden SQLite DB
                assertEquals("[$variant] golden DB hashes unchanged", hashesBefore, computeSha256Map(goldenDbFiles))
            }
        }
    }

    // ── 7. Verification-Failure Retry, Cold-Relaunch Recovery & Side-Effect-Free Probe ─

    @Test
    fun verificationFailureRetryAndColdRelaunchNeverBypassIntoNotNeeded() = runBlocking {
        seedFullAndroidSandbox(context)
        val assetsDir = tempFolder.newFolder("bayaan_data_verfail")
        val userDbFile = File(tempFolder.newFolder("v4_db_verfail"), "bayaan_user.db")

        val discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromContext(context, systemLocalesProvider = { listOf("en-US") }),
        )

        // Sub-case A: Stage 10 commits `migration_v2_full_completed = '1'`, then verification returns passed=false.
        // Tapping Retry (`migrateIfNeeded()`) MUST re-verify, drain widgets, sync locale, and fire hooks!
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val failNextVerify = AtomicBoolean(true)
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val faultInjectingBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport {
                    val actual = realBridge.verifyAndroidRnV2Migration(paths)
                    return if (failNextVerify.compareAndSet(true, false)) {
                        actual.copy(
                            passed = false,
                            mismatches = listOf("injected verification mismatch after stage 10 commit"),
                        )
                    } else {
                        actual
                    }
                }
            }

            val completedCallbacks = AtomicInteger(0)
            val widgetRefreshCalls = AtomicInteger(0)
            val syncedLocales = CopyOnWriteArrayList<AndroidMigrationLocaleSync>()

            val migrator = AndroidUpgradeMigrator(
                engine = faultInjectingBridge,
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
                onLocaleSynced = { syncedLocales += it },
                onMigrationCompleted = { completedCallbacks.incrementAndGet() },
                onWidgetsRefreshRequested = { widgetRefreshCalls.incrementAndGet() },
            )

            // Pass 1: Stage 10 commits in Rust, then verification fails!
            val first = migrator.migrateIfNeeded()
            assertTrue("Expected Failed(VerificationFailed), got $first", first is AndroidUpgradeResult.Failed)
            assertTrue((first as AndroidUpgradeResult.Failed).failure is AndroidUpgradeFailure.VerificationFailed)
            assertTrue(migrator.state.value is AndroidUpgradeState.Failed)
            assertTrue("Stage 10 already committed in Rust", engine.isRnV2MigrationCompleted())
            assertEquals(
                AndroidUpgradeMigrator.VERIFICATION_STATE_PENDING,
                engine.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE),
            )
            assertEquals(0, completedCallbacks.get())
            assertEquals(0, widgetRefreshCalls.get())
            assertTrue(syncedLocales.isEmpty())

            // Pending widget queues MUST remain intact after verification failure!
            val livePrefs = context.getSharedPreferences(
                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            assertTrue("pendingTasbeeh must survive verification failure", livePrefs.contains("pendingTasbeeh"))
            assertTrue("pendingEvents must survive verification failure", livePrefs.contains("pendingEvents"))

            // Side-effect-free probe check: calling evaluateRequirement() while Failed/Migrating
            // must NEVER mutate `_state` into NotNeeded!
            val reqAfterFail = migrator.evaluateRequirement()
            assertTrue(
                "Pending verification must report Required, got $reqAfterFail",
                reqAfterFail is AndroidMigrationRequirement.Required,
            )
            assertTrue("evaluateRequirement must not clobber Failed state", migrator.state.value is AndroidUpgradeState.Failed)

            // Simulate MainActivity's Retry (`migrateIfNeeded()`): MUST NOT short-circuit to NotNeeded!
            val retryResult = migrator.migrateIfNeeded()
            assertTrue("Retry must complete cleanly, got $retryResult", retryResult is AndroidUpgradeResult.Completed)
            val retryOutcome = (retryResult as AndroidUpgradeResult.Completed).outcome
            assertTrue(retryOutcome.verification.passed)
            assertEquals(
                AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED,
                engine.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE),
            )
            // Even though Stage 9 already committed in Pass 1, Retry drains pending widget queues!
            assertFalse("pendingTasbeeh must be drained after verified Retry", livePrefs.contains("pendingTasbeeh"))
            assertTrue("pendingEvents stay queued for the widget sync", livePrefs.contains("pendingEvents"))
            assertEquals(CONFIG_42_JSON, livePrefs.getString("config.42", null))
            assertEquals(1, completedCallbacks.get())
            assertEquals(1, widgetRefreshCalls.get())
            assertEquals(AppLanguageChoice.AR, syncedLocales.single().choice)

            // Now that verification passed & marker is "verified", cold-launch probe is fast-path NotNeeded!
            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.probeRequirement())
            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.migrateIfNeeded())

            // @ai-start
            // An explicit rerun leaves the verified import alone: verifying it again would fail as
            // soon as the user had deleted an imported item.
            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.rerunMigration())
            assertEquals(1, completedCallbacks.get())
            // @ai-end
        }

        // Sub-case B: Cold process kill & relaunch after Stage-10-committed VerificationFailed.
        val relaunchDb = File(tempFolder.newFolder("v4_db_verfail_relaunch"), "bayaan_user.db")
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString("pendingTasbeeh", PENDING_TASBEEH_JSON)
            .putString("config.42", CONFIG_42_JSON)
            .commit()

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = relaunchDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine1 ->
            val real1 = UniFfiAndroidMigrationBridge(engine1)
            val alwaysFailVerify = object : AndroidMigrationEngineBridge by real1 {
                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport = real1.verifyAndroidRnV2Migration(paths).copy(
                    passed = false,
                    mismatches = listOf("forced verify failure before kill"),
                )
            }
            val migrator1 = AndroidUpgradeMigrator(
                engine = alwaysFailVerify,
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
            )
            assertTrue(migrator1.migrateIfNeeded() is AndroidUpgradeResult.Failed)
            assertTrue(engine1.isRnV2MigrationCompleted())
        }

        // Fresh process / fresh AndroidUpgradeMigrator instance on the SAME WAL UserDb:
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = relaunchDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine2 ->
            val migrator2 = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine2),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
            )

            // Cold-launch synchronous probe MUST detect pending verification and block Frame 0!
            val coldReq = migrator2.probeAndPrepareOnColdLaunch()
            assertTrue(
                "Cold relaunch after verification failure MUST require recovery, got $coldReq",
                coldReq is AndroidMigrationRequirement.Required,
            )
            assertTrue(
                "probeAndPrepareOnColdLaunch must synchronously set Migrating before Frame 0",
                migrator2.state.value is AndroidUpgradeState.Migrating,
            )

            // Verify concurrent read-only evaluateRequirement() during Migrating does not clobber state
            migrator2.evaluateRequirement()
            assertTrue(migrator2.state.value is AndroidUpgradeState.Migrating)

            val recovered = migrator2.runMigration((coldReq as AndroidMigrationRequirement.Required).inventory)
            assertTrue("Cold relaunch recovery must pass, got $recovered", recovered is AndroidUpgradeResult.Completed)
            assertTrue((recovered as AndroidUpgradeResult.Completed).outcome.verification.passed)
            assertEquals(
                AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED,
                engine2.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE),
            )
            assertFalse(
                context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
                    .contains("pendingTasbeeh"),
            )
        }
    }

    // ── 8. Cold-Boot Probe, Fail-Closed Analytics, Device-ID Preservation & Consumer Hydration ─

    @Test
    fun coldBootProbeFailClosedAnalyticsDeviceIdPreservationAndSettingsBridgeHydration() = runBlocking {
        // Test both opted-out user (privacy zero-leak + device_id preservation) and opted-in user
        // (unquoted migrated device_id sent cleanly to PostHog after migration).
        for (analyticsConsentEnabled in listOf(false, true)) {
            val sandboxRoot = tempFolder.newFolder("coldboot_consent_$analyticsConsentEnabled")
            val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
            val sqliteDir = File(filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR).apply { mkdirs() }
            val mmkvDir = File(filesDir, AndroidLegacyMigrationDiscovery.MMKV_SUBDIR).apply { mkdirs() }
            val databasesDir = File(sandboxRoot, "databases").apply { mkdirs() }
            val sharedPrefsDir = File(sandboxRoot, "shared_prefs").apply { mkdirs() }

            executeSqlite(
                File(sqliteDir, "verse-annotations.db"),
                """
                CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
                INSERT INTO bookmarks VALUES ('cb-bm-1', '2:255', 2, 255, 1730000000000);
                """.trimIndent(),
            )
            val rkEntries = buildAll31RkStorageEntries().toMutableMap()
            rkEntries["analytics-consent-store"] = """{"state":{"analyticsEnabled":$analyticsConsentEnabled},"version":0}"""
            rkEntries["settings-storage"] = """{"state":{"askEveryTime":true,"defaultReciterSelection":"useDefault","browseViewMode":"list","browseSortOption":"revelation","reciterProfileViewMode":"card","reciterProfileSortOption":"desc","reciterPreferences":{},"recitersViewOpenCount":3},"version":0}"""
            rkEntries["theme-storage"] = """{"state":{"themeMode":"dark","primaryColor":"Teal"},"version":0}"""
            writeAndroidRkStorage(File(databasesDir, AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME), rkEntries)

            MmkvV4TestFixtureWriter(pageSizePad = 4096)
                .putString("language_preference", "ar")
                .writeToDir(mmkvDir, "i18n")
            MmkvV4TestFixtureWriter(pageSizePad = 4096)
                .putString("device_id", "dev-uuid-android-m10")
                .writeToDir(mmkvDir, "analytics")
            MmkvV4TestFixtureWriter(pageSizePad = 4096)
                .putBool("lastScreenWasMushaf", true)
                .putF64("lastReadPage", 293.0)
                .writeToDir(mmkvDir, "mushaf-session")

            val assetsDir = tempFolder.newFolder("coldboot_assets_$analyticsConsentEnabled")
            val userDbFile = File(tempFolder.newFolder("coldboot_v4_$analyticsConsentEnabled"), "bayaan_user.db")
            val rawEngine = BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            )
            val nativeEngine = UniFfiBayaanNativeEngine(initialEngine = rawEngine, assetsRootDir = assetsDir)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
            val postedPayloads = CopyOnWriteArrayList<String>()
            val transport = AnalyticsHttpTransport { _, _, _, body ->
                postedPayloads += body.toString(Charsets.UTF_8)
                200
            }

            val analytics = BayaanAnalyticsCoordinator(
                engineProvider = { nativeEngine.engine },
                buildAnalyticsEnabled = true,
                postHogApiKey = "phc_test_key",
                sentryDsn = "https://public@example.ingest.sentry.io/1",
                transport = transport,
                ioDispatcher = Dispatchers.Unconfined,
                watchdogDispatcher = Dispatchers.Unconfined,
                enablePeriodicPostHogFlush = false,
            )
            val repository = RustBayaanRepository(
                nativeEngine = nativeEngine,
                documentsDir = filesDir,
                scope = scope,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val settingsBridge = RustSettingsBridge(
                repository = repository,
                engineProvider = { nativeEngine.engine },
                ioDispatcher = Dispatchers.Unconfined,
                parentScope = scope,
            )
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )

            try {
                val discovery = AndroidLegacyMigrationDiscovery(
                    AndroidSandboxRoots.fromDirectories(
                        filesDir = filesDir,
                        databasesDir = databasesDir,
                        sharedPrefsDir = sharedPrefsDir,
                        systemLocales = listOf("en-US"),
                    ),
                )
                val migrator = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge { nativeEngine.engine },
                    discovery = discovery,
                    engineEvents = nativeEngine.engineEvents,
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                    onLocaleSynced = { sync ->
                        i18n.setLanguageChoice(sync.choice, syncSystemLocale = false)
                    },
                    onMigrationCompleted = {
                        settingsBridge.refreshFromRust()
                        analytics.hydrateConsentFromRust()
                        analytics.onAppMounted(FfiAppLifecycleState.ACTIVE)
                    },
                )

                // 1. Synchronous cold-launch probe transitions state to Migrating BEFORE Frame 0!
                val req = migrator.probeAndPrepareOnColdLaunch()
                assertTrue(req is AndroidMigrationRequirement.Required)
                assertTrue(migrator.state.value is AndroidUpgradeState.Migrating)
                assertTrue(migrator.isBlockingAppStartup())

                // 2. Simulate MainActivity.onCreate() calling analytics.onAppMounted() while
                //    migration is still running (analytics stays fail-closed: hasHydrated == false).
                analytics.onAppMounted(FfiAppLifecycleState.ACTIVE)
                analytics.flush()
                assertTrue("Pre-migration analytics must be fail-closed", postedPayloads.isEmpty())
                assertNull(
                    "Pre-migration onAppMounted must NOT clobber analytics.device_id before Stage 8",
                    nativeEngine.engine.getPreference("analytics.device_id"),
                )

                // 3. Execute migration -> normalizes preferences -> hydrates SettingsBridge + Analytics
                val result = migrator.runMigration((req as AndroidMigrationRequirement.Required).inventory)
                assertTrue("Expected Completed, got $result", result is AndroidUpgradeResult.Completed)
                assertFalse(migrator.isBlockingAppStartup())

                // 4. Verify Android consumers faithfully preserve ALL migrated settings (`R1-MAJOR-1`):
                val hydrated = settingsBridge.state.value
                assertEquals("Migrated Arabic language preserved", LanguageCode.AR, hydrated.language)
                assertEquals(
                    "Migrated AppLanguageChoice.AR must NOT revert to SYSTEM",
                    AppLanguageChoice.AR,
                    hydrated.languageChoice,
                )
                assertEquals(LanguageCode.AR, i18n.activeLanguage.value)
                assertTrue("Migrated askEveryTime=true preserved", hydrated.askEveryTime)
                assertEquals("Migrated primary accent Teal preserved", "Teal", hydrated.accent)
                assertEquals("Migrated analyticsConsent preserved", analyticsConsentEnabled, hydrated.analyticsConsent)
                assertTrue(
                    "Migrated lastScreenWasMushaf preserved for cold Mushaf restore",
                    nativeEngine.engine.getAppSettings().lastScreenWasMushaf,
                )
                assertEquals(
                    "Migrated analytics.device_id unquoted & preserved",
                    "dev-uuid-android-m10",
                    nativeEngine.engine.getPreference("analytics.device_id"),
                )

                analytics.flush()
                if (!analyticsConsentEnabled) {
                    assertFalse(analytics.policy.value.isConsentGranted)
                    assertTrue(
                        "Opted-out user must emit ZERO PostHog/Sentry payloads",
                        postedPayloads.isEmpty(),
                    )
                } else {
                    assertTrue(analytics.policy.value.isConsentGranted)
                    assertTrue(
                        "Opted-in user must emit app_opened with exact unquoted migrated device_id",
                        postedPayloads.any {
                            it.contains("\"event\":\"app_opened\"") &&
                                it.contains("\"distinct_id\":\"dev-uuid-android-m10\"")
                        },
                    )
                }
            } finally {
                analytics.close()
                settingsBridge.close()
                scope.cancel()
                nativeEngine.close()
            }
        }
    }

    // ── 9. Concurrent Widget Tap Guard, Zero-Drained Check & Zero Deletion on Failure ─

    @Test
    fun concurrentWidgetTapGuardZeroDrainedCheckAndZeroLegacyDeletionOnFailure() = runBlocking {
        val qcfDir = File(context.filesDir, AndroidLegacyMigrationDiscovery.QCF_FONTS_SUBDIR).apply { mkdirs() }
        val legacyQcfV2 = File(qcfDir, "QCF2001.ttf").apply { writeBytes("legacy-qcf-v2".toByteArray()) }
        val stalePart = File(context.filesDir, "001_rec.mp3.part").apply { writeBytes("partial".toByteArray()) }

        val widgetsPrefs = context.getSharedPreferences(
            AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        widgetsPrefs.edit()
            .putString("pendingTasbeeh", PENDING_TASBEEH_JSON)
            .putString("pendingEvents", PENDING_EVENTS_JSON)
            .putString("config.42", CONFIG_42_JSON)
            .commit()

        val discovery = AndroidLegacyMigrationDiscovery(context)
        val inventoryBeforeTap = discovery.discover()

        val assetsDir = tempFolder.newFolder("bayaan_data_tap_guard")
        val userDbFile = File(tempFolder.newFolder("v4_db_tap_guard"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val classification = engine.classifyWidgetPrefsKeys(inventoryBeforeTap.paths.widgetsPrefsJson!!)
            val zeroReport = engine.migrateAndroidRnV2(
                FfiAndroidMigrationPaths(
                    filesDir = tempFolder.newFolder("empty_f").absolutePath,
                    sqliteDir = tempFolder.newFolder("empty_s").absolutePath,
                    rkStorageDbPath = null,
                    mmkvDir = null,
                    widgetsPrefsJson = null,
                    i18nUtilPrefsJson = null,
                    currentSystemLocales = listOf("en-US"),
                ),
                null,
            )

            // 1. Zero-drained count guard: when Rust drained 0 records, do NOT blindly clear queues!
            val zeroDrain = discovery.drainVerifiedLiveWidgetQueues(
                classification = classification,
                report = zeroReport,
                snapshottedWidgetValues = inventoryBeforeTap.widgetsPrefsSnapshot,
                allowPriorCommittedStage9 = false,
            )
            assertTrue("Must not clear queues when Rust drained 0", zeroDrain.drainedKeys.isEmpty())
            assertTrue(widgetsPrefs.contains("pendingTasbeeh"))
            assertTrue(widgetsPrefs.contains("pendingEvents"))

            // 2. Concurrent widget tap guard: simulate user tapping Tasbeeh widget while migration runs.
            val freshTapJson = """[{"dhikrId":"91","count":34,"day":"2026-11-18","reset":false}]"""
            widgetsPrefs.edit().putString("pendingTasbeeh", freshTapJson).commit()

            val reportWithCounts = zeroReport.copy(
                widgetPendingTasbeehDrained = 1u,
                widgetPendingEventsDrained = 1u,
            )
            val drainResult = discovery.drainVerifiedLiveWidgetQueues(
                classification = classification,
                report = reportWithCounts,
                snapshottedWidgetValues = inventoryBeforeTap.widgetsPrefsSnapshot,
                allowPriorCommittedStage9 = false,
            )
            // The events, the concurrent tap and `config.42` all survived.
            assertEquals(emptyList<String>(), drainResult.drainedKeys)
            assertEquals(listOf("config.42"), drainResult.preservedConfigKeys)
            // @ai-start
            // The 33 imported counts are gone, so the next widget sync adds only the new tap.
            assertEquals(
                """[{"dhikrId":"91","count":1,"day":"2026-11-18","reset":false}]""",
                widgetsPrefs.getString("pendingTasbeeh", null),
            )
            // @ai-end
            assertTrue(widgetsPrefs.contains("pendingEvents"))
            assertEquals(CONFIG_42_JSON, widgetsPrefs.getString("config.42", null))

            // 3. Quarantine wrapper shields bayaan_widgets from destructive edits & premature drains
            //    while migration is running or in Failed state, AND an actually-executed failing
            //    runMigration never invokes post-completion callbacks or touches legacy files.
            widgetsPrefs.edit()
                .putString("pendingTasbeeh", freshTapJson)
                .putString("pendingEvents", PENDING_EVENTS_JSON)
                .putString("commandQueue", """[{"command":{"type":"play"}}]""")
                .putString("snapshot", """{"version":2}""")
                .putString("config.42", CONFIG_42_JSON)
                .commit()

            val quarantined = MigrationQuarantinedWidgetPrefs(widgetsPrefs)
            assertNull(quarantined.getString("pendingTasbeeh", null))
            assertNull(quarantined.getString("commandQueue", null))
            assertNull(quarantined.getString("pendingEvents", null))
            assertFalse(quarantined.contains("pendingTasbeeh"))
            assertFalse(quarantined.contains("commandQueue"))
            assertEquals(CONFIG_42_JSON, quarantined.getString("config.42", null))
            assertEquals("""{"version":2}""", quarantined.getString("snapshot", null))

            val commitResult = quarantined.edit()
                .remove("pendingTasbeeh")
                .remove("commandQueue")
                .putString("snapshot", """{"empty":true}""")
                .clear()
                .commit()
            quarantined.edit().remove("pendingEvents").apply()
            assertFalse("Quarantined widget prefs must refuse mutations while blocking", commitResult)
            assertEquals(freshTapJson, widgetsPrefs.getString("pendingTasbeeh", null))
            assertEquals(PENDING_EVENTS_JSON, widgetsPrefs.getString("pendingEvents", null))
            assertEquals("""[{"command":{"type":"play"}}]""", widgetsPrefs.getString("commandQueue", null))
            assertEquals("""{"version":2}""", widgetsPrefs.getString("snapshot", null))
            assertEquals(CONFIG_42_JSON, widgetsPrefs.getString("config.42", null))

            val postCompletionCallbacksRan = AtomicInteger(0)
            val failingBridge = object : AndroidMigrationEngineBridge by UniFfiAndroidMigrationBridge(engine) {
                override fun migrateAndroidRnV2(
                    paths: FfiAndroidMigrationPaths,
                    cancel: FfiCancellationToken?,
                ): FfiRnV2FullMigrationReport {
                    throw IllegalStateException("Simulated SQLite I/O failure during Stage 2")
                }
            }
            val failingMigrator = AndroidUpgradeMigrator(
                engine = failingBridge,
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
                onMigrationCompleted = { postCompletionCallbacksRan.incrementAndGet() },
                onWidgetsRefreshRequested = { postCompletionCallbacksRan.incrementAndGet() },
            )
            val failedResult = failingMigrator.runMigration(discovery.discover())
            assertTrue("Expected Failed result, got $failedResult", failedResult is AndroidUpgradeResult.Failed)
            assertTrue(failingMigrator.isBlockingAppStartup())
            assertEquals(
                "Post-migration hydration, Phase 2 orphan sweep & widget sync must never run on failure",
                0,
                postCompletionCallbacksRan.get(),
            )
            assertTrue("Legacy QCF2 font must remain untouched on failure", legacyQcfV2.isFile)
            assertTrue("Legacy .part file must remain untouched on failure", stalePart.isFile)
            assertEquals(freshTapJson, widgetsPrefs.getString("pendingTasbeeh", null))
        }
    }

    // ── 10. Exhaustive EN+AR Localization of All 24 Categories, 10 Stages, Statuses & Failures ─

    @Test
    fun all24VerificationCategories10StagesJournalStatusesAndFailuresLocalizeCleanlyInEnAndAr() {
        val assetsDir = tempFolder.newFolder("bayaan_data_i18n_labels")
        val userDbFile = File(tempFolder.newFolder("v4_db_i18n_labels"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val ctrl = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.EN,
                initialChoice = AppLanguageChoice.EN,
            )

            val all24Categories = listOf(
                "bookmarks",
                "notes",
                "highlights",
                "playlists",
                "playlist_items",
                "favorite_adhkar",
                "tasbih_daily_counts",
                "custom_reciters",
                "user_uploads",
                "recitation_takes",
                "recitation_take_ayat",
                "recitation_word_results",
                "recitation_dismissed_flags",
                "timestamps_cached_surahs",
                "timestamps_ayahs",
                "tafaseer_editions",
                "tafaseer_verses",
                "translation_editions",
                "translation_verses",
                "favorite_reciters",
                "favorite_surahs",
                "listening_history",
                "downloaded_surahs",
                "khatmah_plans",
            )
            val all11Stages = listOf(
                "prepare",
                "verse_annotations",
                "playlists",
                "adhkar",
                "uploads",
                "recitation_log",
                "timestamps_cache",
                "offline_editions",
                "key_value_and_mmkv",
                "widgets_and_app_group",
                "finalize",
            )
            val allStatuses = listOf("completed", "pending", "running", "skipped", "failed", "cancelled")

            // Pass 1: English LTR (engine active language = EN)
            val enStrings = ctrl.strings.value
            for (slug in all24Categories) {
                val enLabel = localizedVerificationCategoryLabel(slug, enStrings)
                assertTrue(
                    "EN label for '$slug' must not be blank or snake_case: '$enLabel'",
                    enLabel.isNotBlank() && !enLabel.contains('_'),
                )
            }
            for (stage in all11Stages) {
                val enStage = localizedMigrationStageLabel(stage, enStrings)
                assertTrue(
                    "EN stage '$stage' must be human-readable: '$enStage'",
                    enStage.isNotBlank() && !enStage.contains('_'),
                )
            }
            for (status in allStatuses) {
                val enStatus = localizedMigrationJournalStatus(status, isArabic = false)
                assertTrue(enStatus.isNotBlank() && enStatus[0].isUpperCase())
            }
            assertEquals("12 → 12", formatMigrationCountTransition(12L, 12L, enStrings))

            // @ai-start
            assertEquals(
                "Couldn't finish updating your library. Your previous data is safe. Please try again.",
                localizedMigrationFailureMessage(AndroidUpgradeFailure.MigrationFailed("SQLiteException: locked"), enStrings),
            )
            val diskFull = "There isn't enough free storage to update your library. Free up some space, then try again."
            for (failure in listOf(
                AndroidUpgradeFailure.MigrationFailed("message=database or disk is full"),
                AndroidUpgradeFailure.MigrationFailed("write failed", IOException("No space left on device")),
            )) {
                assertEquals(diskFull, localizedMigrationFailureMessage(failure, enStrings))
            }
            // @ai-end

            // Pass 2: Arabic RTL (switch single Rust engine to AR before translating)
            ctrl.setLanguageChoice(AppLanguageChoice.AR, syncSystemLocale = false)
            val arStrings = ctrl.strings.value
            for (slug in all24Categories) {
                val arLabel = localizedVerificationCategoryLabel(slug, arStrings)
                assertTrue(
                    "AR label for '$slug' must not be blank, snake_case, or ASCII: '$arLabel'",
                    arLabel.isNotBlank() && !arLabel.contains('_') && arLabel.none { it in 'a'..'z' || it in 'A'..'Z' },
                )
            }
            // Canonical Rust bayaan-i18n Arabic glossary alignment with AndroidMigrationDiagnosticsCard:
            assertEquals(arStrings.get("common:terms.bookmarks"), localizedVerificationCategoryLabel("bookmarks", arStrings))
            assertEquals(arStrings.get("collection:collectionScreen.loved"), localizedVerificationCategoryLabel("favorite_surahs", arStrings))
            assertEquals(arStrings.get("common:terms.uploads"), localizedVerificationCategoryLabel("user_uploads", arStrings))
            assertEquals(arStrings.get("common:terms.translations"), localizedVerificationCategoryLabel("translation_editions", arStrings))

            for (stage in all11Stages) {
                val arStage = localizedMigrationStageLabel(stage, arStrings)
                assertTrue(
                    "AR stage '$stage' must be pure Arabic: '$arStage'",
                    arStage.isNotBlank() && arStage.none { it in 'a'..'z' || it in 'A'..'Z' || it == '_' },
                )
            }
            for (status in allStatuses) {
                val arStatus = localizedMigrationJournalStatus(status, isArabic = true)
                assertTrue(
                    "AR status '$status' must be pure Arabic: '$arStatus'",
                    arStatus.isNotBlank() && arStatus.none { it in 'a'..'z' || it in 'A'..'Z' },
                )
            }

            val arTransition = formatMigrationCountTransition(12L, 12L, arStrings)
            assertTrue(
                "RTL transition must use ← and Arabic-Indic digits: '$arTransition'",
                arTransition.contains("←") && !arTransition.contains("→") && arTransition.contains("١٢"),
            )

            // All 4 failure variants localize cleanly in AR with Arabic-Indic digits & zero ASCII prose
            val failedVer = FfiMigrationVerificationReport(
                passed = false,
                migrationCompleted = true,
                journalStagesCompleted = 10u,
                journalStagesTotal = 10u,
                categories = emptyList(),
                mediaContinuity = FfiMediaContinuityReport(0u, 0uL, 0u, 0u, 0u, 0u, 0u, emptyList()),
                verificationChecksum = "abc",
                mismatches = listOf("bookmarks mismatch", "notes mismatch"),
            )
            val arCancelled = localizedMigrationFailureMessage(AndroidUpgradeFailure.Cancelled(5, 10), arStrings)
            assertTrue(
                "AR Cancelled must use Arabic-Indic digits: '$arCancelled'",
                arCancelled.contains("٥") && arCancelled.contains("١٠") && arCancelled.none { it in 'a'..'z' || it in 'A'..'Z' },
            )
            val arVerFailed = localizedMigrationFailureMessage(AndroidUpgradeFailure.VerificationFailed(failedVer), arStrings)
            assertTrue(
                "AR VerificationFailed must use Arabic-Indic count: '$arVerFailed'",
                arVerFailed.contains("٢") && arVerFailed.none { it in 'a'..'z' || it in 'A'..'Z' },
            )
            val arVerErr = localizedMigrationFailureMessage(AndroidUpgradeFailure.VerificationError("IOException"), arStrings)
            assertTrue(
                "AR VerificationError must not leak raw English: '$arVerErr'",
                arVerErr.none { it in 'a'..'z' || it in 'A'..'Z' },
            )
            val arMigFailed = localizedMigrationFailureMessage(AndroidUpgradeFailure.MigrationFailed("SQLite disk full"), arStrings)
            assertTrue(
                "AR MigrationFailed must not leak raw English: '$arMigFailed'",
                arMigFailed.none { it in 'a'..'z' || it in 'A'..'Z' },
            )
            // @ai-start
            assertEquals("لا توجد مساحة تخزين كافية لتحديث مكتبتك. أخلِ بعض المساحة ثم أعد المحاولة.", arMigFailed)
            assertEquals(
                "تعذّر إكمال نقل البيانات. بياناتك السابقة محفوظة بأمان، يُرجى إعادة المحاولة.",
                localizedMigrationFailureMessage(AndroidUpgradeFailure.MigrationFailed("SQLiteException: locked"), arStrings),
            )
            // @ai-end
        }
    }

    // ── 11. Coroutine Cancellation Exits Migrating Cleanly & Recovers on Retry (`R3-MAJOR-2`) ─

    @Test
    fun coroutineCancellationCancelsTokenExitsMigratingStateAndRecoversOnRetry() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        seedFullAndroidSandbox(context)
        val assetsDir = tempFolder.newFolder("bayaan_data_cancel_coroutine")
        val userDbFile = File(tempFolder.newFolder("v4_db_cancel_coroutine"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            runBlocking {
                val enteredMigration = java.util.concurrent.CountDownLatch(1)
                val allowMigrationReturn = java.util.concurrent.CountDownLatch(1)
                val tokenCancelled = AtomicBoolean(false)
                val shouldBlockOnce = AtomicBoolean(true)
                val delegate = UniFfiAndroidMigrationBridge(engine)
                val blockingBridge = object : AndroidMigrationEngineBridge by delegate {
                    override fun migrateAndroidRnV2(
                        paths: FfiAndroidMigrationPaths,
                        cancel: FfiCancellationToken?,
                    ): FfiRnV2FullMigrationReport {
                        if (shouldBlockOnce.compareAndSet(true, false)) {
                            enteredMigration.countDown()
                            allowMigrationReturn.await(5, java.util.concurrent.TimeUnit.SECONDS)
                            tokenCancelled.set(cancel?.isCancelled() == true)
                            throw kotlinx.coroutines.CancellationException("Simulated caller scope cancellation")
                        }
                        return delegate.migrateAndroidRnV2(paths, cancel)
                    }
                }

                val discovery = AndroidLegacyMigrationDiscovery(context)
                val migrator = AndroidUpgradeMigrator(
                    engine = blockingBridge,
                    discovery = discovery,
                    ioDispatcher = Dispatchers.IO,
                    mainDispatcher = Dispatchers.Unconfined,
                    drainLiveWidgetQueues = false,
                    localeApplier = {},
                )

                val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
                val job = scope.launch {
                    migrator.runMigration(discovery.discover())
                }
                assertTrue("Expected migration to enter Rust FFI call", enteredMigration.await(5, java.util.concurrent.TimeUnit.SECONDS))
                job.cancel()
                allowMigrationReturn.countDown()
                job.join()
                scope.cancel()

                assertTrue("Coroutine cancellation must cooperatively cancel FfiCancellationToken", tokenCancelled.get())
                val stateAfterCancel = migrator.state.value
                assertTrue(
                    "Cancelled migration must NEVER deadlock in Migrating; expected Failed(Cancelled), got $stateAfterCancel",
                    stateAfterCancel is AndroidUpgradeState.Failed &&
                        stateAfterCancel.failure is AndroidUpgradeFailure.Cancelled,
                )

                // Retry recovers cleanly into Completed.
                val retryResult = migrator.retryMigration()
                assertTrue("Expected retryMigration() to complete cleanly, got $retryResult", retryResult is AndroidUpgradeResult.Completed)
                assertTrue(migrator.state.value is AndroidUpgradeState.Completed)
            }
        }
    }

    // ── Synthetic Authentic Android RN v2.1.2–v2.3.0 Sandbox Builder ─────────

    private data class SeededAndroidSandbox(
        val rkStorageFile: File,
        val mergedMp3File: File,
        val allImmutableLegacyFiles: List<File>,
    )

    private fun seedFullAndroidSandbox(context: Context): SeededAndroidSandbox {
        val filesDir = context.filesDir.apply { mkdirs() }
        val sqliteDir = File(filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR).apply { mkdirs() }
        val mmkvDir = File(filesDir, AndroidLegacyMigrationDiscovery.MMKV_SUBDIR).apply { mkdirs() }
        val rkFile = context.getDatabasePath(AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME)
        rkFile.parentFile?.mkdirs()

        val immutableFiles = mutableListOf<File>()

        // ── A. All 8 legacy Expo SQLite DBs in <filesDir>/SQLite/ ──

        // 1. verse-annotations.db (pre-v2.3 schema without rewayah_id + orphan notes_new with 'shouba')
        val verseAnnotationsDb = File(sqliteDir, "verse-annotations.db")
        executeSqlite(
            verseAnnotationsDb,
            """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, verse_keys TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE notes_new (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, verse_keys TEXT, rewayah_id TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);
            INSERT INTO bookmarks VALUES ('bm-1', '2:255', 2, 255, 1730000000);
            INSERT INTO bookmarks VALUES ('bm-2', '18:10:2', 18, 10, 1730000001000);
            INSERT INTO notes VALUES ('note-1', '2:255', 2, 255, 'Ayat al-Kursi reflection', '2:255,2:256', 1730000100, 1730000200);
            INSERT INTO notes_new VALUES ('note-orphan', '36:1', 36, 1, 'Recovered orphan note', NULL, 'shouba', 1730000300000, 1730000300000);
            INSERT INTO highlights VALUES ('hl-1', '1:1', 1, 1, 'yellow', 1730000400000);
            INSERT INTO highlights VALUES ('hl-2', '112:1', 112, 1, 'purple', 1730000405000);
            """.trimIndent(),
        )
        immutableFiles += verseAnnotationsDb

        // 2. playlists.db (with RECITER_MERGES source ID)
        val playlistsDb = File(sqliteDir, "playlists.db")
        executeSqlite(
            playlistsDb,
            """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL, user_recitation_id TEXT);
            INSERT INTO user_playlists VALUES ('pl-1', 'Fajr Favorites', 'Calm recitations', '#2E7D32', 1730001000000, 1730001000000);
            INSERT INTO playlist_items VALUES ('pi-1', 'pl-1', '18', '$MERGED_FROM_ID', 'rw-hafs', 0, 1730001001000, NULL);
            INSERT INTO playlist_items VALUES ('pi-2', 'pl-1', '67', 'rec-alafasy', 'rw-alafasy', 1, 1730001002000, NULL);
            """.trimIndent(),
        )
        immutableFiles += playlistsDb

        // 3. adhkar.db
        val adhkarDb = File(sqliteDir, "adhkar.db")
        executeSqlite(
            adhkarDb,
            """
            CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER);
            CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER NOT NULL, last_updated INTEGER);
            INSERT INTO dhikr_favorites VALUES ('morning-1', 1730002000000);
            INSERT INTO dhikr_counts VALUES ('morning:morning-1', 33, 1730002000000);
            """.trimIndent(),
        )
        immutableFiles += adhkarDb

        // 4. uploads.db (older schema without style/recording_type + merged reciter + legacy 'qaloon')
        val uploadsDb = File(sqliteDir, "uploads.db")
        executeSqlite(
            uploadsDb,
            """
            CREATE TABLE custom_reciters (id TEXT PRIMARY KEY, name TEXT NOT NULL, image_uri TEXT, created_at INTEGER NOT NULL);
            CREATE TABLE uploaded_recitations (id TEXT PRIMARY KEY, file_path TEXT NOT NULL, original_filename TEXT NOT NULL, duration REAL, date_added INTEGER NOT NULL, type TEXT, surah_number INTEGER, start_verse INTEGER, end_verse INTEGER, title TEXT, category TEXT, reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER, rewayah TEXT);
            INSERT INTO custom_reciters VALUES ('cr-1', 'Local Imam', NULL, 1730003000000);
            INSERT INTO uploaded_recitations VALUES ('up-1', 'file:///data/user/0/com.bayaan.app/files/user-recitations/taraweeh_01.m4a', 'taraweeh_01.m4a', 185.5, 1730003005000, 'surah', 1, 1, 7, 'Al-Fatihah Live', NULL, '$MERGED_FROM_ID', 'cr-1', 0, 'qaloon');
            """.trimIndent(),
        )
        immutableFiles += uploadsDb

        // 5. recitation-log.db (v4 schema with `added` discriminator)
        val recitationLogDb = File(sqliteDir, "recitation-log.db")
        executeSqlite(
            recitationLogDb,
            """
            CREATE TABLE takes (id TEXT PRIMARY KEY, purpose TEXT NOT NULL, started_at INTEGER NOT NULL, ended_at INTEGER NOT NULL, hidden INTEGER NOT NULL, stop_reason TEXT NOT NULL, ayat_count INTEGER NOT NULL, flag_count INTEGER NOT NULL, peek_count INTEGER NOT NULL, stall_count INTEGER NOT NULL, payload TEXT NOT NULL);
            CREATE TABLE take_ayat (take_id TEXT NOT NULL, ordinal INTEGER NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, recited INTEGER NOT NULL, hidden INTEGER NOT NULL, flags INTEGER NOT NULL, peeks INTEGER NOT NULL, stalls INTEGER NOT NULL, recited_at INTEGER NOT NULL);
            CREATE TABLE word_results (take_id TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, result TEXT NOT NULL, kind TEXT, hidden INTEGER NOT NULL, at INTEGER NOT NULL, added INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE dismissed_flags (key TEXT PRIMARY KEY, kind TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, dismissed_at INTEGER NOT NULL);
            INSERT INTO takes VALUES ('take-1', 'practice', 1730004000000, 1730004060000, 1, 'completed', 1, 1, 0, 0, '{}');
            INSERT INTO take_ayat VALUES ('take-1', 0, 1, 1, 1, 1, 1, 0, 0, 1730004010000);
            INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'ok', NULL, 1, 1730004011000, 0);
            INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'flag', 'addition', 1, 1730004012000, 1);
            INSERT INTO dismissed_flags VALUES ('1:1:1:addition', 'addition', 1, 1, 1, 1730004020000);
            """.trimIndent(),
        )
        immutableFiles += recitationLogDb

        // 6. timestamps_v5.db (ayah 0 pre-roll + orphan surah 2 without cached_surahs)
        val timestampsV5Db = File(sqliteDir, "timestamps_v5.db")
        executeSqlite(
            timestampsV5Db,
            """
            CREATE TABLE cached_surahs (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, source TEXT NOT NULL, fetched_at INTEGER NOT NULL, data_version INTEGER NOT NULL DEFAULT 5, PRIMARY KEY (rewayat_id, surah_number));
            CREATE TABLE ayah_timestamps (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL);
            INSERT INTO cached_surahs VALUES ('rw-alafasy', 1, 'cdn', 1730005000000, 5);
            INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 0, 0, 4200, 4200);
            INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 1, 4200, 9100, 4900);
            INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 2, 1, 0, 3000, 3000);
            """.trimIndent(),
        )
        immutableFiles += timestampsV5Db

        // 7. tafaseer.db (legacy schema_version=0 without group_verse_key)
        val tafaseerDb = File(sqliteDir, "tafaseer.db")
        executeSqlite(
            tafaseerDb,
            """
            CREATE TABLE tafseer_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT, downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL);
            CREATE TABLE tafaseer (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL);
            INSERT INTO tafseer_metadata VALUES ('169', 'تفسير ابن كثير', 'Ibn Kathir', 'en', 'ltr', 1730006000000, 2);
            INSERT INTO tafaseer VALUES ('169', '1:1', 1, 1, '<p>Bismillah commentary</p>');
            INSERT INTO tafaseer VALUES ('169', '1:2', 1, 2, '<p>Alhamdulillah commentary</p>');
            """.trimIndent(),
        )
        immutableFiles += tafaseerDb

        // 8. translations.db
        val translationsDb = File(sqliteDir, "translations.db")
        executeSqlite(
            translationsDb,
            """
            CREATE TABLE translation_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT, downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL);
            CREATE TABLE translations (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL);
            INSERT INTO translation_metadata VALUES ('en.pickthall', 'Pickthall', 'Pickthall', 'en', 'ltr', 1730007000000, 1);
            INSERT INTO translations VALUES ('en.pickthall', '1:1', 1, 1, 'In the name of Allah, the Beneficent, the Merciful.');
            """.trimIndent(),
        )
        immutableFiles += translationsDb

        // Retired & bundled DBs that MUST be ignored completely
        for (ignoredName in listOf("timestamps_v3.db", "timestamps_v4.db", "irab-v1.db", "quran-search-v1.db", "dk_words.v2.db")) {
            val f = File(sqliteDir, ignoredName)
            executeSqlite(f, "CREATE TABLE dummy (id INTEGER PRIMARY KEY); INSERT INTO dummy VALUES (1);")
            immutableFiles += f
        }

        // ── B. <databasesDir>/RKStorage (all 17 persisted Zustand stores + 14 raw/legacy keys) ──
        writeAndroidRkStorage(rkFile, buildAll31RkStorageEntries())
        immutableFiles += rkFile

        // ── C. All 8 MMKVCore 2.4.0 Meta v4 stores (<filesDir>/mmkv/<id> + <id>.crc) ──
        // 1. i18n (overwrite + tombstone -> authoritative "ar")
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putString("language_preference", "en")
            .putString("obsolete_key", "delete_me")
            .putTombstone("obsolete_key")
            .putString("language_preference", "ar")
            .writeToDir(mmkvDir, "i18n")

        // 2. tablet-sidebar
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putBool("collapsed", true)
            .writeToDir(mmkvDir, "tablet-sidebar")

        // 3. analytics (checkpoint + truncated corrupt tail -> recovers cleanly!)
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("device_id", "dev-uuid-android-m10")
            .markLastConfirmedCheckpoint()
            .appendRawTail(byteArrayOf(0x05, 'b'.code.toByte(), 'a'.code.toByte(), 'd'.code.toByte()))
            .writeToDir(mmkvDir, "analytics")

        // 4. analytics-aggregation (daily reciters w/ RECITER_MERGES + khatmah:current + goal)
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putString(
                "analytics:daily:2026-11-10",
                """{"listeningMs":90000,"reciters":{"$MERGED_FROM_ID":30000,"$MERGED_TO_ID":40000}}""",
            )
            .putString(
                "analytics:khatmah:current",
                """{"id":"khatmah-mmkv-1","startedAt":"2026-11-01T00:00:00Z","surahsCompleted":[1,2,3,4,5]}""",
            )
            .putString("analytics:goal", "45")
            .writeToDir(mmkvDir, "analytics-aggregation")

        // 5. mushaf-session (lastReadPage = 293.0, lastScreenWasMushaf = true)
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putBool("lastScreenWasMushaf", true)
            .putF64("lastReadPage", 293.0)
            .putF64("lastReadSurahId", 18.0)
            .putF64("lastReadSurahPage", 293.0)
            .putF64("lastOpeningPage", 293.0)
            .putString("lastOpeningText", "الْحَمْدُ لِلَّهِ الَّذِي أَنزَلَ عَلَىٰ عَبْدِهِ الْكِتَابَ")
            .writeToDir(mmkvDir, "mushaf-session")

        // 6. timing-set-rewayah (legacy 'shouba' -> canonical 'shubah')
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("rw-shubah-reciter", "shouba")
            .writeToDir(mmkvDir, "timing-set-rewayah")

        // 7 & 8. Disposable MMKV caches (MUST be skipped!)
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("cached_layout_p1", """{"disposable":true}""")
            .writeToDir(mmkvDir, "mushaf-layouts")
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("cached_fit_p1", """{"disposable":true}""")
            .writeToDir(mmkvDir, "mushaf-line-fits")

        // ── D. On-disk media & fonts (<filesDir>/001_*.mp3, qcf-fonts/p*-v4.ttf, user-recitations/) ──
        val mergedMp3 = File(filesDir, "001_${MERGED_FROM_ID}_hafs.mp3")
        mergedMp3.writeBytes(ByteArray(4096) { 0xAA.toByte() })
        immutableFiles += mergedMp3

        val otherMp3 = File(filesDir, "018_rec-alafasy_rw-alafasy.mp3")
        otherMp3.writeBytes(ByteArray(8192) { 0xBB.toByte() })
        immutableFiles += otherMp3

        val qcfDir = File(filesDir, AndroidLegacyMigrationDiscovery.QCF_FONTS_SUBDIR).apply { mkdirs() }
        val p1V4 = File(qcfDir, "p1-v4.ttf").apply { writeBytes("qcf-v4-font-1".toByteArray()) }
        val p2V4 = File(qcfDir, "p2-v4.ttf").apply { writeBytes("qcf-v4-font-2".toByteArray()) }
        val legacyQcf = File(qcfDir, "QCF2001.ttf").apply { writeBytes("legacy-v2".toByteArray()) }
        immutableFiles += listOf(p1V4, p2V4, legacyQcf)

        val uploadsDir = File(filesDir, AndroidLegacyMigrationDiscovery.USER_RECITATIONS_SUBDIR).apply { mkdirs() }
        val uploadAudio = File(uploadsDir, "taraweeh_01.m4a").apply { writeBytes("audio-upload-bytes".toByteArray()) }
        immutableFiles += uploadAudio

        // ── E. Live SharedPreferences: bayaan_widgets & I18nUtil ──
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString("pendingTasbeeh", PENDING_TASBEEH_JSON)
            .putString("adhkarSession", ADHKAR_SESSION_JSON)
            .putString("pendingEvents", PENDING_EVENTS_JSON)
            .putString("config.42", CONFIG_42_JSON)
            .putString("config.101", CONFIG_101_JSON)
            .commit()

        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean("RCTI18nUtil_allowRTL", false)
            .putBoolean("RCTI18nUtil_forceRTL", false)
            .putBoolean("RCTI18nUtil_makeRTLFlipLeftAndRightStyles", true)
            .commit()

        return SeededAndroidSandbox(
            rkStorageFile = rkFile,
            mergedMp3File = mergedMp3,
            allImmutableLegacyFiles = immutableFiles,
        )
    }

    private fun buildAll31RkStorageEntries(): Map<String, String> {
        val kv = LinkedHashMap<String, String>()

        // 17 Persisted Zustand Stores (exact keys from origin/develop)
        kv["settings-storage"] = """{"state":{"askEveryTime":false,"defaultReciterSelection":"useDefault","browseViewMode":"list","browseSortOption":"revelation","reciterProfileViewMode":"card","reciterProfileSortOption":"desc","reciterPreferences":{"$MERGED_FROM_ID":"warsh-rewayat-id"},"recitersViewOpenCount":7},"version":0}"""
        kv["downloads-store"] = """{"state":{"downloads":[{"reciterId":"$MERGED_FROM_ID","surahId":1,"rewayatId":"hafs","filePath":"file:///data/user/0/com.bayaan.app/files/001_${MERGED_FROM_ID}_hafs.mp3","fileSize":0,"downloadDate":1730008000000,"status":"completed"},{"reciterId":"rec-alafasy","surahId":18,"rewayatId":"rw-alafasy","filePath":"018_rec-alafasy_rw-alafasy.mp3","fileSize":0,"downloadDate":1730008100000,"status":"completed"}],"playlists":[]},"version":0}"""
        kv["player-favorite-reciters-storage"] = """{"state":{"favoriteReciterIds":["$MERGED_FROM_ID","rec-alafasy"],"favoriteReciters":{"$MERGED_FROM_ID":{"id":"$MERGED_FROM_ID","favoritedAt":1730009000000},"rec-alafasy":{"id":"rec-alafasy","favoritedAt":1730009100000}}},"version":0}"""
        kv["loved-tracks-store"] = """{"state":{"tracks":[{"reciterId":"$MERGED_FROM_ID","surahId":67,"rewayatId":"hafs","timestamp":1730009500000}]},"version":0}"""
        kv["player-recently-played-storage"] = """{"state":{"recentTracks":[{"reciter":{"id":"$MERGED_FROM_ID","name":"Yaser Salamah"},"surah":{"id":18},"rewayatId":"hafs","progress":0.5,"duration":200.0,"timestamp":1730010000000}]},"version":0}"""
        kv["player-store"] = """{"state":{"settings":{"sleepTimerInterval":30},"playback":{"state":"playing","buffering":true,"rate":1.25}},"version":0}"""
        kv["adhkar-settings"] = """{"state":{"showTranslation":true,"showTransliteration":false,"arabicFontSize":30,"translationFontSize":22,"transliterationFontSize":18},"version":0}"""
        kv["ambient-store"] = """{"state":{"isEnabled":true,"currentSound":"rain","volume":0.65},"version":0}"""
        kv["analytics-consent-store"] = """{"state":{"analyticsEnabled":true},"version":0}"""
        kv["dev-settings-store"] = """{"state":{"debugOverlay":false},"version":0}"""
        kv["mushaf-player-store"] = """{"state":{"verseRepeatCount":3,"rangeRepeatCount":2,"reciterId":"$MERGED_FROM_ID"},"version":0}"""
        kv["mushaf-settings"] = JsonObject(
            mapOf(
                "state" to JsonObject(
                    mapOf(
                        "rewayah" to JsonPrimitive("warsh"),
                        "showTajweed" to JsonPrimitive(true),
                        "showThemes" to JsonPrimitive(true),
                        "showWBW" to JsonPrimitive(true),
                        "mushafRenderer" to JsonPrimitive("dk_v2"),
                        "arabicFontSize" to JsonPrimitive(34),
                        "translationFontSize" to JsonPrimitive(22),
                        "transliterationFontSize" to JsonPrimitive(18),
                        "viewMode" to JsonPrimitive("reading"),
                        "scrollDirection" to JsonPrimitive("vertical"),
                        "pageLayout" to JsonPrimitive("fullscreen"),
                        "arabicTextWeight" to JsonPrimitive("medium"),
                        "lightThemeId" to JsonPrimitive("sand"),
                        "darkThemeId" to JsonPrimitive("dark-amber"),
                        "selectedTranslationId" to JsonPrimitive("en.pickthall"),
                        "showAllahNameHighlight" to JsonPrimitive(true),
                        "allahNameHighlightColor" to JsonPrimitive("emerald"),
                        "recitationHideText" to JsonPrimitive(true),
                        "readingAidsByLanguage" to JsonObject(
                            mapOf(
                                "en" to JsonObject(
                                    mapOf(
                                        "showTranslation" to JsonPrimitive(true),
                                        "showTransliteration" to JsonPrimitive(true),
                                        "wbwShowTranslation" to JsonPrimitive(true),
                                        "wbwShowTransliteration" to JsonPrimitive(false),
                                    ),
                                ),
                                "ar" to JsonObject(
                                    mapOf(
                                        "showTranslation" to JsonPrimitive(false),
                                        "showTransliteration" to JsonPrimitive(false),
                                        "wbwShowTranslation" to JsonPrimitive(false),
                                        "wbwShowTransliteration" to JsonPrimitive(false),
                                    ),
                                ),
                            ),
                        ),
                    ),
                ),
                "version" to JsonPrimitive(22),
            ),
        ).toString()
        kv["play-count-storage"] = """{"state":{"counts":{"1":12}},"version":0}"""
        kv["reciter-storage"] = """{"state":{"defaultReciter":{"id":"$MERGED_FROM_ID"}},"version":0}"""
        kv["tafseer-store"] = JsonObject(
            mapOf(
                "state" to JsonObject(mapOf("selectedTafseerId" to JsonNull)),
                "version" to JsonPrimitive(2),
            ),
        ).toString()
        kv["theme-storage"] = """{"state":{"themeMode":"dark","primaryColor":"Teal"},"version":0}"""
        kv["follow-along-store"] = """{"state":{"preferredMode":"mushaf"},"version":0}"""

        // 14 Raw / Legacy AsyncStorage Keys (+ legacy app-language)
        kv["mushaf-search-history"] = JsonArray(listOf(JsonPrimitive("الكرسي"), JsonPrimitive("الرحمن"))).toString()
        kv["recentSearches"] = """[{"type":"reciter","item":{"id":"$MERGED_FROM_ID","name":"Yaser Salamah"},"timestamp":1730011000000},{"type":"verse","verseKey":"2:255","positions":[1,2],"timestamp":1730011100000}]"""
        kv["adhkar-session-v1"] = """{"listId":"morning-adhkar","listTitle":"Morning Adhkar","mode":"all","loop":false,"dhikrId":"1","positionSec":3.5,"lastActiveAt":1730011500000}"""
        kv["bayaan:lastSeenCatalogVersion"] = "42"
        kv["bayaan_reciter_merges_applied"] = "$MERGED_FROM_ID->$MERGED_TO_ID"
        kv["uploads_last_orphan_check"] = "1730012000000"
        kv["@Bayaan:hasRated"] = "true"
        kv["@bayaan_last_seen_version"] = "2.3.0"
        kv["favoriteReciters"] = """["legacy-ignored-reciter"]"""
        kv["favoriteRecitersTimestamps"] = """{"legacy-ignored-reciter":1700000000000}"""
        kv["@bayaan/last_track"] = """{"reciterId":"$MERGED_FROM_ID","surahId":1}"""
        kv["@bayaan/last_position"] = "42"
        kv["bayaan_reciters"] = """[{"id":"cached-only"}]"""
        kv["bayaan_reciter_servers"] = """{"cached":"https://example.invalid"}"""
        kv["app-language"] = "en"

        return kv
    }

    private fun stageGoldenFixtureSqliteDbs(
        variant: String,
        targetSqliteDir: File,
    ): List<File> {
        val dbNames = listOf(
            "verse-annotations.db",
            "playlists.db",
            "uploads.db",
            "tafaseer.db",
            "translations.db",
            "adhkar.db",
        )
        val goldenSourceDir = locateDevelopRefGoldenDir(variant)
        if (goldenSourceDir != null && dbNames.all { File(goldenSourceDir, it).isFile }) {
            return dbNames.map { name ->
                val dest = File(targetSqliteDir, name)
                File(goldenSourceDir, name).copyTo(dest, overwrite = true)
                dest
            }
        }
        return materializeVerbatimGoldenSqliteDbs(variant = variant, targetSqliteDir = targetSqliteDir)
    }

    private fun locateDevelopRefGoldenDir(variant: String): File? {
        val candidates = buildList {
            System.getenv("BAYAAN_DEVELOP_REF_DIR")?.takeIf { it.isNotBlank() }?.let {
                add(File(it, "test-fixtures/golden/$variant"))
            }
            var ancestor: File? = File(System.getProperty("user.dir") ?: ".").absoluteFile
            repeat(6) {
                val dir = ancestor ?: return@repeat
                add(File(dir, "develop-ref/test-fixtures/golden/$variant"))
                add(File(dir, "Bayaan/develop-ref/test-fixtures/golden/$variant"))
                ancestor = dir.parentFile
            }
        }
        return candidates.firstOrNull { it.isDirectory }
    }

    /**
     * Deterministically materializes the exact 1:1 DDL schemas and rows from
     * `develop-ref/test-fixtures/golden/{v2.1.2,v2.2.1-first-launch,v2.2.1,v2.3.0}` when running
     * in isolated cloud/CI containers (such as Modal) that pack only `bayaan-native`.
     */
    private fun materializeVerbatimGoldenSqliteDbs(
        variant: String,
        targetSqliteDir: File,
    ): List<File> {
        val hasRewayahColumn = variant != "v2.1.2"
        val hasNotesNewTable = variant != "v2.2.1-first-launch"
        val usesPreCanonicalSlugs = variant == "v2.2.1-first-launch"
        val tsBase = 1791410422591L
        val longNote = "x".repeat(5000)

        // 1. verse-annotations.db
        val verseAnnotationsDb = File(targetSqliteDir, "verse-annotations.db")
        val bookmarkKeys = listOf(
            Triple("1:1", 1, 1),
            Triple("2:2", 2, 2),
            Triple("18:3", 18, 3),
            Triple("114:4", 114, 4),
            Triple("1:5", 1, 5),
            Triple("2:6", 2, 6),
            Triple("18:7", 18, 7),
            Triple("114:8", 114, 8),
            Triple("1:9", 1, 9),
            Triple("2:10", 2, 10),
            Triple("18:11", 18, 11),
            Triple("114:12", 114, 12),
            Triple("1:13", 1, 13),
            Triple("2:14", 2, 14),
            Triple("18:15", 18, 15),
        )
        val bookmarkRewayat: List<String?> = if (usesPreCanonicalSlugs) {
            listOf(
                "hafs", "warsh", "shubah", "al-bazzi", "qunbul", "qalun", "al-duri-abi-amr",
                "al-susi", "shouba", "bazzi", "qumbul", "qaloon", "doori", "soosi", null,
            )
        } else {
            listOf(
                "hafs", "warsh", "shubah", "al-bazzi", "qunbul", "qalun", "al-duri-abi-amr",
                "al-susi", "shubah", "al-bazzi", "qunbul", "qalun", "al-duri-abi-amr", "al-susi", "hafs",
            )
        }
        val highlightColors = listOf("yellow", "green", "blue", "orange", "purple")
        val highlightRewayat: List<String?> = if (usesPreCanonicalSlugs) {
            listOf("hafs", null, "hafs", null, "hafs")
        } else {
            listOf("hafs", "hafs", "hafs", "hafs", "hafs")
        }
        val noteRows = listOf(
            arrayOf<Any?>("g-note-1", "1:1", 1, 1, "Edited note body", null, if (usesPreCanonicalSlugs) "hafs" else "hafs"),
            arrayOf<Any?>("g-note-2", "2:255", 2, 255, "Ayat al-Kursi reflection", null, "warsh"),
            arrayOf<Any?>("g-note-3", "2:1", 2, 1, "Multi verse note", "2:1,2:2,2:3", if (usesPreCanonicalSlugs) "shouba" else "shubah"),
            arrayOf<Any?>("g-note-4", "18:10", 18, 10, longNote, null, if (usesPreCanonicalSlugs) null else "hafs"),
            arrayOf<Any?>("g-note-5", "114:1", 114, 1, "قُلْ أَعُوذُ بِرَبِّ ٱلنَّاسِ 🕋✨", null, if (usesPreCanonicalSlugs) "doori" else "al-duri-abi-amr"),
            arrayOf<Any?>("g-note-6", "1:2", 1, 2, "Original text", null, if (usesPreCanonicalSlugs) "qaloon" else "qalun"),
        )

        val vaDdl = buildString {
            if (hasRewayahColumn) {
                appendLine("CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);")
                appendLine("CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);")
                appendLine("CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, verse_keys TEXT, rewayah_id TEXT);")
            } else {
                appendLine("CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);")
                appendLine("CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);")
                appendLine("CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, verse_keys TEXT);")
            }
            if (hasNotesNewTable) {
                appendLine("CREATE TABLE notes_new (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);")
            }
        }
        executeSqlite(verseAnnotationsDb, vaDdl)
        val vaDb = SQLiteDatabase.openDatabase(
            verseAnnotationsDb.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            vaDb.beginTransaction()
            try {
                bookmarkKeys.forEachIndexed { idx, (vk, s, a) ->
                    if (hasRewayahColumn) {
                        vaDb.execSQL(
                            "INSERT INTO bookmarks VALUES (?, ?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-bm-$idx", vk, s, a, tsBase + idx, bookmarkRewayat[idx]),
                        )
                    } else {
                        vaDb.execSQL(
                            "INSERT INTO bookmarks VALUES (?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-bm-$idx", vk, s, a, tsBase + idx),
                        )
                    }
                }
                highlightColors.forEachIndexed { idx, color ->
                    val ayah = idx + 1
                    if (hasRewayahColumn) {
                        vaDb.execSQL(
                            "INSERT INTO highlights VALUES (?, ?, ?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-hl-$idx", "1:$ayah", 1, ayah, color, tsBase + 100 + idx, highlightRewayat[idx]),
                        )
                    } else {
                        vaDb.execSQL(
                            "INSERT INTO highlights VALUES (?, ?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-hl-$idx", "1:$ayah", 1, ayah, color, tsBase + 100 + idx),
                        )
                    }
                }
                noteRows.forEachIndexed { idx, row ->
                    if (hasRewayahColumn) {
                        vaDb.execSQL(
                            "INSERT INTO notes VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                            arrayOf(row[0], row[1], row[2], row[3], row[4], tsBase + 200 + idx, tsBase + 200 + idx, row[5], row[6]),
                        )
                    } else {
                        vaDb.execSQL(
                            "INSERT INTO notes VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                            arrayOf(row[0], row[1], row[2], row[3], row[4], tsBase + 200 + idx, tsBase + 200 + idx, row[5]),
                        )
                    }
                }
                vaDb.setTransactionSuccessful()
            } finally {
                vaDb.endTransaction()
            }
        } finally {
            vaDb.close()
        }

        // 2. playlists.db
        val playlistsDb = File(targetSqliteDir, "playlists.db")
        executeSqlite(
            playlistsDb,
            """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL, user_recitation_id TEXT);
            INSERT INTO user_playlists VALUES ('playlist-1', 'Golden playlist 1', 'First golden playlist', '#FF0000', $tsBase, $tsBase);
            INSERT INTO user_playlists VALUES ('playlist-2', 'Golden playlist 2', NULL, '#0000FF', $tsBase, $tsBase);
            INSERT INTO playlist_items VALUES ('item-1-0', 'playlist-1', '1', 'reciter-1', 'hafs', 0, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-1-1', 'playlist-1', '2', 'reciter-1', NULL, 1, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-1-2', 'playlist-1', '3', 'reciter-1', NULL, 2, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-2-0', 'playlist-2', '1', 'reciter-2', 'hafs', 0, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-2-1', 'playlist-2', '2', 'reciter-2', NULL, 1, $tsBase, 'user-recitation-1');
            INSERT INTO playlist_items VALUES ('item-2-2', 'playlist-2', '3', 'reciter-2', NULL, 2, $tsBase, NULL);
            """.trimIndent(),
        )

        // 3. uploads.db
        val uploadsDb = File(targetSqliteDir, "uploads.db")
        executeSqlite(
            uploadsDb,
            """
            CREATE TABLE custom_reciters (id TEXT PRIMARY KEY, name TEXT NOT NULL, image_uri TEXT, created_at INTEGER NOT NULL);
            CREATE TABLE uploaded_recitations (id TEXT PRIMARY KEY, file_path TEXT NOT NULL, original_filename TEXT NOT NULL, duration INTEGER, date_added INTEGER NOT NULL, type TEXT, surah_number INTEGER, start_verse INTEGER, end_verse INTEGER, title TEXT, category TEXT, reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER DEFAULT 0, rewayah TEXT, style TEXT, recording_type TEXT);
            INSERT INTO custom_reciters VALUES ('custom-reciter-1', 'Synthetic Reciter', NULL, $tsBase);
            INSERT INTO uploaded_recitations VALUES ('user-recitation-1', 'user-recitation-1.mp3', 'fatiha.m4a', 123, $tsBase, 'surah', 1, NULL, NULL, NULL, NULL, 'reciter-1', NULL, 0, 'hafs', 'murattal', 'studio');
            INSERT INTO uploaded_recitations VALUES ('user-recitation-2', 'user-recitation-2.mp3', 'dua.mp3', 45, ${tsBase + 1}, 'other', NULL, NULL, NULL, 'Synthetic dua', 'dua', NULL, 'custom-reciter-1', 1, NULL, NULL, 'salah');
            INSERT INTO uploaded_recitations VALUES ('user-recitation-3', 'user-recitation-3.mp3', 'untagged.wav', NULL, ${tsBase + 2}, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL, NULL);
            """.trimIndent(),
        )

        // 4. tafaseer.db
        val tafaseerDb = File(targetSqliteDir, "tafaseer.db")
        executeSqlite(
            tafaseerDb,
            """
            CREATE TABLE schema_version (id INTEGER PRIMARY KEY CHECK (id = 1), version INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE tafseer_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT NOT NULL DEFAULT 'rtl', downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE tafaseer (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL, group_verse_key TEXT, from_ayah INTEGER, to_ayah INTEGER, PRIMARY KEY (identifier, verse_key));
            INSERT INTO schema_version VALUES (1, 1);
            INSERT INTO tafseer_metadata VALUES ('169', 'Synthetic Tafsir', 'Synthetic Tafsir', 'ar', 'rtl', $tsBase, 7);
            INSERT INTO tafseer_metadata VALUES ('16', 'Synthetic Tafsir B', 'Synthetic Tafsir B', 'ar', 'rtl', ${tsBase + 1}, 5);
            INSERT INTO tafaseer VALUES ('169', '1:1', 1, 1, 'synthetic 1:1', '1:1', 1, 1);
            INSERT INTO tafaseer VALUES ('169', '1:2', 1, 2, 'synthetic 1:2', '1:2', 2, 2);
            INSERT INTO tafaseer VALUES ('169', '1:3', 1, 3, 'synthetic 1:3', '1:3', 3, 3);
            INSERT INTO tafaseer VALUES ('169', '2:1', 2, 1, 'synthetic group 2:1-3', '2:1', 1, 3);
            INSERT INTO tafaseer VALUES ('169', '2:2', 2, 2, 'synthetic group 2:1-3', '2:1', 1, 3);
            INSERT INTO tafaseer VALUES ('169', '2:3', 2, 3, 'synthetic group 2:1-3', '2:1', 1, 3);
            INSERT INTO tafaseer VALUES ('169', '2:4', 2, 4, 'synthetic 2:4', '2:4', 4, 4);
            INSERT INTO tafaseer VALUES ('16', '1:1', 1, 1, 'synthetic B 1:1', '1:1', 1, 1);
            INSERT INTO tafaseer VALUES ('16', '1:2', 1, 2, 'synthetic B 1:2', '1:2', 2, 2);
            INSERT INTO tafaseer VALUES ('16', '1:3', 1, 3, 'synthetic B 1:3', '1:3', 3, 3);
            INSERT INTO tafaseer VALUES ('16', '1:4', 1, 4, 'synthetic B 1:4', '1:4', 4, 4);
            INSERT INTO tafaseer VALUES ('16', '1:5', 1, 5, 'synthetic B 1:5', '1:5', 5, 5);
            """.trimIndent(),
        )

        // 5. translations.db
        val translationsDb = File(targetSqliteDir, "translations.db")
        val trSql = buildString {
            appendLine("CREATE TABLE translation_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT NOT NULL DEFAULT 'ltr', downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL DEFAULT 0);")
            appendLine("CREATE TABLE translations (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL, PRIMARY KEY (identifier, verse_key));")
            appendLine("INSERT INTO translation_metadata VALUES ('en.itani', 'Synthetic Translation', 'Synthetic Translation', 'en', 'ltr', $tsBase, 10);")
            for (ayah in 1..10) {
                appendLine("INSERT INTO translations VALUES ('en.itani', '1:$ayah', 1, $ayah, 'synthetic translation 1:$ayah');")
            }
        }
        executeSqlite(translationsDb, trSql)

        // 6. adhkar.db
        val adhkarDb = File(targetSqliteDir, "adhkar.db")
        executeSqlite(
            adhkarDb,
            """
            CREATE TABLE adhkar_meta (key TEXT PRIMARY KEY, value TEXT);
            CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER DEFAULT 0, last_updated INTEGER);
            CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER DEFAULT (strftime('%s', 'now')));
            INSERT INTO adhkar_meta VALUES ('data_version', '5');
            INSERT INTO dhikr_counts VALUES ('1', 33, $tsBase);
            INSERT INTO dhikr_counts VALUES ('3', 7, $tsBase);
            INSERT INTO dhikr_favorites VALUES ('1', $tsBase);
            INSERT INTO dhikr_favorites VALUES ('2', $tsBase);
            """.trimIndent(),
        )

        return listOf(verseAnnotationsDb, playlistsDb, uploadsDb, tafaseerDb, translationsDb, adhkarDb)
    }

    private fun executeSqlite(dbFile: File, sqlBatch: String) {
        dbFile.parentFile?.mkdirs()
        if (dbFile.exists()) dbFile.delete()
        val db = SQLiteDatabase.openDatabase(
            dbFile.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            db.beginTransaction()
            try {
                for (stmt in sqlBatch.split(';')) {
                    val trimmed = stmt.trim()
                    if (trimmed.isNotEmpty()) {
                        db.execSQL(trimmed)
                    }
                }
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        } finally {
            db.close()
        }
    }

    private fun writeAndroidRkStorage(dbFile: File, entries: Map<String, String>) {
        dbFile.parentFile?.mkdirs()
        if (dbFile.exists()) dbFile.delete()
        val db = SQLiteDatabase.openDatabase(
            dbFile.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            db.execSQL(
                "CREATE TABLE IF NOT EXISTS catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT NOT NULL)",
            )
            db.beginTransaction()
            try {
                val stmt = db.compileStatement(
                    "INSERT OR REPLACE INTO catalystLocalStorage (key, value) VALUES (?, ?)",
                )
                for ((k, v) in entries) {
                    stmt.clearBindings()
                    stmt.bindString(1, k)
                    stmt.bindString(2, v)
                    stmt.executeInsert()
                }
                stmt.close()
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        } finally {
            db.close()
        }
    }

    private inline fun <T> withEngine(engine: BayaanEngine, block: (BayaanEngine) -> T): T =
        try {
            block(engine)
        } finally {
            engine.close()
        }

    private fun sparseLanguagePatch(language: FfiLanguageCode): FfiAppSettingsPatch =
        FfiAppSettingsPatch(
            language = language,
            readingThemeId = null,
            darkReadingThemeId = null,
            mushafScript = null,
            rewayah = null,
            tajweedEnabled = null,
            rewayahHighlightsEnabled = null,
            setAllahNameHighlight = false,
            allahNameHighlightColor = null,
            keepScreenAwake = null,
            arabicFontScale = null,
            translationFontScale = null,
            activeTranslationIds = null,
            setActiveTafseer = false,
            activeTafseerId = null,
            setDefaultReciter = false,
            defaultReciterId = null,
            defaultRewayatId = null,
            playbackSpeed = null,
            recitationHideText = null,
            hapticsEnabled = null,
            analyticsConsent = null,
        )

    private fun computeSha256Map(files: List<File>): Map<String, String> =
        files.sortedBy { it.absolutePath }.associate { file ->
            file.absolutePath to sha256Hex(file)
        }

    private fun sha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(file.readBytes())
        return digest.joinToString("") { "%02x".format(it) }
    }

    /**
     * Byte-exact Kotlin synthesizer for MMKVCore 2.4.0 Meta v4 binary stores (`<id>` + `<id>.crc`),
     * matching `crates/bayaan-db/src/mmkv_v4.rs` (`data[0..4] == 0x00000000`, authoritative
     * `m_actualSize` u32 LE at `.crc[28..32]`, IEEE CRC32 at `.crc[0..4]`, `m_version = 4` at
     * `.crc[4..8]`, `m_lastConfirmedMetaInfo` at `.crc[32..40]`, leading varint32 at offset 4,
     * double-length strings, 8-byte f64 LE, 1-byte bool, tombstones, and optional page padding).
     */
    private class MmkvV4TestFixtureWriter(
        private val pageSizePad: Int? = null,
    ) {
        private val recordsBuf = ByteArrayOutputStream()
        private val rawTail = ByteArrayOutputStream()
        private var lastConfirmedActualSize: Int = 0
        private var lastConfirmedCrcDigest: Int = 0

        fun putString(key: String, value: String): MmkvV4TestFixtureWriter {
            val utf8 = value.toByteArray(Charsets.UTF_8)
            val inner = ByteArrayOutputStream()
            writeVarint32(utf8.size, inner)
            inner.write(utf8)
            appendRawRecord(key, inner.toByteArray())
            return this
        }

        fun putF64(key: String, value: Double): MmkvV4TestFixtureWriter {
            val bytes = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putDouble(value).array()
            appendRawRecord(key, bytes)
            return this
        }

        fun putBool(key: String, value: Boolean): MmkvV4TestFixtureWriter {
            appendRawRecord(key, byteArrayOf(if (value) 1 else 0))
            return this
        }

        fun putTombstone(key: String): MmkvV4TestFixtureWriter {
            appendRawRecord(key, ByteArray(0))
            return this
        }

        fun markLastConfirmedCheckpoint(): MmkvV4TestFixtureWriter {
            val payload = assemblePayload()
            lastConfirmedActualSize = payload.size
            lastConfirmedCrcDigest = crc32Ieee(payload)
            return this
        }

        fun appendRawTail(bytes: ByteArray): MmkvV4TestFixtureWriter {
            rawTail.write(bytes)
            return this
        }

        fun writeToDir(dir: File, storeId: String): List<File> {
            dir.mkdirs()
            val payload = assemblePayload()
            val crcDigest = crc32Ieee(payload)

            // Meta v4: data[0..4] == 0x00000000, payload starts at byte 4
            var data = ByteArray(4 + payload.size)
            System.arraycopy(payload, 0, data, 4, payload.size)

            // 112-byte MMKVMetaInfo header
            var crc = ByteArray(112)
            val crcBuf = ByteBuffer.wrap(crc).order(ByteOrder.LITTLE_ENDIAN)
            crcBuf.putInt(0, crcDigest) // m_crcDigest
            crcBuf.putInt(4, 4) // m_version = 4 (MMKVCore 2.4.0 Meta v4)
            crcBuf.putInt(8, 1) // m_sequence = 1
            // [12..28] m_vector = [0; 16] (unencrypted)
            crcBuf.putInt(28, payload.size) // m_actualSize (authoritative!)
            crcBuf.putInt(32, lastConfirmedActualSize) // m_lastConfirmedMetaInfo.lastActualSize
            crcBuf.putInt(36, lastConfirmedCrcDigest) // m_lastConfirmedMetaInfo.lastCRCDigest
            crcBuf.putLong(104, 0L) // m_flags = 0

            pageSizePad?.takeIf { it > 0 }?.let { pad ->
                data = padToMultiple(data, pad)
                crc = padToMultiple(crc, pad)
            }

            val dataFile = File(dir, storeId).apply { writeBytes(data) }
            val crcFile = File(dir, "$storeId.crc").apply { writeBytes(crc) }
            return listOf(dataFile, crcFile)
        }

        private fun appendRawRecord(key: String, rawVal: ByteArray) {
            val keyBytes = key.toByteArray(Charsets.UTF_8)
            writeVarint32(keyBytes.size, recordsBuf)
            recordsBuf.write(keyBytes)
            writeVarint32(rawVal.size, recordsBuf)
            recordsBuf.write(rawVal)
        }

        private fun assemblePayload(): ByteArray {
            if (recordsBuf.size() == 0 && rawTail.size() == 0) return ByteArray(0)
            val out = ByteArrayOutputStream()
            writeVarint32(0, out) // leading protobuf varint32 at file offset 4
            out.write(recordsBuf.toByteArray())
            out.write(rawTail.toByteArray())
            return out.toByteArray()
        }

        private fun writeVarint32(value: Int, out: ByteArrayOutputStream) {
            var v = value
            while ((v and 0x7F.inv()) != 0) {
                out.write((v and 0x7F) or 0x80)
                v = v ushr 7
            }
            out.write(v and 0x7F)
        }

        private fun crc32Ieee(bytes: ByteArray): Int =
            CRC32().apply { update(bytes) }.value.toInt()

        private fun padToMultiple(bytes: ByteArray, multiple: Int): ByteArray {
            val rem = bytes.size % multiple
            if (rem == 0 && bytes.isNotEmpty()) return bytes
            val target = if (bytes.isEmpty()) multiple else bytes.size + (multiple - rem)
            return bytes.copyOf(target)
        }
    }

    private companion object {
        const val MERGED_FROM_ID = "37761060-bd83-4b46-8fec-e71627eb0531"
        const val MERGED_TO_ID = "b5312425-cc6b-4e53-b862-5b389c5dea94"
        const val PENDING_TASBEEH_JSON = """[{"dhikrId":"91","count":33,"day":"2026-11-18","reset":false}]"""
        const val ADHKAR_SESSION_JSON = """{"period":"evening","index":1}"""
        const val PENDING_EVENTS_JSON = """[{"name":"glance_tap","ts":1730030000000}]"""
        const val CONFIG_42_JSON = """{"dhikrId":"91","label":"SubhanAllah"}"""
        const val CONFIG_101_JSON = """{"reciterId":"rec-alafasy"}"""
    }
}
