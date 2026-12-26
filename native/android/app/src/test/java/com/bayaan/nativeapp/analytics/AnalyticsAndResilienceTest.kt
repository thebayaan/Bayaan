package com.bayaan.nativeapp.analytics

import android.app.Application
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAnalyticsLifecycleEvent
import com.bayaan.core.ffi.FfiAppLifecycleState
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.resilience.AppErrorBoundaryScreen
import com.bayaan.nativeapp.ui.resilience.AppErrorBoundaryState
import com.bayaan.nativeapp.ui.resilience.AppErrorScreen
import com.bayaan.nativeapp.ui.resilience.ErrorBoundarySession
import com.bayaan.nativeapp.ui.resilience.NetworkToastEvent
import com.bayaan.nativeapp.ui.resilience.NetworkToastKind
import com.bayaan.nativeapp.ui.resilience.NetworkStatusTracker
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Live-JNI + Robolectric verification of Android Analytics & Resilience parity:
 * - Fail-closed pre-hydration PostHog + Sentry gating via Rust `settingsEvaluateAnalyticsPolicy`.
 * - Sentry Android release tag (`${applicationId}@${versionName}+${versionCode}`), envelope
 *   format, `tracesSampleRate = 0.2`, and `beforeSend` drop on opt-out.
 * - Background launch lifecycle suppression (`settingsAnalyticsLifecycleOnMount` / `Transition`).
 * - 8-second [ColdBootWatchdog] timeout & completion cancellation.
 * - [NetworkStatusTracker] transition-only connectivity toasts & reconnect callback.
 * - Provider-free [AppErrorScreen] and 2-retry session budget ([AppErrorBoundaryState]).
 */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class AnalyticsAndResilienceTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private data class RecordedHttpPost(
        val url: String,
        val headers: Map<String, String>,
        val contentType: String,
        val bodyText: String,
    )

    private fun openEngine(name: String): BayaanEngine {
        val dir = tempFolder.newFolder(name)
        val db = File(dir, "analytics_user.db")
        return BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = db.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
    }

    @Test
    fun analyticsAndSentryAreStrictlyFailClosedBeforeHydrationAndRespectOptOutAfterHydration() {
        val posts = CopyOnWriteArrayList<RecordedHttpPost>()
        val transport = AnalyticsHttpTransport { url, headers, contentType, body ->
            posts.add(RecordedHttpPost(url, headers, contentType, String(body, Charsets.UTF_8)))
            200
        }

        openEngine("fail_closed").use { engine ->
            // Persist user opt-out in Rust UserDb before booting coordinator.
            engine.analyticsSetConsent(false)

            BayaanAnalyticsCoordinator(
                engineProvider = { engine },
                buildAnalyticsEnabled = true,
                applicationId = "com.bayaan.app",
                versionName = "2.3.1",
                versionCode = 42,
                environment = "production",
                postHogApiKey = "phc_test_key_123",
                sentryDsn = "https://publickey123@o1.ingest.sentry.io/42",
                transport = transport,
                ioDispatcher = Dispatchers.Unconfined,
                enablePeriodicPostHogFlush = false,
            ).use { coordinator ->
                // 1. Pre-hydration: strictly fail-closed even when keys & buildAnalyticsEnabled are set.
                val prePolicy = coordinator.evaluatePolicy()
                assertFalse("Pre-hydration consent must be false", prePolicy.isConsentGranted)
                assertFalse("Pre-hydration PostHog must be false", prePolicy.canCapturePosthog)
                assertFalse("Pre-hydration capture readiness must be false", prePolicy.isReadyToCapture)
                assertFalse("Pre-hydration Sentry must be false", prePolicy.isSentryEnabled)
                assertEquals("com.bayaan.app@2.3.1+42", coordinator.sentryReleaseTag)

                assertFalse(coordinator.capture("pre_hydration_event"))
                assertNull(coordinator.captureException(IllegalStateException("pre_hydration_err"), sendImmediately = true))
                coordinator.flush()
                assertEquals("Zero network calls allowed before hydration", 0, posts.size)

                // 2. Hydrate from Rust UserDb (saved consent = false): STILL fail-closed!
                val optedOutPolicy = coordinator.hydrateConsentFromRust()
                assertFalse(optedOutPolicy.isConsentGranted)
                assertFalse(optedOutPolicy.canCapturePosthog)
                assertFalse(optedOutPolicy.isSentryEnabled)
                assertFalse(coordinator.capture("opted_out_event"))
                assertNull(coordinator.captureException(RuntimeException("opted_out_err"), sendImmediately = true))
                coordinator.flush()
                assertEquals("Zero network calls allowed when user opted out", 0, posts.size)

                // 3. User opts back in -> PostHog /batch/ & Sentry envelope work with exact metadata.
                val optedInPolicy = coordinator.onConsentChanged(true)
                assertTrue(optedInPolicy.isConsentGranted)
                assertTrue(optedInPolicy.isReadyToCapture)
                assertTrue(optedInPolicy.isSentryEnabled)
                assertTrue("Consent persisted to Rust UserDb", engine.analyticsGetConsent())

                assertTrue(coordinator.capture("surah_played", mapOf("surah" to 1)))
                coordinator.flush()

                val postHogCall = posts.firstOrNull { it.url.endsWith("/batch/") }
                assertNotNull("Expected PostHog /batch/ request", postHogCall)
                assertEquals("https://us.i.posthog.com/batch/", postHogCall!!.url)
                assertTrue(postHogCall.bodyText.contains("\"event\":\"surah_played\""))
                assertTrue(postHogCall.bodyText.contains("\"platform\":\"mobile\""))
                val storedDeviceId = engine.getPreference(BayaanAnalyticsCoordinator.KEY_DEVICE_ID)
                assertNotNull("Anonymous device_id must be persisted in Rust UserDb", storedDeviceId)
                assertTrue(postHogCall.bodyText.contains(storedDeviceId!!))

                val eventId = coordinator.captureException(
                    IllegalArgumentException("test_boom"),
                    tags = mapOf("screen" to "settings"),
                    sendImmediately = true,
                )
                assertNotNull(eventId)
                val sentryCall = posts.firstOrNull { it.url.contains("/api/42/envelope/") }
                assertNotNull("Expected Sentry envelope POST", sentryCall)
                assertEquals("application/x-sentry-envelope", sentryCall!!.contentType)
                assertTrue(sentryCall.headers["X-Sentry-Auth"].orEmpty().contains("sentry_key=publickey123"))
                assertTrue(sentryCall.bodyText.contains("\"release\":\"com.bayaan.app@2.3.1+42\""))
                assertTrue(sentryCall.bodyText.contains("\"dist\":\"42\""))
                // @ai-start
                // Sentry knows no "android" platform and files such events under "other".
                assertTrue(sentryCall.bodyText.contains("\"platform\":\"java\""))
                // @ai-end
                assertTrue(sentryCall.bodyText.contains("\"traces_sample_rate\":0.2"))

                // 4. Rust-governed lifecycle: background launch suppresses app_opened; foreground return emits it.
                assertNull(coordinator.onAppMounted(FfiAppLifecycleState.BACKGROUND))
                assertEquals(
                    FfiAnalyticsLifecycleEvent.APP_OPENED,
                    coordinator.onAppLifecycleChanged(FfiAppLifecycleState.ACTIVE),
                )
                assertEquals(
                    FfiAnalyticsLifecycleEvent.APP_BACKGROUNDED,
                    coordinator.onAppLifecycleChanged(FfiAppLifecycleState.BACKGROUND),
                )
            }
        }
    }

    @Test
    fun coldBootWatchdogFiresAt8SecondsWhenStalledAndCancelsWhenBootCompletes() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val stallReport = AtomicReference<ColdBootTimeoutReport?>()
        val sentryReports = AtomicInteger(0)

        ColdBootWatchdog(
            timeoutMs = ColdBootWatchdog.DEFAULT_TIMEOUT_MS,
            dispatcher = dispatcher,
            clockMs = { testScheduler.currentTime },
            sentryReporter = { sentryReports.incrementAndGet() },
            onTimeout = { stallReport.set(it) },
        ).use { watchdog ->
            watchdog.start(ColdBootWatchdog.PHASE_OPEN_FAST)
            watchdog.updatePhase(ColdBootWatchdog.PHASE_RUST_HYDRATE)

            advanceTimeBy(7_999L)
            runCurrent()
            assertFalse("Must NOT fire before 8000ms", watchdog.didTimeout)
            assertNull(stallReport.get())

            advanceTimeBy(1L)
            runCurrent()
            assertTrue("Must fire at 8000ms", watchdog.didTimeout)
            assertNotNull(stallReport.get())
            assertEquals(ColdBootWatchdog.PHASE_RUST_HYDRATE, stallReport.get()!!.lastPhase)
            assertEquals(1, sentryReports.get())
        }

        // Fast boot scenario: completes at 1.5s -> watchdog never fires.
        val fastBootTimedOut = AtomicInteger(0)
        ColdBootWatchdog(
            timeoutMs = ColdBootWatchdog.DEFAULT_TIMEOUT_MS,
            dispatcher = dispatcher,
            clockMs = { testScheduler.currentTime },
            onTimeout = { fastBootTimedOut.incrementAndGet() },
        ).use { fastWatchdog ->
            fastWatchdog.start(ColdBootWatchdog.PHASE_OPEN_FAST)
            advanceTimeBy(1_500L)
            fastWatchdog.markBootCompleted()
            advanceTimeBy(15_000L)
            runCurrent()
            assertTrue(fastWatchdog.isCompleted)
            assertFalse(fastWatchdog.didTimeout)
            assertEquals(0, fastBootTimedOut.get())
        }
    }

    @Test
    fun networkStatusTrackerEmitsTransitionOnlyToastsAndInvokesReconnect() = runTest {
        val reconnects = AtomicInteger(0)
        val tracker = NetworkStatusTracker(onReconnect = { reconnects.incrementAndGet() })
        val emitted = mutableListOf<NetworkToastEvent>()
        val collectJob = launch(Dispatchers.Unconfined) {
            tracker.toasts.collect { emitted.add(it) }
        }

        // Initial online boot -> completely silent.
        tracker.onConnectivityChanged(true)
        assertEquals(0, emitted.size)

        // Online -> Offline -> emits offline toast.
        tracker.onConnectivityChanged(false)
        assertEquals(1, emitted.size)
        assertEquals(NetworkToastKind.OFFLINE, emitted[0].kind)
        assertEquals(NetworkStatusTracker.KEY_OFFLINE, emitted[0].titleKey)
        assertNull(emitted[0].messageKey)

        // @ai-start
        // A network that is not proven yet changes what is known, but says nothing.
        val pending = NetworkStatusTracker()
        pending.onConnectivityUnproven()
        assertFalse(pending.status.value.isConnected)
        pending.onConnectivityChanged(true)
        assertTrue(pending.status.value.isConnected)
        // @ai-end

        // Duplicate offline -> silent.
        tracker.onConnectivityChanged(false)
        assertEquals(1, emitted.size)

        // Offline -> Online -> emits restored toast and invokes reconnect callback.
        tracker.onConnectivityChanged(true)
        assertEquals(2, emitted.size)
        assertEquals(NetworkToastKind.RESTORED, emitted[1].kind)
        assertEquals(1, reconnects.get())

        // Backend disrupted false -> true -> true -> false -> true emits exactly twice.
        tracker.onBackendDisruptedChanged(true)
        tracker.onBackendDisruptedChanged(true)
        tracker.onBackendDisruptedChanged(false)
        tracker.onBackendDisruptedChanged(true)
        assertEquals(4, emitted.size)
        assertEquals(NetworkToastKind.DISRUPTED, emitted[2].kind)
        assertEquals(NetworkToastKind.DISRUPTED, emitted[3].kind)

        // Verify Android title+message toast formatting with live Rust i18n.
        openEngine("net_i18n").use { engine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val formatted = emitted[0].formatMessage(i18n.strings.value)
            assertEquals("No internet connection", formatted)
        }

        collectJob.cancel()
    }

    @Test
    fun appErrorScreenRendersProviderFreeAndEnforcesTwoRetrySessionBudget() {
        openEngine("err_boundary").use { engine ->
            val session = ErrorBoundarySession()
            val boundary = AppErrorBoundaryState.fromEngine(engine, session = session)
            assertEquals(2, boundary.maxRetries)
            boundary.recordError(IllegalStateException("crash 1"))

            composeRule.setContent {
                // Intentionally mounted with ZERO BayaanTheme / BayaanLocalizationProvider!
                AppErrorBoundaryScreen(
                    boundaryState = boundary,
                    darkTheme = false,
                )
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("app_error_screen").assertIsDisplayed()
            composeRule.onNodeWithTag("app_error_retry_button").assertIsDisplayed()

            // Retry #1
            composeRule.onNodeWithTag("app_error_retry_button").performClick()
            composeRule.waitForIdle()
            assertEquals(1, boundary.retryCount)
            assertTrue(boundary.canRetry)

            // Crash #2 + Retry #2
            boundary.recordError(IllegalStateException("crash 2"))
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("app_error_retry_button").performClick()
            composeRule.waitForIdle()
            assertEquals(2, boundary.retryCount)
            assertFalse("Session retry budget (2) must be exhausted", boundary.canRetry)

            // Crash #3 -> retry button must be omitted so crash loops cannot spin forever.
            boundary.recordError(IllegalStateException("crash 3"))
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("app_error_screen").assertIsDisplayed()
            composeRule.onNodeWithTag("app_error_retry_button").assertDoesNotExist()
            // @ai-start
            assertFalse(
                "The screen a retry creates goes on counting",
                AppErrorBoundaryState.fromEngine(engine, session = session).canRetry,
            )
            // @ai-end
        }
    }

    @Test
    fun analyticsCoordinatorUnquotesJsonDeviceIdAndResetsCacheOnHydrateConsentFromRust() {
        val posts = CopyOnWriteArrayList<RecordedHttpPost>()
        val transport = AnalyticsHttpTransport { url, headers, contentType, body ->
            posts.add(RecordedHttpPost(url, headers, contentType, String(body, Charsets.UTF_8)))
            200
        }

        openEngine("quoted_device_id").use { engine ->
            engine.analyticsSetConsent(true)
            // Seed JSON-quoted legacy RN v2 device_id (as persisted by EngineLegacyMigrationRunner).
            engine.setPreference(
                BayaanAnalyticsCoordinator.KEY_DEVICE_ID,
                "\"legacy-quoted-uuid-42\"",
                1_730_000_000_000L,
            )

            BayaanAnalyticsCoordinator(
                engineProvider = { engine },
                buildAnalyticsEnabled = true,
                postHogApiKey = "phc_test_key_quoted",
                sentryDsn = "",
                transport = transport,
                ioDispatcher = Dispatchers.Unconfined,
                enablePeriodicPostHogFlush = false,
            ).use { coordinator ->
                coordinator.hydrateConsentFromRust()
                assertTrue(coordinator.capture("first_event"))
                coordinator.flush()

                val firstPost = posts.lastOrNull { it.url.endsWith("/batch/") }
                assertNotNull(firstPost)
                assertTrue(
                    "PostHog distinct_id must be unquoted, got: ${firstPost!!.bodyText}",
                    firstPost.bodyText.contains("\"distinct_id\":\"legacy-quoted-uuid-42\""),
                )
                assertEquals(
                    "Stored analytics.device_id should be normalized unquoted",
                    "legacy-quoted-uuid-42",
                    engine.getPreference(BayaanAnalyticsCoordinator.KEY_DEVICE_ID),
                )

                // Now simulate a post-migration update to analytics.device_id in Rust UserDb and
                // re-hydrate consent: cachedDeviceId MUST reset so the new migrated ID is picked up!
                engine.setPreference(
                    BayaanAnalyticsCoordinator.KEY_DEVICE_ID,
                    "\"migrated-uuid-99\"",
                    1_730_000_001_000L,
                )
                coordinator.hydrateConsentFromRust()
                assertTrue(coordinator.capture("second_event"))
                coordinator.flush()

                val secondPost = posts.lastOrNull { it.url.endsWith("/batch/") }
                assertNotNull(secondPost)
                assertTrue(
                    "hydrateConsentFromRust must reset cachedDeviceId and unquote new ID, got: ${secondPost!!.bodyText}",
                    secondPost.bodyText.contains("\"distinct_id\":\"migrated-uuid-99\""),
                )
            }
        }
    }

    @Test
    fun appErrorScreenDirectProviderFreeDarkModeWorks() {
        composeRule.setContent {
            AppErrorScreen(
                title = "Error",
                message = "Fallback message",
                onRetry = null,
                darkTheme = true,
            )
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("app_error_screen").assertIsDisplayed()
        composeRule.onNodeWithTag("app_error_retry_button").assertDoesNotExist()
    }
}
