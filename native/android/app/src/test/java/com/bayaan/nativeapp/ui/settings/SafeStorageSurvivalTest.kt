package com.bayaan.nativeapp.ui.settings

import kotlinx.coroutines.cancel
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.CoroutineScope
import com.bayaan.nativeapp.media.PlaybackSessionStore
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.media.AmbientAudioMixer
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.UserPreferences
import android.app.Application
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.testing.WorkManagerTestInitHelper
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiStorageCategoryId
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.AssetDownloadWorker
import com.bayaan.nativeapp.data.download.WorkManagerDownloadScheduler
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Live-JNI + Robolectric `IR-AND-002` Safe Storage survival test proving:
 * - Protected Android caches (`sentry/`, `io.sentry/`, `bayaan-car/`, `code_cache/`,
 *   `androidx.work/`, `com.apple.nsurlsessiond/`) survive `SafeStorageManager.safeClearCache`.
 * - Bundled assets (`<filesDir>/bayaan_data/`) and user recitations (`<filesDir>/user-recitations/`)
 *   and completed surah MP3s survive `safeClearCache` and `bayaan_data/` is excluded from `otherBytes`.
 * - Stale cache files & `.part` orphans in both `cacheDir` and `filesDir` are swept cleanly.
 * - Player reset hook runs and Rust `storageClearPlayerCacheKeys()` are removed from `UserDb`.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class SafeStorageSurvivalTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun safeClearCacheProtectsAllCriticalAndroidCachesAndUserDataWhileSweepingStaleAndPartOrphans() = runBlocking {
        val sandboxRoot = tempFolder.newFolder("ir_and_002_sandbox")
        val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
        val cacheDir = File(sandboxRoot, "cache").apply { mkdirs() }
        val sqliteDir = File(filesDir, "SQLite").apply { mkdirs() }
        val bundledAssetsDir = File(filesDir, "bayaan_data").apply { mkdirs() }
        val userDbFile = File(filesDir, "bayaan_user.db")

        // 1. Seed protected cache directories that MUST survive clear cache.
        val sentryEvent = File(cacheDir, "sentry/event.json").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(1_024) { 1 })
        }
        val ioSentrySession = File(cacheDir, "io.sentry/session.json").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(512) { 2 })
        }
        val carArtwork = File(cacheDir, "bayaan-car/artwork/1.png").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(2_048) { 3 })
        }
        val codeCache = File(cacheDir, "code_cache/jit.bin").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(4_096) { 4 })
        }
        val workDb = File(cacheDir, "androidx.work/work.db").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(2_048) { 5 })
        }
        val nsUrlSession = File(cacheDir, "com.apple.nsurlsessiond/bg.dat").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(512) { 6 })
        }

        // 2. Seed stale cache entries & `.part` orphans that MUST be cleared.
        val staleHttp = File(cacheDir, "stale-http/response.tmp").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(8_192) { 7 })
        }
        val staleCachePart = File(cacheDir, "orphan_download.mp3.part").apply {
            writeBytes(ByteArray(3_072) { 8 })
        }
        val staleDocsPart = File(filesDir, "002_alafasy.mp3.part").apply {
            writeBytes(ByteArray(4_096) { 9 })
        }

        // 3. Seed bundled assets, user recitations, QCF fonts, SQLite translations, and downloaded audio that MUST survive clear cache.
        val bundledMushafDb = File(bundledAssetsDir, "databases/digital-khatt-v2.db").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(16_384) { 10 })
        }
        val userRecitation = File(filesDir, "user-recitations/rec1.m4a").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(5_120) { 11 })
        }
        val downloadedAudio = File(filesDir, "001_alafasy.mp3").apply {
            writeBytes(ByteArray(6_144) { 12 })
        }
        val qcfFont = File(filesDir, "qcf-fonts/p1-v4.ttf").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(3_072) { 13 })
        }
        val translationsDb = File(sqliteDir, "translations.db").apply {
            writeBytes(ByteArray(4_096) { 14 })
        }

        val paths = SafeStorageManager.buildPaths(
            filesDir = filesDir,
            cacheDir = cacheDir,
            sqliteDir = sqliteDir,
            bundledAssetsDir = bundledAssetsDir,
        )

        BayaanEngine.openFast(
            assetsDir = bundledAssetsDir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        ).use { engine ->
            // Verify Rust IR-AND-002 protected cache exclusions list includes all critical Android caches.
            val exclusions = SafeStorageManager.protectedCacheExclusions(engine)
            assertTrue("sentry must be protected", "sentry" in exclusions)
            assertTrue("io.sentry must be protected", "io.sentry" in exclusions)
            assertTrue("bayaan-car must be protected", "bayaan-car" in exclusions)
            assertTrue("code_cache must be protected", "code_cache" in exclusions)
            assertTrue("androidx.work must be protected", "androidx.work" in exclusions)

            // Verify storageUsageBreakdown excludes bayaan_data from otherBytes and reports uploads/audio/caches.
            val beforeBreakdown = engine.storageUsageBreakdown(paths)
            assertEquals(5_120UL, beforeBreakdown.uploadsBytes)
            assertEquals(6_144UL, beforeBreakdown.surahAudioBytes)
            assertTrue(
                "bayaan_data (${bundledMushafDb.length()}B) MUST be excluded from otherBytes (got ${beforeBreakdown.otherBytes})",
                beforeBreakdown.otherBytes < 16_384UL,
            )

            // Verify 5-segment summary categories match canonical Rust order.
            val beforeSummary = SafeStorageManager.loadUsageSummary(paths, engine, filesDir)
            assertEquals(
                listOf(
                    FfiStorageCategoryId.OTHER_APPS,
                    FfiStorageCategoryId.DOWNLOADS,
                    FfiStorageCategoryId.UPLOADS,
                    FfiStorageCategoryId.CACHE,
                    FfiStorageCategoryId.FREE,
                ),
                beforeSummary.categories.map { it.id },
            )

            // Seed sentinel user preference + player cache keys to verify bayaan_user.db stays intact while player cache keys clear.
            val now = System.currentTimeMillis()
            engine.setPreference("survival.sentinel", "intact", now)
            val playerCacheKeys = engine.storageClearPlayerCacheKeys()
            assertTrue("Rust must declare player cache keys to reset", playerCacheKeys.isNotEmpty())
            playerCacheKeys.forEach { key -> engine.setPreference(key, "cached-value", now) }

            // Execute IR-AND-002 Safe Clear Cache.
            val playerStopped = AtomicBoolean(false)
            val result = SafeStorageManager.safeClearCache(
                paths = paths,
                engine = engine,
                onStopAndResetPlayer = { playerStopped.set(true) },
            )

            assertTrue("Player stop/reset hook must run", playerStopped.get())
            assertTrue("Reclaimed bytes should be > 0", result.totalReclaimedBytes > 0L)
            assertTrue("Should clear player cache keys", result.clearedPlayerCacheKeys >= playerCacheKeys.size)
            playerCacheKeys.forEach { key ->
                assertNull("Player cache key '$key' must be deleted", engine.getPreference(key))
            }

            // Protected caches MUST survive 100% intact.
            assertTrue("sentry/event.json MUST survive", sentryEvent.isFile)
            assertTrue("io.sentry/session.json MUST survive", ioSentrySession.isFile)
            assertTrue("bayaan-car/artwork/1.png MUST survive", carArtwork.isFile)
            assertTrue("code_cache/jit.bin MUST survive", codeCache.isFile)
            assertTrue("androidx.work/work.db MUST survive", workDb.isFile)
            assertTrue("com.apple.nsurlsessiond/bg.dat MUST survive", nsUrlSession.isFile)

            // Bundled assets, user recitations, QCF fonts, SQLite translations, bayaan_user.db, and completed audio MUST survive.
            assertTrue("bayaan_data/databases/digital-khatt-v2.db MUST survive", bundledMushafDb.isFile)
            assertTrue("user-recitations/rec1.m4a MUST survive", userRecitation.isFile)
            assertTrue("001_alafasy.mp3 MUST survive clear cache", downloadedAudio.isFile)
            assertTrue("qcf-fonts/p1-v4.ttf MUST survive clear cache", qcfFont.isFile)
            assertTrue("SQLite/translations.db MUST survive clear cache", translationsDb.isFile)
            assertTrue("bayaan_user.db MUST survive clear cache", userDbFile.isFile)
            assertEquals("bayaan_user.db MUST remain queryable after clear cache", "intact", engine.getPreference("survival.sentinel"))

            // Stale caches and `.part` orphans MUST be deleted.
            assertFalse("stale-http/response.tmp MUST be cleared", staleHttp.exists())
            assertFalse("cache orphan .part MUST be cleared", staleCachePart.exists())
            assertFalse("docs orphan .part MUST be swept", staleDocsPart.exists())
        }
    }

    @Test
    fun safeRemoveAllDownloadsCancelsActiveWorkStopsAudioAndPreservesUserDataAndBundledAssets() = runBlocking {
        val sandboxRoot = tempFolder.newFolder("remove_downloads_sandbox")
        val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
        val cacheDir = File(sandboxRoot, "cache").apply { mkdirs() }
        val sqliteDir = File(filesDir, "SQLite").apply { mkdirs() }
        val bundledAssetsDir = File(filesDir, "bayaan_data").apply { mkdirs() }
        val userDbFile = File(filesDir, "bayaan_user.db")

        val bundledMushafDb = File(bundledAssetsDir, "databases/digital-khatt-v2.db").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(8_192) { 1 })
        }
        val userRecitation = File(filesDir, "user-recitations/my_take.m4a").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(4_096) { 2 })
        }
        val qcfFont = File(filesDir, "qcf-fonts/p1-v4.ttf").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(2_048) { 3 })
        }
        val stalePart = File(filesDir, "003_alafasy.mp3.part").apply {
            writeBytes(ByteArray(1_024) { 4 })
        }

        val paths = SafeStorageManager.buildPaths(
            filesDir = filesDir,
            cacheDir = cacheDir,
            sqliteDir = sqliteDir,
            bundledAssetsDir = bundledAssetsDir,
        )

        BayaanEngine.openFast(
            assetsDir = bundledAssetsDir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        ).use { engine ->
            engine.setPreference("remove.sentinel", "preserved", System.currentTimeMillis())

            val downloadsCancelled = AtomicBoolean(false)
            val audioStopped = AtomicBoolean(false)
            SafeStorageManager.safeRemoveAllDownloads(
                paths = paths,
                engine = engine,
                onCancelActiveDownloads = { downloadsCancelled.set(true) },
                onStopAndResetPlayer = { audioStopped.set(true) },
            )

            assertTrue("Active downloads hook must execute before file removal", downloadsCancelled.get())
            assertTrue("Audio stop/reset hook must execute before file removal", audioStopped.get())
            assertTrue("user-recitations MUST survive removeAllDownloads", userRecitation.isFile)
            assertTrue("bayaan_data MUST survive removeAllDownloads", bundledMushafDb.isFile)
            assertTrue("qcf-fonts MUST survive removeAllDownloads", qcfFont.isFile)
            assertTrue("bayaan_user.db MUST survive removeAllDownloads", userDbFile.isFile)
            assertEquals("preserved", engine.getPreference("remove.sentinel"))
            assertFalse("Stale .part orphan MUST be swept", stalePart.exists())
        }
    }

    @Test
    fun formatBytesLocalizedInterpolatesUnitTemplatesInEnglishAndArabicWithoutPlaceholders() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("storage_fmt_i18n"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nEn = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)

            val en256Kb = StorageCalculator.formatBytesLocalized(256UL * 1024UL, engine, i18nEn.strings.value)
            val en24Gb = StorageCalculator.formatBytesLocalized(24UL * 1024UL * 1024UL * 1024UL, engine, i18nEn.strings.value)
            assertEquals("256 KB", en256Kb)
            assertFalse("Must never leak literal {{value}} in EN", "{{value}}" in en256Kb)
            assertTrue("24 GB must format cleanly in EN (got: $en24Gb)", en24Gb.endsWith("GB") && "{{value}}" !in en24Gb)

            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val ar256Kb = StorageCalculator.formatBytesLocalized(256UL * 1024UL, engine, i18nAr.strings.value)
            val ar24Gb = StorageCalculator.formatBytesLocalized(24UL * 1024UL * 1024UL * 1024UL, engine, i18nAr.strings.value)
            assertFalse("Must never leak literal {{value}} in AR (got: $ar256Kb)", "{{value}}" in ar256Kb)
            assertFalse("Arabic bytes must not leak Latin KB (got: $ar256Kb)", "KB" in ar256Kb)
            assertTrue("Arabic 256 KB must contain Arabic-Indic digits (got: $ar256Kb)", "٢٥٦" in ar256Kb)
            assertFalse("Must never leak literal {{value}} in AR GB (got: $ar24Gb)", "{{value}}" in ar24Gb)
            assertFalse("Arabic GB must not leak Latin GB (got: $ar24Gb)", "GB" in ar24Gb)

            // Verify R2-MINOR-1: unmounted fallback resolves .kb / .mb / .gb accurately instead of falling back to "B".
            val unmounted = BayaanStrings.unmountedDefault()
            assertEquals("256 KB", StorageCalculator.formatBytesLocalized(256UL * 1024UL, engine, unmounted))
            assertTrue(
                "Unmounted MB fallback must end with MB",
                StorageCalculator.formatBytesLocalized(2UL * 1024UL * 1024UL, engine, unmounted).endsWith("MB"),
            )
            assertTrue(
                "Unmounted GB fallback must end with GB",
                StorageCalculator.formatBytesLocalized(24UL * 1024UL * 1024UL * 1024UL, engine, unmounted).endsWith("GB"),
            )
        }
    }

    @Test
    fun activeTafseerDownloadTitleLocalizesInArabicAndStopPlayerDispatchesSequentially() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("storage_tafseer_i18n"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val knownTask = DownloadTask(
                id = "tafseer_group:14",
                title = "Tafseer 14",
                subtitle = "1/114",
                category = StorageCategory.TRANSLATIONS,
                bytesDownloaded = 1024L,
                totalBytes = 4096L,
                state = DownloadState.RUNNING,
            )

            // Test Arabic while the shared Rust engine is set to AR (before switching it to EN).
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val arTitle = resolveLocalizedDownloadTaskTitle(knownTask, i18nAr.strings.value)
            assertFalse("Arabic active download title must not leak raw 'Tafseer' (got: $arTitle)", arTitle.contains("Tafseer"))
            assertTrue("Arabic tafseer 14 must resolve to Arabic name (got: $arTitle)", arTitle.contains("ابن كثير"))

            val unknownTask = knownTask.copy(id = "tafseer_group:custom-999", title = "Tafseer custom-999")
            val arFallbackTitle = resolveLocalizedDownloadTaskTitle(unknownTask, i18nAr.strings.value)
            assertFalse("Unknown tafseer in Arabic must never leak 'Tafseer' (got: $arFallbackTitle)", arFallbackTitle.contains("Tafseer"))
            assertTrue("Unknown tafseer in Arabic must use localized term (got: $arFallbackTitle)", arFallbackTitle.contains("تفسير"))

            // Verify A8 R3-MINOR-1: QCF V4 font and untitled Surah tasks localize cleanly in Arabic RTL without raw English leaks.
            val qcfTask = knownTask.copy(id = "qcf-v4:p12", title = "Mushaf Page 12", category = StorageCategory.MUSHAF)
            val arQcfTitle = resolveLocalizedDownloadTaskTitle(qcfTask, i18nAr.strings.value)
            assertFalse("Arabic QCF download must never leak 'Mushaf' or 'Page' (got: $arQcfTitle)", "Mushaf" in arQcfTitle || "Page" in arQcfTitle)
            assertTrue("Arabic QCF download must contain Arabic page label & ١٢ (got: $arQcfTitle)", "صفحة" in arQcfTitle && "١٢" in arQcfTitle)

            val untitledSurahTask = knownTask.copy(id = "surah:alafasy:002", title = "Surah 2", category = StorageCategory.AUDIO)
            val arSurahTitle = resolveLocalizedDownloadTaskTitle(untitledSurahTask, i18nAr.strings.value)
            assertFalse("Arabic untitled Surah download must never leak 'Surah' (got: $arSurahTitle)", "Surah" in arSurahTitle)
            assertEquals("سورة ٢", arSurahTitle)

            val namedSurahTask = knownTask.copy(id = "surah:alafasy:002", title = "سورة البقرة", category = StorageCategory.AUDIO)
            assertEquals("Already-localized Surah title must be preserved", "سورة البقرة", resolveLocalizedDownloadTaskTitle(namedSurahTask, i18nAr.strings.value))

            val i18nEn = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val enTitle = resolveLocalizedDownloadTaskTitle(knownTask, i18nEn.strings.value)
            assertEquals("Tafsir Ibn Kathir", enTitle)
            assertEquals("Mushaf · Page 12", resolveLocalizedDownloadTaskTitle(qcfTask, i18nEn.strings.value))
            assertEquals("Surah 2", resolveLocalizedDownloadTaskTitle(untitledSurahTask, i18nEn.strings.value))

            // Verify stopPlayerSequentially dispatches Stop -> MushafStop -> ClearQueue -> Dismiss in order.
            val dispatched = mutableListOf<AudioCommand>()
            val recordingBridge = object : PlayerBridge {
                override val uiState: StateFlow<PlayerUiState> = MutableStateFlow(PlayerUiState())
                override val miniPlayerState: StateFlow<MiniPlayerState> = MutableStateFlow(MiniPlayerState())
                override val activeVerseKey: StateFlow<VerseKey?> = MutableStateFlow(null)
                override fun dispatch(command: AudioCommand) {
                    dispatched.add(command)
                }
            }
            stopPlayerSequentially(recordingBridge)
            assertEquals(4, dispatched.size)
            assertEquals(AudioCommand.Stop, dispatched[0])
            assertEquals(AudioCommand.MushafStop, dispatched[1])
            assertTrue(dispatched[2] is AudioCommand.ClearQueue)
            assertEquals(AudioCommand.Dismiss, dispatched[3])
        }
    }

    // @ai-start
    private class RecordingPlayer(state: PlayerUiState = PlayerUiState()) : PlayerBridge {
        val dispatched = mutableListOf<AudioCommand>()
        override val uiState: StateFlow<PlayerUiState> = MutableStateFlow(state)
        override val miniPlayerState: StateFlow<MiniPlayerState> = MutableStateFlow(MiniPlayerState())
        override val activeVerseKey: StateFlow<VerseKey?> = MutableStateFlow(null)
        override fun dispatch(command: AudioCommand) {
            dispatched.add(command)
        }
    }

    private fun withSession(name: String, block: suspend (StagedRustSession) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session -> runBlocking { block(session) } }
    }

    @Test
    fun clearCacheResetsTimerSpeedAndRepeatBeforeStopping() = withSession("reset_order") { session ->
        val player = RecordingPlayer()
        resetPlayerForClearCache(player, session.nativeEngine.engine, session.repository, NoOpAudioFocusCoordinator())
        stopPlayerSequentially(player)
        // Speed and repeat are reset in the engine: an empty player ignores the commands for them.
        assertEquals(
            listOf(
                AudioCommand.SetSleepTimer(durationMs = null),
                AudioCommand.Stop,
                AudioCommand.MushafStop,
                AudioCommand.ClearQueue(),
                AudioCommand.Dismiss,
            ),
            player.dispatched,
        )
    }

    @Test
    fun clearCacheLeavesTheSpeedOfAMushafPlayerAloneWhenTheMainPlayerIsEmpty() =
        withSession("reset_mushaf") { session ->
            val player = RecordingPlayer(PlayerUiState(activeChannel = FfiAudioChannel.MUSHAF))
            resetPlayerForClearCache(player, session.nativeEngine.engine, session.repository, NoOpAudioFocusCoordinator())
            // No speed command reaches the player, which would set the Mushaf's own speed.
            assertEquals(listOf<AudioCommand>(AudioCommand.SetSleepTimer(durationMs = null)), player.dispatched)
        }

    // @ai-start
    @Test
    fun clearCacheResetsAndStopsThePlayerWhenThePreferencesCannotBeSaved() =
        withSession("reset_full_disk") { session ->
            val fullDisk = object : BayaanRepository by session.repository {
                override suspend fun updatePreferences(transform: (UserPreferences) -> UserPreferences) =
                    throw java.io.IOException("No space left on device")
            }
            val focus = NoOpAudioFocusCoordinator()
            var transitions = 0
            focus.registerTransitionListener { transitions += 1 }
            val player = RecordingPlayer()

            resetPlayerForClearCache(player, session.nativeEngine.engine, fullDisk, focus)
            stopPlayerSequentially(player)

            assertEquals("the engine is reset", 1, transitions)
            assertEquals(AudioCommand.ClearQueue(), player.dispatched[3])
        }
    // @ai-end

    @Test
    fun clearCacheResetsAnEmptyPlayerAndTheScreenFollows() = withSession("reset_empty") { session ->
        val focus = NoOpAudioFocusCoordinator()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        val controller = BayaanPlaybackController(
            repository = session.repository,
            ambientMixer = AmbientAudioMixer(
                context = ApplicationProvider.getApplicationContext(),
                dispatcher = Dispatchers.Unconfined,
                assetsRootDir = session.assetsDir,
            ),
            scope = scope,
            audioFocusCoordinator = focus,
            ioDispatcher = Dispatchers.Unconfined,
        )
        try {
            val track = AudioTrack(
                id = "main-surah-1",
                source = AudioSourceKind.MAIN,
                title = "Surah 1",
                subtitle = "",
                artist = "Reciter",
                url = "https://example.invalid/001.mp3",
                durationMs = 45_000L,
                surah = 1,
                ayah = 1,
                reciterId = "alafasy",
                rewayahId = "alafasy-hafs",
            )
            val load = AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track))
            suspend fun choose() {
                controller.dispatchSuspending(load)
                controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
                controller.dispatchSuspending(AudioCommand.SetRepeatMode(RepeatMode.ALL))
                assertEquals(1.5f, controller.uiState.value.playbackRate, 0f)
                assertEquals(RepeatMode.ALL, controller.uiState.value.repeatMode)
            }
            fun assertDefaults() {
                assertEquals(1f, controller.uiState.value.playbackRate, 0f)
                assertEquals(RepeatMode.OFF, controller.uiState.value.repeatMode)
            }
            suspend fun reset() =
                resetPlayerForClearCache(controller, session.nativeEngine.engine, session.repository, focus)

            // With a queue loaded the screen follows at once.
            choose()
            reset()
            assertDefaults()

            // An empty player ignores speed and repeat commands: the next queue must not get the old ones.
            choose()
            controller.dispatchSuspending(AudioCommand.Dismiss)
            reset()
            controller.dispatchSuspending(load)
            assertDefaults()
            assertEquals(1f, session.repository.observeAppSettings().value.playbackSpeed, 0f)
            assertEquals(RepeatMode.OFF, PlaybackSessionStore(session.repository, Dispatchers.Unconfined).repeatMode())
        } finally {
            controller.release()
            scope.cancel()
        }
    }

    @Test
    fun removingAllDownloadsCancelsSurahJobsTheAppNoLongerLists() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        WorkManagerTestInitHelper.initializeTestWorkManager(context)
        val scheduler = WorkManagerDownloadScheduler(context)
        val dir = tempFolder.newFolder("queued_work")
        fun enqueue(taskId: String, kind: DownloadKind) = scheduler.enqueue(
            spec = DownloadSpec(
                taskId = taskId,
                kind = kind,
                url = "https://example.invalid/$taskId",
                partPath = File(dir, "$taskId.part").absolutePath,
                finalPath = File(dir, taskId).absolutePath,
                relativePath = taskId,
                expectedBytes = null,
                expectedSha256 = null,
                allowCellular = true,
                metadataJson = "{}",
            ),
            title = taskId,
            requireUnmetered = false,
        )
        enqueue("surah:alafasy:2", DownloadKind.SURAH_AUDIO)
        enqueue("translation:en", DownloadKind.TRANSLATION)
        fun stateOf(taskId: String) = WorkManager.getInstance(context)
            .getWorkInfosForUniqueWork(AssetDownloadWorker.uniqueWorkName(taskId))
            .get()
            .single()
            .state

        cancelQueuedSurahDownloads(context)

        assertEquals(WorkInfo.State.CANCELLED, stateOf("surah:alafasy:2"))
        assertEquals(WorkInfo.State.ENQUEUED, stateOf("translation:en"))
    }
    // @ai-end
}
