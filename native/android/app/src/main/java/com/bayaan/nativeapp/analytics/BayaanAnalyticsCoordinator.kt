package com.bayaan.nativeapp.analytics

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAnalyticsLifecycleEvent
import com.bayaan.core.ffi.FfiAnalyticsPolicyStatus
import com.bayaan.core.ffi.FfiAppLifecycleState
import com.bayaan.core.ffi.FfiTelemetryConfig
import com.bayaan.nativeapp.BuildConfig
import java.io.Closeable
import java.util.UUID
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import okhttp3.OkHttpClient

/**
 * Production Android analytics & crash telemetry coordinator strictly governed by Rust
 * `crates/bayaan-content/src/settings_metadata.rs` (`settingsEvaluateAnalyticsPolicy`,
 * `settingsTelemetryConfig`, `settingsAnalyticsLifecycleOnMount`,
 * `settingsAnalyticsLifecycleTransition`, `settingsSentryReleaseTag`) and `UserDb` consent
 * (`analyticsGetConsent` / `analyticsSetConsent`).
 *
 * Fail-closed privacy invariants:
 * - Before [hydrateConsentFromRust] or [onSettingsHydrated] completes, `hasHydrated == false`:
 *   Rust policy enforces `canCapturePosthog == false`, `isReadyToCapture == false`, and
 *   `isSentryEnabled == false`, dropping 100% of PostHog events and Sentry envelopes.
 * - After hydration, opt-out (`userAnalyticsEnabled == false`) immediately clears queued events
 *   and suppresses all future PostHog & Sentry transmission.
 * - Anonymous `device_id` is persisted solely in Rust `UserDb` (`"analytics.device_id"`),
 *   never in `SharedPreferences`.
 */
class BayaanAnalyticsCoordinator(
    private val engineProvider: () -> BayaanEngine?,
    private val buildAnalyticsEnabled: Boolean,
    private val applicationId: String = BuildConfig.APPLICATION_ID,
    private val versionName: String = BuildConfig.VERSION_NAME,
    private val versionCode: Int = BuildConfig.VERSION_CODE,
    private val environment: String = if (BuildConfig.DEBUG) "debug" else "production",
    postHogApiKey: String = "",
    sentryDsn: String = "",
    transport: AnalyticsHttpTransport,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    watchdogDispatcher: CoroutineDispatcher = Dispatchers.Default,
    nowMsProvider: () -> Long = { System.currentTimeMillis() },
    enablePeriodicPostHogFlush: Boolean = true,
    onColdBootTimeout: (ColdBootTimeoutReport) -> Unit = {},
) : Closeable {

    val telemetryConfig: FfiTelemetryConfig = runCatching {
        engineProvider()?.settingsTelemetryConfig()
    }.getOrNull() ?: DEFAULT_TELEMETRY_CONFIG

    val sentryReleaseTag: String = runCatching {
        engineProvider()?.settingsSentryReleaseTag(
            appId = applicationId,
            semanticVersion = versionName,
            buildNumber = versionCode.toString(),
        )
    }.getOrNull() ?: "$applicationId@$versionName+$versionCode"

    @Volatile
    private var hasHydrated: Boolean = false

    @Volatile
    private var userAnalyticsEnabled: Boolean = false

    @Volatile
    private var wasBackgrounded: Boolean = false

    @Volatile
    private var cachedDeviceId: String? = null

    private val _policy = MutableStateFlow(
        FfiAnalyticsPolicyStatus(
            isConsentGranted = false,
            canCapturePosthog = false,
            isReadyToCapture = false,
            isSentryEnabled = false,
        ),
    )
    val policy: StateFlow<FfiAnalyticsPolicyStatus> = _policy.asStateFlow()

    val postHogClient: BayaanPostHogClient = BayaanPostHogClient(
        apiKey = postHogApiKey,
        distinctIdProvider = { resolveOrCreateDeviceId() },
        appVersion = versionName,
        buildNumber = versionCode.toString(),
        config = telemetryConfig,
        transport = transport,
        ioDispatcher = ioDispatcher,
        nowMsProvider = nowMsProvider,
        enablePeriodicFlush = enablePeriodicPostHogFlush,
    )

    val sentryClient: BayaanSentryClient = BayaanSentryClient(
        dsn = sentryDsn,
        releaseTag = sentryReleaseTag,
        dist = versionCode.toString(),
        environment = environment,
        config = telemetryConfig,
        isEnabledProvider = { evaluatePolicy().isSentryEnabled },
        transport = transport,
        distinctIdProvider = { cachedDeviceId },
        ioDispatcher = ioDispatcher,
        nowMsProvider = nowMsProvider,
    )

    val coldBootWatchdog: ColdBootWatchdog = ColdBootWatchdog(
        timeoutMs = ColdBootWatchdog.DEFAULT_TIMEOUT_MS,
        dispatcher = watchdogDispatcher,
        clockMs = nowMsProvider,
        sentryReporter = { report ->
            sentryClient.addBreadcrumb(
                category = "cold_boot",
                message = "Watchdog stalled in phase ${report.lastPhase}",
                level = "warning",
                data = mapOf("elapsed_ms" to report.elapsedMs.toString()),
            )
            sentryClient.captureMessage(
                message = "Cold boot exceeded ${report.timeoutMs}ms watchdog in phase '${report.lastPhase}'",
                level = "warning",
                tags = mapOf(
                    "boot_phase" to report.lastPhase,
                    "watchdog" to "cold_boot_8s",
                ),
                extra = mapOf(
                    "elapsed_ms" to report.elapsedMs.toString(),
                    "main_thread_stack" to report.mainThreadStackSummary,
                ),
            )
        },
        onTimeout = onColdBootTimeout,
    )

    init {
        postHogClient.setOptedOut(true)
        recomputePolicy()
    }

    /** Evaluates current consent & capture gating strictly through Rust `settingsEvaluateAnalyticsPolicy`. */
    fun evaluatePolicy(): FfiAnalyticsPolicyStatus {
        val engine = runCatching { engineProvider() }.getOrNull()
        val status = if (engine != null) {
            runCatching {
                engine.settingsEvaluateAnalyticsPolicy(
                    buildAnalyticsEnabled = buildAnalyticsEnabled,
                    hasHydrated = hasHydrated,
                    userAnalyticsEnabled = userAnalyticsEnabled,
                    posthogAttached = postHogClient.isConfigured,
                )
            }.getOrNull()
        } else {
            null
        } ?: fallbackEvaluatePolicy()
        _policy.value = status
        return status
    }

    /**
     * Hydrates analytics consent directly from Rust `UserDb` (`BayaanEngine.analyticsGetConsent`)
     * and transitions out of the fail-closed pre-hydration state.
     */
    fun hydrateConsentFromRust(): FfiAnalyticsPolicyStatus {
        cachedDeviceId = null
        val engine = runCatching { engineProvider() }.getOrNull()
            ?: return evaluatePolicy()
        val consent = runCatching { engine.analyticsGetConsent() }.getOrDefault(false)
        return onSettingsHydrated(consent)
    }

    /** Marks persisted settings hydrated with [consentEnabled] and updates PostHog/Sentry opt-out state. */
    fun onSettingsHydrated(consentEnabled: Boolean): FfiAnalyticsPolicyStatus {
        hasHydrated = true
        userAnalyticsEnabled = consentEnabled
        return applyPolicySideEffects()
    }

    /** Updates user opt-in/opt-out consent (persisting to Rust `UserDb` via `analyticsSetConsent`). */
    fun onConsentChanged(enabled: Boolean): FfiAnalyticsPolicyStatus {
        hasHydrated = true
        userAnalyticsEnabled = enabled
        runCatching { engineProvider()?.analyticsSetConsent(enabled) }
            .onFailure { err -> Log.w(TAG, "Failed to persist analyticsSetConsent($enabled)", err) }
        return applyPolicySideEffects()
    }

    /** Captures a PostHog analytics event strictly if Rust policy reports `isReadyToCapture == true`. */
    fun capture(
        event: String,
        properties: Map<String, Any?> = emptyMap(),
    ): Boolean {
        val status = evaluatePolicy()
        if (!status.isReadyToCapture) return false
        return postHogClient.capture(event, properties)
    }

    /** Captures a non-fatal exception to Sentry strictly if Rust policy reports `isSentryEnabled == true`. */
    fun captureException(
        throwable: Throwable,
        tags: Map<String, String> = emptyMap(),
        extra: Map<String, String> = emptyMap(),
        sendImmediately: Boolean = false,
    ): String? {
        val status = evaluatePolicy()
        if (!status.isSentryEnabled) return null
        return sentryClient.captureException(
            throwable = throwable,
            tags = tags,
            extra = extra,
            sendImmediately = sendImmediately,
        )
    }

    /** Records a Sentry breadcrumb (never sent unless an error occurs while `isSentryEnabled == true`). */
    fun addBreadcrumb(
        category: String,
        message: String,
        level: String = "info",
        data: Map<String, String> = emptyMap(),
    ) {
        sentryClient.addBreadcrumb(category, message, level, data)
    }

    /**
     * Handles initial app mount lifecycle strictly via Rust `settingsAnalyticsLifecycleOnMount`:
     * suppresses `app_opened` if process booted in `BACKGROUND`.
     */
    fun onAppMounted(initialState: FfiAppLifecycleState): FfiAnalyticsLifecycleEvent? {
        val step = runCatching {
            engineProvider()?.settingsAnalyticsLifecycleOnMount(initialState)
        }.getOrNull()
        val emitted = if (step != null) {
            wasBackgrounded = step.nowBackgrounded
            step.emittedEvent
        } else {
            wasBackgrounded = initialState == FfiAppLifecycleState.BACKGROUND
            if (initialState == FfiAppLifecycleState.ACTIVE) FfiAnalyticsLifecycleEvent.APP_OPENED else null
        }
        dispatchLifecycleEvent(emitted)
        return emitted
    }

    /**
     * Handles foreground/background lifecycle transitions strictly via Rust
     * `settingsAnalyticsLifecycleTransition`, flushing PostHog & Sentry when backgrounding.
     */
    fun onAppLifecycleChanged(nextState: FfiAppLifecycleState): FfiAnalyticsLifecycleEvent? {
        val step = runCatching {
            engineProvider()?.settingsAnalyticsLifecycleTransition(wasBackgrounded, nextState)
        }.getOrNull()
        val emitted = if (step != null) {
            wasBackgrounded = step.nowBackgrounded
            step.emittedEvent
        } else {
            val prevBg = wasBackgrounded
            wasBackgrounded = nextState == FfiAppLifecycleState.BACKGROUND
            when {
                prevBg && nextState == FfiAppLifecycleState.ACTIVE -> FfiAnalyticsLifecycleEvent.APP_OPENED
                !prevBg && nextState == FfiAppLifecycleState.BACKGROUND -> FfiAnalyticsLifecycleEvent.APP_BACKGROUNDED
                else -> null
            }
        }
        dispatchLifecycleEvent(emitted)
        return emitted
    }

    /** Flushes pending PostHog events and Sentry envelopes synchronously. */
    fun flush() {
        val status = evaluatePolicy()
        if (status.isReadyToCapture) {
            postHogClient.flushSync()
        }
        if (status.isSentryEnabled) {
            sentryClient.flushSync()
        }
    }

    fun installCrashHandler() {
        sentryClient.installUncaughtExceptionHandler()
    }

    override fun close() {
        coldBootWatchdog.close()
        postHogClient.close()
        sentryClient.close()
    }

    private fun applyPolicySideEffects(): FfiAnalyticsPolicyStatus {
        val status = recomputePolicy()
        postHogClient.setOptedOut(!status.canCapturePosthog)
        if (!status.isSentryEnabled) {
            sentryClient.purgePending()
        }
        return status
    }

    private fun recomputePolicy(): FfiAnalyticsPolicyStatus = evaluatePolicy()

    private fun dispatchLifecycleEvent(event: FfiAnalyticsLifecycleEvent?) {
        when (event) {
            FfiAnalyticsLifecycleEvent.APP_OPENED -> {
                capture("app_opened")
                sentryClient.startSession()
            }
            FfiAnalyticsLifecycleEvent.APP_BACKGROUNDED -> {
                capture("app_backgrounded")
                sentryClient.endSession(status = "exited")
                flush()
            }
            null -> Unit
        }
    }

    private fun resolveOrCreateDeviceId(): String {
        cachedDeviceId?.let { return it }
        val engine = runCatching { engineProvider() }.getOrNull()
        val raw = runCatching { engine?.getPreference(KEY_DEVICE_ID) }.getOrNull()
        val existing = raw?.trim()?.trim('"')?.trim()?.takeIf { it.isNotBlank() }
        if (existing != null) {
            cachedDeviceId = existing
            if (raw != existing) {
                runCatching {
                    engine?.setPreference(KEY_DEVICE_ID, existing, System.currentTimeMillis())
                }.onFailure { err ->
                    Log.w(TAG, "Failed to normalize $KEY_DEVICE_ID in Rust UserDb", err)
                }
            }
            return existing
        }
        val created = UUID.randomUUID().toString()
        cachedDeviceId = created
        runCatching {
            engine?.setPreference(KEY_DEVICE_ID, created, System.currentTimeMillis())
        }.onFailure { err ->
            Log.w(TAG, "Failed to persist $KEY_DEVICE_ID in Rust UserDb", err)
        }
        return created
    }

    private fun fallbackEvaluatePolicy(): FfiAnalyticsPolicyStatus {
        val consentGranted = buildAnalyticsEnabled && hasHydrated && userAnalyticsEnabled
        val canPostHog = consentGranted
        val ready = canPostHog && postHogClient.isConfigured
        return FfiAnalyticsPolicyStatus(
            isConsentGranted = consentGranted,
            canCapturePosthog = canPostHog,
            isReadyToCapture = ready,
            isSentryEnabled = consentGranted,
        )
    }

    companion object {
        private const val TAG = "BayaanAnalytics"
        const val KEY_DEVICE_ID = "analytics.device_id"

        private val DEFAULT_TELEMETRY_CONFIG = FfiTelemetryConfig(
            posthogHost = "https://us.i.posthog.com",
            posthogFlushAt = 20u,
            posthogFlushIntervalMs = 30_000UL,
            posthogPlatform = "mobile",
            sentryTracesSampleRate = 0.2,
            sentryAutoSessionTracking = true,
            analyticsConsentStorageKey = "bayaan_analytics_enabled",
            analyticsOptOutDefault = true,
            errorBoundaryMaxSessionRetries = 2u,
        )

        /** Production convenience factory sharing [OkHttpClient] and [BayaanEngine]. */
        fun create(
            engineProvider: () -> BayaanEngine?,
            okHttpClient: OkHttpClient,
            postHogApiKey: String = "",
            sentryDsn: String = "",
            buildAnalyticsEnabled: Boolean = !BuildConfig.DEBUG,
            onColdBootTimeout: (ColdBootTimeoutReport) -> Unit = {},
        ): BayaanAnalyticsCoordinator = BayaanAnalyticsCoordinator(
            engineProvider = engineProvider,
            buildAnalyticsEnabled = buildAnalyticsEnabled,
            postHogApiKey = postHogApiKey,
            sentryDsn = sentryDsn,
            transport = OkHttpAnalyticsTransport(okHttpClient),
            onColdBootTimeout = onColdBootTimeout,
        )
    }
}
