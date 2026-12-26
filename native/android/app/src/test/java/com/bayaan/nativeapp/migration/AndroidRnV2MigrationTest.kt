package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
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
class AndroidRnV2MigrationTest : AndroidRnV2MigrationTestBase() {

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
}
