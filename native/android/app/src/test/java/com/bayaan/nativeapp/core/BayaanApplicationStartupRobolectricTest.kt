// @ai-generated
package com.bayaan.nativeapp.core

import android.content.ComponentName
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteFullException
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Looper
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import androidx.work.Configuration
import androidx.work.Constraints
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.impl.WorkManagerImpl
import androidx.work.testing.WorkManagerTestInitHelper
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.analytics.AnalyticsHttpTransport
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.data.bootstrap.AssetBootstrapManager
import com.bayaan.nativeapp.data.bootstrap.AssetCategory
import com.bayaan.nativeapp.data.bootstrap.AssetEntry
import com.bayaan.nativeapp.data.bootstrap.AssetSource
import com.bayaan.nativeapp.data.bootstrap.BayaanDataPaths
import com.bayaan.nativeapp.data.bootstrap.BootstrapPhase
import com.bayaan.nativeapp.data.bootstrap.BundledAssetManifest
import com.bayaan.nativeapp.data.download.AssetDownloadWorker
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import java.io.File
import java.io.FileNotFoundException
import java.io.InputStream
import java.time.Duration
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config

/** Recovery of [BayaanApplication] from a failed start, and what it does with pending downloads. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanApplicationStartupRobolectricTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadEmptyComposeRule()

    @After
    fun tearDown() {
        runCatching { ApplicationProvider.getApplicationContext<BayaanApplication>().shutdown() }
    }

    private fun waitUntil(timeoutMs: Long = 10_000L, predicate: () -> Boolean): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        val mainLooper = Shadows.shadowOf(Looper.getMainLooper())
        while (System.currentTimeMillis() < deadline) {
            mainLooper.idle()
            runCatching { composeRule.mainClock.advanceTimeBy(16L) }
            runCatching { composeRule.waitForIdle() }
            if (predicate()) return true
            mainLooper.idleFor(Duration.ofMillis(16L))
            Thread.sleep(15L)
        }
        return predicate()
    }

    private fun isDisplayed(tag: String): Boolean = runCatching {
        composeRule.onNodeWithTag(tag).assertIsDisplayed()
        true
    }.getOrDefault(false)

    @Test
    @Config(sdk = [34], application = UnreadableUserDbApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun userDatabaseThatCannotOpenShowsTheErrorScreenAndRetryStartsTheApp() {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<UnreadableUserDbApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())
        assertNotNull(app.startupError)
        val recording = File(app.filesDir, "user-recitations/mine.m4a").apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(16))
        }

        val controller = Robolectric.buildActivity(
            MainActivity::class.java,
            Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://quran/2/255")),
        ).setup()
        assertTrue(waitUntil { isDisplayed("app_error_screen") })
        composeRule.onNodeWithTag("app_error_title").assertTextEquals("Couldn't open your library")
        assertTrue(isDisplayed("app_error_message"))
        assertTrue(isDisplayed("app_error_retry_button"))
        app.onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_COMPLETE)
        assertTrue("The unreadable file must stay as it is", app.userDbPath.isDirectory)
        assertTrue(recording.isFile)

        assertTrue(app.userDbPath.deleteRecursively())
        controller.recreate()
        assertNull(app.startupError)
        assertFalse(app.isBlockingUpgradeStartup())
        assertTrue(
            "Expected the launch link to open after the retry, got ${controller.get().lastObservedRoute}",
            waitUntil { BayaanRoutes.routeBase(controller.get().lastObservedRoute) == "mushaf" },
        )
        assertTrue(recording.isFile)
        controller.pause().stop().destroy()
    }

    @Test
    @Config(sdk = [34], application = FullDiskOnceApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun failedUnpackIsExplainedInTheReaderAndRetryReloadsTheData() {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<FullDiskOnceApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())
        assertTrue(waitUntil { app.mushafDataUnavailable.value })
        assertEquals(BootstrapPhase.ERROR, app.assetBootstrapManager.state.value.phase)

        val controller = Robolectric.buildActivity(
            MainActivity::class.java,
            Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://mushaf?page=5")),
        ).setup()
        assertTrue(waitUntil { isDisplayed("app_error_retry_button") })
        composeRule.onNodeWithTag("app_error_title").assertTextEquals("Couldn't load the mushaf")

        val reloads = AtomicInteger(0)
        val scope = CoroutineScope(Dispatchers.Unconfined)
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            app.nativeEngine.engineEvents.collect { event ->
                if (event is FfiEngineEvent.AssetsHydrated) reloads.incrementAndGet()
            }
        }
        app.hasFreeSpace = true
        composeRule.onNodeWithTag("app_error_retry_button").performClick()
        assertTrue(
            "Expected the retry to unpack and reload, got ${app.assetBootstrapManager.state.value}",
            waitUntil { app.assetBootstrapManager.state.value.isReady && reloads.get() > 0 },
        )
        assertFalse(app.mushafDataUnavailable.value)
        scope.cancel()
        controller.pause().stop().destroy()
    }

    @Test
    @Config(sdk = [34], application = CoreFitsOnlyApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun coreFilesUnpackedBeforeTheDiskFilledUpAreLoadedInTheSameSession() {
        val app = ApplicationProvider.getApplicationContext<CoreFitsOnlyApplication>()
        assertTrue(waitUntil { app.assetBootstrapManager.state.value.phase == BootstrapPhase.ERROR })
        assertTrue(
            "Expected Rust to look for the files again, got ${app.nativeEngine.assetStatus()}",
            waitUntil { app.nativeEngine.assetStatus().localesLoaded },
        )
    }

    @Test
    @Config(sdk = [34], application = AnalyticsRecordingApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun playerAndDownloadsReportToAnalytics() {
        val app = ApplicationProvider.getApplicationContext<AnalyticsRecordingApplication>()
        assertSame(app.analyticsCoordinator.listenTracker, app.playbackController.listenTracker)
        assertSame(app.analyticsCoordinator.events, app.playbackController.analyticsEvents)

        app.nativeEngine.engine.analyticsSetConsent(true)
        app.analyticsCoordinator.hydrateConsentFromRust()
        val target = File(app.filesDir, "002_reciter.mp3")
        val spec = DownloadSpec(
            taskId = "surah:reciter:002",
            kind = DownloadKind.SURAH_AUDIO,
            url = "https://example.com/002.mp3",
            partPath = "${target.absolutePath}.part",
            finalPath = target.absolutePath,
            relativePath = target.name,
            expectedBytes = null,
            expectedSha256 = null,
            allowCellular = true,
            metadataJson = """{"reciter_id":"reciter","surah":2}""",
        )
        app.downloadExecutor.ensureTaskRegistered(spec)
        app.downloadExecutor.onWorkerStarted(spec.taskId)
        File(spec.partPath).writeBytes(ByteArray(16))
        app.downloadExecutor.onWorkerStaged(spec.taskId, 16L)
        app.analyticsCoordinator.flush()

        val sent = app.postedPayloads.joinToString("\n")
        assertTrue(sent, sent.contains("\"event\":\"download_completed\""))
        assertTrue(sent, sent.contains("\"file_size_bytes\":16"))
    }

    @Test
    fun workManagerThatCannotOpenItsDatabaseDoesNotEndTheProcess() {
        val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
        val folder = File(app.cacheDir, "full-disk")
        // A directory in place of the database fails like a full disk does. Were it empty, it would be deleted.
        File(folder, "androidx.work.workdb/file").mkdirs()
        val context = object : ContextWrapper(app) {
            override fun getApplicationContext(): Context = this
            override fun getNoBackupFilesDir(): File = folder
        }
        val handler = app.workManagerConfiguration.initializationExceptionHandler
        assertNotNull("Without a handler WorkManager throws on its own thread and ends the process", handler)
        val handled = CopyOnWriteArrayList<Throwable>()
        WorkManagerImpl(
            context,
            Configuration.Builder()
                .setInitializationExceptionHandler { err ->
                    handler!!.accept(err)
                    handled += err
                }
                .build(),
        )
        assertTrue(waitUntil(timeoutMs = 30_000L) { handled.isNotEmpty() })

        val startup = app.packageManager.getProviderInfo(
            ComponentName(app, "androidx.startup.InitializationProvider"),
            PackageManager.GET_META_DATA,
        )
        assertFalse(
            "The default start would ignore the app's configuration",
            startup.metaData.containsKey("androidx.work.WorkManagerInitializer"),
        )
    }

    @Test
    fun aDiskThatFillsUpWhileWorkManagerWritesDoesNotEndTheProcess() {
        val tasks = ApplicationProvider.getApplicationContext<BayaanApplication>().workManagerConfiguration.taskExecutor
        val uncaught = CopyOnWriteArrayList<Throwable>()
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { _, err -> uncaught += err }
        try {
            tasks.execute { throw SQLiteFullException("database or disk is full") }
            tasks.execute { throw IllegalStateException("a mistake") }
            assertTrue(waitUntil(timeoutMs = 10_000L) { uncaught.isNotEmpty() })
            val done = CountDownLatch(8)
            repeat(8) { tasks.execute { done.countDown() } }
            assertTrue(done.await(10, TimeUnit.SECONDS))
            assertEquals("Only other errors stay visible", listOf("a mistake"), uncaught.map { it.message })
        } finally {
            Thread.setDefaultUncaughtExceptionHandler(before)
        }
    }

    @Test
    fun orphanSweepKeepsPartialFilesWhileDownloadsAreQueued() {
        val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
        WorkManagerTestInitHelper.initializeTestWorkManager(app)
        val workManager = WorkManager.getInstance(app)
        val waitingForNetwork = OneTimeWorkRequestBuilder<AssetDownloadWorker>()
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .addTag(AssetDownloadWorker.WORK_TAG_ALL)
            .build()
        workManager.enqueue(waitingForNetwork).result.get()
        val part = File(app.filesDir, "002_queued.mp3.part").apply { writeBytes(ByteArray(64)) }

        app.sweepOrphanedDownloads()
        assertTrue("A queued download resumes from its .part file", part.isFile)

        workManager.cancelAllWorkByTag(AssetDownloadWorker.WORK_TAG_ALL).result.get()
        app.sweepOrphanedDownloads()
        assertFalse("With nothing queued the .part file is an orphan", part.exists())
    }

    @Test
    fun translationDownloadsDoNotWaitForWifi() {
        val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
        WorkManagerTestInitHelper.initializeTestWorkManager(app)
        val workManager = WorkManager.getInstance(app)

        app.downloadsController.enqueueEdition("en.sahih")

        fun queued() = workManager.getWorkInfosByTag(AssetDownloadWorker.WORK_TAG_ALL).get()
        assertTrue(waitUntil { queued().isNotEmpty() })
        val asked = queued().map { requireNotNull(it.constraints.requiredNetworkRequest) }
        assertTrue(asked.none { it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) })
    }
}

/** Puts a directory where the user database belongs, so SQLite cannot open it. */
class UnreadableUserDbApplication : BayaanApplication() {
    val userDbPath: File get() = File(filesDir, "bayaan_user.db")

    override fun onCreate() {
        userDbPath.mkdirs()
        super.onCreate()
    }
}

/** Records the analytics events it would send. */
class AnalyticsRecordingApplication : BayaanApplication() {
    val postedPayloads = CopyOnWriteArrayList<String>()

    override fun createAnalyticsCoordinator(): BayaanAnalyticsCoordinator = BayaanAnalyticsCoordinator(
        engineProvider = { nativeEngine.engine },
        buildAnalyticsEnabled = true,
        postHogApiKey = "phc_wiring_test",
        sentryDsn = "",
        transport = AnalyticsHttpTransport { _, _, _, body ->
            postedPayloads += body.toString(Charsets.UTF_8)
            200
        },
        ioDispatcher = Dispatchers.Unconfined,
        watchdogDispatcher = Dispatchers.Unconfined,
        enablePeriodicPostHogFlush = false,
    )
}

/** Reports no free storage until [hasFreeSpace] is set. */
class FullDiskOnceApplication : BayaanApplication() {
    @Volatile
    var hasFreeSpace: Boolean = false

    override fun createAssetBootstrapManager(): AssetBootstrapManager = AssetBootstrapManager(
        paths = BayaanDataPaths(rootDir = File(filesDir, BayaanDataPaths.ROOT_DIR_NAME), documentsDir = filesDir),
        assetSource = InMemoryAssetSource(mapOf("audio/clip.bin" to byteArrayOf(1))),
        storageChecker = { if (hasFreeSpace) Long.MAX_VALUE else 0L },
    )
}

/** Has room for the core files but not for the optional ones that are unpacked after them. */
class CoreFitsOnlyApplication : BayaanApplication() {
    override fun createAssetBootstrapManager(): AssetBootstrapManager {
        val manifest = BundledAssetManifest(
            bundleVersion = 1,
            entries = listOf(
                AssetEntry(relativePath = CORE_FILE, category = AssetCategory.LOCALES),
                AssetEntry(relativePath = OPTIONAL_FILE, category = AssetCategory.DATA, required = false),
            ),
        )
        val storageChecks = AtomicInteger(0)
        return AssetBootstrapManager(
            paths = BayaanDataPaths(rootDir = File(filesDir, BayaanDataPaths.ROOT_DIR_NAME), documentsDir = filesDir),
            assetSource = InMemoryAssetSource(
                mapOf(
                    AssetBootstrapManager.MANIFEST_ASSET_PATH to
                        Json.encodeToString(BundledAssetManifest.serializer(), manifest).toByteArray(),
                    CORE_FILE to "{}".toByteArray(),
                    OPTIONAL_FILE to byteArrayOf(1),
                ),
            ),
            storageChecker = { if (storageChecks.incrementAndGet() == 1) Long.MAX_VALUE else 0L },
        )
    }

    private companion object {
        const val CORE_FILE = "locales/placeholder.json"
        const val OPTIONAL_FILE = "data/optional.bin"
    }
}

private class InMemoryAssetSource(private val files: Map<String, ByteArray>) : AssetSource {
    override fun list(path: String): List<String> = files.keys
        .filter { it.startsWith("$path/") }
        .map { it.removePrefix("$path/").substringBefore('/') }
        .distinct()

    override fun open(path: String): InputStream =
        files[path]?.inputStream() ?: throw FileNotFoundException(path)

    override fun exists(path: String): Boolean = path in files
}
