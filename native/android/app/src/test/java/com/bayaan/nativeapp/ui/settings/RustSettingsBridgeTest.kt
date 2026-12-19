package com.bayaan.nativeapp.ui.settings

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI tests verifying [RustSettingsBridge] concurrency, hydration, and sync guarantees:
 * - Pre-hydration `update { ... }` NEVER clobbers persisted `UserDb` keys (`allahHighlight`,
 *   `accent`, `appearanceMode`, `wifiOnlyDownloads`, `dualPage`, `tabletSidebarCollapsed`).
 * - Rapid Slider drag ticks serialize in FIFO/latest-wins order on real multi-threaded IO.
 * - External `repository.updateAppSettings(readingThemeId = "parchment")` updates
 *   `RustSettingsBridge.state` reactively via `FfiEngineEvent.UserDataChanged(SETTINGS)` and is
 *   never reverted on subsequent `update(...)` writes.
 * - `readingThemes()` / `readingThemeCatalog()` hydrate strictly from Rust with zero fallback to
 *   hardcoded `ReadingThemes.all`.
 * - `RustBayaanRepository.updateAppSettings` preserves `followAlongEnabled`.
 */
class RustSettingsBridgeTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun openEngine(assetsDir: File, userDbFile: File): UniFfiBayaanNativeEngine =
        UniFfiBayaanNativeEngine(
            initialEngine = BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
            assetsRootDir = assetsDir,
        )

    @Test
    fun updateBeforeHydrationNeverClobbersPersistedUserDbKeysAndAppliesToggleOnce() = runBlocking {
        val pool = Executors.newFixedThreadPool(4)
        val ioDispatcher = pool.asCoroutineDispatcher()
        val assetsDir = tempFolder.newFolder("settings_hydrate_assets")
        val userDbFile = File(tempFolder.root, "settings_hydrate.db")

        try {
            // Session 1: persist non-default values across both FfiAppSettings and UserDb preferences.
            openEngine(assetsDir, userDbFile).use { engine1 ->
                val repo1 = RustBayaanRepository(nativeEngine = engine1, ioDispatcher = ioDispatcher)
                val bridge1 = RustSettingsBridge(
                    repository = repo1,
                    engineProvider = { engine1.engine },
                    ioDispatcher = ioDispatcher,
                )
                bridge1.update {
                    it.copy(
                        readingThemeId = "parchment",
                        darkReadingThemeId = "oled",
                        accent = "Teal",
                        appearanceMode = AppearanceMode.DARK,
                        allahHighlight = AllahHighlight.GOLD,
                        dualPage = false,
                        wifiOnlyDownloads = false,
                        tabletSidebarCollapsed = false,
                    )
                }
                bridge1.awaitPendingWrites()
                bridge1.close()
                repo1.close()
            }

            // Session 2: simulate delayed hydration (eagerHydrate = false) + immediate sidebar toggle
            // BEFORE refreshFromRust() completes.
            openEngine(assetsDir, userDbFile).use { engine2 ->
                val repo2 = RustBayaanRepository(nativeEngine = engine2, ioDispatcher = ioDispatcher)
                val engineAvailable = AtomicBoolean(false)
                val bridge2 = RustSettingsBridge(
                    repository = repo2,
                    engineProvider = { if (engineAvailable.get()) engine2.engine else null },
                    ioDispatcher = ioDispatcher,
                    eagerHydrate = false,
                )

                // Invoke toggle BEFORE engine hydration runs.
                bridge2.update { it.copy(tabletSidebarCollapsed = !it.tabletSidebarCollapsed) }
                engineAvailable.set(true)
                bridge2.refreshFromRust()
                bridge2.awaitPendingWrites()

                val merged = bridge2.state.value
                assertTrue("Sidebar toggle must apply once onto persisted false -> true", merged.tabletSidebarCollapsed)
                assertEquals("parchment", merged.readingThemeId)
                assertEquals("oled", merged.darkReadingThemeId)
                assertEquals("Teal", merged.accent)
                assertEquals(AppearanceMode.DARK, merged.appearanceMode)
                assertEquals(AllahHighlight.GOLD, merged.allahHighlight)
                assertFalse("Persisted dualPage=false must NOT be clobbered", merged.dualPage)
                assertFalse("Persisted wifiOnlyDownloads=false must NOT be clobbered", merged.wifiOnlyDownloads)
                bridge2.close()
                repo2.close()
            }

            // Session 3: reopen SQLite UserDb from disk and verify zero data loss on disk.
            openEngine(assetsDir, userDbFile).use { engine3 ->
                val repo3 = RustBayaanRepository(nativeEngine = engine3, ioDispatcher = ioDispatcher)
                val bridge3 = RustSettingsBridge(
                    repository = repo3,
                    engineProvider = { engine3.engine },
                    ioDispatcher = ioDispatcher,
                )
                val persisted = bridge3.state.value
                assertTrue(persisted.tabletSidebarCollapsed)
                assertEquals("parchment", persisted.readingThemeId)
                assertEquals("oled", persisted.darkReadingThemeId)
                assertEquals("Teal", persisted.accent)
                assertEquals(AppearanceMode.DARK, persisted.appearanceMode)
                assertEquals(AllahHighlight.GOLD, persisted.allahHighlight)
                assertFalse(persisted.dualPage)
                assertFalse(persisted.wifiOnlyDownloads)
                bridge3.close()
                repo3.close()
            }
        } finally {
            ioDispatcher.close()
            pool.shutdownNow()
        }
    }

    @Test
    fun rapidSliderDragWritesSerializeLatestValueWinsOnMultiThreadedIo() = runBlocking {
        val pool = Executors.newFixedThreadPool(4)
        val ioDispatcher = pool.asCoroutineDispatcher()
        val assetsDir = tempFolder.newFolder("slider_assets")
        val userDbFile = File(tempFolder.root, "slider_user.db")

        try {
            openEngine(assetsDir, userDbFile).use { engine ->
                val repo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = ioDispatcher)
                val bridge = RustSettingsBridge(
                    repository = repo,
                    engineProvider = { engine.engine },
                    ioDispatcher = ioDispatcher,
                )

                val steps = (0..40).map { idx -> 0.8f + (idx / 40f) * 0.6f }
                for (scale in steps) {
                    val quantized = Math.round(scale * 20) / 20f
                    bridge.update { it.copy(fontScale = quantized, ambientVolume = (quantized - 0.8f).coerceIn(0f, 1f)) }
                }
                bridge.awaitPendingWrites()

                val expectedScale = 1.4f
                val expectedVolume = 0.6f
                assertEquals(expectedScale, bridge.state.value.fontScale, 0.001f)
                assertEquals(expectedVolume, bridge.state.value.ambientVolume, 0.001f)
                bridge.close()
                repo.close()
            }

            // Reopen from disk to prove the final slider tick won in SQLite UserDb.
            openEngine(assetsDir, userDbFile).use { reopened ->
                assertEquals(1.4f, reopened.getAppSettings().arabicFontScale, 0.001f)
                assertEquals(
                    0.6f,
                    reopened.engine.getPreference(RustSettingsBridge.KEY_AMBIENT_VOLUME)?.toFloat() ?: -1f,
                    0.001f,
                )
            }
        } finally {
            ioDispatcher.close()
            pool.shutdownNow()
        }
    }

    @Test
    fun externalRepositoryUpdateAppSettingsSyncsToRustSettingsBridgeWithoutReverting() = runBlocking {
        val pool = Executors.newFixedThreadPool(4)
        val ioDispatcher = pool.asCoroutineDispatcher()
        val assetsDir = tempFolder.newFolder("sync_assets")
        val userDbFile = File(tempFolder.root, "sync_user.db")

        try {
            openEngine(assetsDir, userDbFile).use { engine ->
                val repo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = ioDispatcher)
                val bridge = RustSettingsBridge(
                    repository = repo,
                    engineProvider = { engine.engine },
                    ioDispatcher = ioDispatcher,
                )

                assertEquals("default", bridge.state.value.readingThemeId)
                assertTrue(repo.observePreferences().value.followAlongEnabled)

                // Verify MINOR-2: repository.updateAppSettings preserves followAlongEnabled override.
                repo.updatePreferences { it.copy(followAlongEnabled = false) }
                assertFalse(repo.observePreferences().value.followAlongEnabled)

                // External mutation via repository (e.g. from Mushaf theme picker).
                repo.updateAppSettings(
                    appSettingsPatch(
                        readingThemeId = "parchment",
                        darkReadingThemeId = "dark-sepia",
                    ),
                )
                val syncedState = withTimeout(5_000L) {
                    bridge.state.first { it.readingThemeId == "parchment" }
                }

                assertEquals(
                    "External repository.updateAppSettings MUST propagate to RustSettingsBridge.state",
                    "parchment",
                    syncedState.readingThemeId,
                )
                assertEquals("dark-sepia", syncedState.darkReadingThemeId)
                assertFalse(
                    "RustBayaanRepository.updateAppSettings must preserve followAlongEnabled",
                    repo.observePreferences().value.followAlongEnabled,
                )

                // Subsequent local edit via settingsBridge must NOT revert parchment back to default!
                bridge.update { it.copy(tabletSidebarCollapsed = true) }
                bridge.awaitPendingWrites()

                assertTrue(bridge.state.value.tabletSidebarCollapsed)
                assertEquals("parchment", bridge.state.value.readingThemeId)
                assertEquals("parchment", engine.getAppSettings().readingThemeId)

                // Verify 14 themes come strictly from Rust repository/engine.
                assertEquals(14, bridge.readingThemes().size)
                assertEquals(14, bridge.readingThemeCatalog().all.size)
                assertEquals(ReadingThemeCatalog.fromFfi(engine.getReadingThemes()).all, bridge.readingThemeCatalog().all)

                bridge.close()
                repo.close()
            }
        } finally {
            ioDispatcher.close()
            pool.shutdownNow()
        }
    }

    @Test
    fun setMushafScriptAndRewayahFollowedImmediatelyByUpdatePersistsAllFieldsWithoutRevert() = runBlocking {
        val repoPool = Executors.newFixedThreadPool(2)
        val bridgePool = Executors.newSingleThreadExecutor()
        val repoDispatcher = repoPool.asCoroutineDispatcher()
        val bridgeDispatcher = bridgePool.asCoroutineDispatcher()
        val assetsDir = tempFolder.newFolder("script_update_race_assets")
        val userDbFile = File(tempFolder.root, "script_update_race.db")

        try {
            openEngine(assetsDir, userDbFile).use { engine ->
                val repo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = repoDispatcher)
                val bridge = RustSettingsBridge(
                    repository = repo,
                    engineProvider = { engine.engine },
                    ioDispatcher = bridgeDispatcher,
                )

                // Start from Hafs + tajweed=true so switching to Warsh must also force tajweed=false.
                bridge.update { it.copy(tajweed = true, keepScreenOn = false, dualPage = true) }
                bridge.awaitPendingWrites()
                assertTrue(bridge.state.value.tajweed)

                // Deterministically block the single bridge IO thread so SetScriptAndRewayah and
                // PersistLatest are both queued in writeChannel BEFORE SetScriptAndRewayah executes.
                val workerBlocked = CountDownLatch(1)
                val releaseWorker = CountDownLatch(1)
                bridgePool.execute {
                    workerBlocked.countDown()
                    releaseWorker.await(10, TimeUnit.SECONDS)
                }
                assertTrue(workerBlocked.await(5, TimeUnit.SECONDS))

                bridge.setMushafScriptAndRewayah(MushafScript.MADANI_1421, RewayahId.WARSH)
                bridge.update { it.copy(keepScreenOn = true, dualPage = false) }

                releaseWorker.countDown()
                // Barrier 1 flushes SetScriptAndRewayah + PersistLatest; Barrier 2 drains any
                // UserDataChanged(SETTINGS) RefreshFromRust emitted by Rust observer.
                bridge.awaitPendingWrites()
                bridge.awaitPendingWrites()

                assertFalse("Switching to Warsh must force tajweed=false", bridge.state.value.tajweed)
                assertTrue(
                    "Concurrent update(keepScreenOn = true) must NOT be skipped or reverted",
                    bridge.state.value.keepScreenOn,
                )
                assertFalse(
                    "Concurrent update(dualPage = false) must NOT be skipped or reverted",
                    bridge.state.value.dualPage,
                )

                val rustSnap = engine.getAppSettings()
                assertEquals(FfiMushafScript.MADANI1421, rustSnap.mushafScript)
                assertEquals(FfiRewayahId.WARSH, rustSnap.rewayah)
                assertFalse(rustSnap.tajweedEnabled)
                assertTrue("keepScreenAwake must be persisted to UserDb", rustSnap.keepScreenAwake)
                assertEquals(
                    "dualPage must be persisted to UserDb",
                    "false",
                    engine.engine.getPreference(RustSettingsBridge.KEY_DUAL_PAGE),
                )

                bridge.close()
                repo.close()
            }

            // Reopen SQLite UserDb from disk to confirm 100% durable persistence.
            openEngine(assetsDir, userDbFile).use { reopened ->
                val snap = reopened.getAppSettings()
                assertEquals(FfiMushafScript.MADANI1421, snap.mushafScript)
                assertEquals(FfiRewayahId.WARSH, snap.rewayah)
                assertFalse(snap.tajweedEnabled)
                assertTrue(snap.keepScreenAwake)
                assertEquals("false", reopened.engine.getPreference(RustSettingsBridge.KEY_DUAL_PAGE))
            }
        } finally {
            bridgeDispatcher.close()
            repoDispatcher.close()
            bridgePool.shutdownNow()
            repoPool.shutdownNow()
        }
    }

    @Test
    fun setLanguageFollowedImmediatelyByUpdatePersistsAllFieldsWithoutRevert() = runBlocking {
        val repoPool = Executors.newFixedThreadPool(2)
        val bridgePool = Executors.newSingleThreadExecutor()
        val repoDispatcher = repoPool.asCoroutineDispatcher()
        val bridgeDispatcher = bridgePool.asCoroutineDispatcher()
        val assetsDir = tempFolder.newFolder("lang_update_race_assets")
        val userDbFile = File(tempFolder.root, "lang_update_race.db")

        try {
            openEngine(assetsDir, userDbFile).use { engine ->
                val repo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = repoDispatcher)
                val bridge = RustSettingsBridge(
                    repository = repo,
                    engineProvider = { engine.engine },
                    ioDispatcher = bridgeDispatcher,
                )

                assertEquals(LanguageCode.EN, bridge.state.value.language)
                assertTrue(bridge.state.value.wifiOnlyDownloads)
                assertTrue(bridge.state.value.keepScreenOn)

                // Deterministically queue SetLanguage followed immediately by update { ... }.
                val workerBlocked = CountDownLatch(1)
                val releaseWorker = CountDownLatch(1)
                bridgePool.execute {
                    workerBlocked.countDown()
                    releaseWorker.await(10, TimeUnit.SECONDS)
                }
                assertTrue(workerBlocked.await(5, TimeUnit.SECONDS))

                bridge.setLanguage(LanguageCode.AR)
                bridge.update { it.copy(wifiOnlyDownloads = false, keepScreenOn = false) }

                releaseWorker.countDown()
                bridge.awaitPendingWrites()
                bridge.awaitPendingWrites()

                assertEquals(LanguageCode.AR, bridge.state.value.language)
                assertFalse(
                    "Concurrent update(wifiOnlyDownloads = false) must NOT be skipped or reverted",
                    bridge.state.value.wifiOnlyDownloads,
                )
                assertFalse(
                    "Concurrent update(keepScreenOn = false) must NOT be skipped or reverted",
                    bridge.state.value.keepScreenOn,
                )

                val rustSnap = engine.getAppSettings()
                assertEquals(FfiLanguageCode.AR, rustSnap.language)
                assertFalse(rustSnap.keepScreenAwake)
                assertEquals(
                    "false",
                    engine.engine.getPreference(RustSettingsBridge.KEY_WIFI_ONLY_DOWNLOADS),
                )

                bridge.close()
                repo.close()
            }

            // Reopen SQLite UserDb from disk to confirm 100% durable persistence.
            openEngine(assetsDir, userDbFile).use { reopened ->
                val snap = reopened.getAppSettings()
                assertEquals(FfiLanguageCode.AR, snap.language)
                assertFalse(snap.keepScreenAwake)
                assertEquals(
                    "false",
                    reopened.engine.getPreference(RustSettingsBridge.KEY_WIFI_ONLY_DOWNLOADS),
                )
            }
        } finally {
            bridgeDispatcher.close()
            repoDispatcher.close()
            bridgePool.shutdownNow()
            repoPool.shutdownNow()
        }
    }

    @Test
    fun failedSparseWriteDoesNotAdvanceLastPersistedGenerationAndRetriesOnNextUpdate() = runBlocking {
        val pool = Executors.newFixedThreadPool(2)
        val ioDispatcher = pool.asCoroutineDispatcher()
        val assetsDir = tempFolder.newFolder("retry_write_assets")
        val userDbFile = File(tempFolder.root, "retry_write.db")

        try {
            openEngine(assetsDir, userDbFile).use { engine ->
                val realRepo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = ioDispatcher)
                val patchAttempts = AtomicInteger(0)
                val flakyRepo = object : BayaanRepository by realRepo {
                    override suspend fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot {
                        if (patchAttempts.incrementAndGet() == 1) {
                            throw IllegalStateException("Simulated transient UserDb write error")
                        }
                        return realRepo.updateAppSettings(patch)
                    }
                }
                val bridge = RustSettingsBridge(
                    repository = flakyRepo,
                    engineProvider = { engine.engine },
                    ioDispatcher = ioDispatcher,
                )

                assertTrue(bridge.state.value.keepScreenOn)

                // First write fails on updateAppSettings -> must NOT advance lastPersistedGeneration
                // or mark keepScreenOn as persisted in lastKnownRustState.
                bridge.update { it.copy(keepScreenOn = false) }
                bridge.awaitPendingWrites()
                assertEquals(1, patchAttempts.get())
                assertFalse("Optimistic UI state must not revert on failed write", bridge.state.value.keepScreenOn)
                assertTrue("First write simulated failure so UserDb still true", engine.getAppSettings().keepScreenAwake)

                // Subsequent unrelated update retries the dirty keepScreenOn field and succeeds.
                bridge.update { it.copy(dualPage = false) }
                bridge.awaitPendingWrites()
                assertEquals(2, patchAttempts.get())
                assertFalse("keepScreenOn must be retried and persisted to UserDb", engine.getAppSettings().keepScreenAwake)
                assertEquals("false", engine.engine.getPreference(RustSettingsBridge.KEY_DUAL_PAGE))

                bridge.close()
                realRepo.close()
            }
        } finally {
            ioDispatcher.close()
            pool.shutdownNow()
        }
    }

    @Test
    fun defaultsAskEveryTimeTrueAndHydratesMigratedRnV2NumericAndQuotedPreferences() = runBlocking {
        val pool = Executors.newFixedThreadPool(2)
        val ioDispatcher = pool.asCoroutineDispatcher()
        val assetsDir = tempFolder.newFolder("migrated_prefs_assets")
        val userDbFile = File(tempFolder.root, "migrated_prefs.db")

        try {
            // 1. Fresh install defaults askEveryTime == true (develop-ref parity)
            openEngine(assetsDir, userDbFile).use { engine ->
                val repo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = ioDispatcher)
                val bridge = RustSettingsBridge(
                    repository = repo,
                    engineProvider = { engine.engine },
                    ioDispatcher = ioDispatcher,
                )
                assertTrue("Default askEveryTime must match develop-ref (true)", bridge.state.value.askEveryTime)
                assertEquals(1.0f, bridge.state.value.transliterationFontScale, 0.001f)

                // Seed migrated RN v2 style preferences: numeric booleans ("0"/"1"), JSON quotes, legacy accent & font level keys.
                val now = System.currentTimeMillis()
                engine.engine.setPreference(RustSettingsBridge.KEY_ASK_EVERY_TIME, "0", now)
                engine.engine.setPreference(RustSettingsBridge.KEY_LANGUAGE_PREFERENCE, "\"ar\"", now)
                engine.engine.setPreference(RustSettingsBridge.KEY_LEGACY_ACCENT, "\"Emerald\"", now)
                engine.engine.setPreference(RustSettingsBridge.KEY_DEFAULT_RECITER_SELECTION, "\"useDefault\"", now)
                engine.engine.setPreference(RustSettingsBridge.KEY_TABLET_SIDEBAR_COLLAPSED, "1", now)
                engine.engine.setPreference(RustSettingsBridge.KEY_LEGACY_TRANSLITERATION_FONT_LEVEL, "5", now)

                bridge.refreshFromRust()
                val hydrated = bridge.state.value
                assertFalse("Migrated '0' for askEveryTime must hydrate as false", hydrated.askEveryTime)
                assertEquals(AppLanguageChoice.AR, hydrated.languageChoice)
                assertEquals("Emerald", hydrated.accent)
                assertEquals(BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT, hydrated.defaultReciterSelection)
                assertTrue("Migrated '1' for tablet-sidebar.collapsed must hydrate as true", hydrated.tabletSidebarCollapsed)
                assertEquals(
                    "Migrated ui.mushafTransliterationFontSize=5 must hydrate to level 5 scale (26/18)",
                    translationLevelToScale(5),
                    hydrated.transliterationFontScale,
                    0.001f,
                )

                // Persist full Rust-parity font scale range (Arabic level 10 = 1.80f, translation level 9 = 42/18) and confirm disk round-trip.
                bridge.update {
                    it.copy(
                        fontScale = arabicLevelToScale(10),
                        translationFontScale = translationLevelToScale(9),
                        transliterationFontScale = 1.20f,
                    )
                }
                bridge.awaitPendingWrites()
                bridge.close()
                repo.close()
            }

            openEngine(assetsDir, userDbFile).use { reopened ->
                val repo2 = RustBayaanRepository(nativeEngine = reopened, ioDispatcher = ioDispatcher)
                val bridge2 = RustSettingsBridge(
                    repository = repo2,
                    engineProvider = { reopened.engine },
                    ioDispatcher = ioDispatcher,
                )
                assertEquals(1.80f, bridge2.state.value.fontScale, 0.001f)
                assertEquals(translationLevelToScale(9), bridge2.state.value.translationFontScale, 0.001f)
                assertEquals(1.20f, bridge2.state.value.transliterationFontScale, 0.001f)
                assertFalse(bridge2.state.value.askEveryTime)
                assertEquals("Emerald", bridge2.state.value.accent)
                bridge2.close()
                repo2.close()
            }
        } finally {
            ioDispatcher.close()
            pool.shutdownNow()
        }
    }
}
