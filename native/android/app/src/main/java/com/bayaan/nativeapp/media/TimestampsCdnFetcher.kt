package com.bayaan.nativeapp.media

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request

/** Thin CDN HTTP fetcher passing raw timestamp JSON straight into Rust `TimestampsDb`. */
fun interface TimestampsCdnFetcher {
    suspend fun fetchJson(url: String): String?
}

/** OkHttp-backed [TimestampsCdnFetcher] reusing the process-wide [OkHttpClient]. */
class OkHttpTimestampsCdnFetcher(
    private val client: OkHttpClient,
) : TimestampsCdnFetcher {
    override suspend fun fetchJson(url: String): String? = withContext(Dispatchers.IO) {
        try {
            val request = Request.Builder().url(url).get().build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) return@use null
                response.body?.string()?.takeIf { it.isNotBlank() }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            null
        }
    }
}
