// @ai-generated
package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiAppLifecycleState
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiMediaContinuityReport
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.analytics.AnalyticsHttpTransport
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import java.io.File
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The probe at startup, widget taps meanwhile, and the texts of the migration. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class AndroidRnV2MigrationStartupTest : AndroidRnV2MigrationTestBase() {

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

    // ── 10. Exhaustive EN+AR Localization of All 25 Categories, 10 Stages, Statuses & Failures ─

    @Test
    fun all25VerificationCategories10StagesJournalStatusesAndFailuresLocalizeCleanlyInEnAndAr() {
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

            val allCategories = listOf(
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
                "translation_footnotes",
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
            for (slug in allCategories) {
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
                AndroidUpgradeFailure.VerificationError("message=database or disk is full"),
            )) {
                assertEquals(diskFull, localizedMigrationFailureMessage(failure, enStrings))
            }
            // @ai-end

            // Pass 2: Arabic RTL (switch single Rust engine to AR before translating)
            ctrl.setLanguageChoice(AppLanguageChoice.AR, syncSystemLocale = false)
            val arStrings = ctrl.strings.value
            for (slug in allCategories) {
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
}
