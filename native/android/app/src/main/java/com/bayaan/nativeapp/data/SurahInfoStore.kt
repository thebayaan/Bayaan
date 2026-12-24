package com.bayaan.nativeapp.data

import android.content.Context
import android.util.Log
import com.bayaan.nativeapp.data.bootstrap.ApkAssetSource
import com.bayaan.nativeapp.data.bootstrap.AssetSource
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json

/**
 * The bundled "Learn about this surah" articles (`data/surahInfo.json`, English HTML), read from
 * the APK so they do not depend on the first-launch extraction.
 *
 * The file is parsed on the first request and kept; a failed read is tried again on the next one.
 */
class SurahInfoStore(
    private val assetSource: AssetSource,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    @Serializable
    private data class Entry(val text: String)

    private val loadMutex = Mutex()

    @Volatile
    private var articles: Map<String, Entry>? = null

    /** The article of [surahId] (1..114) as HTML, or `null` when there is none or it cannot be read. */
    suspend fun html(surahId: Int): String? {
        val loaded = articles ?: loadMutex.withLock {
            articles ?: load()?.also { articles = it }
        }
        return loaded?.get(surahId.toString())?.text?.takeIf { it.isNotBlank() }
    }

    private suspend fun load(): Map<String, Entry>? = withContext(ioDispatcher) {
        try {
            val body = assetSource.open(ASSET_PATH).use { it.readBytes().toString(Charsets.UTF_8) }
            json.decodeFromString(MapSerializer(String.serializer(), Entry.serializer()), body)
        } catch (err: IOException) {
            Log.w(TAG, "Could not read $ASSET_PATH", err)
            null
        } catch (err: SerializationException) {
            Log.w(TAG, "Could not parse $ASSET_PATH", err)
            null
        }
    }

    companion object {
        private const val TAG = "SurahInfoStore"
        private const val ASSET_PATH = "data/surahInfo.json"
        private val json = Json { ignoreUnknownKeys = true }

        @Volatile
        private var shared: SurahInfoStore? = null

        /** The process-wide store, so that every surah menu shares one parsed copy. */
        fun get(context: Context): SurahInfoStore = shared ?: synchronized(this) {
            shared ?: SurahInfoStore(ApkAssetSource(context.applicationContext.assets))
                .also { shared = it }
        }
    }
}
