package com.bayaan.nativeapp.data.download

import java.io.File
import java.util.concurrent.TimeUnit
import okhttp3.Cache
import okhttp3.OkHttpClient

/**
 * Pure OkHttp transport factory (`okhttp:4.12.1+` security floor enforced in Gradle).
 * Zero API endpoints, URL builders, R2 cache-busting rules, or JSON DTOs live here.
 */
object BayaanOkHttpFactory {
    private const val CACHE_DIR_NAME = "bayaan_http_cache"
    private const val CACHE_MAX_BYTES = 16L * 1024L * 1024L

    fun createClient(cacheDir: File? = null): OkHttpClient {
        val builder = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(60, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
        if (cacheDir != null) {
            val httpCacheDir = File(cacheDir, CACHE_DIR_NAME)
            builder.cache(Cache(httpCacheDir, CACHE_MAX_BYTES))
        }
        return builder.build()
    }
}
