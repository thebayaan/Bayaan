package com.bayaan.nativeapp.analytics

import android.util.Log
import com.bayaan.core.ffi.FfiTelemetryConfig
import java.io.Closeable
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** Minimal HTTP transport abstraction shared by PostHog and Sentry clients for deterministic tests. */
fun interface AnalyticsHttpTransport {
    fun post(
        url: String,
        headers: Map<String, String>,
        contentType: String,
        body: ByteArray,
    ): Int
}

/** Production [AnalyticsHttpTransport] backed by Bayaan's shared [OkHttpClient]. */
class OkHttpAnalyticsTransport(
    private val client: OkHttpClient,
) : AnalyticsHttpTransport {
    override fun post(
        url: String,
        headers: Map<String, String>,
        contentType: String,
        body: ByteArray,
    ): Int {
        val builder = Request.Builder()
            .url(url)
            .post(body.toRequestBody(contentType.toMediaType()))
        headers.forEach { (k, v) -> builder.header(k, v) }
        return client.newCall(builder.build()).execute().use { response -> response.code }
    }
}

/**
 * Lean, native Android PostHog HTTP `/batch/` client matching `origin/develop`
 * (`services/analytics/AnalyticsService.ts`) and Rust `FfiTelemetryConfig`:
 * - Host: `https://us.i.posthog.com`
 * - `flushAt`: 20 events
 * - `flushIntervalMs`: 30,000 ms
 * - `platform`: `"mobile"`
 * - Anonymous `distinct_id` sourced strictly from Rust `UserDb` (`analytics.device_id`), zero PII,
 *   zero `SharedPreferences`.
 */
class BayaanPostHogClient(
    private val apiKey: String,
    private val distinctIdProvider: () -> String,
    private val appVersion: String,
    private val buildNumber: String,
    private val config: FfiTelemetryConfig,
    private val transport: AnalyticsHttpTransport,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val nowMsProvider: () -> Long = { System.currentTimeMillis() },
    enablePeriodicFlush: Boolean = true,
) : Closeable {

    private val queueLock = Any()
    private val pendingEvents = mutableListOf<JsonObject>()
    private val scope = CoroutineScope(
        SupervisorJob() + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )
    private var flushTimerJob: Job? = null

    @Volatile
    private var optedOut: Boolean = false

    val isConfigured: Boolean get() = apiKey.isNotBlank()
    val host: String get() = config.posthogHost.trimEnd('/')
    val flushAt: Int get() = config.posthogFlushAt.toInt().coerceAtLeast(1)
    val flushIntervalMs: Long get() = config.posthogFlushIntervalMs.toLong().coerceAtLeast(1_000L)

    init {
        if (enablePeriodicFlush && isConfigured) {
            flushTimerJob = scope.launch {
                while (isActive) {
                    delay(flushIntervalMs)
                    flushSync()
                }
            }
        }
    }

    /** Enqueues a single anonymous event. Drops silently when unconfigured or opted out. */
    fun capture(
        event: String,
        properties: Map<String, Any?> = emptyMap(),
    ): Boolean {
        if (!isConfigured || optedOut) return false
        val distinctId = distinctIdProvider().takeIf { it.isNotBlank() } ?: return false

        val propsMap = linkedMapOf<String, JsonElement>(
            "platform" to JsonPrimitive(config.posthogPlatform),
            "os" to JsonPrimitive("android"),
            "app_version" to JsonPrimitive(appVersion),
            "build_number" to JsonPrimitive(buildNumber),
        )
        properties.forEach { (k, v) ->
            propsMap[k] = toJsonElement(v)
        }

        val eventPayload = JsonObject(
            mapOf(
                "event" to JsonPrimitive(event),
                "distinct_id" to JsonPrimitive(distinctId),
                "timestamp" to JsonPrimitive(formatIso8601Utc(nowMsProvider())),
                "properties" to JsonObject(propsMap),
            ),
        )

        val shouldFlush = synchronized(queueLock) {
            if (optedOut) return false
            if (pendingEvents.size >= MAX_QUEUE_SIZE) {
                pendingEvents.removeAt(0)
            }
            pendingEvents.add(eventPayload)
            pendingEvents.size >= flushAt
        }

        if (shouldFlush) {
            flushAsync()
        }
        return true
    }

    /** Opts out or back in; opting out immediately purges all queued unsent events. */
    fun setOptedOut(optedOut: Boolean) {
        this.optedOut = optedOut
        if (optedOut) {
            synchronized(queueLock) {
                pendingEvents.clear()
            }
        }
    }

    /** Returns count of queued events waiting for the next batch flush. */
    fun pendingCount(): Int = synchronized(queueLock) { pendingEvents.size }

    /** Schedules an asynchronous batch flush on [ioDispatcher]. */
    fun flushAsync() {
        if (!isConfigured || optedOut) return
        scope.launch { flushSync() }
    }

    /** Synchronously flushes all queued events to PostHog `/batch/`. Returns true if accepted or empty. */
    fun flushSync(): Boolean {
        if (!isConfigured || optedOut) {
            synchronized(queueLock) { pendingEvents.clear() }
            return false
        }
        val batch = synchronized(queueLock) {
            if (pendingEvents.isEmpty()) return true
            val copy = pendingEvents.toList()
            pendingEvents.clear()
            copy
        }
        val payload = JsonObject(
            mapOf(
                "api_key" to JsonPrimitive(apiKey),
                "batch" to JsonArray(batch),
            ),
        ).toString()

        return try {
            val status = transport.post(
                url = "$host/batch/",
                headers = mapOf("Accept" to "application/json"),
                contentType = "application/json; charset=utf-8",
                body = payload.toByteArray(Charsets.UTF_8),
            )
            status in 200..299
        } catch (err: Throwable) {
            Log.w(TAG, "PostHog batch flush failed (${batch.size} events)", err)
            false
        }
    }

    override fun close() {
        flushTimerJob?.cancel()
        scope.cancel()
    }

    companion object {
        private const val TAG = "BayaanPostHogClient"
        private const val MAX_QUEUE_SIZE = 200

        internal fun formatIso8601Utc(epochMs: Long): String {
            val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
            fmt.timeZone = TimeZone.getTimeZone("UTC")
            return fmt.format(Date(epochMs))
        }

        private fun toJsonElement(value: Any?): JsonElement = when (value) {
            null -> JsonNull
            is JsonElement -> value
            is Boolean -> JsonPrimitive(value)
            is Number -> JsonPrimitive(value)
            is String -> JsonPrimitive(value)
            is Collection<*> -> JsonArray(value.map { toJsonElement(it) })
            is Map<*, *> -> JsonObject(
                value.entries.associate { (k, v) -> k.toString() to toJsonElement(v) },
            )
            else -> JsonPrimitive(value.toString())
        }
    }
}
