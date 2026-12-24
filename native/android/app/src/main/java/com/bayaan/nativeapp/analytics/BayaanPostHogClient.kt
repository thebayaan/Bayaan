package com.bayaan.nativeapp.analytics

import android.os.Build
import android.util.Log
import com.bayaan.core.ffi.FfiTelemetryConfig
import java.io.Closeable
import java.io.File
import java.text.SimpleDateFormat
import java.util.Collections
import java.util.Date
import java.util.IdentityHashMap
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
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
 *
 * An event leaves the queue only when the server took it or refused it for good. With a [queueFile]
 * the queue also survives the death of the process, as in `posthog-react-native`.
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
    private val queueFile: File? = null,
) : Closeable {

    private val queueLock = Any()
    private val pendingEvents = mutableListOf<JsonObject>()

    /** One flush at a time, so two of them cannot send the same events. */
    private val flushLock = Any()
    private val flushScheduled = AtomicBoolean(false)

    private val fileLock = Any()
    private var isQueueFileRead = false
    private val persistScheduled = AtomicBoolean(false)

    private var sessionId: String = ""
    private var sessionStartedAtMs: Long = 0L
    private var sessionLastEventAtMs: Long = 0L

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

    /**
     * Enqueues a single anonymous event. Drops silently when unconfigured or opted out.
     * [timestampMs] dates an event that happened earlier; the default is now.
     */
    fun capture(
        event: String,
        properties: Map<String, Any?> = emptyMap(),
        timestampMs: Long? = null,
    ): Boolean {
        if (!isConfigured || optedOut) return false
        val distinctId = distinctIdProvider().takeIf { it.isNotBlank() } ?: return false

        val nowMs = nowMsProvider()
        val propsMap = linkedMapOf<String, JsonElement>(
            // Without this flag PostHog creates a person profile for every device.
            "\$process_person_profile" to JsonPrimitive(false),
            "\$is_identified" to JsonPrimitive(false),
            "\$session_id" to JsonPrimitive(currentSessionId(nowMs)),
            "\$lib" to JsonPrimitive("bayaan-android"),
            "\$os" to JsonPrimitive("Android"),
            "\$os_name" to JsonPrimitive("Android"),
            "\$os_version" to JsonPrimitive(Build.VERSION.RELEASE.orEmpty()),
            "\$app_version" to JsonPrimitive(appVersion),
            "\$app_build" to JsonPrimitive(buildNumber),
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
                // Lets the server drop the copy when a batch is sent again after a lost answer.
                "uuid" to JsonPrimitive(newUuidV7(nowMs)),
                "event" to JsonPrimitive(event),
                "distinct_id" to JsonPrimitive(distinctId),
                "timestamp" to JsonPrimitive(formatIso8601Utc(timestampMs ?: nowMs)),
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
        schedulePersist()

        if (shouldFlush) {
            flushAsync()
        }
        return true
    }

    /** Stops capture until the saved consent is known. Keeps the events of the last launch. */
    fun suspendCapture() {
        optedOut = true
    }

    /** Opts out or back in; opting out immediately purges all queued unsent events. */
    fun setOptedOut(optedOut: Boolean) {
        this.optedOut = optedOut
        if (optedOut) {
            synchronized(queueLock) {
                pendingEvents.clear()
            }
            if (queueFile != null) {
                synchronized(fileLock) { queueFile.delete() }
            }
        } else {
            schedulePersist()
        }
    }

    /** Returns count of queued events waiting for the next batch flush. */
    fun pendingCount(): Int = synchronized(queueLock) { pendingEvents.size }

    /** Schedules an asynchronous batch flush on [ioDispatcher]. */
    fun flushAsync() {
        if (!isConfigured || optedOut) return
        if (!flushScheduled.compareAndSet(false, true)) return
        scope.launch {
            flushScheduled.set(false)
            flushSync()
        }
    }

    /**
     * Sends all queued events to PostHog `/batch/` on the calling thread, which must not be the main
     * thread. Returns true if every event was accepted, or none was queued.
     */
    fun flushSync(): Boolean {
        if (!isConfigured) return false
        return synchronized(flushLock) {
            readQueueFileOnce()
            sendAll()
        }
    }

    private fun sendAll(): Boolean {
        var isEverythingAccepted = true
        while (!optedOut) {
            val batch = synchronized(queueLock) { pendingEvents.take(MAX_BATCH_SIZE) }
            if (batch.isEmpty()) return isEverythingAccepted
            val result = post(batch)
            if (result == DeliveryResult.RETRY) return false
            if (result == DeliveryResult.REJECTED) isEverythingAccepted = false
            removeFromQueue(batch)
            persistQueue()
        }
        return false
    }

    private fun post(batch: List<JsonObject>): DeliveryResult {
        val payload = JsonObject(
            mapOf(
                "api_key" to JsonPrimitive(apiKey),
                "batch" to JsonArray(batch),
            ),
        ).toString()
        return transport.deliver(
            logTag = TAG,
            url = "$host/batch/",
            headers = mapOf("Accept" to "application/json"),
            contentType = "application/json; charset=utf-8",
            body = payload.toByteArray(Charsets.UTF_8),
        )
    }

    /** By identity: events captured during the request may have pushed old ones out of the queue. */
    private fun removeFromQueue(batch: List<JsonObject>) {
        val sent = Collections.newSetFromMap(IdentityHashMap<JsonObject, Boolean>())
        sent.addAll(batch)
        synchronized(queueLock) { pendingEvents.removeAll { it in sent } }
    }

    private fun schedulePersist() {
        if (queueFile == null || !persistScheduled.compareAndSet(false, true)) return
        scope.launch {
            persistScheduled.set(false)
            persistQueue()
        }
    }

    private fun persistQueue() {
        val file = queueFile ?: return
        synchronized(fileLock) {
            if (optedOut) return
            readQueueFileOnce()
            val events = synchronized(queueLock) { pendingEvents.toList() }
            try {
                if (events.isEmpty()) {
                    file.delete()
                } else {
                    file.writeAtomically(JsonArray(events).toString().toByteArray(Charsets.UTF_8))
                }
            } catch (err: Exception) {
                Log.w(TAG, "Could not save ${events.size} queued events", err)
            }
        }
    }

    /** Puts the events an earlier process left behind before the ones of this process. */
    private fun readQueueFileOnce() {
        val file = queueFile ?: return
        synchronized(fileLock) {
            if (optedOut || isQueueFileRead) return
            isQueueFileRead = true
            if (!file.exists()) return
            val stored = runCatching {
                (Json.parseToJsonElement(file.readText()) as JsonArray).filterIsInstance<JsonObject>()
            }.onFailure { err -> Log.w(TAG, "Dropped an unreadable event queue", err) }
                .getOrDefault(emptyList())
            synchronized(queueLock) {
                if (optedOut) return
                val room = (MAX_QUEUE_SIZE - pendingEvents.size).coerceAtLeast(0)
                pendingEvents.addAll(0, stored.takeLast(room))
            }
        }
    }

    /** A session ends after 30 minutes without an event, or after 24 hours. */
    @Synchronized
    private fun currentSessionId(nowMs: Long): String {
        val isExpired = sessionId.isEmpty() ||
            nowMs - sessionLastEventAtMs > SESSION_IDLE_LIMIT_MS ||
            nowMs - sessionStartedAtMs > SESSION_LENGTH_LIMIT_MS
        if (isExpired) {
            sessionId = newUuidV7(nowMs)
            sessionStartedAtMs = nowMs
        }
        sessionLastEventAtMs = nowMs
        return sessionId
    }

    override fun close() {
        flushTimerJob?.cancel()
        scope.cancel()
    }

    companion object {
        private const val TAG = "BayaanPostHogClient"
        private const val MAX_QUEUE_SIZE = 1_000
        private const val MAX_BATCH_SIZE = 100
        private const val SESSION_IDLE_LIMIT_MS = 30L * 60L * 1_000L
        private const val SESSION_LENGTH_LIMIT_MS = 24L * 60L * 60L * 1_000L

        /** Time-ordered UUID: PostHog reads the start of a session from its id. */
        private fun newUuidV7(epochMs: Long): String {
            val random = UUID.randomUUID()
            val high = (epochMs shl 16) or 0x7000L or (random.mostSignificantBits and 0x0FFFL)
            return UUID(high, random.leastSignificantBits).toString()
        }

        internal fun formatIso8601Utc(epochMs: Long): String {
            val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
            fmt.timeZone = TimeZone.getTimeZone("UTC")
            return fmt.format(Date(epochMs))
        }

        private fun toJsonElement(value: Any?): JsonElement = when (value) {
            null -> JsonNull
            is JsonElement -> value
            is Boolean -> JsonPrimitive(value)
            // JSON has no NaN or infinity, and one bad number makes the server refuse the whole batch.
            is Double -> if (value.isFinite()) JsonPrimitive(value) else JsonNull
            is Float -> if (value.isFinite()) JsonPrimitive(value) else JsonNull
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
