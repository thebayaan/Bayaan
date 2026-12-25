// @ai-generated
package com.bayaan.nativeapp.analytics

import android.app.Application
import android.os.Looper
import android.os.NetworkOnMainThreadException
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAppLifecycleState
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiWidgetPendingEvent
import com.bayaan.core.models.LanguageCode
// @ai-start
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
// @ai-end
import java.io.File
import java.io.IOException
import java.net.URI
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** What happens to events and crash reports that cannot be sent at once. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class TelemetryDeliveryTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val bodies = CopyOnWriteArrayList<String>()
    private var now = 1_760_000_000_000L

    /** Answers with this, or throws it. */
    private var answer: Any = 200

    private val transport = AnalyticsHttpTransport { _, _, _, body ->
        when (val current = answer) {
            is Throwable -> throw current
            else -> {
                if (current == 200) bodies += String(body, Charsets.UTF_8)
                current as Int
            }
        }
    }

    private fun openEngine(name: String): BayaanEngine {
        val dir = tempFolder.newFolder(name)
        return BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = LanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
    }

    private fun coordinator(
        engine: BayaanEngine,
        storageDir: File? = null,
        dsn: String = "https://publickey123@o1.ingest.sentry.io/42",
        transport: AnalyticsHttpTransport = this.transport,
        ioDispatcher: CoroutineDispatcher = Dispatchers.Unconfined,
        processExits: (() -> List<ProcessExitRecord>)? = null,
    ) = BayaanAnalyticsCoordinator(
        engineProvider = { engine },
        buildAnalyticsEnabled = true,
        applicationId = "com.bayaan.app",
        versionName = "2.4.0",
        versionCode = 42,
        environment = "production",
        postHogApiKey = "phc_test",
        sentryDsn = dsn,
        transport = transport,
        ioDispatcher = ioDispatcher,
        nowMsProvider = { now },
        enablePeriodicPostHogFlush = false,
        storageDir = storageDir,
        proguardUuid = "6a3e6f0e-0c3b-4e5e-9f0a-111111111111",
        processExitReader = processExits,
    )

    private fun postHogEvents(): List<JsonObject> = bodies
        .filter { it.contains("\"api_key\"") }
        .flatMap { Json.parseToJsonElement(it).jsonObject.getValue("batch").jsonArray }
        .map { it.jsonObject }

    private fun JsonObject.text(key: String): String = getValue(key).jsonPrimitive.content
    private val JsonObject.props: JsonObject get() = getValue("properties").jsonObject

    /** The payloads of the Sentry `event` items that arrived. */
    private fun sentryEvents(): List<JsonObject> = bodies
        .filterNot { it.contains("\"api_key\"") }
        .map { it.lines() }
        .filter { Json.parseToJsonElement(it[1]).jsonObject.text("type") == "event" }
        .map { Json.parseToJsonElement(it[2]).jsonObject }

    @Test
    fun backgroundingSendsTheQueueOffTheMainThread() {
        val offMainOnly = AnalyticsHttpTransport { url, headers, contentType, body ->
            if (Looper.myLooper() == Looper.getMainLooper()) throw NetworkOnMainThreadException()
            transport.post(url, headers, contentType, body)
        }
        val executor = Executors.newSingleThreadExecutor()
        try {
            openEngine("background").use { engine ->
                coordinator(
                    engine,
                    transport = offMainOnly,
                    ioDispatcher = executor.asCoroutineDispatcher(),
                ).use { coordinator ->
                    coordinator.onConsentChanged(true)
                    coordinator.onAppMounted(FfiAppLifecycleState.ACTIVE)
                    now += 20_000L
                    coordinator.onAppLifecycleChanged(FfiAppLifecycleState.BACKGROUND)
                    executor.submit(Runnable {}).get()

                    val events = postHogEvents()
                    assertEquals(listOf("app_opened", "app_backgrounded"), events.map { it.text("event") })
                    assertEquals("20000", events[1].props.text("session_duration_ms"))
                    assertEquals("0", events[1].props.text("total_listen_ms"))
                }
            }
        } finally {
            executor.shutdownNow()
        }
    }

    // @ai-start
    @Test
    fun anImmediateExceptionFromTheMainThreadIsSentOnTheIoDispatcherAndKeptOnFailure() {
        val requestsOnMain = CopyOnWriteArrayList<Boolean>()
        val recording = AnalyticsHttpTransport { url, headers, contentType, body ->
            requestsOnMain += Looper.myLooper() == Looper.getMainLooper()
            transport.post(url, headers, contentType, body)
        }
        val executor = Executors.newSingleThreadExecutor()
        try {
            openEngine("immediate").use { engine ->
                coordinator(
                    engine,
                    transport = recording,
                    ioDispatcher = executor.asCoroutineDispatcher(),
                ).use { coordinator ->
                    coordinator.onConsentChanged(true)
                    executor.submit(Runnable { answer = IOException("offline") }).get()
                    coordinator.captureException(IllegalStateException("startup"), sendImmediately = true)
                    executor.submit(Runnable { answer = 200 }).get()
                    assertEquals(listOf(false), requestsOnMain.toList())
                    assertEquals(1, coordinator.sentryClient.pendingCount())

                    coordinator.flushAsync()
                    executor.submit(Runnable {}).get()
                    assertEquals(listOf(false, false), requestsOnMain.toList())
                    assertEquals(0, coordinator.sentryClient.pendingCount())
                    assertEquals(1, sentryEvents().size)
                }
            }
        } finally {
            executor.shutdownNow()
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun listeningEventsNameTheReciterAsTheCatalogueDoesInEveryLanguage() {
        val dir = tempFolder.newFolder("catalogue")
        File(dir, "reciters-fallback.json")
            .writeText("""[{"id":"reciter-1","name":"English name","rewayat":[]}]""")
        val engine = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = LanguageCode.AR,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        engine.use {
            coordinator(it).use { coordinator ->
                coordinator.onConsentChanged(true)
                coordinator.listenTracker.onState(
                    PlayerUiState(
                        activeSource = AudioSourceKind.MAIN,
                        status = PlaybackStatus.PLAYING,
                        currentTrack = AudioTrack(
                            id = "track-1",
                            source = AudioSourceKind.MAIN,
                            title = "",
                            subtitle = "",
                            artist = "\u0627\u0644\u0642\u0627\u0631\u0626",
                            url = "",
                            surah = 1,
                            reciterId = "reciter-1",
                            rewayahId = "hafs",
                        ),
                        positionMs = 0L,
                        durationMs = 120_000L,
                    ),
                )
                coordinator.flush()

                val started = postHogEvents().single { event -> event.text("event") == "playback_started" }
                assertEquals("English name", started.props.text("reciter_name"))
            }
        }
    }
    // @ai-end

    @Test
    fun offlineEventsSurviveTheProcessAndKeepTheirTime() {
        val storage = tempFolder.newFolder("offline_storage")
        val queueFile = File(storage, "posthog-queue.json")
        openEngine("offline").use { engine ->
            answer = IOException("offline")
            coordinator(engine, storage).use { first ->
                first.onConsentChanged(true)
                first.capture("one")
                now += 60_000L
                first.capture("two")
                first.flush()
                assertEquals(2, first.postHogClient.pendingCount())
            }
            assertTrue(queueFile.exists())

            now += 3_600_000L
            coordinator(engine, storage).use { second ->
                // Before the saved consent is known the file must stay.
                assertTrue(queueFile.exists())
                second.onConsentChanged(true)
                answer = 503
                second.flush()
                assertEquals(2, second.postHogClient.pendingCount())
                answer = 200
                second.capture("three")
                second.flush()
                assertEquals(0, second.postHogClient.pendingCount())
            }
            val events = postHogEvents()
            assertEquals(listOf("one", "two", "three"), events.map { it.text("event") })
            assertEquals(
                BayaanPostHogClient.formatIso8601Utc(1_760_000_000_000L),
                events[0].text("timestamp"),
            )
            assertEquals(3, events.map { it.text("uuid") }.toSet().size)
            assertFalse(queueFile.exists())
        }
    }

    @Test
    fun refusedBatchIsDroppedAndOptOutDeletesTheStoredQueue() {
        val storage = tempFolder.newFolder("optout_storage")
        openEngine("optout").use { engine ->
            coordinator(engine, storage).use { coordinator ->
                coordinator.onConsentChanged(true)
                answer = 400
                coordinator.capture("refused")
                coordinator.flush()
                assertEquals(0, coordinator.postHogClient.pendingCount())

                answer = IOException("offline")
                coordinator.capture("kept")
                coordinator.captureException(IllegalStateException("kept"), sendImmediately = true)
                assertTrue(File(storage, "posthog-queue.json").exists())
                assertEquals(1, File(storage, "sentry-outbox").listFiles().orEmpty().size)

                coordinator.onConsentChanged(false)
                assertFalse(File(storage, "posthog-queue.json").exists())
                assertEquals(0, File(storage, "sentry-outbox").listFiles().orEmpty().size)
                answer = 200
                coordinator.onConsentChanged(true)
                coordinator.flush()
                assertTrue(bodies.isEmpty())
            }
        }
    }

    @Test
    fun optOutDuringAnEnvelopeWriteLeavesNothingBehind() {
        val outbox = File(tempFolder.newFolder("race_storage"), "sentry-outbox")
        var policyChecks = 0
        openEngine("race").use { engine ->
            BayaanSentryClient(
                dsn = "https://publickey123@o1.ingest.sentry.io/42",
                releaseTag = "release",
                dist = "42",
                environment = "production",
                config = engine.settingsTelemetryConfig(),
                // Consent is there when the capture starts and gone once it is written.
                isEnabledProvider = { policyChecks++ == 0 },
                transport = transport,
                ioDispatcher = Dispatchers.Unconfined,
                outboxDir = outbox,
            ).use { client ->
                client.captureException(IllegalStateException("late"), sendImmediately = true)
                assertEquals(0, outbox.listFiles().orEmpty().size)
                assertEquals(0, client.pendingCount())
                assertTrue(bodies.isEmpty())
            }
        }
    }

    @Test
    fun aNumberJsonCannotHoldIsSentAsNull() {
        openEngine("nan").use { engine ->
            coordinator(engine).use { coordinator ->
                coordinator.onConsentChanged(true)
                coordinator.capture("a", mapOf("rtf" to Double.NaN, "rate" to Float.POSITIVE_INFINITY, "ok" to 1.5))
                coordinator.flush()
            }
        }
        val props = postHogEvents().single().props
        assertEquals(JsonNull, props["rtf"])
        assertEquals(JsonNull, props["rate"])
        assertEquals("1.5", props.text("ok"))
    }

    @Test
    fun crashIsStoredAndSentByTheNextLaunch() {
        val storage = tempFolder.newFolder("crash_storage")
        val systemHandler = Thread.getDefaultUncaughtExceptionHandler()
        val passedOn = AtomicReference<Throwable?>()
        val crash = IllegalStateException("boom")
        try {
            Thread.setDefaultUncaughtExceptionHandler { _, err -> passedOn.set(err) }
            openEngine("crash").use { engine ->
                answer = NetworkOnMainThreadException()
                coordinator(engine, storage).use { first ->
                    first.onConsentChanged(true)
                    first.installCrashHandler()
                    Thread.getDefaultUncaughtExceptionHandler()!!
                        .uncaughtException(Thread.currentThread(), crash)
                    assertSame(crash, passedOn.get())
                }
                assertEquals(1, File(storage, "sentry-outbox").listFiles().orEmpty().size)

                val crashedAt = BayaanPostHogClient.formatIso8601Utc(now)
                now += 86_400_000L
                answer = 200
                coordinator(engine, storage).use { second ->
                    assertTrue(bodies.isEmpty())
                    second.hydrateConsentFromRust()
                }
                val report = sentryEvents().single()
                assertEquals(crashedAt, report.text("timestamp"))
                assertEquals("fatal", report.text("level"))
                assertEquals(engine.getPreference("analytics.device_id")?.trim('"'), report.getValue("user").jsonObject.text("id"))
                val contexts = report.getValue("contexts").jsonObject
                assertEquals("Android", contexts.getValue("os").jsonObject.text("name"))
                val app = contexts.getValue("app").jsonObject
                assertEquals(
                    listOf("com.bayaan.app", "2.4.0"),
                    listOf(app.text("app_identifier"), app.text("app_version")),
                )
                val mechanism = report.getValue("exception").jsonObject.getValue("values").jsonArray.last()
                    .jsonObject.getValue("mechanism").jsonObject
                assertEquals("false", mechanism.text("handled"))
                val header = Json.parseToJsonElement(bodies.single().lines()[0]).jsonObject
                assertEquals(BayaanPostHogClient.formatIso8601Utc(now), header.text("sent_at"))
                assertEquals(0, File(storage, "sentry-outbox").listFiles().orEmpty().size)
            }
        } finally {
            Thread.setDefaultUncaughtExceptionHandler(systemHandler)
        }
    }

    @Test
    fun sentryEnvelopeHasARealDsnTheCauseChainAndTheMapping() {
        val dsns = mapOf(
            "https://publickey123:secret@o1.ingest.sentry.io/42" to "https://publickey123@o1.ingest.sentry.io/42",
            "http://key@sentry.example.org:9000/prefix/7" to "http://key@sentry.example.org:9000/prefix/7",
        )
        for ((configured, expected) in dsns) {
            bodies.clear()
            openEngine("dsn_${expected.hashCode()}").use { engine ->
                coordinator(engine, dsn = configured).use { coordinator ->
                    coordinator.onConsentChanged(true)
                    val root = IOException("disk full")
                    coordinator.captureException(RuntimeException("Unable to start activity", root))
                }
            }
            val dsn = Json.parseToJsonElement(bodies.single().lines()[0]).jsonObject.text("dsn")
            assertEquals(expected, dsn)
            assertEquals(expected.substringAfter("://").substringBefore('@'), URI(dsn).userInfo)

            val event = sentryEvents().single()
            assertEquals("java", event.text("platform"))
            assertEquals("error", event.text("level"))
            val values = event.getValue("exception").jsonObject.getValue("values").jsonArray.map { it.jsonObject }
            assertEquals(listOf("IOException", "RuntimeException"), values.map { it.text("type") })
            assertEquals(listOf("java.io", "java.lang"), values.map { it.text("module") })
            val image = event.getValue("debug_meta").jsonObject.getValue("images").jsonArray.single().jsonObject
            assertEquals("proguard", image.text("type"))
            assertEquals("6a3e6f0e-0c3b-4e5e-9f0a-111111111111", image.text("uuid"))
        }
    }

    @Test
    fun aCauseCycleEndsTheExceptionChain() {
        val outer = RuntimeException("outer")
        val inner = IllegalStateException("inner", outer)
        outer.initCause(inner)
        openEngine("cycle").use { engine ->
            coordinator(engine).use { coordinator ->
                coordinator.onConsentChanged(true)
                coordinator.captureException(outer)
            }
        }
        val values = sentryEvents().single().getValue("exception").jsonObject.getValue("values") as JsonArray
        assertEquals(2, values.size)
    }

    @Test
    fun eventsAreAnonymousAndShareASessionUntilThirtyIdleMinutes() {
        openEngine("session").use { engine ->
            coordinator(engine).use { coordinator ->
                coordinator.onConsentChanged(true)
                coordinator.capture("a")
                now += 10 * 60_000L
                coordinator.capture("b")
                now += 31 * 60_000L
                coordinator.capture("c")
                coordinator.flush()
            }
        }
        val props = postHogEvents().map { it.props }
        assertTrue(props.all { it["\$process_person_profile"] == JsonPrimitive(false) })
        val sessions = props.map { it.text("\$session_id") }
        assertEquals(sessions[0], sessions[1])
        assertNotEquals(sessions[1], sessions[2])
        assertEquals("mobile", props[0].text("platform"))
    }

    @Test
    fun widgetSessionsAreSentWithTheTimeTheyWereFinished() {
        val finished = FfiWidgetPendingEvent(
            name = "adhkar_session_completed",
            propsJson = """{"category":"morning","duration_ms":90000,"dhikr_count":31}""",
            completedAtMs = now - 3_600_000L,
        )
        val unknown = FfiWidgetPendingEvent(name = "other", propsJson = "{}", completedAtMs = null)
        openEngine("widget").use { engine ->
            coordinator(engine).use { coordinator ->
                assertFalse("The saved consent is not known yet", coordinator.isReadyToDrain())
                coordinator.onConsentChanged(false)
                assertTrue("Events are dropped by design", coordinator.isReadyToDrain())
                coordinator.trackWidgetEvents(listOf(finished))
                coordinator.onConsentChanged(true)
                assertTrue(coordinator.isReadyToDrain())
                coordinator.trackWidgetEvents(listOf(finished, unknown))
                coordinator.flush()
            }
        }
        val event = postHogEvents().single()
        assertEquals("adhkar_session_completed", event.text("event"))
        assertEquals(BayaanPostHogClient.formatIso8601Utc(now - 3_600_000L), event.text("timestamp"))
        assertEquals("morning", event.props.text("category"))
        assertEquals("31", event.props.text("dhikr_count"))
    }

    @Test
    fun earlierAnrsAreReportedOnceAndNotFromBeforeTheFirstLaunch() {
        fun anr(timestampMs: Long) = ProcessExitRecord(
            reason = ProcessExitReason.ANR,
            timestampMs = timestampMs,
            processName = "com.bayaan.app",
            description = "Input dispatching timed out",
            importance = 100,
            pssKb = 1L,
            readTrace = { "\"main\" prio=5" },
        )
        val old = anr(now - 1_000L)
        val new = anr(now + 1_000L)
        openEngine("exits").use { engine ->
            engine.analyticsSetConsent(true)
            listOf(listOf(old), listOf(new, old), listOf(new, old)).forEach { exits ->
                coordinator(engine, processExits = { exits }).use { it.hydrateConsentFromRust() }
            }
        }
        val event = sentryEvents().single()
        assertEquals("fatal", event.text("level"))
        assertEquals(BayaanPostHogClient.formatIso8601Utc(new.timestampMs), event.text("timestamp"))
        assertEquals("\"main\" prio=5", event.getValue("extra").jsonObject.text("trace"))
    }

    @Test
    fun anrTraceStartsAtTheMainThread() {
        val dump = "----- pid 1 -----\nZygote loaded classes=1\n\"main\" prio=5 tid=1 Blocked\n  at a.b"
        assertEquals("\"main\" prio=5 tid=1 Blocked\n  at a.b", mainThreadTrace(dump))
        assertEquals("no threads", mainThreadTrace("no threads"))
    }

    @Test
    fun coldBootWatchdogIgnoresAProcessWithoutUi() = runTest {
        val reports = mutableListOf<ColdBootTimeoutReport>()
        ColdBootWatchdog(
            dispatcher = StandardTestDispatcher(testScheduler),
            clockMs = { testScheduler.currentTime },
            onTimeout = { reports += it },
            armOnUiLaunch = true,
        ).use { watchdog ->
            watchdog.start(ColdBootWatchdog.PHASE_OPEN_FAST)
            watchdog.updatePhase(ColdBootWatchdog.PHASE_RUST_HYDRATE)
            advanceTimeBy(60_000L)
            runCurrent()
            assertTrue(reports.isEmpty())
            assertFalse(watchdog.didTimeout)

            watchdog.onUiLaunched()
            advanceTimeBy(8_000L)
            runCurrent()
            assertEquals(8_000L, reports.single().elapsedMs)
            assertEquals(ColdBootWatchdog.PHASE_RUST_HYDRATE, reports.single().lastPhase)
        }
    }
}
