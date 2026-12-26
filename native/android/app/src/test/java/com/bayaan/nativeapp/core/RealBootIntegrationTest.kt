package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.data.download.DownloadWorkerBridge
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.settings.DownloadState
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI integration tests verifying Android's thin Kotlin runtime against the real
 * compiled Rust `libbayaan_ffi.so`:
 * - Phased cold boot: `BayaanEngine.openFast` -> `BayaanEngineObserver` -> `hydrateBackground`
 * - Persistent WAL `UserDb` settings (`getAppSettings` / `updateAppSettings`) across reopen
 * - 14 canonical Reading Themes (`getReadingThemes()`)
 * - 100% Rust-backed `bayaan-i18n` (`en`/`ar` parity, CLDR plurals, localized numbers)
 * - Rust `DownloadCoordinator` + [BayaanDownloadExecutor] + [BayaanDownloadsBridge]
 */
@OptIn(ExperimentalCoroutinesApi::class)
class RealBootIntegrationTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @After
    fun tearDown() {
        DownloadWorkerBridge.bridge = null
    }

    private class RecordingWorkScheduler : DownloadWorkScheduler {
        val enqueued = CopyOnWriteArrayList<DownloadSpec>()
        val cancelled = CopyOnWriteArrayList<String>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueued += spec
        }

        override fun cancel(taskId: String) {
            cancelled += taskId
        }
    }

    @Test
    fun openFastThenHydrateBackgroundEmitsObserverEventsAndHydratesThemesAndI18n() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val assetsDir = tempFolder.newFolder("bayaan_data")
        val userDbFile = File(tempFolder.root, "bayaan_user.db")

        val rawEngine = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val engine = UniFfiBayaanNativeEngine(
            initialEngine = rawEngine,
            assetsRootDir = assetsDir,
        )

        val observedEvents = CopyOnWriteArrayList<FfiEngineEvent>()
        val collector = launch(dispatcher) {
            engine.engineEvents.collect { observedEvents += it }
        }

        try {
            // Phase 1: openFast succeeds immediately without blocking on full asset DBs.
            assertFalse(engine.isHydrated.value)
            assertTrue(engine.coreVersion().isNotBlank())
            assertEquals(TOTAL_SURAHS, engine.getSurahs().size)
            assertEquals(42, engine.getPageForVerse(VerseKey(2, 255), MushafScript.MADANI_1421))
            assertEquals(582, engine.getPageForJuz(30, MushafScript.MADANI_1421))
            assertTrue(engine.isValidMushafPage(MushafScript.MADANI_1421, TOTAL_MUSHAF_PAGES))
            assertFalse(engine.isValidMushafPage(MushafScript.MADANI_1421, TOTAL_MUSHAF_PAGES + 1))

            // 14 canonical Reading Themes (7 light + 7 dark) are available immediately in Phase 1.
            val themeDefs = engine.getReadingThemes()
            val catalog = ReadingThemeCatalog.fromFfi(themeDefs)
            assertEquals(14, catalog.all.size)
            assertEquals(7, catalog.lightThemes.size)
            assertEquals(7, catalog.darkThemes.size)
            assertEquals("dark-sepia", catalog.counterpartOf(requireNotNull(catalog.byId("parchment"))).id)

            // Phase 1 Rust bayaan-i18n (en / ar) works immediately with embedded locales.
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
            )
            assertEquals("6,236", i18n.strings.value.formatNumber(6236))
            i18n.setLanguage(LanguageCode.AR, syncSystemLocale = false)
            assertEquals("٦٬٢٣٦", i18n.strings.value.formatNumber(6236))
            assertTrue(i18n.strings.value.isRtl)
            assertFalse(i18n.strings.value.allowsLetterSpacing)

            // Phase 2: hydrateBackground completes cooperatively and emits AssetsHydrated.
            val cancelToken = FfiCancellationToken()
            val report = engine.hydrateBackground(cancelToken)
            assertNotNull(report)
            assertTrue(engine.isHydrated.value)
            assertTrue(
                "Expected FfiEngineEvent.AssetsHydrated via BayaanEngineObserver, got $observedEvents",
                observedEvents.any { it is FfiEngineEvent.AssetsHydrated },
            )

            // Reloading assetsDir in-place preserves live UserDb & observer wiring.
            val reloaded = engine.reloadAssetsDir(null)
            assertNotNull(reloaded)
            assertTrue(engine.isHydrated.value)
        } finally {
            collector.cancel()
            engine.close()
        }
    }

    @Test
    fun userDbAppSettingsBookmarksNotesAndHighlightsPersistAcrossEngineReopen() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val assetsDir = tempFolder.newFolder("bayaan_persist_data")
        val userDbFile = File(tempFolder.root, "persist_user.db")

        // Session 1: mutate settings, bookmarks, notes, highlights, and last read page via RustBayaanRepository.
        val engine1 = UniFfiBayaanNativeEngine(
            initialEngine = BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
            assetsRootDir = assetsDir,
        )
        val observedDomains = CopyOnWriteArrayList<FfiUserDataDomain>()
        val eventCollector = launch(dispatcher) {
            engine1.engineEvents.collect { event ->
                if (event is FfiEngineEvent.UserDataChanged) {
                    observedDomains.addAll(event.domains)
                }
            }
        }
        try {
            val repo1 = RustBayaanRepository(
                nativeEngine = engine1,
                documentsDir = tempFolder.root,
                ioDispatcher = dispatcher,
                scope = backgroundScope,
            )

            val patched = repo1.updateAppSettings(
                appSettingsPatch(
                    language = FfiLanguageCode.AR,
                    readingThemeId = "parchment",
                    darkReadingThemeId = "oled",
                    mushafScript = FfiMushafScript.MADANI1421,
                    rewayah = FfiRewayahId.WARSH,
                    tajweedEnabled = true,
                    keepScreenAwake = true,
                    arabicFontScale = 1.25f,
                    playbackSpeed = 1.5f,
                    hapticsEnabled = false,
                    analyticsConsent = false,
                ),
            )
            assertEquals(FfiLanguageCode.AR, patched.language)
            assertEquals("parchment", patched.readingThemeId)
            assertEquals("oled", patched.darkReadingThemeId)
            assertEquals(FfiRewayahId.WARSH, patched.rewayah)
            assertTrue(patched.tajweedEnabled)
            assertTrue(patched.keepScreenAwake)
            assertEquals(1.25f, patched.arabicFontScale, 0.001f)
            assertEquals(1.5f, patched.playbackSpeed, 0.001f)
            assertFalse(patched.hapticsEnabled)
            assertFalse(patched.analyticsConsent)

            assertTrue(repo1.toggleBookmark(VerseKey(2, 255), pageNumber = 42, label = "Ayat al-Kursi"))
            val savedNote = repo1.saveNote(VerseKey(2, 255), body = "Tadabbur reflection", tags = listOf("tawheed"))
            assertEquals("Tadabbur reflection", savedNote.body)
            val savedHighlight = repo1.setHighlight(VerseKey(2, 255), colorHex = "#FFF3B0")
            assertEquals("#FFF3B0", savedHighlight?.colorHex)
            repo1.setLastReadPage(293)

            assertTrue(repo1.whatsNewShouldShow("2.4.0"))
            repo1.whatsNewMarkSeen("2.4.0")
            assertFalse(repo1.whatsNewShouldShow("2.4.0"))

            assertTrue(
                "Expected UserDataChanged(SETTINGS) via BayaanEngineObserver, got $observedDomains",
                FfiUserDataDomain.SETTINGS in observedDomains,
            )
        } finally {
            eventCollector.cancel()
            engine1.close()
        }

        // Session 2: reopen the exact same SQLite WAL userDbPath and confirm 100% persistence.
        val engine2 = UniFfiBayaanNativeEngine(
            initialEngine = BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
            assetsRootDir = assetsDir,
        )
        try {
            val repo2 = RustBayaanRepository(
                nativeEngine = engine2,
                documentsDir = tempFolder.root,
                ioDispatcher = dispatcher,
                scope = backgroundScope,
            )

            val snap = repo2.observeAppSettings().value
            assertEquals(FfiLanguageCode.AR, snap.language)
            assertEquals("parchment", snap.readingThemeId)
            assertEquals("oled", snap.darkReadingThemeId)
            assertEquals(FfiRewayahId.WARSH, snap.rewayah)
            assertTrue(snap.tajweedEnabled)
            assertTrue(snap.keepScreenAwake)
            assertEquals(1.25f, snap.arabicFontScale, 0.001f)
            assertEquals(1.5f, snap.playbackSpeed, 0.001f)
            assertFalse(snap.hapticsEnabled)
            assertFalse(snap.analyticsConsent)

            val bookmarks = repo2.observeBookmarks().first()
            assertEquals(1, bookmarks.size)
            assertEquals(VerseKey(2, 255), bookmarks.first().verseKey)
            assertEquals("Ayat al-Kursi", bookmarks.first().label)

            val notes = repo2.observeNotes().first()
            assertEquals(1, notes.size)
            assertEquals("Tadabbur reflection", notes.first().body)

            val highlights = repo2.observeHighlights().first()
            assertEquals(1, highlights.size)
            assertEquals("#FFF3B0", highlights.first().colorHex)

            assertEquals(293, repo2.getLastReadPage())
            assertFalse(repo2.whatsNewShouldShow("2.4.0"))
        } finally {
            engine2.close()
        }
    }

    @Test
    fun downloadsBridgeDelegatesPlanningToRustDownloadCoordinator() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        val docsDir = tempFolder.newFolder("docs")
        val cacheDir = tempFolder.newFolder("cache")
        val scheduler = RecordingWorkScheduler()
        val http = OkHttpClient.Builder()
            .connectTimeout(2, TimeUnit.SECONDS)
            .readTimeout(2, TimeUnit.SECONDS)
            .build()

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler,
                okHttpClient = http,
                engineEvents = engine.engineEvents,
                ioDispatcher = dispatcher,
                scope = scope,
            )
            val bridge = BayaanDownloadsBridge(
                downloadExecutor = executor,
                nativeEngine = engine,
                wifiOnlyProvider = { false },
                scope = scope,
            )

            // Translation edition delegates planning straight to Rust DownloadCoordinator.
            bridge.enqueueEdition("en.sahih")
            assertEquals(1, scheduler.enqueued.size)
            assertEquals(DownloadKind.TRANSLATION, scheduler.enqueued.first().kind)
            assertTrue(scheduler.enqueued.first().url.startsWith("https://"))
            assertEquals(1, bridge.tasks.value.size)
            assertEquals(DownloadState.QUEUED, bridge.tasks.value.first().state)

            // Pause -> Resume -> Cancel round-trip via Rust DownloadCoordinator.
            val taskId = bridge.tasks.value.first().id
            bridge.pause(taskId)
            assertEquals(DownloadState.PAUSED, bridge.tasks.value.first().state)

            bridge.resume(taskId)
            assertEquals(DownloadState.QUEUED, bridge.tasks.value.first().state)

            bridge.cancel(taskId)
            assertTrue(bridge.tasks.value.isEmpty())
            assertTrue(taskId in scheduler.cancelled)
            bridge.close()
            executor.close()
        }
    }

    @Test
    fun undispatchedObserverNeverDropsAssetsHydratedOnRealMultiThreadedDispatcher() = runBlocking {
        val pool = Executors.newFixedThreadPool(4)
        val multiThreadedDispatcher = pool.asCoroutineDispatcher()
        try {
            repeat(25) { iteration ->
                val assetsDir = tempFolder.newFolder("mt_assets_$iteration")
                val userDbFile = File(tempFolder.root, "mt_user_$iteration.db")
                val engine = UniFfiBayaanNativeEngine(
                    initialEngine = BayaanEngine.openFast(
                        assetsDir = assetsDir.absolutePath,
                        userDbPath = userDbFile.absolutePath,
                        initialLanguage = FfiLanguageCode.EN,
                        memoryTier = FfiMemoryTier.STANDARD4_GB,
                    ),
                    assetsRootDir = assetsDir,
                )
                val appScope = CoroutineScope(SupervisorJob() + multiThreadedDispatcher)
                val hydratedEvent = CompletableDeferred<FfiEngineEvent.AssetsHydrated>()
                val i18n = BayaanLocalizationController(
                    rustBridge = UniFfiRustI18nBridge { engine.engine },
                    initialLanguage = LanguageCode.EN,
                )
                val initialStrings = i18n.strings.value
                try {
                    // Exact BayaanApplication.onCreate pattern: UNDISPATCHED collector registers slot
                    // synchronously before concurrent Phase 2 hydration launches on multi-threaded IO.
                    appScope.launch(start = CoroutineStart.UNDISPATCHED) {
                        engine.engineEvents.collect { event ->
                            if (event is FfiEngineEvent.AssetsHydrated) {
                                i18n.reloadCurrentLanguage()
                                hydratedEvent.complete(event)
                            }
                        }
                    }

                    val hydrationJob = appScope.launch {
                        engine.hydrateBackground(FfiCancellationToken())
                    }

                    val delivered = withTimeout(5_000L) { hydratedEvent.await() }
                    hydrationJob.join()
                    assertNotNull(delivered)
                    assertTrue(engine.isHydrated.value)
                    assertTrue(
                        "Expected post-hydration reloadCurrentLanguage to publish a fresh BayaanStrings snapshot on iter=$iteration",
                        i18n.strings.value !== initialStrings,
                    )
                } finally {
                    appScope.cancel()
                    engine.close()
                }
            }
        } finally {
            multiThreadedDispatcher.close()
            pool.shutdownNow()
        }
    }
}
