// @ai-generated
package com.bayaan.nativeapp.ui.settings

import android.app.Application
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiCategoryVerification
import com.bayaan.core.ffi.FfiMediaContinuityReport
import com.bayaan.core.ffi.FfiMigrationJournalEntry
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.models.BayaanException
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import com.bayaan.nativeapp.migration.AndroidMigrationEngineBridge
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.bayaan.nativeapp.migration.UniFfiAndroidMigrationBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The page that imports the data of the previous app. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SettingsMigrationRobolectricTest : SettingsRobolectricTestBase() {

    @Test
    fun migrationPageRendersLocalizedArabicCopyWithoutHardcodedEnglish() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_ar_rtl"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val fakeRunner = object : LegacyMigrationRunner {
                override suspend fun hasLegacyData(paths: FfiAndroidMigrationPaths): Boolean = true
                override suspend fun isCompleted(): Boolean = true
                override suspend fun journal(): List<FfiMigrationJournalEntry> = listOf(
                    FfiMigrationJournalEntry(
                        stage = "verse_annotations",
                        status = "completed",
                        schemaVersion = 1u,
                        checksum = "abcdef0123456789",
                        rowsImported = 5u,
                        updatedAtMs = 1_700_000_000_000L,
                    ),
                )
                override suspend fun verifyAndroidMigration(
                    paths: FfiAndroidMigrationPaths,
                ): Result<FfiMigrationVerificationReport> = Result.success(
                    FfiMigrationVerificationReport(
                        passed = false,
                        migrationCompleted = true,
                        journalStagesCompleted = 10u,
                        journalStagesTotal = 10u,
                        categories = listOf(
                            FfiCategoryVerification(
                                category = "bookmarks",
                                sourceCount = 5u,
                                migratedCount = 5u,
                                passed = true,
                                note = "ok-note-english",
                            ),
                            FfiCategoryVerification(
                                category = "favorite_surahs",
                                sourceCount = 4u,
                                migratedCount = 4u,
                                passed = true,
                                note = null,
                            ),
                            FfiCategoryVerification(
                                category = "user_uploads",
                                sourceCount = 2u,
                                migratedCount = 2u,
                                passed = true,
                                note = null,
                            ),
                            FfiCategoryVerification(
                                category = "translation_editions",
                                sourceCount = 3u,
                                migratedCount = 2u,
                                passed = false,
                                note = "raw-english-mismatch",
                            ),
                            FfiCategoryVerification(
                                category = "downloaded_surahs",
                                sourceCount = 6u,
                                migratedCount = 6u,
                                passed = true,
                                note = null,
                            ),
                        ),
                        mediaContinuity = FfiMediaContinuityReport(
                            downloadedMp3FilesFound = 1u,
                            downloadedMp3TotalBytes = 1024UL,
                            stalePartFilesDetected = 0u,
                            qcfV4FontsPreserved = 2u,
                            legacyQcfV2FontsDetected = 0u,
                            userRecitationFilesFound = 1u,
                            tilawaOnnxModelsFound = 0u,
                            missingTrackedUploadFiles = emptyList(),
                        ),
                        verificationChecksum = "0123456789abcdef",
                        mismatches = emptyList(),
                    ),
                )
            }

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        MigrationPage(
                            runner = fakeRunner,
                            onBack = {},
                            settingsBridge = bridge,
                            engine = engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("نقل البيانات").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("Data Migration").fetchSemanticsNodes().isEmpty())

            // Trigger Verify and confirm canonical Rust bayaan-i18n Arabic glossary, RTL ← arrow, and stages/statuses.
            composeRule.onNodeWithTag("migration_verify_button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_verification_section").assertExists()
            composeRule.onNodeWithText("العلامات المرجعية").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("المحبّبة").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("الملفات المستوردة").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("الترجمات").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("التنزيلات").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("٥ ← ٥").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("العلامات والملاحظات والتظليلات").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("مكتمل").performScrollTo().assertIsDisplayed()
            assertTrue("Arabic RTL count transition must NEVER render LTR arrow '→'", composeRule.onAllNodesWithText("→", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("الإشارات المرجعية", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("السور المفضلة", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("التلاوات المرفوعة", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("التراجم", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("bookmarks").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("verse_annotations").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("completed").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("raw-english-mismatch").fetchSemanticsNodes().isEmpty())
            bridge.close()
        }
    }

    @Test
    fun migrationPageDisplaysLocalizedArabicFailureBannersAndClearsOnCompletion() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_ar_failures"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()

            val realBridge = UniFfiAndroidMigrationBridge(engine)
            var runAttempt = 0
            val stagedBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun migrateAndroidRnV2(
                    paths: FfiAndroidMigrationPaths,
                    cancel: FfiCancellationToken?,
                ): FfiRnV2FullMigrationReport {
                    runAttempt += 1
                    if (runAttempt == 1) {
                        throw BayaanException.Cancelled()
                    }
                    return realBridge.migrateAndroidRnV2(paths, cancel)
                }

                override fun listMigrationJournal(): List<FfiMigrationJournalEntry> {
                    if (runAttempt == 1) {
                        return listOf(
                            "verse_annotations",
                            "playlists",
                            "adhkar",
                            "uploads",
                            "recitation_log",
                        ).map { stage ->
                            FfiMigrationJournalEntry(
                                stage = stage,
                                status = AndroidUpgradeMigrator.JOURNAL_STATUS_COMPLETED,
                                schemaVersion = 1u,
                                checksum = "111122223333",
                                rowsImported = 1u,
                                updatedAtMs = 1_700_000_000_000L,
                            )
                        }
                    }
                    return realBridge.listMigrationJournal()
                }

                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport {
                    if (runAttempt == 2) {
                        return FfiMigrationVerificationReport(
                            passed = false,
                            migrationCompleted = true,
                            journalStagesCompleted = 10u,
                            journalStagesTotal = 10u,
                            categories = emptyList(),
                            mediaContinuity = FfiMediaContinuityReport(0u, 0uL, 0u, 0u, 0u, 0u, 0u, emptyList()),
                            verificationChecksum = "deadbeef",
                            mismatches = listOf("bm mismatch", "notes mismatch"),
                        )
                    }
                    return realBridge.verifyAndroidRnV2Migration(paths)
                }
            }
            val migrator = AndroidUpgradeMigrator(
                engine = stagedBridge,
                discovery = AndroidLegacyMigrationDiscovery(context),
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        MigrationPage(
                            runner = null,
                            onBack = {},
                            upgradeMigrator = migrator,
                            settingsBridge = bridge,
                            engine = engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
            composeRule.waitForIdle()

            // Attempt 1: Cancelled after 5/10 stages -> localized Arabic-Indic ٥ & ١٠, zero raw English.
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_error_banner").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("بعد ٥ من ١٠ مراحل", substring = true).performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("إعادة المحاولة", substring = true).performScrollTo().assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("Migration cancelled", substring = true).fetchSemanticsNodes().isEmpty())

            // Attempt 2: VerificationFailed with 2 mismatches -> localized Arabic-Indic (٢) + data-safety reassurance.
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_error_banner").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("تعذّر التحقق من اكتمال نقل البيانات (٢)", substring = true).performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("بياناتك السابقة محفوظة بأمان", substring = true).performScrollTo().assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithText("bm mismatch", substring = true).fetchSemanticsNodes().isEmpty())

            // Attempt 3: Completed -> stale error banner MUST clear cleanly.
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertTrue("Attempt 3 must reach Completed", migrator.state.value is AndroidUpgradeState.Completed)
            composeRule.onNodeWithTag("migration_error_banner").assertDoesNotExist()
            bridge.close()
        }
    }

    @Test
    fun manualImportSurvivesTheUpgradeOverlayReplacingTheMigrationPage() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_overlay"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val release = CountDownLatch(1)
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val slowBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun migrateAndroidRnV2(
                    paths: FfiAndroidMigrationPaths,
                    cancel: FfiCancellationToken?,
                ): FfiRnV2FullMigrationReport {
                    release.await(30, TimeUnit.SECONDS)
                    return realBridge.migrateAndroidRnV2(paths, cancel)
                }
            }
            val migrator = AndroidUpgradeMigrator(
                engine = slowBridge,
                discovery = AndroidLegacyMigrationDiscovery(context),
                ioDispatcher = Dispatchers.IO,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        // Same rule as MainActivity: the overlay replaces the page.
                        val state by migrator.state.collectAsState()
                        if (state is AndroidUpgradeState.Migrating || state is AndroidUpgradeState.Failed) {
                            Box(Modifier.testTag("upgrade_overlay"))
                        } else {
                            MigrationPage(
                                runner = null,
                                onBack = {},
                                upgradeMigrator = migrator,
                                settingsBridge = bridge,
                                engine = engine,
                                ioDispatcher = Dispatchers.IO,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            try {
                composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
                composeRule.waitUntil(10_000L) {
                    composeRule.onAllNodesWithTag("upgrade_overlay").fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithTag("settings_migration_page").assertDoesNotExist()
            } finally {
                release.countDown()
            }

            composeRule.waitUntil(30_000L) {
                composeRule.waitForIdle()
                migrator.state.value !is AndroidUpgradeState.Migrating
            }
            assertTrue(
                "Leaving the page must not cancel the import: ${migrator.state.value}",
                migrator.state.value is AndroidUpgradeState.Completed,
            )
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_migration_page").assertIsDisplayed()
            composeRule.onNodeWithTag("migration_error_banner").assertDoesNotExist()
            bridge.close()
        }
    }

    @Test
    fun aPageOpenedAgainDuringAnImportShowsItRunningAndHowItEnds() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_reopened"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val catalog = session.repository.getReadingThemeCatalog()
            val release = CompletableDeferred<Unit>()
            val runs = AtomicInteger()
            val runner = object : LegacyMigrationRunner {
                override suspend fun hasLegacyData(paths: FfiAndroidMigrationPaths): Boolean = true
                override suspend fun migrateFullAndroid(
                    paths: FfiAndroidMigrationPaths,
                    cancel: FfiCancellationToken?,
                ): Result<FfiRnV2FullMigrationReport> {
                    runs.incrementAndGet()
                    release.await()
                    return Result.failure(IllegalStateException("disk"))
                }
            }
            var isOpen by mutableStateOf(true)
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        if (isOpen) MigrationPage(runner = runner, onBack = {}, engine = engine, ioDispatcher = Dispatchers.IO)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitUntil(20_000L) { runs.get() == 1 }

            isOpen = false
            composeRule.waitForIdle()
            isOpen = true
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").assertIsNotEnabled()

            release.complete(Unit)
            composeRule.waitUntil(20_000L) {
                composeRule.onAllNodesWithTag("migration_error_banner").fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithTag("migration_run_button").assertIsEnabled()
            assertEquals(1, runs.get())
        }
    }

    @Test
    fun theDataMigrationRowIgnoresTheQueueOfAWidgetOnAFreshInstall() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_row"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val widgets = context.getSharedPreferences(
                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            val sqliteDir = File(context.filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR)
            val annotations = File(sqliteDir, "verse-annotations.db")
            widgets.edit()
                .putString("pendingTasbeeh", """[{"dhikrId":"91","count":11,"day":"2026-11-19","reset":false}]""")
                .commit()
            try {
                val runner = EngineLegacyMigrationRunner(engine)
                assertFalse(
                    "A widget's own queue is no evidence of RN data",
                    runBlocking { runner.hasLegacyData(LegacyInventory.buildAndroidMigrationPaths(context)) },
                )
                val asked = AtomicInteger()
                val countingRunner = object : LegacyMigrationRunner by runner {
                    override suspend fun isCompleted(): Boolean {
                        asked.incrementAndGet()
                        return runner.isCompleted()
                    }
                }
                fun migrator() = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge(engine),
                    discovery = AndroidLegacyMigrationDiscovery(context),
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                )
                val current = mutableStateOf(migrator())
                val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
                val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
                val catalog = session.repository.getReadingThemeCatalog()
                composeRule.setContent {
                    CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                        BayaanLocalizationProvider(controller = i18n) {
                            BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                                SettingsScreen(
                                    repository = session.repository,
                                    onLanguageChanged = {},
                                    settingsBridge = bridge,
                                    engine = engine,
                                    migrationRunner = countingRunner,
                                    localizationController = i18n,
                                    upgradeMigrator = current.value,
                                )
                            }
                        }
                    }
                }
                composeRule.waitUntil(10_000L) {
                    composeRule.waitForIdle()
                    asked.get() > 0
                }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("hub_row_migration").assertDoesNotExist()

                sqliteDir.mkdirs()
                SQLiteDatabase.openOrCreateDatabase(annotations, null).use { db ->
                    db.execSQL(
                        "CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, " +
                            "surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL)",
                    )
                    db.execSQL("INSERT INTO bookmarks VALUES ('b1', '2:255', 2, 255, 1730000000000)")
                }
                current.value = migrator()
                composeRule.waitUntil(10_000L) {
                    composeRule.waitForIdle()
                    composeRule.onAllNodesWithTag("hub_row_migration").fetchSemanticsNodes().isNotEmpty()
                }
            } finally {
                widgets.edit().clear().commit()
                annotations.delete()
            }
        }
    }

    @Test
    fun aVerifiedImportHidesRerunAndReportsLowerCountsAsRemovals() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("migration_verified"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            var itemsRemoved = false
            val stagedBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport {
                    val real = realBridge.verifyAndroidRnV2Migration(paths)
                    if (!itemsRemoved) return real
                    return real.copy(
                        passed = false,
                        categories = listOf(FfiCategoryVerification("bookmarks", 5u, 4u, false, null)),
                        mismatches = listOf("category 'bookmarks' count mismatch: source=5, migrated=4"),
                    )
                }
            }
            fun migrator() = AndroidUpgradeMigrator(
                engine = stagedBridge,
                discovery = AndroidLegacyMigrationDiscovery(context),
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )
            val current = mutableStateOf(migrator())
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        key(current.value) {
                            MigrationPage(
                                runner = null,
                                onBack = {},
                                upgradeMigrator = current.value,
                                settingsBridge = bridge,
                                engine = engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").performScrollTo().performClick()
            composeRule.waitUntil(30_000L) {
                composeRule.waitForIdle()
                current.value.state.value is AndroidUpgradeState.Completed
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").assertDoesNotExist()

            // A later visit in a new process knows only what UserDb says.
            itemsRemoved = true
            current.value = migrator()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("migration_run_button").assertDoesNotExist()
            composeRule.onNodeWithTag("migration_verify_button").performScrollTo().performClick()
            composeRule.waitForIdle()
            // Said once for the report and once on the category that lost rows.
            composeRule.onAllNodesWithText("Items removed since the import").assertCountEquals(2)
            composeRule.onNodeWithText("Some counts are now lower", substring = true)
                .performScrollTo()
                .assertIsDisplayed()
            composeRule.onNodeWithText("CHANGED SINCE IMPORT").assertExists()
            composeRule.onNodeWithText("VERIFICATION MISMATCHES").assertDoesNotExist()
            composeRule.onNodeWithTag("migration_error_banner").assertDoesNotExist()
            bridge.close()
        }
    }
}
