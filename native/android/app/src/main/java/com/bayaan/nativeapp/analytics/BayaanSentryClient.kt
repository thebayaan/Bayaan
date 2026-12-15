package com.bayaan.nativeapp.analytics

import android.util.Log
import com.bayaan.core.ffi.FfiTelemetryConfig
import java.io.Closeable
import java.net.URI
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Parsed Sentry DSN components (`https://<publicKey>@<host>/<projectId>`). */
data class ParsedSentryDsn(
    val envelopeUrl: String,
    val publicKey: String,
    val projectId: String,
) {
    companion object {
        fun parse(dsn: String?): ParsedSentryDsn? {
            val raw = dsn?.trim().orEmpty()
            if (raw.isEmpty()) return null
            return runCatching {
                val uri = URI(raw)
                val scheme = uri.scheme?.takeIf { it == "https" || it == "http" } ?: return null
                val host = uri.host?.takeIf { it.isNotBlank() } ?: return null
                val publicKey = uri.userInfo?.substringBefore(':')?.takeIf { it.isNotBlank() } ?: return null
                val pathSegments = uri.path.orEmpty().trim('/').split('/').filter { it.isNotBlank() }
                val projectId = pathSegments.lastOrNull()?.takeIf { it.isNotBlank() } ?: return null
                val prefixPath = if (pathSegments.size > 1) {
                    "/" + pathSegments.dropLast(1).joinToString("/")
                } else {
                    ""
                }
                val portSuffix = if (uri.port != -1) ":${uri.port}" else ""
                ParsedSentryDsn(
                    envelopeUrl = "$scheme://$host$portSuffix$prefixPath/api/$projectId/envelope/",
                    publicKey = publicKey,
                    projectId = projectId,
                )
            }.getOrNull()
        }
    }
}

/** Breadcrumb entry attached to Sentry envelopes (bounded ring buffer, max 50). */
data class SentryBreadcrumb(
    val timestampIso: String,
    val category: String,
    val message: String,
    val level: String = "info",
    val data: Map<String, String> = emptyMap(),
)

/**
 * Lean, fail-closed Android Sentry v7 Envelope HTTP client matching `origin/develop`
 * (`app/_layout.tsx` + Rust `settingsTelemetryConfig` & `settingsSentryReleaseTag`):
 *
 * - Release format: `${applicationId}@${versionName}+${versionCode}` (from Rust `settingsSentryReleaseTag`).
 * - Dist: `${versionCode}`.
 * - `tracesSampleRate`: `0.2`, `enableAutoSessionTracking`: `true` (from Rust `FfiTelemetryConfig`).
 * - **Fail-closed `beforeSend` gate**: drops 100% of events, exceptions, messages, and sessions
 *   until [isEnabledProvider] returns `true` (post-hydration + user consent + build enabled).
 */
class BayaanSentryClient(
    dsn: String?,
    val releaseTag: String,
    val dist: String,
    val environment: String,
    val config: FfiTelemetryConfig,
    private val isEnabledProvider: () -> Boolean,
    private val transport: AnalyticsHttpTransport,
    private val distinctIdProvider: () -> String? = { null },
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val nowMsProvider: () -> Long = { System.currentTimeMillis() },
) : Closeable {

    val parsedDsn: ParsedSentryDsn? = ParsedSentryDsn.parse(dsn)
    val isConfigured: Boolean get() = parsedDsn != null
    val tracesSampleRate: Double get() = config.sentryTracesSampleRate
    val autoSessionTracking: Boolean get() = config.sentryAutoSessionTracking

    private val scope = CoroutineScope(
        SupervisorJob() + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )
    private val breadcrumbs = CopyOnWriteArrayList<SentryBreadcrumb>()
    private val queueLock = Any()
    private val pendingEnvelopes = mutableListOf<ByteArray>()

    @Volatile
    private var currentSessionId: String? = null

    @Volatile
    private var sessionStartedAtIso: String? = null

    @Volatile
    private var previousUncaughtHandler: Thread.UncaughtExceptionHandler? = null

    @Volatile
    private var crashHandlerInstalled: Boolean = false

    fun addBreadcrumb(
        category: String,
        message: String,
        level: String = "info",
        data: Map<String, String> = emptyMap(),
    ) {
        if (breadcrumbs.size >= MAX_BREADCRUMBS) {
            runCatching { breadcrumbs.removeAt(0) }
        }
        breadcrumbs.add(
            SentryBreadcrumb(
                timestampIso = BayaanPostHogClient.formatIso8601Utc(nowMsProvider()),
                category = category,
                message = message,
                level = level,
                data = data,
            ),
        )
    }

    /**
     * Captures a throwable if and only if DSN is configured AND fail-closed [isEnabledProvider] is true.
     * Returns the Sentry `event_id` when accepted, or `null` when dropped by fail-closed `beforeSend`.
     */
    fun captureException(
        throwable: Throwable,
        tags: Map<String, String> = emptyMap(),
        extra: Map<String, String> = emptyMap(),
        sendImmediately: Boolean = false,
    ): String? {
        if (!isConfigured || !isEnabledProvider()) return null
        val eventId = newSentryEventId()
        val nowIso = BayaanPostHogClient.formatIso8601Utc(nowMsProvider())

        val frames = throwable.stackTrace.reversed().map { frame ->
            JsonObject(
                buildMap {
                    put("module", JsonPrimitive(frame.className))
                    put("function", JsonPrimitive(frame.methodName))
                    frame.fileName?.let { put("filename", JsonPrimitive(it)) }
                    if (frame.lineNumber > 0) put("lineno", JsonPrimitive(frame.lineNumber))
                    put("in_app", JsonPrimitive(frame.className.startsWith("com.bayaan")))
                },
            )
        }

        val exceptionObj = JsonObject(
            mapOf(
                "values" to JsonArray(
                    listOf(
                        JsonObject(
                            buildMap {
                                put("type", JsonPrimitive(throwable.javaClass.name))
                                put("value", JsonPrimitive(throwable.message ?: throwable.javaClass.simpleName))
                                put("stacktrace", JsonObject(mapOf("frames" to JsonArray(frames))))
                            },
                        ),
                    ),
                ),
            ),
        )

        val payload = buildEventJson(
            eventId = eventId,
            timestampIso = nowIso,
            level = "error",
            message = null,
            exception = exceptionObj,
            tags = tags,
            extra = extra,
        )
        enqueueEnvelope(buildEnvelopeBytes(eventId, "event", payload), sendImmediately)
        return eventId
    }

    /**
     * Captures a diagnostic message (e.g. 8-second cold-boot watchdog stall) gated strictly by
     * fail-closed [isEnabledProvider].
     */
    fun captureMessage(
        message: String,
        level: String = "warning",
        tags: Map<String, String> = emptyMap(),
        extra: Map<String, String> = emptyMap(),
        sendImmediately: Boolean = false,
    ): String? {
        if (!isConfigured || !isEnabledProvider()) return null
        val eventId = newSentryEventId()
        val nowIso = BayaanPostHogClient.formatIso8601Utc(nowMsProvider())
        val payload = buildEventJson(
            eventId = eventId,
            timestampIso = nowIso,
            level = level,
            message = message,
            exception = null,
            tags = tags,
            extra = extra,
        )
        enqueueEnvelope(buildEnvelopeBytes(eventId, "event", payload), sendImmediately)
        return eventId
    }

    /** Starts a Sentry release-health session envelope when `autoSessionTracking` & policy allow. */
    fun startSession(): String? {
        if (!isConfigured || !autoSessionTracking || !isEnabledProvider()) return null
        val sid = UUID.randomUUID().toString()
        val nowIso = BayaanPostHogClient.formatIso8601Utc(nowMsProvider())
        currentSessionId = sid
        sessionStartedAtIso = nowIso
        val sessionJson = JsonObject(
            buildMap {
                put("sid", JsonPrimitive(sid))
                distinctIdProvider()?.takeIf { it.isNotBlank() }?.let { put("did", JsonPrimitive(it)) }
                put("init", JsonPrimitive(true))
                put("started", JsonPrimitive(nowIso))
                put("timestamp", JsonPrimitive(nowIso))
                put("status", JsonPrimitive("ok"))
                put("errors", JsonPrimitive(0))
                put("attrs", JsonObject(mapOf("release" to JsonPrimitive(releaseTag), "environment" to JsonPrimitive(environment))))
            },
        )
        enqueueEnvelope(buildEnvelopeBytes(eventId = null, itemType = "session", payload = sessionJson), sendImmediately = false)
        return sid
    }

    /** Ends the active Sentry release-health session cleanly (`"exited"` or `"crashed"`). */
    fun endSession(status: String = "exited", sendImmediately: Boolean = false) {
        val sid = currentSessionId ?: return
        val started = sessionStartedAtIso ?: BayaanPostHogClient.formatIso8601Utc(nowMsProvider())
        currentSessionId = null
        sessionStartedAtIso = null
        if (!isConfigured || !autoSessionTracking || !isEnabledProvider()) return
        val nowIso = BayaanPostHogClient.formatIso8601Utc(nowMsProvider())
        val sessionJson = JsonObject(
            buildMap {
                put("sid", JsonPrimitive(sid))
                distinctIdProvider()?.takeIf { it.isNotBlank() }?.let { put("did", JsonPrimitive(it)) }
                put("init", JsonPrimitive(false))
                put("started", JsonPrimitive(started))
                put("timestamp", JsonPrimitive(nowIso))
                put("status", JsonPrimitive(status))
                put("errors", JsonPrimitive(if (status == "crashed") 1 else 0))
                put("attrs", JsonObject(mapOf("release" to JsonPrimitive(releaseTag), "environment" to JsonPrimitive(environment))))
            },
        )
        enqueueEnvelope(buildEnvelopeBytes(eventId = null, itemType = "session", payload = sessionJson), sendImmediately = sendImmediately)
    }

    /** Installs a chained `Thread.UncaughtExceptionHandler` honoring fail-closed consent. */
    fun installUncaughtExceptionHandler() {
        if (crashHandlerInstalled) return
        crashHandlerInstalled = true
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        previousUncaughtHandler = previous
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            runCatching {
                if (isEnabledProvider()) {
                    captureException(
                        throwable = throwable,
                        tags = mapOf("mechanism" to "uncaught_exception", "thread" to thread.name),
                        sendImmediately = true,
                    )
                    endSession(status = "crashed", sendImmediately = true)
                }
            }
            previous?.uncaughtException(thread, throwable)
        }
    }

    /** Purges any unsent queued envelopes immediately (invoked when user opts out). */
    fun purgePending() {
        synchronized(queueLock) {
            pendingEnvelopes.clear()
        }
        currentSessionId = null
        sessionStartedAtIso = null
    }

    fun pendingCount(): Int = synchronized(queueLock) { pendingEnvelopes.size }

    /** Synchronously drains pending envelopes if policy currently permits transmission. */
    fun flushSync(): Int {
        val dsn = parsedDsn ?: return 0
        if (!isEnabledProvider()) {
            purgePending()
            return 0
        }
        val batch = synchronized(queueLock) {
            if (pendingEnvelopes.isEmpty()) return 0
            val copy = pendingEnvelopes.toList()
            pendingEnvelopes.clear()
            copy
        }
        var delivered = 0
        val headers = mapOf(
            "X-Sentry-Auth" to "Sentry sentry_version=7, sentry_client=bayaan-android/$releaseTag, sentry_key=${dsn.publicKey}",
        )
        for (envelope in batch) {
            val ok = try {
                val status = transport.post(
                    url = dsn.envelopeUrl,
                    headers = headers,
                    contentType = "application/x-sentry-envelope",
                    body = envelope,
                )
                status in 200..299
            } catch (err: Throwable) {
                Log.w(TAG, "Sentry envelope delivery failed", err)
                false
            }
            if (ok) delivered += 1
        }
        return delivered
    }

    override fun close() {
        if (crashHandlerInstalled) {
            crashHandlerInstalled = false
            Thread.setDefaultUncaughtExceptionHandler(previousUncaughtHandler)
            previousUncaughtHandler = null
        }
        scope.cancel()
    }

    private fun enqueueEnvelope(bytes: ByteArray, sendImmediately: Boolean) {
        synchronized(queueLock) {
            if (pendingEnvelopes.size >= MAX_PENDING_ENVELOPES) {
                pendingEnvelopes.removeAt(0)
            }
            pendingEnvelopes.add(bytes)
        }
        if (sendImmediately) {
            flushSync()
        } else {
            scope.launch { flushSync() }
        }
    }

    private fun buildEventJson(
        eventId: String,
        timestampIso: String,
        level: String,
        message: String?,
        exception: JsonObject?,
        tags: Map<String, String>,
        extra: Map<String, String>,
    ): JsonObject {
        val crumbs = breadcrumbs.map { b ->
            JsonObject(
                buildMap {
                    put("timestamp", JsonPrimitive(b.timestampIso))
                    put("category", JsonPrimitive(b.category))
                    put("message", JsonPrimitive(b.message))
                    put("level", JsonPrimitive(b.level))
                    if (b.data.isNotEmpty()) {
                        put("data", JsonObject(b.data.mapValues { JsonPrimitive(it.value) }))
                    }
                },
            )
        }
        return JsonObject(
            buildMap<String, JsonElement> {
                put("event_id", JsonPrimitive(eventId))
                put("timestamp", JsonPrimitive(timestampIso))
                put("platform", JsonPrimitive("android"))
                put("level", JsonPrimitive(level))
                put("release", JsonPrimitive(releaseTag))
                put("dist", JsonPrimitive(dist))
                put("environment", JsonPrimitive(environment))
                put("traces_sample_rate", JsonPrimitive(tracesSampleRate))
                message?.let { put("message", JsonPrimitive(it)) }
                exception?.let { put("exception", it) }
                if (tags.isNotEmpty()) {
                    put("tags", JsonObject(tags.mapValues { JsonPrimitive(it.value) }))
                }
                if (extra.isNotEmpty()) {
                    put("extra", JsonObject(extra.mapValues { JsonPrimitive(it.value) }))
                }
                if (crumbs.isNotEmpty()) {
                    put("breadcrumbs", JsonObject(mapOf("values" to JsonArray(crumbs))))
                }
            },
        )
    }

    private fun buildEnvelopeBytes(
        eventId: String?,
        itemType: String,
        payload: JsonObject,
    ): ByteArray {
        val dsn = parsedDsn
        val envHeader = JsonObject(
            buildMap {
                eventId?.let { put("event_id", JsonPrimitive(it)) }
                dsn?.let { put("dsn", JsonPrimitive(it.envelopeUrl)) }
                put("sent_at", JsonPrimitive(BayaanPostHogClient.formatIso8601Utc(nowMsProvider())))
            },
        ).toString()
        val payloadBytes = payload.toString().toByteArray(Charsets.UTF_8)
        val itemHeader = JsonObject(
            mapOf(
                "type" to JsonPrimitive(itemType),
                "length" to JsonPrimitive(payloadBytes.size),
            ),
        ).toString()
        return "$envHeader\n$itemHeader\n${String(payloadBytes, Charsets.UTF_8)}\n".toByteArray(Charsets.UTF_8)
    }

    private companion object {
        const val TAG = "BayaanSentryClient"
        const val MAX_BREADCRUMBS = 50
        const val MAX_PENDING_ENVELOPES = 32

        fun newSentryEventId(): String = UUID.randomUUID().toString().replace("-", "")
    }
}
