package com.bayaan.nativeapp.analytics

import android.os.Build
import android.util.Log
import com.bayaan.core.ffi.FfiTelemetryConfig
import java.io.Closeable
import java.io.File
import java.net.URI
import java.util.Collections
import java.util.IdentityHashMap
import java.util.Locale
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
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
    /** Canonical DSN without the legacy secret key, for the envelope header. */
    val dsn: String,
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
                    dsn = "$scheme://$publicKey@$host$portSuffix$prefixPath/$projectId",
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

/** Unsent envelopes on disk, oldest first, so a crash report outlives the process that crashed. */
private class SentryOutbox(private val dir: File) {
    private val sequence = AtomicInteger()

    fun add(envelope: ByteArray, nowMs: Long): Boolean = try {
        val name = "%019d-%06d-%s".format(Locale.ROOT, nowMs, sequence.getAndIncrement(), UUID.randomUUID())
        File(dir, name + SUFFIX).writeAtomically(envelope)
        files().dropLast(MAX_PENDING_ENVELOPES).forEach { it.delete() }
        true
    } catch (err: Exception) {
        Log.w(TAG, "Could not save a Sentry envelope", err)
        false
    }

    fun files(): List<File> = dir.listFiles().orEmpty()
        .filter { it.name.endsWith(SUFFIX) }
        .sortedBy { it.name }

    fun clear() {
        dir.listFiles().orEmpty().forEach { it.delete() }
    }

    private companion object {
        const val SUFFIX = ".envelope"
    }
}

/**
 * Lean, fail-closed Android Sentry v7 Envelope HTTP client matching `origin/develop`
 * (`app/_layout.tsx` + Rust `settingsTelemetryConfig` & `settingsSentryReleaseTag`):
 *
 * - Release format: `${applicationId}@${versionName}+${versionCode}` (from Rust `settingsSentryReleaseTag`).
 * - Dist: `${versionCode}`.
 * - `tracesSampleRate`: `0.2`, `enableAutoSessionTracking`: `true` (from Rust `FfiTelemetryConfig`).
 * - **Fail-closed `beforeSend` gate**: drops 100% of events, exceptions, messages, and sessions
 *   until [isEnabledProvider] returns `true` (post-hydration + user consent + build enabled).
 * - With an [outboxDir], a crash is written to disk and sent on the next launch, and an envelope
 *   that cannot be delivered waits there. Opting out deletes both.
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
    outboxDir: File? = null,
    /** Names the R8 mapping of this build in Sentry; blank when none was uploaded. */
    private val proguardUuid: String = "",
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
    private val outbox: SentryOutbox? = outboxDir?.let(::SentryOutbox)

    /** One flush at a time, so two of them cannot send the same envelope. */
    private val flushLock = Any()

    /** The process is about to die: envelopes are only stored, not sent. */
    @Volatile
    private var isCrashing: Boolean = false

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
     * [sendImmediately] stores the event before returning; the request itself never runs on the
     * calling thread. [isCrash] marks an exception that ended the process, which Sentry otherwise
     * lists as one the app handled.
     */
    fun captureException(
        throwable: Throwable,
        tags: Map<String, String> = emptyMap(),
        extra: Map<String, String> = emptyMap(),
        sendImmediately: Boolean = false,
        isCrash: Boolean = false,
    ): String? {
        if (!isConfigured || !isEnabledProvider()) return null
        val eventId = newSentryEventId()
        val nowIso = BayaanPostHogClient.formatIso8601Utc(nowMsProvider())

        val exceptionObj = JsonObject(mapOf("values" to exceptionValues(throwable, isCrash)))

        val payload = buildEventJson(
            eventId = eventId,
            timestampIso = nowIso,
            level = if (isCrash) "fatal" else "error",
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
     * fail-closed [isEnabledProvider]. [timestampMs] dates something that happened earlier.
     */
    fun captureMessage(
        message: String,
        level: String = "warning",
        tags: Map<String, String> = emptyMap(),
        extra: Map<String, String> = emptyMap(),
        sendImmediately: Boolean = false,
        timestampMs: Long? = null,
    ): String? {
        if (!isConfigured || !isEnabledProvider()) return null
        val eventId = newSentryEventId()
        val nowIso = BayaanPostHogClient.formatIso8601Utc(timestampMs ?: nowMsProvider())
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
                    isCrashing = true
                    captureException(
                        throwable = throwable,
                        tags = mapOf("mechanism" to "uncaught_exception", "thread" to thread.name),
                        sendImmediately = true,
                        isCrash = true,
                    )
                    endSession(status = "crashed", sendImmediately = true)
                    if (pendingCount() > 0) flushBeforeExit()
                }
            }
            isCrashing = false
            previous?.uncaughtException(thread, throwable)
        }
    }

    /** Purges any unsent queued envelopes immediately (invoked when user opts out). */
    fun purgePending() {
        synchronized(queueLock) {
            pendingEnvelopes.clear()
        }
        outbox?.clear()
        currentSessionId = null
        sessionStartedAtIso = null
    }

    fun pendingCount(): Int = synchronized(queueLock) { pendingEnvelopes.size }

    /** Schedules delivery of everything unsent, also what an earlier process stored. */
    fun flushAsync() {
        if (!isConfigured) return
        scope.launch { flushSync() }
    }

    /**
     * Sends pending envelopes on the calling thread, which must not be the main thread, if policy
     * currently permits transmission. Returns how many were accepted.
     */
    fun flushSync(): Int {
        val dsn = parsedDsn ?: return 0
        return synchronized(flushLock) {
            outbox?.let(::movePendingTo)
            sendAll(dsn)
        }
    }

    /** Stored envelopes first: they are the older ones. */
    private fun sendAll(dsn: ParsedSentryDsn): Int {
        var delivered = 0
        for (file in outbox?.files().orEmpty()) {
            if (!isEnabledProvider()) return delivered
            // Opting out may have deleted it meanwhile.
            val envelope = runCatching { file.readBytes() }.getOrNull() ?: continue
            val result = post(dsn, envelope)
            if (result == DeliveryResult.RETRY) return delivered
            file.delete()
            if (result == DeliveryResult.ACCEPTED) delivered += 1
        }
        while (isEnabledProvider()) {
            val envelope = synchronized(queueLock) { pendingEnvelopes.firstOrNull() } ?: break
            val result = post(dsn, envelope)
            if (result == DeliveryResult.RETRY) break
            synchronized(queueLock) { pendingEnvelopes.remove(envelope) }
            if (result == DeliveryResult.ACCEPTED) delivered += 1
        }
        return delivered
    }

    private fun movePendingTo(outbox: SentryOutbox) {
        while (isEnabledProvider()) {
            val envelope = synchronized(queueLock) { pendingEnvelopes.firstOrNull() } ?: return
            if (!outbox.add(envelope, nowMsProvider())) return
            synchronized(queueLock) { pendingEnvelopes.remove(envelope) }
            discardIfOptedOut()
        }
    }

    /** An opt-out during a write purges before the file exists, so a writer checks again afterwards. */
    private fun discardIfOptedOut() {
        if (!isEnabledProvider()) purgePending()
    }

    private fun post(dsn: ParsedSentryDsn, envelope: ByteArray): DeliveryResult = transport.deliver(
        logTag = TAG,
        url = dsn.envelopeUrl,
        headers = mapOf(
            "X-Sentry-Auth" to "Sentry sentry_version=7, sentry_client=bayaan-android/$releaseTag, sentry_key=${dsn.publicKey}",
        ),
        contentType = "application/x-sentry-envelope",
        body = withSentAt(envelope),
    )

    /**
     * Sentry corrects the event time by the gap between `sent_at` and the arrival, so a stored
     * envelope must carry the time of this request, not the time it was written.
     */
    private fun withSentAt(envelope: ByteArray): ByteArray {
        val sentAt = BayaanPostHogClient.formatIso8601Utc(nowMsProvider())
        val start = "{\"sent_at\":\"$sentAt\",".toByteArray(Charsets.UTF_8)
        return start + envelope.copyOfRange(1, envelope.size)
    }

    /** Last chance for envelopes that are only in memory. Android forbids requests on the main thread. */
    private fun flushBeforeExit() {
        thread(name = "sentry-crash-flush", isDaemon = true) { runCatching { flushSync() } }
            .join(CRASH_FLUSH_LIMIT_MS)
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
        val isStored = sendImmediately && outbox?.add(bytes, nowMsProvider()) == true
        if (!isStored) {
            synchronized(queueLock) {
                if (pendingEnvelopes.size >= MAX_PENDING_ENVELOPES) {
                    pendingEnvelopes.removeAt(0)
                }
                pendingEnvelopes.add(bytes)
            }
        }
        discardIfOptedOut()
        if (!isCrashing) flushAsync()
    }

    /** The throwable and its causes, root cause first, as Sentry expects them. */
    private fun exceptionValues(throwable: Throwable, isCrash: Boolean): JsonArray {
        val seen = Collections.newSetFromMap(IdentityHashMap<Throwable, Boolean>())
        val chain = generateSequence(throwable) { it.cause }
            .takeWhile { seen.add(it) }
            .take(MAX_EXCEPTION_CHAIN)
            .toList()
        return JsonArray(chain.asReversed().map { exceptionValue(it, isCrash) })
    }

    private fun exceptionValue(throwable: Throwable, isCrash: Boolean): JsonObject {
        val className = throwable.javaClass.name
        // Sentry looks up "module.type" in the R8 mapping, so the two must be apart.
        val packageName = className.substringBeforeLast('.', missingDelimiterValue = "")
        return JsonObject(
            buildMap {
                put("type", JsonPrimitive(className.removePrefix("$packageName.")))
                if (packageName.isNotEmpty()) put("module", JsonPrimitive(packageName))
                put("value", JsonPrimitive(throwable.message ?: throwable.javaClass.simpleName))
                put("stacktrace", JsonObject(mapOf("frames" to stackFrames(throwable))))
                if (isCrash) {
                    put(
                        "mechanism",
                        JsonObject(
                            mapOf(
                                "type" to JsonPrimitive("UncaughtExceptionHandler"),
                                "handled" to JsonPrimitive(false),
                            ),
                        ),
                    )
                }
            },
        )
    }

    private fun stackFrames(throwable: Throwable): JsonArray = JsonArray(
        throwable.stackTrace.reversed().map { frame ->
            JsonObject(
                buildMap {
                    put("module", JsonPrimitive(frame.className))
                    put("function", JsonPrimitive(frame.methodName))
                    frame.fileName?.let { put("filename", JsonPrimitive(it)) }
                    if (frame.lineNumber > 0) put("lineno", JsonPrimitive(frame.lineNumber))
                    isInApp(frame.className)?.let { put("in_app", JsonPrimitive(it)) }
                },
            )
        },
    )

    /** `null` when R8 may have renamed the class: Sentry decides after it restored the name. */
    private fun isInApp(className: String): Boolean? = when {
        className.startsWith("com.bayaan.") -> true
        PLATFORM_PACKAGES.any { className.startsWith(it) } -> false
        else -> null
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
                put("platform", JsonPrimitive("java"))
                put("level", JsonPrimitive(level))
                put("release", JsonPrimitive(releaseTag))
                put("dist", JsonPrimitive(dist))
                put("environment", JsonPrimitive(environment))
                put("traces_sample_rate", JsonPrimitive(tracesSampleRate))
                // Sentry counts the affected users by it, as with the id its own SDK makes per installation.
                distinctIdProvider()?.takeIf { it.isNotBlank() }?.let {
                    put("user", JsonObject(mapOf("id" to JsonPrimitive(it))))
                }
                put("contexts", deviceContexts())
                message?.let { put("message", JsonPrimitive(it)) }
                exception?.let { put("exception", it) }
                if (proguardUuid.isNotBlank()) {
                    val mapping = JsonObject(
                        mapOf(
                            "type" to JsonPrimitive("proguard"),
                            "uuid" to JsonPrimitive(proguardUuid),
                        ),
                    )
                    put("debug_meta", JsonObject(mapOf("images" to JsonArray(listOf(mapping)))))
                }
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

    /** What Sentry groups by phone, Android version and app version; the names are those of its SDK. */
    private fun deviceContexts(): JsonObject = JsonObject(
        mapOf(
            "os" to stringFields(
                "name" to "Android",
                "version" to Build.VERSION.RELEASE,
                "build" to Build.DISPLAY,
            ),
            "device" to stringFields(
                "manufacturer" to Build.MANUFACTURER,
                "brand" to Build.BRAND,
                "family" to Build.MODEL?.substringBefore(' '),
                "model" to Build.MODEL,
                "model_id" to Build.ID,
            ),
            // "<package>@<version>+<build>", as `sentry_release_tag` in Rust writes it.
            "app" to stringFields(
                "app_identifier" to releaseTag.substringBefore('@'),
                "app_version" to releaseTag.substringAfter('@').substringBeforeLast('+'),
                "app_build" to dist,
            ),
        ),
    )

    private fun stringFields(vararg fields: Pair<String, String?>): JsonObject = JsonObject(
        fields.mapNotNull { (name, value) -> value?.takeIf { it.isNotBlank() }?.let { name to JsonPrimitive(it) } }.toMap(),
    )

    private fun buildEnvelopeBytes(
        eventId: String?,
        itemType: String,
        payload: JsonObject,
    ): ByteArray {
        val dsn = parsedDsn
        val envHeader = JsonObject(
            buildMap {
                eventId?.let { put("event_id", JsonPrimitive(it)) }
                dsn?.let { put("dsn", JsonPrimitive(it.dsn)) }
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
        const val MAX_BREADCRUMBS = 50
        const val MAX_EXCEPTION_CHAIN = 20
        const val CRASH_FLUSH_LIMIT_MS = 2_000L

        /** Packages of the Android runtime, which R8 never renames. */
        val PLATFORM_PACKAGES = listOf("android.", "com.android.", "java.", "dalvik.", "libcore.")

        fun newSentryEventId(): String = UUID.randomUUID().toString().replace("-", "")
    }
}

private const val TAG = "BayaanSentryClient"
private const val MAX_PENDING_ENVELOPES = 32
