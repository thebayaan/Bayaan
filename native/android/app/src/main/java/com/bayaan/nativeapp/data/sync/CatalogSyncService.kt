package com.bayaan.nativeapp.data.sync

import android.util.Log
import com.bayaan.core.ffi.BayaanEngineInterface
import com.bayaan.core.ffi.FfiCatalogApiSyncPlan
import com.bayaan.nativeapp.BuildConfig
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.CacheControl
import okhttp3.OkHttpClient
import okhttp3.Request

/** Lightweight HTTP response returned by [CatalogSyncHttpTransport]. */
data class CatalogSyncHttpResponse(
    val statusCode: Int,
    val body: String,
)

/**
 * Injectable thin HTTP GET transport for [CatalogSyncService].
 * Production uses [OkHttpCatalogSyncTransport]; unit tests inject deterministic mocks.
 */
fun interface CatalogSyncHttpTransport {
    suspend fun get(
        url: String,
        headers: Map<String, String>,
        timeoutMs: Long,
    ): CatalogSyncHttpResponse
}

/**
 * Production OkHttp transport deriving a per-call timeout from Bayaan's shared [OkHttpClient]
 * (sharing connection pool & dispatcher; bypassing HTTP cache to match `cache: 'no-store'`).
 */
class OkHttpCatalogSyncTransport(
    private val client: OkHttpClient,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) : CatalogSyncHttpTransport {
    override suspend fun get(
        url: String,
        headers: Map<String, String>,
        timeoutMs: Long,
    ): CatalogSyncHttpResponse = withContext(ioDispatcher) {
        val clampedMs = timeoutMs.coerceIn(MIN_TIMEOUT_MS, MAX_TIMEOUT_MS)
        val perCallClient = client.newBuilder()
            .callTimeout(clampedMs, TimeUnit.MILLISECONDS)
            .connectTimeout(clampedMs, TimeUnit.MILLISECONDS)
            .readTimeout(clampedMs, TimeUnit.MILLISECONDS)
            .build()
        val requestBuilder = Request.Builder()
            .url(url)
            .cacheControl(CacheControl.FORCE_NETWORK)
            .get()
        headers.forEach { (key, value) -> requestBuilder.header(key, value) }
        perCallClient.newCall(requestBuilder.build()).execute().use { response ->
            CatalogSyncHttpResponse(
                statusCode = response.code,
                body = response.body?.string().orEmpty(),
            )
        }
    }

    private companion object {
        const val MIN_TIMEOUT_MS = 500L
        const val MAX_TIMEOUT_MS = 600_000L
    }
}

/**
 * Native Android runtime configuration for `A-CT-01` catalog synchronization (`BAYAAN_API_URL`,
 * `BAYAAN_API_KEY`, optional `BAYAAN_KILLSWITCH_URL`, optional `BAYAAN_CATALOG_VERSION_ENDPOINT`).
 *
 * Unconfigured endpoints remain strict zero-network no-ops matching `origin/develop`.
 */
data class CatalogSyncConfiguration(
    val apiBaseUrl: String? = null,
    val apiKey: String? = null,
    val killswitchUrl: String? = null,
    val catalogVersionEndpoint: String? = null,
) {
    companion object {
        fun fromBuildConfig(): CatalogSyncConfiguration = CatalogSyncConfiguration(
            apiBaseUrl = BuildConfig.BAYAAN_API_URL.trim().takeIf { it.isNotEmpty() },
            apiKey = BuildConfig.BAYAAN_API_KEY.trim().takeIf { it.isNotEmpty() },
            killswitchUrl = BuildConfig.BAYAAN_KILLSWITCH_URL.trim().takeIf { it.isNotEmpty() },
            catalogVersionEndpoint = BuildConfig.BAYAAN_CATALOG_VERSION_ENDPOINT.trim()
                .takeIf { it.isNotEmpty() },
        )
    }
}

/** Summary of one [CatalogSyncService.syncNow] execution. */
data class CatalogSyncOutcome(
    val backendEnabled: Boolean,
    val fallbackApplied: Boolean,
    val catalogVersionUpdatedTo: String?,
    val apiPagesFetched: Int,
    val activeReciterCount: UInt?,
)

/**
 * Thin fail-open Android OkHttp runtime hook for `A-CT-01` (1:1 parity with iOS
 * `CatalogSyncService.swift` and `origin/develop` `catalogVersionPoll.ts` + `dataService.ts`):
 * - Remote killswitch evaluation reverting to Rust's bundled 224-reciter fallback (`reciters-fallback.json`)
 * - Catalog version polling updating `bayaan:lastSeenCatalogVersion`
 * - Optional paginated `/v1/reciters` refresh
 *
 * All JSON parsing, fail-open rules, debounce/retry windows, pagination URL construction,
 * watermark comparison, and `RECITER_MERGES` folding live exclusively in Rust (`bayaan-content::catalog_sync`).
 */
class CatalogSyncService(
    private val engineProvider: () -> BayaanEngineInterface,
    val configuration: CatalogSyncConfiguration = CatalogSyncConfiguration.fromBuildConfig(),
    private val transport: CatalogSyncHttpTransport,
    private val scope: CoroutineScope,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val nowMsProvider: () -> Long = { System.currentTimeMillis() },
) {
    private val stateLock = Any()
    private var lastVersionPollAtMs: Long? = null
    private var lastApiRefreshAtMs: Long? = null
    private var isApiDisrupted: Boolean = false
    private var inFlightDeferred: Deferred<CatalogSyncOutcome>? = null

    /** Triggers an asynchronous fail-open cold-start catalog sync (strict no-op when unconfigured). */
    fun scheduleLaunchSync() {
        scope.launch(ioDispatcher) {
            try {
                syncNow(recheckKillswitch = true)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                Log.w(TAG, "Launch catalog sync failed (fail-open)", err)
            }
        }
    }

    /** Triggers an asynchronous fail-open foreground catalog sync obeying Rust debounce intervals. */
    fun scheduleForegroundSync() {
        scope.launch(ioDispatcher) {
            try {
                syncNow(recheckKillswitch = true)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                Log.w(TAG, "Foreground catalog sync failed (fail-open)", err)
            }
        }
    }

    /**
     * Runs killswitch evaluation, `catalogVersionPoll`, and optional backend API refresh in
     * Rust-governed order, coalescing concurrent callers onto a single in-flight operation.
     */
    suspend fun syncNow(recheckKillswitch: Boolean = true): CatalogSyncOutcome {
        val active = synchronized(stateLock) {
            val existing = inFlightDeferred
            if (existing != null && !existing.isCompleted) {
                existing
            } else {
                val next = scope.async(ioDispatcher, start = CoroutineStart.LAZY) {
                    performSync(recheckKillswitch = recheckKillswitch)
                }
                inFlightDeferred = next
                next.invokeOnCompletion {
                    synchronized(stateLock) {
                        if (inFlightDeferred === next) {
                            inFlightDeferred = null
                        }
                    }
                }
                next
            }
        }
        return active.await()
    }

    private suspend fun performSync(recheckKillswitch: Boolean): CatalogSyncOutcome {
        val engine = engineProvider()
        val nowMs = nowMsProvider()
        val (prevApiRefreshAtMs, prevDisrupted, prevVersionPollAtMs) = synchronized(stateLock) {
            Triple(lastApiRefreshAtMs, isApiDisrupted, lastVersionPollAtMs)
        }

        val apiPlan = engine.catalogPlanApiSync(
            apiBaseUrl = configuration.apiBaseUrl,
            apiKey = configuration.apiKey,
            killswitchUrl = configuration.killswitchUrl,
            lastRefreshAtMs = prevApiRefreshAtMs,
            isDisrupted = prevDisrupted,
            nowMs = nowMs,
        )

        // 1. Optional Remote Killswitch (`services/dataService.ts:31-50`).
        //    Unconfigured URL skips cleanly with zero network requests.
        val ksUrl = apiPlan.killswitchUrl
        if (recheckKillswitch && ksUrl != null) {
            val response = safeGet(
                url = ksUrl,
                headers = emptyMap(),
                timeoutMs = apiPlan.killswitchTimeoutMs.toSafeTimeoutMs(),
            )
            if (response != null) {
                val status = response.statusCode.coerceIn(0, UShort.MAX_VALUE.toInt()).toUShort()
                val ksResult = runCatching {
                    engine.catalogEvaluateKillswitchResponse(
                        httpStatus = status,
                        body = response.body,
                    )
                }.getOrNull()
                if (ksResult != null && !ksResult.useBackendApi) {
                    return CatalogSyncOutcome(
                        backendEnabled = false,
                        fallbackApplied = ksResult.fallbackApplied,
                        catalogVersionUpdatedTo = null,
                        apiPagesFetched = 0,
                        activeReciterCount = ksResult.activeReciterCount,
                    )
                }
            }
        }

        var updatedVersion: String? = null
        var apiPagesFetched = 0
        var lastReciterCount: UInt? = null

        // 2. Optional Catalog Version Poll (`services/catalogVersionPoll.ts`).
        //    Unconfigured endpoint returns `shouldPoll = false` from Rust (strict no-op).
        val pollPlan = engine.catalogPlanVersionPoll(
            endpointUrl = configuration.catalogVersionEndpoint,
            lastPolledAtMs = prevVersionPollAtMs,
            nowMs = nowMs,
        )
        val pollEndpoint = pollPlan.endpointUrl
        if (pollPlan.shouldPoll && pollEndpoint != null) {
            synchronized(stateLock) { lastVersionPollAtMs = nowMs }
            val response = safeGet(
                url = pollEndpoint,
                headers = emptyMap(),
                timeoutMs = pollPlan.timeoutMs.toSafeTimeoutMs(),
            )
            if (response != null) {
                val status = response.statusCode.coerceIn(0, UShort.MAX_VALUE.toInt()).toUShort()
                val decision = runCatching {
                    engine.catalogEvaluateVersionPollResponse(
                        httpStatus = status,
                        body = response.body,
                    )
                }.getOrNull()
                val remoteVersion = decision?.remoteVersion
                if (decision != null && decision.shouldRefetch && remoteVersion != null) {
                    var refetchSucceeded = true
                    val versionedUrl = decision.versionedUrl
                    if (versionedUrl != null) {
                        val catalogResponse = safeGet(
                            url = versionedUrl,
                            headers = emptyMap(),
                            timeoutMs = apiPlan.refreshTimeoutMs.toSafeTimeoutMs(),
                        )
                        val loaded = if (catalogResponse != null && catalogResponse.statusCode in 200..299) {
                            runCatching { engine.loadRecitersJson(catalogResponse.body) }.getOrNull()
                        } else {
                            null
                        }
                        if (loaded != null) {
                            lastReciterCount = loaded
                            apiPagesFetched += 1
                        } else {
                            refetchSucceeded = false
                        }
                    } else if (apiPlan.canFetchFromApi) {
                        val fetchResult = fetchPaginatedApiCatalog(
                            engine = engine,
                            apiPlan = apiPlan,
                            timeoutMs = apiPlan.refreshTimeoutMs.toSafeTimeoutMs(),
                        )
                        apiPagesFetched += fetchResult.pagesFetched
                        if (fetchResult.activeReciterCount != null) {
                            lastReciterCount = fetchResult.activeReciterCount
                        }
                        refetchSucceeded = fetchResult.succeeded
                        synchronized(stateLock) {
                            if (fetchResult.succeeded) {
                                lastApiRefreshAtMs = nowMs
                                isApiDisrupted = false
                            } else {
                                isApiDisrupted = true
                            }
                        }
                    }

                    if (refetchSucceeded) {
                        val committed = runCatching {
                            engine.catalogCheckVersion(remoteVersion = remoteVersion)
                        }.getOrDefault(false)
                        if (committed) {
                            updatedVersion = remoteVersion
                        }
                    }
                }
            }
        }

        // 3. Optional Paginated Backend API Refresh (`services/dataService.ts:135-171`).
        //    Only runs when BOTH `BAYAAN_API_URL` and `BAYAAN_API_KEY` are configured.
        if (apiPagesFetched == 0 && apiPlan.canFetchFromApi && apiPlan.shouldRefreshNow) {
            val timeoutMs = if (prevApiRefreshAtMs == null) {
                apiPlan.firstLoadTimeoutMs.toSafeTimeoutMs()
            } else {
                apiPlan.refreshTimeoutMs.toSafeTimeoutMs()
            }
            synchronized(stateLock) { lastApiRefreshAtMs = nowMs }
            val fetchResult = fetchPaginatedApiCatalog(
                engine = engine,
                apiPlan = apiPlan,
                timeoutMs = timeoutMs,
            )
            apiPagesFetched += fetchResult.pagesFetched
            if (fetchResult.activeReciterCount != null) {
                lastReciterCount = fetchResult.activeReciterCount
            }
            synchronized(stateLock) { isApiDisrupted = !fetchResult.succeeded }
        }

        return CatalogSyncOutcome(
            backendEnabled = true,
            fallbackApplied = false,
            catalogVersionUpdatedTo = updatedVersion,
            apiPagesFetched = apiPagesFetched,
            activeReciterCount = lastReciterCount,
        )
    }

    private suspend fun fetchPaginatedApiCatalog(
        engine: BayaanEngineInterface,
        apiPlan: FfiCatalogApiSyncPlan,
        timeoutMs: Long,
    ): PaginatedFetchResult {
        val apiBaseUrl = configuration.apiBaseUrl ?: return PaginatedFetchResult(0, null, false)
        val headers = buildMap {
            put("Content-Type", "application/json")
            val apiKey = configuration.apiKey?.trim()
            if (!apiKey.isNullOrEmpty()) {
                put("Authorization", "Bearer $apiKey")
            }
        }

        var page = 1u
        var fetched = 0
        var latestCount: UInt? = null

        while (page <= MAX_API_PAGES) {
            val pageUrl = engine.catalogBuildRecitersApiPageUrl(
                apiBaseUrl = apiBaseUrl,
                page = page,
                limit = apiPlan.pageSize,
            ) ?: return PaginatedFetchResult(fetched, latestCount, fetched > 0)

            val response = safeGet(
                url = pageUrl,
                headers = headers,
                timeoutMs = timeoutMs,
            )
            if (response == null || response.statusCode !in 200..299) {
                return PaginatedFetchResult(fetched, latestCount, false)
            }
            val count = runCatching { engine.loadRecitersJson(response.body) }.getOrNull()
                ?: return PaginatedFetchResult(fetched, latestCount, false)
            fetched += 1
            latestCount = count

            val nextPage = engine.catalogParseRecitersApiNextPage(
                pageJson = response.body,
                currentPage = page,
            ) ?: break
            page = nextPage
        }

        return PaginatedFetchResult(fetched, latestCount, fetched > 0)
    }

    private suspend fun safeGet(
        url: String,
        headers: Map<String, String>,
        timeoutMs: Long,
    ): CatalogSyncHttpResponse? = try {
        transport.get(url = url, headers = headers, timeoutMs = timeoutMs)
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (err: Throwable) {
        Log.d(TAG, "Fail-open catalog GET error for $url: ${err.message}")
        null
    }

    private data class PaginatedFetchResult(
        val pagesFetched: Int,
        val activeReciterCount: UInt?,
        val succeeded: Boolean,
    )

    companion object {
        private const val TAG = "CatalogSyncService"
        private val MAX_API_PAGES: UInt = 50u
        private const val MIN_TIMEOUT_MS = 500L
        private const val MAX_TIMEOUT_MS = 600_000L

        private fun ULong.toSafeTimeoutMs(): Long =
            coerceAtMost(MAX_TIMEOUT_MS.toULong()).toLong().coerceAtLeast(MIN_TIMEOUT_MS)

        fun create(
            engineProvider: () -> BayaanEngineInterface,
            okHttpClient: OkHttpClient,
            scope: CoroutineScope,
            configuration: CatalogSyncConfiguration = CatalogSyncConfiguration.fromBuildConfig(),
            ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
        ): CatalogSyncService = CatalogSyncService(
            engineProvider = engineProvider,
            configuration = configuration,
            transport = OkHttpCatalogSyncTransport(
                client = okHttpClient,
                ioDispatcher = ioDispatcher,
            ),
            scope = scope,
            ioDispatcher = ioDispatcher,
        )
    }
}
