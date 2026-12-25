// @ai-generated
package com.bayaan.nativeapp.shell

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiAdhkarPlayAllItem
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.analytics.AnalyticsHttpTransport
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.createMainThreadEmptyComposeRule
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.migration.AndroidMigrationRequirement
import com.bayaan.nativeapp.ui.adhkar.AdhkarBackend
import com.bayaan.nativeapp.ui.adhkar.AdhkarPlaybackCoordinator
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionJson
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import com.bayaan.nativeapp.ui.adhkar.RustAdhkarBackend
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import java.io.File
import java.time.Duration
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowToast

/** What [MainActivity] restores, how it opens shared links, and the lifecycle events it reports. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
class MainActivityRestoreAndLinksRobolectricTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadEmptyComposeRule()

    @After
    fun tearDown() {
        runCatching { ApplicationProvider.getApplicationContext<BayaanApplication>().shutdown() }
    }

    private fun <T : BayaanApplication> preparedApp(): T {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<T>()
        app.attachPlayerBridge(InMemoryPlayerBridge())
        return app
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

    private fun viewIntent(uri: String) = Intent(Intent.ACTION_VIEW, Uri.parse(uri))

    @Test
    fun linkWithThemeHintKeepsTheUsersAppearance() {
        val app = preparedApp<BayaanApplication>()
        app.settingsBridge.update { it.copy(appearanceMode = AppearanceMode.DARK) }
        runBlocking { app.settingsBridge.awaitPendingWrites() }

        val controller = Robolectric.buildActivity(
            MainActivity::class.java,
            viewIntent("https://app.thebayaan.com/quran/2/255?theme=light"),
        ).setup()
        val activity = controller.get()
        assertTrue(
            "Expected the reader to open, got ${activity.lastObservedRoute}",
            waitUntil {
                BayaanRoutes.routeBase(activity.lastObservedRoute) == "mushaf" &&
                    activity.peekPendingDeepLink() == null
            },
        )
        runBlocking { app.settingsBridge.awaitPendingWrites() }
        assertEquals(AppearanceMode.DARK, app.settingsBridge.state.value.appearanceMode)
        controller.pause().stop().destroy()
    }

    @Test
    fun surahLinkWithoutAyahAsksForThePageAndFlashesNoVerse() {
        preparedApp<BayaanApplication>()
        val controller = Robolectric.buildActivity(MainActivity::class.java, viewIntent("bayaan://quran/18")).create()
        assertTrue(waitUntil { controller.get().peekPendingDeepLink() != null })
        assertEquals(DeepLinkTarget.MushafPage(page = 293, surah = 18), controller.get().peekPendingDeepLink())
        controller.destroy()
    }

    @Test
    fun verseLinkStillNamesItsVerse() {
        preparedApp<BayaanApplication>()
        val controller = Robolectric.buildActivity(MainActivity::class.java, viewIntent("bayaan://quran/18/10")).create()
        val target = controller.get().peekPendingDeepLink() as DeepLinkTarget.QuranVerse
        assertEquals(VerseKey(18, 10), target.verseKey)
        controller.destroy()
    }

    @Test
    fun mushafLinkStillRestoresItsRewayah() {
        preparedApp<BayaanApplication>()
        val controller = Robolectric.buildActivity(
            MainActivity::class.java,
            viewIntent("bayaan://mushaf?surah=1&ayah=7&rewayah=warsh"),
        ).create()
        val target = controller.get().peekPendingDeepLink() as DeepLinkTarget.QuranVerse
        assertEquals(RewayahId.WARSH, target.rewayah)
        controller.destroy()
    }

    @Test
    fun savedUiStateIsDroppedAfterProcessDeathAndTheReaderComesFromTheColdRestore() {
        val app = preparedApp<BayaanApplication>()
        val first = Robolectric.buildActivity(MainActivity::class.java, viewIntent("bayaan://mushaf?page=50")).setup()
        first.get().savedStateRegistry.registerSavedStateProvider(PROBE_KEY) { Bundle() }
        assertTrue(
            "Expected the reader to be recorded as the last screen",
            waitUntil { app.repository.observeAppSettings().value.lastScreenWasMushaf },
        )
        val saved = Bundle()
        first.pause().stop().saveInstanceState(saved).destroy()

        // A new controller has no non-configuration instance, like the first Activity of a process.
        val second = Robolectric.buildActivity(MainActivity::class.java).create(saved)
        assertNull(second.get().savedStateRegistry.consumeRestoredStateForKey(PROBE_KEY))
        second.start().postCreate(saved).resume().visible()
        assertTrue(
            "Expected the cold restore to open the reader, got ${second.get().lastObservedRoute}",
            waitUntil { BayaanRoutes.routeBase(second.get().lastObservedRoute) == "mushaf" },
        )
        second.pause().stop().destroy()
    }

    @Test
    fun savedUiStateSurvivesARecreation() {
        preparedApp<BayaanApplication>()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        controller.get().savedStateRegistry.registerSavedStateProvider(PROBE_KEY) { Bundle() }
        controller.recreate()
        assertNotNull(controller.get().savedStateRegistry.consumeRestoredStateForKey(PROBE_KEY))
        controller.pause().stop().destroy()
    }

    @Test
    @Config(sdk = [34], application = BlockedUpgradeApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun everyVisitAfterAnUpgradeReportsOpenedAndBackgrounded() {
        val app = preparedApp<BlockedUpgradeApplication>()
        app.nativeEngine.engine.analyticsSetConsent(true)
        assertTrue(app.isBlockingUpgradeStartup())
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()

        app.shouldFailProbe = false
        app.launchRetryUpgradeMigration()
        assertTrue(
            "Expected the upgrade to finish, got ${app.upgradeMigrator.state.value}",
            waitUntil(timeoutMs = 15_000L) { !app.isBlockingUpgradeStartup() },
        )
        controller.pause().stop()
        // restart() and not start(): only a restarted activity gets another onStop().
        controller.restart().resume()
        controller.pause().stop()

        val expected = listOf("app_opened", "app_backgrounded", "app_opened", "app_backgrounded")
        waitUntil {
            app.analyticsCoordinator.flush()
            app.lifecycleEvents().size >= expected.size
        }
        assertEquals(expected, app.lifecycleEvents())
        controller.destroy()
    }

    @Test
    @Config(sdk = [34], application = BlockedUpgradeApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun importedFollowAlongChoiceAppliesInTheFirstSessionAfterTheUpgrade() {
        val app = preparedApp<BlockedUpgradeApplication>()
        assertTrue(app.repository.observePreferences().value.followAlongEnabled)
        app.nativeEngine.engine.setPreference(
            "follow-along-store",
            """{"state":{"followAlongEnabled":false},"version":0}""",
            1L,
        )

        app.shouldFailProbe = false
        app.launchRetryUpgradeMigration()
        assertTrue(waitUntil(timeoutMs = 15_000L) { !app.isBlockingUpgradeStartup() })
        assertTrue(
            "Expected Follow Along to be off",
            waitUntil { !app.repository.observePreferences().value.followAlongEnabled },
        )
    }

    @Test
    @Config(sdk = [34], application = BlockedUpgradeApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun continuingWithoutTheImportOpensTheAppAndSendsNoAnalytics() {
        val app = preparedApp<BlockedUpgradeApplication>()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()

        app.launchContinueWithoutUpgrade()
        assertTrue(
            "Expected the app to open, got ${app.upgradeMigrator.state.value}",
            waitUntil(timeoutMs = 15_000L) { !app.isBlockingUpgradeStartup() },
        )
        assertTrue(
            "Expected a screen, got ${controller.get().lastObservedRoute}",
            waitUntil { controller.get().lastObservedRoute != null },
        )
        controller.pause().stop()
        app.analyticsCoordinator.flush()
        assertEquals(emptyList<String>(), app.lifecycleEvents())
        assertFalse("The next launch must not opt the user in", app.nativeEngine.engine.analyticsGetConsent())
        controller.destroy()
    }

    @Test
    @Config(sdk = [34], application = BlockedUpgradeApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun analyticsTurnedOnAfterContinuingStaysOnWhenALaterLaunchIsUnblocked() {
        val app = preparedApp<BlockedUpgradeApplication>()
        app.launchContinueWithoutUpgrade()
        assertTrue(waitUntil(timeoutMs = 15_000L) { !app.isBlockingUpgradeStartup() })
        assertFalse(app.nativeEngine.engine.analyticsGetConsent())
        app.analyticsCoordinator.onConsentChanged(enabled = true)

        app.upgradeMigrator.markColdLaunchProbeFailed(IllegalStateException("Simulated probe failure"))
        app.launchRetryUpgradeMigration()
        assertTrue(waitUntil(timeoutMs = 15_000L) { !app.isBlockingUpgradeStartup() })
        assertTrue("The user's own choice must stay", app.nativeEngine.engine.analyticsGetConsent())
    }

    @Test
    fun failedSurahDownloadIsExplainedOnceForABatch() {
        val app = preparedApp<BayaanApplication>()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val executor = app.downloadExecutor
        fun fail(surah: Int) {
            val spec = surahSpec(app, surah)
            executor.ensureTaskRegistered(spec)
            executor.onWorkerStarted(spec.taskId)
            executor.onWorkerFailed(spec.taskId, "not_found", "Not Found", 404)
        }
        fun message(surah: Int): String {
            val strings = app.localizationController.strings.value
            val name = requireNotNull(RustQuranMetadata.surahById(surah)).name
            val title = strings.format("sheets:options.downloadFailedTitle", mapOf("surah" to name))
            return "$title: ${strings.get("sheets:options.downloadFailedHint")}"
        }

        fail(surah = 2)
        fail(surah = 3)
        assertTrue(
            "Expected '${message(2)}', got '${ShadowToast.getTextOfLatestToast()}'",
            waitUntil { ShadowToast.showedToast(message(2)) },
        )
        assertFalse(ShadowToast.showedToast(message(3)))
        controller.pause().stop().destroy()
    }

    // @ai-start
    @Test
    fun returningToTheAppDropsAStalePausedAdhkarSession() {
        val app = preparedApp<BayaanApplication>()
        var elapsedMs = 0L
        val coordinator = pausedAdhkarSession(app) { System.currentTimeMillis() + elapsedMs }
        assertNotNull(coordinator.session.value)
        elapsedMs = TWO_DAYS_MS
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()

        assertNull(coordinator.session.value)
        controller.pause().stop().destroy()
    }

    @Test
    fun returningToTheAppKeepsARecentPausedAdhkarSession() {
        val app = preparedApp<BayaanApplication>()
        val coordinator = pausedAdhkarSession(app)
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()

        assertNotNull(coordinator.session.value)
        controller.pause().stop().destroy()
    }

    /** The session a process still holds after it was paused just now. */
    private fun pausedAdhkarSession(
        app: BayaanApplication,
        clockMs: () -> Long = System::currentTimeMillis,
    ): AdhkarPlaybackCoordinator {
        val saved = FfiAdhkarPlaybackSession(
            listId = "before-sleep",
            listTitle = "Before Sleep",
            items = listOf(
                FfiAdhkarPlayAllItem(
                    index = 0u,
                    dhikrId = "28:99",
                    categoryId = "28",
                    audioFile = "99.mp3",
                    remoteUrl = null,
                    playable = true,
                    repeatCount = 1u,
                    preview = "",
                ),
            ),
            index = 0u,
            mode = FfiAdhkarPlaybackMode.ALL,
            loopSingle = false,
            status = FfiAdhkarPlaybackStatus.PAUSED,
            error = false,
            trackToken = 1uL,
            positionSec = 0.0,
            durationSec = null,
            lastActiveAtMs = System.currentTimeMillis(),
        )
        val backend = object : AdhkarBackend by RustAdhkarBackend(app.nativeEngine.engine) {
            override fun getPreference(key: String): String = AdhkarSessionJson.encode(saved)

            override fun restoreSession(
                session: FfiAdhkarPlaybackSession,
                tzOffsetSeconds: Int,
                nowMs: Long,
            ): FfiAdhkarPlaybackSession = session
        }
        val coordinator = AdhkarSessionRuntime.forBridge(app.playerBridge, backend, clockMs)
        runBlocking { coordinator.hydrateSessionIfNeeded() }
        return coordinator
    }
    // @ai-end

    private fun surahSpec(app: BayaanApplication, surah: Int): DownloadSpec {
        val target = File(app.filesDir, "00${surah}_reciter.mp3")
        return DownloadSpec(
            taskId = "surah:reciter:00$surah",
            kind = DownloadKind.SURAH_AUDIO,
            url = "https://example.com/00$surah.mp3",
            partPath = "${target.absolutePath}.part",
            finalPath = target.absolutePath,
            relativePath = target.name,
            expectedBytes = null,
            expectedSha256 = null,
            allowCellular = true,
            metadataJson = """{"reciter_id":"reciter","surah":$surah}""",
        )
    }

    private companion object {
        const val PROBE_KEY = "test.saved_state_probe"
        // @ai-start
        const val TWO_DAYS_MS = 172_800_000L
        // @ai-end
    }
}

/** Starts blocked on a failed upgrade probe and records the analytics events it would send. */
class BlockedUpgradeApplication : BayaanApplication() {
    @Volatile
    var shouldFailProbe: Boolean = true

    private val postedPayloads = CopyOnWriteArrayList<String>()

    fun lifecycleEvents(): List<String> = postedPayloads.flatMap { payload ->
        EVENT_NAME.findAll(payload).map { it.groupValues[1] }.toList()
    }

    override fun createAnalyticsCoordinator(): BayaanAnalyticsCoordinator =
        BayaanAnalyticsCoordinator(
            engineProvider = { nativeEngine.engine },
            buildAnalyticsEnabled = true,
            postHogApiKey = "phc_lifecycle_test",
            sentryDsn = "",
            transport = AnalyticsHttpTransport { _, _, _, body ->
                postedPayloads += body.toString(Charsets.UTF_8)
                200
            },
            ioDispatcher = Dispatchers.Unconfined,
            watchdogDispatcher = Dispatchers.Unconfined,
            enablePeriodicPostHogFlush = false,
        )

    override fun probeColdBootUpgradeRequirement(): AndroidMigrationRequirement {
        if (shouldFailProbe) throw IllegalStateException("Simulated cold-boot probe failure")
        return super.probeColdBootUpgradeRequirement()
    }

    private companion object {
        val EVENT_NAME = Regex("\"event\":\"(app_opened|app_backgrounded)\"")
    }
}
