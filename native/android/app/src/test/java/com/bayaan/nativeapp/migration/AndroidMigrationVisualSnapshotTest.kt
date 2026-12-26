package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiMediaContinuityReport
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.settings.EngineLegacyMigrationRunner
import com.bayaan.nativeapp.ui.settings.MigrationPage
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite
 * rendering [AndroidUpgradeProgressOverlay] and [AndroidMigrationDiagnosticsCard] using genuine
 * bundled `Manrope` (English LTR) and `IBMPlexSansArabic` (Arabic RTL) fonts, live Rust
 * `bayaan-i18n` translations + localized digits, real 14 Rust themes, and live-JNI migration
 * reports from [AndroidUpgradeMigrator].
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AndroidMigrationVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotFilePath(name: String): String =
        "build/outputs/roborazzi/$name"

    private fun withHydratedSnapshotHarness(
        testName: String,
        language: LanguageCode,
        block: (session: StagedRustSession, i18n: BayaanLocalizationController, fontProvider: LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            block(session, i18n, fontProvider)
        }
    }

    @Composable
    private fun SnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        val activeLanguage by i18n.activeLanguage.collectAsState()
        BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
            BayaanTheme(
                readingTheme = themeSpec,
                language = activeLanguage,
                themeCatalog = catalog,
            ) {
                content()
            }
        }
    }

    /** Runs a real live-JNI migration over a synthetic legacy RN sandbox to obtain a genuine outcome. */
    private fun runLiveMigrationOutcome(session: StagedRustSession, tag: String): AndroidUpgradeOutcome {
        val sandboxRoot = tempFolder.newFolder("snap_sandbox_$tag")
        val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
        val sqliteDir = File(filesDir, "SQLite").apply { mkdirs() }
        val databasesDir = File(sandboxRoot, "databases").apply { mkdirs() }
        val sharedPrefsDir = File(sandboxRoot, "shared_prefs").apply { mkdirs() }

        execSqlite(
            File(sqliteDir, "verse-annotations.db"),
            """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            INSERT INTO bookmarks VALUES ('bm-snap-1', '2:255', 2, 255, 1730000000000);
            INSERT INTO bookmarks VALUES ('bm-snap-2', '18:10', 18, 10, 1730000001000);
            INSERT INTO notes VALUES ('note-snap-1', '2:255', 2, 255, 'Snapshot reflection', 1730000002000, 1730000002000);
            """.trimIndent(),
        )
        execSqlite(
            File(sqliteDir, "playlists.db"),
            """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL);
            INSERT INTO user_playlists VALUES ('pl-snap-1', 'Morning', NULL, '#2E7D32', 1730000003000, 1730000003000);
            INSERT INTO playlist_items VALUES ('pi-snap-1', 'pl-snap-1', '18', 'rec-alafasy', 'hafs', 0, 1730000004000);
            """.trimIndent(),
        )
        File(sharedPrefsDir, "${AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME}.xml").writeText(
            """
            <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
            <map>
                <string name="pendingTasbeeh">[{&quot;dhikrId&quot;:&quot;91&quot;,&quot;count&quot;:33,&quot;day&quot;:&quot;2026-11-18&quot;,&quot;reset&quot;:false}]</string>
                <string name="config.42">{&quot;dhikrId&quot;:&quot;91&quot;}</string>
            </map>
            """.trimIndent(),
        )

        val discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromDirectories(
                filesDir = filesDir,
                databasesDir = databasesDir,
                sharedPrefsDir = sharedPrefsDir,
                systemLocales = listOf("en-US"),
            ),
        )
        val migrator = AndroidUpgradeMigrator(
            engine = UniFfiAndroidMigrationBridge(session.nativeEngine.engine),
            discovery = discovery,
            ioDispatcher = Dispatchers.Unconfined,
            mainDispatcher = Dispatchers.Unconfined,
            localeApplier = {},
        )
        val result = runBlocking { migrator.migrateIfNeeded() }
        assertTrue("Live JNI snapshot migration must pass, got $result", result is AndroidUpgradeResult.Completed)
        return (result as AndroidUpgradeResult.Completed).outcome
    }

    private fun execSqlite(dbFile: File, sql: String) {
        val db = SQLiteDatabase.openDatabase(
            dbFile.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            for (stmt in sql.split(';')) {
                val trimmed = stmt.trim()
                if (trimmed.isNotEmpty()) db.execSQL(trimmed)
            }
        } finally {
            db.close()
        }
    }

    // ── 1. Upgrade Progress Overlay — Light Mode (English LTR, Manrope) ──────

    @Test
    fun migrationProgressOverlayLightEnglishPhone() {
        withHydratedSnapshotHarness("snap_prog_en", LanguageCode.EN) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    AndroidUpgradeProgressOverlay(
                        state = AndroidUpgradeState.Migrating(
                            stage = "timestamps_v5",
                            completedStages = 6,
                            totalStages = 10,
                        ),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
            composeRule.onNodeWithTag("android-upgrade-progress-bar").assertIsDisplayed()
            composeRule.onNodeWithText("Updating your library…").assertIsDisplayed()
            composeRule.onNodeWithText("6 / 10").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("migration_progress_light_en_phone.png"))
        }
    }

    // ── 2. Upgrade Progress Overlay — Dark Mode (Arabic RTL, IBM Plex Sans Arabic) ─

    @Test
    fun migrationProgressOverlayDarkArabicRtlPhone() {
        withHydratedSnapshotHarness("snap_prog_ar", LanguageCode.AR) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    AndroidUpgradeProgressOverlay(
                        state = AndroidUpgradeState.Migrating(
                            stage = "timestamps_v5",
                            completedStages = 6,
                            totalStages = 10,
                        ),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
            composeRule.onNodeWithTag("android-upgrade-progress-bar").assertIsDisplayed()
            composeRule.onNodeWithText("جارٍ تحديث مكتبتك…").assertIsDisplayed()
            composeRule.onNodeWithText("٦ / ١٠").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("migration_progress_dark_ar_rtl_phone.png"))
        }
    }

    // ── 3. Verified Live-JNI Migration Diagnostics Card — Light Mode (EN LTR) ─

    @Test
    fun migrationDiagnosticsCompletedLightEnglishPhone() {
        withHydratedSnapshotHarness("snap_diag_en", LanguageCode.EN) { session, i18n, fontProvider ->
            val outcome = runLiveMigrationOutcome(session, "en")
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(theme.background)
                            .padding(16.dp),
                    ) {
                        AndroidMigrationDiagnosticsCard(outcome = outcome)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-migration-diagnostics-card").assertIsDisplayed()
            composeRule.onNodeWithText("Library Migration").assertIsDisplayed()
            composeRule.onNodeWithText("10 / 10").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("migration_diagnostics_completed_en_phone.png"))
        }
    }

    // ── 4. Verified Live-JNI Migration Diagnostics Card — Dark Mode (AR RTL) ─

    @Test
    fun migrationDiagnosticsCompletedDarkArabicRtlPhone() {
        withHydratedSnapshotHarness("snap_diag_ar", LanguageCode.AR) { session, i18n, fontProvider ->
            val outcome = runLiveMigrationOutcome(session, "ar")
            // Restore Arabic UI language after live migration so RTL Arabic typography renders cleanly.
            i18n.setLanguage(LanguageCode.AR, syncSystemLocale = false)
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(theme.background)
                            .padding(16.dp),
                    ) {
                        AndroidMigrationDiagnosticsCard(outcome = outcome)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-migration-diagnostics-card").assertIsDisplayed()
            composeRule.onNodeWithText("نقل المكتبة").assertIsDisplayed()
            composeRule.onNodeWithText("١٠ / ١٠").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("migration_diagnostics_completed_ar_rtl_dark_phone.png"))
        }
    }

    // ── 5. Idle / NotNeeded Overlay Early-Return Guardrail (`R1-MINOR-3`) ────

    @Test
    fun upgradeProgressOverlayRendersNothingForIdleAndNotNeededStates() {
        withHydratedSnapshotHarness("overlay_idle", LanguageCode.EN) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    AndroidUpgradeProgressOverlay(state = AndroidUpgradeState.Idle)
                    AndroidUpgradeProgressOverlay(state = AndroidUpgradeState.NotNeeded)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertDoesNotExist()
        }
    }

    // @ai-start
    @Test
    fun failedOverlayOffersToContinueOnlyAfterARetryWasTried() {
        withHydratedSnapshotHarness("overlay_continue", LanguageCode.EN) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val continueClicks = AtomicInteger(0)
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    AndroidUpgradeProgressOverlay(
                        state = AndroidUpgradeState.Failed(
                            AndroidUpgradeFailure.MigrationFailed("SQLiteException: disk image is malformed"),
                        ),
                        onContinue = { continueClicks.incrementAndGet() },
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("SQLiteException", substring = true).assertDoesNotExist()
            composeRule.onNodeWithTag("android-upgrade-continue-button").assertDoesNotExist()

            composeRule.onNodeWithTag("android-upgrade-retry-button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Open Bayaan without the old data").assertIsDisplayed()
            composeRule.onNodeWithText(
                "Your old data stays on this phone. You can import it later in Settings > Data Migration.",
            ).assertIsDisplayed()
            composeRule.onNodeWithTag("android-upgrade-continue-button").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            assertEquals(1, continueClicks.get())
        }
    }

    @Test
    fun failedOverlayKeepsContinueReachableWithLargeTextOnAShortScreen() {
        withHydratedSnapshotHarness("overlay_continue_short", LanguageCode.EN) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val continueClicks = AtomicInteger(0)
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    val density = LocalDensity.current.density
                    CompositionLocalProvider(LocalDensity provides Density(density, fontScale = 2f)) {
                        AndroidUpgradeProgressOverlay(
                            state = AndroidUpgradeState.Failed(
                                AndroidUpgradeFailure.MigrationFailed("SQLiteException: locked"),
                            ),
                            modifier = Modifier.height(360.dp),
                            onContinue = { continueClicks.incrementAndGet() },
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-retry-button").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-continue-button")
                .performScrollTo()
                .assertIsDisplayed()
                .performClick()
            composeRule.waitForIdle()
            assertEquals(1, continueClicks.get())
        }
    }
    // @ai-end

    // ── 6. Failed Cancelled State — Localized Arabic RTL + Arabic-Indic Digits + Retry ─

    @Test
    fun upgradeProgressOverlayFailedCancelledArabicRtlWithRetry() {
        withHydratedSnapshotHarness("overlay_fail_ar", LanguageCode.AR) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            val retryClicks = AtomicInteger(0)
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    AndroidUpgradeProgressOverlay(
                        state = AndroidUpgradeState.Failed(
                            AndroidUpgradeFailure.Cancelled(completedStages = 5, totalStages = 10),
                        ),
                        onRetry = { retryClicks.incrementAndGet() },
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
            composeRule.onNodeWithText("٥", substring = true).assertIsDisplayed()
            composeRule.onNodeWithText("١٠", substring = true).assertIsDisplayed()
            composeRule.onNodeWithText("إعادة المحاولة").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            assertEquals(1, retryClicks.get())
        }
    }

    // ── 7. Failed Verification State — Localized English LTR + Retry ─────────

    @Test
    fun upgradeProgressOverlayFailedVerificationEnglishLtrWithRetry() {
        withHydratedSnapshotHarness("overlay_verfail_en", LanguageCode.EN) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val retryClicks = AtomicInteger(0)
            val failedVer = FfiMigrationVerificationReport(
                passed = false,
                migrationCompleted = true,
                journalStagesCompleted = 10u,
                journalStagesTotal = 10u,
                categories = emptyList(),
                mediaContinuity = FfiMediaContinuityReport(
                    downloadedMp3FilesFound = 0u,
                    downloadedMp3TotalBytes = 0uL,
                    stalePartFilesDetected = 0u,
                    qcfV4FontsPreserved = 0u,
                    legacyQcfV2FontsDetected = 0u,
                    userRecitationFilesFound = 0u,
                    tilawaOnnxModelsFound = 0u,
                    missingTrackedUploadFiles = emptyList(),
                ),
                verificationChecksum = "deadbeef",
                mismatches = listOf("bookmarks count mismatch"),
            )
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    AndroidUpgradeProgressOverlay(
                        state = AndroidUpgradeState.Failed(
                            AndroidUpgradeFailure.VerificationFailed(failedVer),
                        ),
                        onRetry = { retryClicks.incrementAndGet() },
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
            composeRule.onNodeWithText("Your previous data is safe", substring = true).assertIsDisplayed()
            composeRule.onNodeWithText("Retry").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            assertEquals(1, retryClicks.get())
        }
    }

    // ── 8 & 9. MigrationPage Live-JNI Interactive Run & Verify (EN LTR & AR RTL) ─

    @Test
    fun migrationPageInteractiveRunAndVerifyLiveJniEnglishLtr() {
        runMigrationPageInteractiveScenario(LanguageCode.EN)
    }

    @Test
    fun migrationPageInteractiveRunAndVerifyLiveJniArabicRtl() {
        runMigrationPageInteractiveScenario(LanguageCode.AR)
    }

    private fun runMigrationPageInteractiveScenario(lang: LanguageCode) {
        withHydratedSnapshotHarness("mig_page_${lang.bcp47}", lang) { session, i18n, fontProvider ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val sqliteDir = File(context.filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR).apply { mkdirs() }
            val annotationsDb = File(sqliteDir, "verse-annotations.db")
            try {
                execSqlite(
                    annotationsDb,
                    """
                    CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
                    INSERT INTO bookmarks VALUES ('mp-bm-1', '2:255', 2, 255, 1730000000000);
                    """.trimIndent(),
                )

                val migrator = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge(session.nativeEngine.engine),
                    discovery = AndroidLegacyMigrationDiscovery(context),
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                )
                val runner = EngineLegacyMigrationRunner(session.nativeEngine.engine)
                val theme = if (lang == LanguageCode.AR) {
                    session.repository.getReadingThemeCatalog().defaultDark
                } else {
                    session.repository.getReadingThemeCatalog().defaultLight
                }

                composeRule.setContent {
                    SnapshotShell(session, i18n, fontProvider, theme) {
                        MigrationPage(
                            runner = runner,
                            onBack = {},
                            upgradeMigrator = migrator,
                        )
                    }
                }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("settings_migration_page").assertIsDisplayed()
                if (lang == LanguageCode.AR) {
                    composeRule.onNodeWithText("نقل البيانات").assertIsDisplayed()
                } else {
                    composeRule.onNodeWithText("Data Migration").assertIsDisplayed()
                }
                composeRule.onNodeWithTag("migration_run_button").performScrollTo().assertIsDisplayed().performClick()
                composeRule.waitUntil(timeoutMillis = 20_000) {
                    migrator.state.value is AndroidUpgradeState.Completed
                }
                composeRule.waitForIdle()

                assertTrue(
                    "MigrationPage Run Import must complete live-JNI migration for $lang",
                    migrator.state.value is AndroidUpgradeState.Completed,
                )
                assertEquals(1, session.nativeEngine.engine.listBookmarks().size)
                composeRule.onNodeWithTag("android-migration-diagnostics-card").performScrollTo().assertIsDisplayed()
                composeRule.onNodeWithTag("migration_verify_button").performScrollTo().assertIsDisplayed().performClick()
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("migration_verification_section").performScrollTo().assertIsDisplayed()

                // Zero raw Rust snake_case slugs may ever leak in either EN or AR mode.
                for (rawSlug in listOf(
                    "verse_annotations",
                    "key_value_and_mmkv",
                    "tasbih_daily_counts",
                    "widgets_and_app_group",
                    "recitation_dismissed_flags",
                )) {
                    composeRule.onNodeWithText(rawSlug, substring = true).assertDoesNotExist()
                }

                if (lang == LanguageCode.AR) {
                    composeRule.onNodeWithText("اكتمل نقل البيانات").performScrollTo().assertIsDisplayed()
                    // @ai-start
                    composeRule.onNodeWithTag("migration_run_button").assertDoesNotExist()
                    // @ai-end
                    composeRule.onNodeWithText("نقل المكتبة").performScrollTo().assertIsDisplayed()
                    composeRule.onNodeWithText("١٠ / ١٠").performScrollTo().assertIsDisplayed()
                    composeRule.onNodeWithText("نجح التحقق").performScrollTo().assertIsDisplayed()
                    composeRule.onNodeWithText("١٠/١٠").performScrollTo().assertIsDisplayed()
                    composeRule.onNodeWithText("سجل النقل").performScrollTo().assertIsDisplayed()
                    assertTrue(
                        "Expected 10 localized Arabic 'مكتمل' journal rows",
                        composeRule.onAllNodesWithText("مكتمل").fetchSemanticsNodes().size >= 10,
                    )
                    for (forbiddenEnglish in listOf(
                        "Data Migration",
                        "Verification Passed",
                        "Migration Journal",
                        "bookmarks",
                        "completed",
                    )) {
                        composeRule.onNodeWithText(forbiddenEnglish, ignoreCase = true).assertDoesNotExist()
                    }
                } else {
                    composeRule.onNodeWithText("Migration completed").performScrollTo().assertIsDisplayed()
                    // @ai-start
                    composeRule.onNodeWithTag("migration_run_button").assertDoesNotExist()
                    // @ai-end
                    composeRule.onNodeWithText("Library Migration").performScrollTo().assertIsDisplayed()
                    composeRule.onNodeWithText("10 / 10").performScrollTo().assertIsDisplayed()
                    composeRule.onNodeWithText("Verification Passed", ignoreCase = true).performScrollTo().assertIsDisplayed()
                    composeRule.onNodeWithText("Migration Journal", ignoreCase = true).performScrollTo().assertIsDisplayed()
                }
            } finally {
                annotationsDb.delete()
            }
        }
    }

    // ── 10. MigrationPage Failed State — Localized Arabic Error Banner (Zero Raw English) ─

    @Test
    fun migrationPageFailedStateShowsLocalizedArabicErrorBannerWithoutRawEnglish() {
        withHydratedSnapshotHarness("mig_page_fail_ar", LanguageCode.AR) { session, i18n, fontProvider ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val migrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(session.nativeEngine.engine),
                discovery = AndroidLegacyMigrationDiscovery(context),
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
            )
            migrator.markColdLaunchProbeFailed(IllegalStateException("Simulated SQLite disk error"))
            val runner = EngineLegacyMigrationRunner(session.nativeEngine.engine)
            val theme = session.repository.getReadingThemeCatalog().defaultDark

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    MigrationPage(
                        runner = runner,
                        onBack = {},
                        upgradeMigrator = migrator,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_migration_page").assertIsDisplayed()
            composeRule.onNodeWithText("تعذّر", substring = true).performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithText("Simulated SQLite disk error", substring = true).assertDoesNotExist()
            composeRule.onNodeWithText("Migration cancelled", substring = true).assertDoesNotExist()
        }
    }
}
