package com.bayaan.nativeapp.data.sync

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.StagedRustTestHarness
import java.io.File
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI tests for Android `A-CT-01` [CatalogSyncService] & [OkHttpCatalogSyncTransport],
 * mirroring `ios/Tests/BayaanCoreTests/CatalogSyncAndLicensesTests.swift` against the real
 * compiled Rust `libbayaan_ffi.so` and staged parity assets (`reciters-fallback.json`):
 *
 * 1. Unconfigured default is a strict zero-network no-op.
 * 2. Remote killswitch `{"useBackendApi": false}` reverts to Rust's bundled 224-reciter fallback
 *    and skips backend API calls; HTTP 503 and transport exceptions fail open.
 * 3. `catalogVersionPoll` commits `bayaan:lastSeenCatalogVersion`, obeys the 5-minute foreground
 *    debounce, keeps the watermark unchanged on refetch error, and rejects downgrades.
 * 4. Paginated `/v1/reciters` refresh fetches all pages with Bearer auth, obeys healthy 5-minute
 *    refresh / 60-second disrupted retry cadences, and fails open on HTTP 503 / network errors.
 * 5. `RECITER_MERGES` remaps legacy `yaser-salamah` (`37761060-bd83-4b46-8fec-e71627eb0531`) to
 *    canonical `yasser-salamah` (`b5312425-cc6b-4e53-b862-5b389c5dea94`) across catalog & UserDb.
 * 6. Concurrent `syncNow()` callers coalesce onto a single in-flight network operation.
 * 7. Real [OkHttpCatalogSyncTransport] executes live HTTP against [MockWebServer] with
 *    `Authorization: Bearer` + `CacheControl.FORCE_NETWORK` and fails open on HTTP 503.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class CatalogSyncServiceTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private data class RecordedRequest(
        val url: String,
        val headers: Map<String, String>,
        val timeoutMs: Long,
    )

    private fun paginatedApiPayload(
        reciterId: String,
        reciterName: String,
        totalPages: Int,
    ): String = """
        {
          "data": [{
            "id": "$reciterId",
            "name": "$reciterName",
            "slug": "$reciterId",
            "rewayat": [{
              "id": "$reciterId-rw",
              "name": "Hafs",
              "style": "Murattal",
              "server": "https://cdn.thebayaan.com/test/$reciterId",
              "surah_list": [1]
            }]
          }],
          "meta": { "total_pages": $totalPages }
        }
    """.trimIndent()

    // ── 1. Unconfigured Default Is Strict Zero-Network No-Op ─────────────────────────────────

    @Test
    fun unconfiguredCatalogSyncIsStrictZeroNetworkNoOp() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        BayaanEngine.inMemory().use { engine ->
            val recorded = CopyOnWriteArrayList<String>()
            val configs = listOf(
                CatalogSyncConfiguration(),
                CatalogSyncConfiguration(
                    apiBaseUrl = "https://api.thebayaan.com",
                    apiKey = "",
                    killswitchUrl = null,
                    catalogVersionEndpoint = null,
                ),
            )

            for (cfg in configs) {
                val service = CatalogSyncService(
                    engineProvider = { engine },
                    configuration = cfg,
                    transport = CatalogSyncHttpTransport { url, _, _ ->
                        recorded.add(url)
                        CatalogSyncHttpResponse(statusCode = 200, body = "{}")
                    },
                    scope = backgroundScope,
                    ioDispatcher = dispatcher,
                )
                val outcome = service.syncNow()
                assertTrue("Unconfigured build must keep backendEnabled=true", outcome.backendEnabled)
                assertFalse("Unconfigured build must not apply fallback", outcome.fallbackApplied)
                assertNull("Unconfigured build must not advance version watermark", outcome.catalogVersionUpdatedTo)
                assertEquals("Unconfigured build must fetch 0 pages", 0, outcome.apiPagesFetched)
                assertNull("Unconfigured build must leave activeReciterCount null", outcome.activeReciterCount)
            }

            assertTrue(
                "Default unconfigured build must perform zero phone-home requests, got $recorded",
                recorded.isEmpty(),
            )
        }
    }

    // ── 2. Killswitch=false Restores Bundled 224-Reciter Fallback & HTTP 503 Fails Open ──────

    @Test
    fun killswitchFalseServesBundled224RecitersAndSkipsBackendApiWhile503FailsOpen() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("killswitch_fallback"),
            ioDispatcher = dispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            val baseline = engine.searchReciters(
                query = null,
                rewayahFilter = null,
                styleFilter = null,
                favoritesOnly = false,
            )
            assertEquals("Expected bundled 224-reciter fallback catalog", 224, baseline.size)

            // Inject an API-only reciter -> 225 active reciters prior to killswitch activation.
            val syntheticApiReciter = paginatedApiPayload(
                reciterId = "android-api-only-reciter",
                reciterName = "Android API Only Reciter",
                totalPages = 1,
            )
            assertEquals(225u, engine.loadRecitersJson(syntheticApiReciter))
            assertNotNull(engine.getReciter("android-api-only-reciter"))

            val ksRecorded = CopyOnWriteArrayList<String>()
            val ksService = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(
                    apiBaseUrl = "https://api.thebayaan.com",
                    apiKey = "test-api-key",
                    killswitchUrl = "https://cdn.thebayaan.com/config/killswitch.json",
                    catalogVersionEndpoint = null,
                ),
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    ksRecorded.add(url)
                    if (url.contains("killswitch.json")) {
                        CatalogSyncHttpResponse(statusCode = 200, body = """{"useBackendApi": false}""")
                    } else {
                        error("Backend API must not be requested when killswitch returns useBackendApi=false: $url")
                    }
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
            )

            val outcome = ksService.syncNow()
            assertFalse(outcome.backendEnabled)
            assertTrue(outcome.fallbackApplied)
            assertEquals(224u, outcome.activeReciterCount)
            assertEquals(0, outcome.apiPagesFetched)
            assertNull(outcome.catalogVersionUpdatedTo)
            assertEquals(
                listOf("https://cdn.thebayaan.com/config/killswitch.json"),
                ksRecorded.toList(),
            )
            assertNull(
                "API-only reciter must be purged after bundled fallback restore",
                engine.getReciter("android-api-only-reciter"),
            )
            assertEquals(
                224,
                engine.searchReciters(null, null, null, false).size,
            )

            // Fail-open verification #1: HTTP 503 on killswitch allows API refresh to proceed.
            val failOpenRecorded = CopyOnWriteArrayList<String>()
            val failOpenService = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(
                    apiBaseUrl = "https://api.thebayaan.com",
                    apiKey = "test-api-key",
                    killswitchUrl = "https://cdn.thebayaan.com/config/killswitch.json",
                    catalogVersionEndpoint = null,
                ),
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    failOpenRecorded.add(url)
                    if (url.contains("killswitch.json")) {
                        CatalogSyncHttpResponse(statusCode = 503, body = """{"useBackendApi": false}""")
                    } else {
                        CatalogSyncHttpResponse(statusCode = 200, body = syntheticApiReciter)
                    }
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
            )

            val failOpenOutcome = failOpenService.syncNow()
            assertTrue(failOpenOutcome.backendEnabled)
            assertFalse(failOpenOutcome.fallbackApplied)
            assertEquals(1, failOpenOutcome.apiPagesFetched)
            assertEquals(225u, failOpenOutcome.activeReciterCount)
            assertEquals(2, failOpenRecorded.size)
            assertNotNull(engine.getReciter("android-api-only-reciter"))

            // Fail-open verification #2: transport IOException on killswitch also allows API refresh.
            assertEquals(224u, engine.catalogRestoreBundledFallbackReciters())
            val ioFailOpenRecorded = CopyOnWriteArrayList<String>()
            val ioFailOpenService = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(
                    apiBaseUrl = "https://api.thebayaan.com",
                    apiKey = "test-api-key",
                    killswitchUrl = "https://cdn.thebayaan.com/config/killswitch.json",
                    catalogVersionEndpoint = null,
                ),
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    ioFailOpenRecorded.add(url)
                    if (url.contains("killswitch.json")) {
                        throw IOException("Simulated CDN timeout")
                    }
                    CatalogSyncHttpResponse(statusCode = 200, body = syntheticApiReciter)
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
            )

            val ioFailOpenOutcome = ioFailOpenService.syncNow()
            assertTrue(ioFailOpenOutcome.backendEnabled)
            assertFalse(ioFailOpenOutcome.fallbackApplied)
            assertEquals(1, ioFailOpenOutcome.apiPagesFetched)
            assertEquals(225u, ioFailOpenOutcome.activeReciterCount)
            assertEquals(2, ioFailOpenRecorded.size)
        }
    }

    // ── 3. catalogVersionPoll Watermark Commit, 5-Min Debounce & Downgrade Rejection ─────────

    @Test
    fun catalogVersionPollCommitsWatermarkDebouncesForegroundAndRejectsDowngrades() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        BayaanEngine.inMemory().use { engine ->
            val clockMs = AtomicLong(1_700_000_000_000L)
            val advertisedVersion = AtomicInteger(9)
            val recorded = CopyOnWriteArrayList<String>()

            val versionedCatalogJson = """
                [{
                  "id": "poll-reciter-1",
                  "name": "Poll Reciter One",
                  "slug": "poll-reciter-1",
                  "rewayat": [{
                    "id": "poll-rw-1",
                    "name": "Hafs",
                    "style": "Murattal",
                    "server": "https://cdn.thebayaan.com/poll",
                    "surah_list": [1, 2]
                  }]
                }]
            """.trimIndent()

            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(
                    apiBaseUrl = null,
                    apiKey = null,
                    killswitchUrl = null,
                    catalogVersionEndpoint = "https://cdn.thebayaan.com/catalog/version.json",
                ),
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    recorded.add(url)
                    when {
                        url.contains("version.json") -> {
                            val ver = advertisedVersion.get()
                            CatalogSyncHttpResponse(
                                statusCode = 200,
                                body = """{"version": $ver, "url": "https://cdn.thebayaan.com/catalog/v$ver.json"}""",
                            )
                        }
                        url.contains("v9.json") -> CatalogSyncHttpResponse(
                            statusCode = 200,
                            body = versionedCatalogJson,
                        )
                        url.contains("v10.json") -> CatalogSyncHttpResponse(
                            statusCode = 500,
                            body = "internal error",
                        )
                        else -> CatalogSyncHttpResponse(statusCode = 404, body = "")
                    }
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                nowMsProvider = { clockMs.get() },
            )

            assertNull(engine.catalogLastSeenVersion())

            // 1. Cold-start poll upgrades watermark to "9" and loads versioned catalog.
            val first = service.syncNow()
            assertEquals("9", first.catalogVersionUpdatedTo)
            assertEquals(1, first.apiPagesFetched)
            assertEquals(1u, first.activeReciterCount)
            assertEquals("9", engine.catalogLastSeenVersion())
            assertNotNull(engine.getReciter("poll-reciter-1"))
            assertEquals(2, recorded.size)

            // 2. Foreground resume within 5 minutes is strictly debounced (zero extra network calls).
            clockMs.set(1_700_000_000_000L + 60_000L)
            val debounced = service.syncNow()
            assertNull(debounced.catalogVersionUpdatedTo)
            assertEquals(0, debounced.apiPagesFetched)
            assertEquals(2, recorded.size)

            // Exact 5-minute boundary is also still debounced (Rust uses strict `>` 300_000 ms).
            clockMs.set(1_700_000_000_000L + 5 * 60_000L)
            val boundaryDebounced = service.syncNow()
            assertNull(boundaryDebounced.catalogVersionUpdatedTo)
            assertEquals(2, recorded.size)

            // 3. After > 5 minutes, polls version.json again; same version 9 triggers no refetch.
            clockMs.set(1_700_000_000_000L + 5 * 60_000L + 1L)
            val sameVersion = service.syncNow()
            assertNull(sameVersion.catalogVersionUpdatedTo)
            assertEquals(0, sameVersion.apiPagesFetched)
            assertEquals(3, recorded.size)

            // 4. Failed versioned catalog fetch (HTTP 500 for v10) must NOT advance watermark.
            advertisedVersion.set(10)
            clockMs.set(clockMs.get() + 5 * 60_000L + 1L)
            val failedUpgrade = service.syncNow()
            assertNull(failedUpgrade.catalogVersionUpdatedTo)
            assertEquals(0, failedUpgrade.apiPagesFetched)
            assertEquals("9", engine.catalogLastSeenVersion())
            assertEquals(5, recorded.size)

            // 5. Downgrade to version 8 is rejected both via poll and direct catalogCheckVersion.
            advertisedVersion.set(8)
            clockMs.set(clockMs.get() + 5 * 60_000L + 1L)
            val downgradePoll = service.syncNow()
            assertNull(downgradePoll.catalogVersionUpdatedTo)
            assertEquals(0, downgradePoll.apiPagesFetched)
            assertFalse("v8.json must never be fetched on downgrade", recorded.any { it.contains("v8.json") })
            assertFalse("Direct downgrade via catalogCheckVersion must fail", engine.catalogCheckVersion("8"))
            assertEquals("9", engine.catalogLastSeenVersion())
        }
    }

    // ── 4. Paginated /v1/reciters Refresh + Fail-Open Error Handling & Retry Cadence ─────────

    @Test
    fun paginatedRecitersApiRefreshFetchesAllPagesAndFailsOpenOnErrors() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("paginated_api"),
            ioDispatcher = dispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            assertEquals(224, engine.searchReciters(null, null, null, false).size)

            val clockMs = AtomicLong(1_700_000_000_000L)
            val mode = AtomicInteger(0) // 0=2-page success, 1=HTTP 503, 2=IOException, 3=recovery
            val requests = CopyOnWriteArrayList<RecordedRequest>()

            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(
                    apiBaseUrl = "https://api.thebayaan.com/",
                    apiKey = "secret-bearer-token",
                    killswitchUrl = null,
                    catalogVersionEndpoint = null,
                ),
                transport = CatalogSyncHttpTransport { url, headers, timeoutMs ->
                    requests.add(RecordedRequest(url, headers, timeoutMs))
                    when (mode.get()) {
                        0 -> when {
                            url.contains("page=1&") -> CatalogSyncHttpResponse(
                                statusCode = 200,
                                body = paginatedApiPayload("api-page-1-reciter", "Page One Reciter", totalPages = 2),
                            )
                            url.contains("page=2&") -> CatalogSyncHttpResponse(
                                statusCode = 200,
                                body = paginatedApiPayload("api-page-2-reciter", "Page Two Reciter", totalPages = 2),
                            )
                            else -> error("Unexpected paginated URL: $url")
                        }
                        1 -> CatalogSyncHttpResponse(statusCode = 503, body = "Service Unavailable")
                        2 -> throw IOException("Simulated socket reset")
                        else -> CatalogSyncHttpResponse(
                            statusCode = 200,
                            body = paginatedApiPayload("api-recovered-reciter", "Recovered Reciter", totalPages = 1),
                        )
                    }
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                nowMsProvider = { clockMs.get() },
            )

            // 1. Initial multi-page sync fetches pages 1 and 2 with Bearer auth and the 2-minute background limit.
            val first = service.syncNow()
            assertTrue(first.backendEnabled)
            assertFalse(first.fallbackApplied)
            assertEquals(2, first.apiPagesFetched)
            assertEquals(226u, first.activeReciterCount)
            assertEquals(
                listOf(
                    "https://api.thebayaan.com/v1/reciters?page=1&limit=200",
                    "https://api.thebayaan.com/v1/reciters?page=2&limit=200",
                ),
                requests.map { it.url },
            )
            requests.forEach { req ->
                assertEquals("Bearer secret-bearer-token", req.headers["Authorization"])
                assertEquals("application/json", req.headers["Content-Type"])
                assertEquals(120_000L, req.timeoutMs)
            }
            assertNotNull(engine.getReciter("api-page-1-reciter"))
            assertNotNull(engine.getReciter("api-page-2-reciter"))

            // 2. Healthy cadence: call within 5 minutes is debounced.
            clockMs.addAndGet(60_000L)
            val healthyDebounced = service.syncNow()
            assertEquals(0, healthyDebounced.apiPagesFetched)
            assertEquals(2, requests.size)

            // 3. Fail-open HTTP 503 after 5-minute refresh interval: preserves catalog & enters disrupted retry mode.
            mode.set(1)
            clockMs.addAndGet(240_000L) // total +300_000 ms from first load
            val err503 = service.syncNow()
            assertTrue(err503.backendEnabled)
            assertFalse(err503.fallbackApplied)
            assertEquals(0, err503.apiPagesFetched)
            assertNull(err503.activeReciterCount)
            assertEquals(3, requests.size)
            assertEquals(120_000L, requests.last().timeoutMs)
            assertNotNull(engine.getReciter("api-page-1-reciter"))
            assertNotNull(engine.getReciter("api-page-2-reciter"))

            // 4. Disrupted retry cadence: debounced at +30s, retries at +60s; IOException fails open.
            mode.set(2)
            clockMs.addAndGet(30_000L)
            assertEquals(0, service.syncNow().apiPagesFetched)
            assertEquals(3, requests.size)

            clockMs.addAndGet(30_000L) // +60_000 ms since 503 failure
            val errIo = service.syncNow()
            assertTrue(errIo.backendEnabled)
            assertEquals(0, errIo.apiPagesFetched)
            assertEquals(4, requests.size)

            // 5. Recovers cleanly on next 60s retry window.
            mode.set(3)
            clockMs.addAndGet(60_000L)
            val recovered = service.syncNow()
            assertTrue(recovered.backendEnabled)
            assertEquals(1, recovered.apiPagesFetched)
            assertEquals(227u, recovered.activeReciterCount)
            assertEquals(5, requests.size)
            assertNotNull(engine.getReciter("api-recovered-reciter"))
        }
    }

    // ── 5. RECITER_MERGES Remaps yaser-salamah -> yasser-salamah ─────────────────────────────

    @Test
    fun reciterMergesRemapsYaserSalamahToYasserSalamah() {
        BayaanEngine.inMemory().use { engine ->
            val duplicateJson = """
                [
                  {
                    "id": "37761060-bd83-4b46-8fec-e71627eb0531",
                    "name": "Yaser Salamah",
                    "slug": "yaser-salamah",
                    "rewayat": [{
                      "id": "rw-old-yaser",
                      "name": "Hafs",
                      "style": "Murattal",
                      "server": "https://cdn.thebayaan.com/yaser-old",
                      "surah_list": [1]
                    }]
                  },
                  {
                    "id": "b5312425-cc6b-4e53-b862-5b389c5dea94",
                    "name": "Yasser Salamah",
                    "slug": "yasser-salamah",
                    "rewayat": [{
                      "id": "rw-new-yasser",
                      "name": "Hafs",
                      "style": "Murattal",
                      "server": "https://cdn.thebayaan.com/yasser-new",
                      "surah_list": [1, 2]
                    }]
                  }
                ]
            """.trimIndent()

            assertEquals(1u, engine.loadRecitersJson(duplicateJson))

            val resolvedById = engine.getReciter("37761060-bd83-4b46-8fec-e71627eb0531")
            assertNotNull(resolvedById)
            assertEquals("b5312425-cc6b-4e53-b862-5b389c5dea94", resolvedById!!.id)
            assertEquals("yasser-salamah", resolvedById.slug)

            val resolvedBySlug = engine.getReciterBySlug("yaser-salamah")
            assertNotNull(resolvedBySlug)
            assertEquals("b5312425-cc6b-4e53-b862-5b389c5dea94", resolvedBySlug!!.id)
            assertEquals("yasser-salamah", resolvedBySlug.slug)

            engine.toggleFavoriteReciter(
                reciterId = "37761060-bd83-4b46-8fec-e71627eb0531",
                rewayatId = null,
                nowMs = 1_700_000_000_000L,
            )
            val migrated = engine.applyReciterMerges()
            assertTrue("Expected at least 1 merged UserDb row, got $migrated", migrated >= 1u)

            val favs = engine.listFavoriteReciters()
            assertTrue(
                "Canonical yasser-salamah ID must exist in favorites",
                favs.any { it.reciterId == "b5312425-cc6b-4e53-b862-5b389c5dea94" },
            )
            assertFalse(
                "Legacy yaser-salamah ID must be rewritten out of favorites",
                favs.any { it.reciterId == "37761060-bd83-4b46-8fec-e71627eb0531" },
            )
        }
    }

    // ── 6. Concurrent syncNow() Coalescing ───────────────────────────────────────────────────

    @Test
    fun concurrentSyncNowCallsCoalesceIntoSingleInFlightRequest() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        BayaanEngine.inMemory().use { engine ->
            val transportEntered = CompletableDeferred<Unit>()
            val gate = CompletableDeferred<Unit>()
            val transportCalls = AtomicInteger(0)
            val payload = paginatedApiPayload(
                reciterId = "coalesced-reciter",
                reciterName = "Coalesced Reciter",
                totalPages = 1,
            )

            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(
                    apiBaseUrl = "https://api.thebayaan.com",
                    apiKey = "coalesce-key",
                ),
                transport = CatalogSyncHttpTransport { _, _, _ ->
                    transportCalls.incrementAndGet()
                    transportEntered.complete(Unit)
                    gate.await()
                    CatalogSyncHttpResponse(statusCode = 200, body = payload)
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
            )

            val call1 = async(dispatcher) { service.syncNow() }
            val call2 = async(dispatcher) { service.syncNow() }
            transportEntered.await()
            assertEquals("Expected single coalesced transport request", 1, transportCalls.get())

            gate.complete(Unit)
            val out1 = call1.await()
            val out2 = call2.await()
            assertEquals(1, transportCalls.get())
            assertEquals(out1, out2)
            assertEquals(1, out1.apiPagesFetched)
            assertEquals(1u, out1.activeReciterCount)
        }
    }

    // ── 7. Live OkHttpCatalogSyncTransport Against Local MockWebServer ───────────────────────

    @Test
    fun okHttpCatalogSyncTransportSendsBearerAuthNoCacheAndFailsOpenOn503() = runBlocking {
        val server = MockWebServer()
        server.start()
        val ioScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val okHttp = OkHttpClient.Builder()
            .connectTimeout(3, TimeUnit.SECONDS)
            .readTimeout(3, TimeUnit.SECONDS)
            .build()

        try {
            val baseUrl = server.url("").toString().trimEnd('/')
            server.enqueue(
                MockResponse()
                    .setResponseCode(200)
                    .setBody(paginatedApiPayload("okhttp-reciter-1", "OkHttp Reciter", totalPages = 1)),
            )

            BayaanEngine.inMemory().use { engine ->
                val service = CatalogSyncService.create(
                    engineProvider = { engine },
                    okHttpClient = okHttp,
                    scope = ioScope,
                    configuration = CatalogSyncConfiguration(
                        apiBaseUrl = baseUrl,
                        apiKey = "live-okhttp-key",
                    ),
                    ioDispatcher = Dispatchers.IO,
                )

                val outcome = service.syncNow()
                assertTrue(outcome.backendEnabled)
                assertEquals(1, outcome.apiPagesFetched)
                assertEquals(1u, outcome.activeReciterCount)
                assertNotNull(engine.getReciter("okhttp-reciter-1"))

                val recorded = server.takeRequest(3, TimeUnit.SECONDS)
                assertNotNull(recorded)
                assertEquals("/v1/reciters?page=1&limit=200", recorded!!.path)
                assertEquals("Bearer live-okhttp-key", recorded.getHeader("Authorization"))
                assertTrue(
                    "Expected FORCE_NETWORK / no-cache Cache-Control header, got ${recorded.getHeader("Cache-Control")}",
                    recorded.getHeader("Cache-Control").orEmpty().contains("no-cache", ignoreCase = true),
                )

                // Second service hitting HTTP 503 fails open cleanly without throwing.
                server.enqueue(MockResponse().setResponseCode(503).setBody("unavailable"))
                val failOpenService = CatalogSyncService.create(
                    engineProvider = { engine },
                    okHttpClient = okHttp,
                    scope = ioScope,
                    configuration = CatalogSyncConfiguration(
                        apiBaseUrl = baseUrl,
                        apiKey = "live-okhttp-key",
                    ),
                    ioDispatcher = Dispatchers.IO,
                )
                val failed = failOpenService.syncNow()
                assertTrue(failed.backendEnabled)
                assertFalse(failed.fallbackApplied)
                assertEquals(0, failed.apiPagesFetched)
                assertNull(failed.activeReciterCount)
            }
        } finally {
            ioScope.cancel()
            okHttp.dispatcher.executorService.shutdown()
            okHttp.connectionPool.evictAll()
            server.shutdown()
        }
    }

    // @ai-start
    // ── 8. Saved Catalogue, Reconnect, Shared Deadline & Killswitch Debounce ─────────────────

    private val apiConfiguration = CatalogSyncConfiguration(
        apiBaseUrl = "https://api.thebayaan.com",
        apiKey = "key",
        killswitchUrl = "https://cdn.thebayaan.com/config/killswitch.json",
    )

    /** An assets folder whose bundled list holds the single reciter `bundled`. */
    private fun newAssetsDir(name: String): File {
        val root = tempFolder.newFolder(name)
        File(root, "data").mkdirs()
        File(root, "data/reciters-fallback.json")
            .writeText(paginatedApiPayload("bundled", "Bundled Reciter", totalPages = 1))
        return root
    }

    private fun cacheFileIn(assetsDir: File): File =
        File(assetsDir, "data/${CatalogSyncService.CACHE_FILE_NAME}")

    private fun openEngine(assetsDir: File): BayaanEngine = BayaanEngine.openFast(
        assetsDir = assetsDir.absolutePath,
        userDbPath = null,
        initialLanguage = FfiLanguageCode.EN,
        memoryTier = FfiMemoryTier.STANDARD4_GB,
    )

    private fun ok(body: String) = CatalogSyncHttpResponse(statusCode = 200, body = body)

    private fun twoPageResponse(url: String): CatalogSyncHttpResponse = when {
        url.contains("killswitch") -> ok("""{"useBackendApi": true}""")
        url.contains("page=1&") -> ok(paginatedApiPayload("page-1", "Page One", totalPages = 2))
        else -> ok(paginatedApiPayload("page-2", "Page Two", totalPages = 2))
    }

    @Test
    fun completeDownloadIsSavedOnceAndSurvivesRestartAndAssetReload() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val assetsDir = newAssetsDir("saved_catalog")
        val changes = AtomicInteger(0)

        openEngine(assetsDir).use { engine ->
            assertNotNull(engine.getReciter("bundled"))
            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = apiConfiguration,
                transport = CatalogSyncHttpTransport { url, _, _ -> twoPageResponse(url) },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                cacheFile = cacheFileIn(assetsDir),
                onCatalogChanged = { changes.incrementAndGet() },
            )
            assertEquals(2, service.syncNow().apiPagesFetched)
            assertEquals(1, changes.get())

            engine.reloadAssetsDir(assetsDir.absolutePath, null)
            assertNotNull("An asset reload must keep the live catalogue", engine.getReciter("page-1"))
            assertNotNull(engine.getReciter("page-2"))
        }

        openEngine(assetsDir).use { restarted ->
            assertNotNull("An offline launch must show the saved catalogue", restarted.getReciter("page-1"))
            assertNotNull(restarted.getReciter("page-2"))
        }
        assertEquals(
            setOf(CatalogSyncService.CACHE_FILE_NAME, "reciters-fallback.json"),
            File(assetsDir, "data").list().orEmpty().toSet(),
        )
    }

    @Test
    fun failedPageChangesNothingAndReconnectRetriesAtOnce() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val assetsDir = newAssetsDir("reconnect")
        val clockMs = AtomicLong(1_700_000_000_000L)
        val requests = CopyOnWriteArrayList<String>()
        val changes = AtomicInteger(0)
        var isServerUp = false

        openEngine(assetsDir).use { engine ->
            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = apiConfiguration,
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    requests.add(url)
                    if (!isServerUp && url.contains("page=2&")) {
                        CatalogSyncHttpResponse(statusCode = 503, body = "")
                    } else {
                        twoPageResponse(url)
                    }
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                nowMsProvider = { clockMs.get() },
                cacheFile = cacheFileIn(assetsDir),
                onCatalogChanged = { changes.incrementAndGet() },
            )

            service.syncNow()
            assertTrue(service.apiDisrupted.value)
            assertNull(engine.getReciter("page-1"))
            assertFalse(cacheFileIn(assetsDir).exists())
            assertEquals(0, changes.get())

            isServerUp = true
            clockMs.addAndGet(1_000L)
            requests.clear()
            service.scheduleForegroundSync()
            assertTrue("A foreground start is still debounced", requests.isEmpty())

            service.scheduleReconnectSync()
            assertEquals(3, requests.size)
            assertFalse(service.apiDisrupted.value)
            assertNotNull(engine.getReciter("page-1"))
            assertTrue(cacheFileIn(assetsDir).isFile)
            assertEquals(1, changes.get())
        }
    }

    @Test
    fun reconnectRetriesAfterVersionCheckLostWithTheConnection() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        BayaanEngine.inMemory().use { engine ->
            val requests = CopyOnWriteArrayList<String>()
            val connectionLost = CompletableDeferred<Unit>()
            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(
                    catalogVersionEndpoint = "https://cdn.thebayaan.com/catalog/version.json",
                ),
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    requests.add(url)
                    if (requests.size == 1) {
                        connectionLost.await()
                        throw IOException("Simulated connection loss")
                    }
                    if (url.contains("version.json")) {
                        ok("""{"version": 9, "url": "https://cdn.thebayaan.com/catalog/v9.json"}""")
                    } else {
                        ok(paginatedApiPayload("versioned", "Versioned Reciter", totalPages = 1))
                    }
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
            )

            service.scheduleForegroundSync()
            service.scheduleReconnectSync()
            assertEquals("The retry waits for the running sync", 1, requests.size)

            connectionLost.complete(Unit)
            testScheduler.runCurrent()
            assertEquals(3, requests.size)
            assertNotNull(engine.getReciter("versioned"))
        }
    }

    @Test
    fun reconnectSendsNothingWhenUnconfigured() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        BayaanEngine.inMemory().use { engine ->
            val requests = CopyOnWriteArrayList<String>()
            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = CatalogSyncConfiguration(),
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    requests.add(url)
                    ok("{}")
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
            )
            service.scheduleReconnectSync()
            assertTrue(requests.isEmpty())
            assertFalse(service.apiDisrupted.value)
        }
    }

    @Test
    fun activeKillswitchDropsTheSavedCatalogueAndIsAskedOncePerInterval() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val assetsDir = newAssetsDir("killswitch_cache")
        cacheFileIn(assetsDir).writeText(paginatedApiPayload("cached", "Cached Reciter", totalPages = 1))
        val clockMs = AtomicLong(1_700_000_000_000L)
        val requests = CopyOnWriteArrayList<String>()

        openEngine(assetsDir).use { engine ->
            assertNotNull(engine.getReciter("cached"))
            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = apiConfiguration,
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    requests.add(url)
                    ok("""{"useBackendApi": false}""")
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                nowMsProvider = { clockMs.get() },
                cacheFile = cacheFileIn(assetsDir),
            )

            assertFalse(service.syncNow().backendEnabled)
            assertFalse(cacheFileIn(assetsDir).exists())
            engine.reloadAssetsDir(assetsDir.absolutePath, null)
            assertNull(engine.getReciter("cached"))
            assertEquals(1, requests.size)

            clockMs.addAndGet(60_000L)
            service.syncNow()
            assertEquals("The killswitch obeys the refresh interval", 1, requests.size)

            clockMs.addAndGet(240_000L)
            service.syncNow()
            assertEquals(2, requests.size)
        }
    }

    @Test
    fun allPagesShareOneTwoMinuteLimit() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        BayaanEngine.inMemory().use { engine ->
            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = apiConfiguration.copy(killswitchUrl = null),
                transport = CatalogSyncHttpTransport { url, _, _ ->
                    delay(70_000L)
                    twoPageResponse(url)
                },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
            )
            val outcome = service.syncNow()
            assertEquals(1, outcome.apiPagesFetched)
            assertNull(outcome.activeReciterCount)
            assertTrue(service.apiDisrupted.value)
        }
    }

    @Test
    fun versionWatermarkFollowsTheSavedCatalogue() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val clockMs = AtomicLong(1_700_000_000_000L)
        val requests = CopyOnWriteArrayList<String>()
        val versionConfiguration = CatalogSyncConfiguration(
            catalogVersionEndpoint = "https://cdn.thebayaan.com/catalog/version.json",
        )
        val transport = CatalogSyncHttpTransport { url, _, _ ->
            requests.add(url)
            if (url.contains("version.json")) {
                ok("""{"version": 9, "url": "https://cdn.thebayaan.com/catalog/v9.json"}""")
            } else {
                ok(paginatedApiPayload("versioned", "Versioned Reciter", totalPages = 1))
            }
        }

        BayaanEngine.inMemory().use { engine ->
            val notAFolder = tempFolder.newFile("not-a-folder")
            CatalogSyncService(
                engineProvider = { engine },
                configuration = versionConfiguration,
                transport = transport,
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                cacheFile = File(notAFolder, CatalogSyncService.CACHE_FILE_NAME),
            ).syncNow()
            assertNotNull(engine.getReciter("versioned"))
            assertNull("An unsaved catalogue must be downloaded again", engine.catalogLastSeenVersion())

            val cacheFile = File(tempFolder.newFolder("versioned"), CatalogSyncService.CACHE_FILE_NAME)
            val service = CatalogSyncService(
                engineProvider = { engine },
                configuration = versionConfiguration,
                transport = transport,
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                nowMsProvider = { clockMs.get() },
                cacheFile = cacheFile,
            )
            service.syncNow()
            assertEquals("9", engine.catalogLastSeenVersion())
            assertTrue(cacheFile.delete())

            // The same version is downloaded again only while its saved copy is missing.
            requests.clear()
            clockMs.addAndGet(5 * 60_000L + 1L)
            service.syncNow()
            assertTrue(cacheFile.isFile)
            assertEquals(2, requests.size)
            clockMs.addAndGet(5 * 60_000L + 1L)
            service.syncNow()
            assertEquals(3, requests.size)
        }
    }

    @Test
    fun okHttpTransportStopsWaitingWhenCancelled() = runBlocking {
        val server = MockWebServer()
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
        server.start()
        val okHttp = OkHttpClient()
        try {
            val startedAtNs = System.nanoTime()
            val response = withTimeoutOrNull(300L) {
                OkHttpCatalogSyncTransport(okHttp)
                    .get(server.url("/").toString(), emptyMap(), timeoutMs = 20_000L)
            }
            val elapsedMs = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - startedAtNs)
            assertNull(response)
            assertTrue("Cancellation took $elapsedMs ms", elapsedMs < 10_000L)
        } finally {
            okHttp.dispatcher.executorService.shutdown()
            okHttp.connectionPool.evictAll()
            server.shutdown()
        }
    }
    // @ai-end
}
