package com.bayaan.nativeapp.data.sync

import android.util.Log
import com.bayaan.core.ffi.BayaanEngineInterface
import com.bayaan.core.ffi.FfiCatalogApiSyncPlan
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.data.bootstrap.AssetBootstrapManager
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import okhttp3.CacheControl
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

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
 * Cancelling the calling coroutine cancels the HTTP call.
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
        val httpCall = perCallClient.newCall(requestBuilder.build())
        suspendCancellableCoroutine { continuation ->
            continuation.invokeOnCancellation { httpCall.cancel() }
            httpCall.enqueue(
                object : Callback {
                    override fun onFailure(call: Call, e: IOException) {
                        continuation.resumeWithException(e)
                    }

                    override fun onResponse(call: Call, response: Response) {
                        continuation.resumeWith(
                            runCatching {
                                response.use {
                                    CatalogSyncHttpResponse(
                                        statusCode = it.code,
                                        body = it.body?.string().orEmpty(),
                                    )
                                }
                            },
                        )
                    }
                },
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
 * - Coming back online retries at once ([scheduleReconnectSync]) and [apiDisrupted] tells the UI
 *   that the last catalogue download failed
 *
 * A complete download replaces [cacheFile], which Rust merges over the bundled list whenever it
 * loads the assets, so the live catalogue survives a restart, an asset reload and offline use.
 * [onCatalogChanged] runs after such a download unless Rust already emitted `CatalogUpdated` for it.
 *
 * Reciter parsing, fail-open rules, debounce/retry windows, pagination URL construction,
 * watermark comparison, and `RECITER_MERGES` folding live exclusively in Rust (`bayaan-content::catalog_sync`).
 */
class CatalogSyncService(
    private val engineProvider: () -> BayaanEngineInterface,
    val configuration: CatalogSyncConfiguration = CatalogSyncConfiguration.fromBuildConfig(),
    private val transport: CatalogSyncHttpTransport,
    private val scope: CoroutineScope,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val nowMsProvider: () -> Long = { System.currentTimeMillis() },
    private val cacheFile: File? = null,
    private val onCatalogChanged: () -> Unit = {},
) {
    private val stateLock = Any()
    private var lastVersionPollAtMs: Long? = null
    private var lastApiRefreshAtMs: Long? = null
    private var inFlightDeferred: Deferred<CatalogSyncOutcome>? = null

    private val _apiDisrupted = MutableStateFlow(false)

    /** `true` while the last attempted catalogue download failed; stays `false` when unconfigured. */
    val apiDisrupted: StateFlow<Boolean> = _apiDisrupted.asStateFlow()

    /** Triggers an asynchronous fail-open cold-start catalog sync (strict no-op when unconfigured). */
    fun scheduleLaunchSync() = launchFailOpen("Launch") {
        syncNow(recheckKillswitch = true)
    }

    /** Triggers an asynchronous fail-open foreground catalog sync obeying Rust debounce intervals. */
    fun scheduleForegroundSync() = launchFailOpen("Foreground") {
        syncNow(recheckKillswitch = true)
    }

    /**
     * Downloads the catalogue again when the network comes back, without waiting for the debounce
     * (`refreshReciters` in `services/dataService.ts`). A sync already in flight may have gone out
     * on the lost connection, so only its success counts as this retry. One that downloaded
     * nothing (debounced, or only its version check was due) does not.
     */
    fun scheduleReconnectSync() = launchFailOpen("Reconnect") {
        val running = synchronized(stateLock) { inFlightDeferred }
        val outcome = try {
            running?.await()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            Log.w(TAG, "The sync before the reconnect failed", err)
            null
        }
        val isDone = outcome != null && !_apiDisrupted.value &&
            (outcome.apiPagesFetched > 0 || !outcome.backendEnabled)
        if (!isDone) {
            syncNow(recheckKillswitch = true, force = true)
        }
    }

    private fun launchFailOpen(label: String, block: suspend () -> Unit) {
        scope.launch(ioDispatcher) {
            try {
                block()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                Log.w(TAG, "$label catalog sync failed (fail-open)", err)
            }
        }
    }

    /**
     * Runs killswitch evaluation, `catalogVersionPoll`, and optional backend API refresh in
     * Rust-governed order, coalescing concurrent callers onto a single in-flight operation.
     * [force] skips the debounce intervals; the killswitch still applies.
     */
    suspend fun syncNow(
        recheckKillswitch: Boolean = true,
        force: Boolean = false,
    ): CatalogSyncOutcome {
        val active = synchronized(stateLock) {
            val existing = inFlightDeferred
            if (existing != null && !existing.isCompleted) {
                existing
            } else {
                val next = scope.async(ioDispatcher, start = CoroutineStart.LAZY) {
                    performSync(recheckKillswitch = recheckKillswitch, force = force)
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

    private suspend fun performSync(recheckKillswitch: Boolean, force: Boolean): CatalogSyncOutcome {
        val engine = engineProvider()
        val nowMs = nowMsProvider()
        val (prevApiRefreshAtMs, prevVersionPollAtMs) = synchronized(stateLock) {
            lastApiRefreshAtMs to lastVersionPollAtMs
        }

        val apiPlan = engine.catalogPlanApiSync(
            apiBaseUrl = configuration.apiBaseUrl,
            apiKey = configuration.apiKey,
            killswitchUrl = configuration.killswitchUrl,
            lastRefreshAtMs = prevApiRefreshAtMs,
            isDisrupted = _apiDisrupted.value,
            nowMs = nowMs,
        )
        // Unconfigured endpoint returns `shouldPoll = false` from Rust (strict no-op).
        val pollPlan = engine.catalogPlanVersionPoll(
            endpointUrl = configuration.catalogVersionEndpoint,
            lastPolledAtMs = if (force) null else prevVersionPollAtMs,
            nowMs = nowMs,
        )
        val isApiRefreshDue = apiPlan.canFetchFromApi && (force || apiPlan.shouldRefreshNow)

        // The killswitch guards a download, so it is only asked when one is due
        // (`refreshOnForeground` in `services/dataService.ts`).
        if (!isApiRefreshDue && !pollPlan.shouldPoll) {
            return CatalogSyncOutcome(
                backendEnabled = true,
                fallbackApplied = false,
                catalogVersionUpdatedTo = null,
                apiPagesFetched = 0,
                activeReciterCount = null,
            )
        }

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
                    // Otherwise the next launch or asset reload would bring the API list back.
                    cacheFile?.delete()
                    synchronized(stateLock) {
                        if (isApiRefreshDue) lastApiRefreshAtMs = nowMs
                        if (pollPlan.shouldPoll) lastVersionPollAtMs = nowMs
                    }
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
        var pagesFetched = 0
        var applied: AppliedCatalog? = null
        var isApiTried = false

        // 2. Optional Catalog Version Poll (`services/catalogVersionPoll.ts`).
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
                val versionedUrl = decision?.versionedUrl
                // The saved copy of the version already seen can be gone (e.g. after the killswitch).
                val isSeenVersionLost = versionedUrl != null && cacheFile?.isFile == false &&
                    remoteVersion == runCatching { engine.catalogLastSeenVersion() }.getOrNull()
                if (decision != null && remoteVersion != null &&
                    (decision.shouldRefetch || isSeenVersionLost)
                ) {
                    var refetchSucceeded = true
                    if (versionedUrl != null) {
                        val catalogResponse = safeGet(
                            url = versionedUrl,
                            headers = emptyMap(),
                            timeoutMs = apiPlan.refreshTimeoutMs.toSafeTimeoutMs(),
                        )
                        if (catalogResponse != null && catalogResponse.statusCode in 200..299) {
                            applied = parseReciters(catalogResponse.body)?.let { applyCatalog(engine, it) }
                        }
                        if (applied != null) pagesFetched += 1
                        refetchSucceeded = applied?.isSaved == true
                        // With an API configured, its own download below decides.
                        if (applied != null || !apiPlan.canFetchFromApi) {
                            _apiDisrupted.value = applied == null
                        }
                    } else if (apiPlan.canFetchFromApi) {
                        isApiTried = true
                        val fetchResult = refreshFromApi(engine, apiPlan, nowMs)
                        pagesFetched += fetchResult.pagesFetched
                        applied = fetchResult.applied
                        refetchSucceeded = applied?.isSaved == true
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
        if (applied == null && !isApiTried && isApiRefreshDue) {
            val fetchResult = refreshFromApi(engine, apiPlan, nowMs)
            pagesFetched += fetchResult.pagesFetched
            applied = fetchResult.applied
        }

        // `catalogCheckVersion` already emitted `CatalogUpdated` for a committed version.
        if (applied != null && updatedVersion == null) {
            onCatalogChanged()
        }

        return CatalogSyncOutcome(
            backendEnabled = true,
            fallbackApplied = false,
            catalogVersionUpdatedTo = updatedVersion,
            apiPagesFetched = pagesFetched,
            activeReciterCount = applied?.reciterCount,
        )
    }

    /**
     * Downloads every page, then swaps the whole list in, so a failed page changes nothing.
     *
     * No screen waits for this download (the saved or bundled list is already showing), so it
     * always gets the long limit, shared by all pages. The 8 s first-load limit only bounds RN's
     * splash screen.
     */
    private suspend fun refreshFromApi(
        engine: BayaanEngineInterface,
        apiPlan: FfiCatalogApiSyncPlan,
        nowMs: Long,
    ): ApiFetchResult {
        synchronized(stateLock) { lastApiRefreshAtMs = nowMs }
        val timeoutMs = apiPlan.refreshTimeoutMs.toSafeTimeoutMs()
        var pagesFetched = 0
        val reciters = withTimeoutOrNull(timeoutMs) {
            downloadApiReciters(engine, apiPlan, timeoutMs, onPage = { pagesFetched += 1 })
        }
        val applied = reciters?.let { applyCatalog(engine, it) }
        // An empty list is an answer from a reachable backend, but never replaces the catalogue.
        _apiDisrupted.value = reciters == null || (reciters.isNotEmpty() && applied == null)
        return ApiFetchResult(pagesFetched, applied)
    }

    private suspend fun downloadApiReciters(
        engine: BayaanEngineInterface,
        apiPlan: FfiCatalogApiSyncPlan,
        timeoutMs: Long,
        onPage: () -> Unit,
    ): List<JsonElement>? {
        val apiBaseUrl = configuration.apiBaseUrl ?: return null
        val headers = buildMap {
            put("Content-Type", "application/json")
            val apiKey = configuration.apiKey?.trim()
            if (!apiKey.isNullOrEmpty()) {
                put("Authorization", "Bearer $apiKey")
            }
        }

        val reciters = mutableListOf<JsonElement>()
        var page = 1u
        while (page <= MAX_API_PAGES) {
            val pageUrl = engine.catalogBuildRecitersApiPageUrl(
                apiBaseUrl = apiBaseUrl,
                page = page,
                limit = apiPlan.pageSize,
            ) ?: return null

            val response = safeGet(
                url = pageUrl,
                headers = headers,
                timeoutMs = timeoutMs,
            )
            if (response == null || response.statusCode !in 200..299) return null
            reciters.addAll(parseReciters(response.body) ?: return null)
            onPage()

            page = engine.catalogParseRecitersApiNextPage(
                pageJson = response.body,
                currentPage = page,
            ) ?: break
        }
        return reciters
    }

    /** The raw reciter rows of `[...]` or `{"data": [...]}`, or `null` when [body] is neither. */
    private fun parseReciters(body: String): List<JsonElement>? = runCatching {
        when (val root = Json.parseToJsonElement(body)) {
            is JsonArray -> root
            is JsonObject ->
                root["data"]?.takeUnless { it is JsonNull }?.jsonArray ?: emptyList<JsonElement>()
            else -> null
        }
    }.getOrNull()

    /** Loads a complete reciter list into Rust and saves it; `null` when it is empty or invalid. */
    private fun applyCatalog(
        engine: BayaanEngineInterface,
        reciters: List<JsonElement>,
    ): AppliedCatalog? {
        if (reciters.isEmpty()) return null
        val json = JsonArray(reciters).toString()
        val count = runCatching { engine.loadRecitersJson(json) }.getOrNull() ?: return null
        return AppliedCatalog(reciterCount = count, isSaved = saveCatalog(json))
    }

    private fun saveCatalog(json: String): Boolean {
        val target = cacheFile ?: return true
        val temp = AssetBootstrapManager.tempFileFor(target)
        return try {
            target.parentFile?.mkdirs()
            FileOutputStream(temp).use { out ->
                out.write(json.toByteArray(Charsets.UTF_8))
                out.fd.sync()
            }
            AssetBootstrapManager.atomicReplace(temp, target)
            true
        } catch (err: Exception) {
            Log.w(TAG, "Could not save the downloaded catalog", err)
            temp.delete()
            false
        }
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

    private data class AppliedCatalog(
        val reciterCount: UInt,
        val isSaved: Boolean,
    )

    private data class ApiFetchResult(
        val pagesFetched: Int,
        val applied: AppliedCatalog?,
    )

    companion object {
        /** The name Rust looks for in the `data/` folder of the assets directory. */
        const val CACHE_FILE_NAME = "reciters_cache.json"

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
            cacheFile: File? = null,
            onCatalogChanged: () -> Unit = {},
        ): CatalogSyncService = CatalogSyncService(
            engineProvider = engineProvider,
            configuration = configuration,
            transport = OkHttpCatalogSyncTransport(
                client = okHttpClient,
                ioDispatcher = ioDispatcher,
            ),
            scope = scope,
            ioDispatcher = ioDispatcher,
            cacheFile = cacheFile,
            onCatalogChanged = onCatalogChanged,
        )
    }
}
