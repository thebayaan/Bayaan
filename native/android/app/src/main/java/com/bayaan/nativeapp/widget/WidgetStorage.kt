package com.bayaan.nativeapp.widget

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Android AppWidget transport & per-instance configuration cache backed by
 * `<sharedPrefsDir>/bayaan_widgets.xml`.
 *
 * Strictly preserves `origin/develop` RN v2 keys:
 * - `config.<appWidgetId>` (all 5 configurable widgets survive in-place Play Store upgrades)
 * - `pendingTasbeeh`, `adhkarSession`, `pendingEvents` (drained into Rust `UserDb`)
 * - `snapshot`, `content`, `catalog` (serialized strictly from Rust `BayaanEngine.buildWidgetSnapshotWithOptions`)
 * - `widgets.playbackOverride`, `commandQueue`, `commandsHandledThrough`, `artworkRequests`
 *
 * Zero portable domain state is owned here: Rust `UserDb` is the single source of truth.
 */
object WidgetStorage {
    const val PREFS_NAME = "bayaan_widgets"
    const val KEY_SNAPSHOT = "snapshot"
    const val KEY_CONTENT = "content"
    const val KEY_CATALOG = "catalog"
    const val KEY_SITUATIONAL = "situational"
    const val KEY_QUEUE = "commandQueue"
    const val KEY_TASBEEH = "pendingTasbeeh"
    const val KEY_PLAYBACK_OVERRIDE = "widgets.playbackOverride"
    const val KEY_ARTWORK_REQUESTS = "artworkRequests"
    const val KEY_ADHKAR_SESSION = "adhkarSession"
    const val KEY_PENDING_EVENTS = "pendingEvents"
    const val KEY_HANDLED_THROUGH = "commandsHandledThrough"
    private const val CONFIG_KEY_PREFIX = "config."
    private const val KEY_ADHKAR_PERIOD_PREFIX = "adhkarPeriod."
    private const val MAX_REQUESTED_RECITERS = 50

    fun configKey(appWidgetId: Int): String = "$CONFIG_KEY_PREFIX$appWidgetId"

    private fun prefs(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    // ── Rust-Generated Snapshot / Content / Catalog / Situational Caches ──────

    fun writeSnapshot(context: Context, json: String) {
        prefs(context).edit().putString(KEY_SNAPSHOT, json).apply()
    }

    fun readSnapshotJson(context: Context): String? =
        prefs(context).getString(KEY_SNAPSHOT, null)

    fun readSnapshot(context: Context): WidgetSnapshot? =
        WidgetWireModels.decodeSnapshot(readSnapshotJson(context))

    fun writeContent(context: Context, json: String) {
        prefs(context).edit().putString(KEY_CONTENT, json).apply()
    }

    fun readContentJson(context: Context): String? =
        prefs(context).getString(KEY_CONTENT, null)

    fun readContent(context: Context): WidgetContent? =
        WidgetWireModels.decodeContent(readContentJson(context))

    fun writeCatalog(context: Context, json: String) {
        prefs(context).edit().putString(KEY_CATALOG, json).apply()
    }

    fun readCatalogJson(context: Context): String? =
        prefs(context).getString(KEY_CATALOG, null)

    fun readCatalog(context: Context): WidgetCatalog? =
        WidgetWireModels.decodeCatalog(readCatalogJson(context))

    fun writeSituational(context: Context, json: String) {
        prefs(context).edit().putString(KEY_SITUATIONAL, json).apply()
    }

    fun readSituationalJson(context: Context): String? =
        prefs(context).getString(KEY_SITUATIONAL, null)

    fun readSituational(context: Context): WidgetSituationalCache? =
        WidgetWireModels.decodeSituational(readSituationalJson(context))

    fun writeAdhkarPeriodCache(context: Context, periodWire: String, json: String) {
        prefs(context).edit().putString("$KEY_ADHKAR_PERIOD_PREFIX$periodWire", json).apply()
    }

    fun readAdhkarPeriodCacheJson(context: Context, periodWire: String): String? =
        prefs(context).getString("$KEY_ADHKAR_PERIOD_PREFIX$periodWire", null)

    // ── Ephemeral 60s Optimistic Playback Override ────────────────────────────

    fun writePlaybackOverride(context: Context, override: PlaybackOverride) {
        prefs(context).edit()
            .putString(KEY_PLAYBACK_OVERRIDE, PlaybackOverrideState.encodeOverride(override))
            .commit()
    }

    fun readPlaybackOverrideJson(context: Context): String? =
        prefs(context).getString(KEY_PLAYBACK_OVERRIDE, null)

    fun clearPlaybackOverride(context: Context) {
        prefs(context).edit().remove(KEY_PLAYBACK_OVERRIDE).apply()
    }

    // ── Command Queue & Watermark ─────────────────────────────────────────────

    @Synchronized
    fun enqueueCommand(context: Context, command: JSONObject, nowMs: Long = System.currentTimeMillis()): Long {
        val raw = prefs(context).getString(KEY_QUEUE, "[]") ?: "[]"
        val queue = runCatching { JSONArray(raw) }.getOrDefault(JSONArray())
        queue.put(JSONObject().put("command", command).put("enqueuedAt", nowMs))
        prefs(context).edit().putString(KEY_QUEUE, queue.toString()).commit()
        return nowMs
    }

    @Synchronized
    fun markCommandsHandled(context: Context, throughMs: Long) {
        val current = prefs(context).getLong(KEY_HANDLED_THROUGH, 0L)
        if (throughMs > current) {
            prefs(context).edit().putLong(KEY_HANDLED_THROUGH, throughMs).commit()
        }
    }

    fun isHandled(context: Context, enqueuedAtMs: Long): Boolean =
        prefs(context).getLong(KEY_HANDLED_THROUGH, 0L) >= enqueuedAtMs

    @Synchronized
    fun takeQueue(context: Context): String {
        val value = prefs(context).getString(KEY_QUEUE, "[]") ?: "[]"
        prefs(context).edit().remove(KEY_QUEUE).commit()
        return value
    }

    // ── Pending Tasbeeh (Updated & Drained via Rust FFI) ──────────────────────

    @Synchronized
    fun readPendingTasbeehJson(context: Context): String =
        prefs(context).getString(KEY_TASBEEH, null)?.takeIf { it.isNotBlank() } ?: "[]"

    @Synchronized
    fun writePendingTasbeehJson(context: Context, json: String) {
        prefs(context).edit().putString(KEY_TASBEEH, json).commit()
    }

    /** Rewrites `pendingTasbeeh` in one step, so a tap can neither undo a drain nor lose another tap. */
    @Synchronized
    fun updatePendingTasbeeh(context: Context, transform: (String) -> String): String {
        val updated = transform(readPendingTasbeehJson(context))
        writePendingTasbeehJson(context, updated)
        return updated
    }

    /** Atomically reads and clears `pendingTasbeeh` for Rust `drainPendingWidgetTasbeeh`. */
    @Synchronized
    fun takePendingTasbeeh(context: Context): String? {
        val raw = prefs(context).getString(KEY_TASBEEH, null)
        prefs(context).edit().remove(KEY_TASBEEH).commit()
        return raw?.takeIf { it.isNotBlank() && it.trim() != "[]" }
    }

    /** Puts the taps of a failed drain back in front of the ones made since. */
    @Synchronized
    fun restorePendingTasbeeh(context: Context, pendingJson: String) {
        val newer = runCatching { JSONArray(readPendingTasbeehJson(context)) }.getOrDefault(JSONArray())
        if (newer.length() == 0) {
            writePendingTasbeehJson(context, pendingJson)
            return
        }
        val merged = runCatching { JSONArray(pendingJson) }.getOrNull() ?: return
        for (i in 0 until newer.length()) merged.put(newer.get(i))
        writePendingTasbeehJson(context, merged.toString())
    }

    // ── Widget-Local Adhkar Card Session & Pending Events ─────────────────────

    fun readAdhkarSessionJson(context: Context): String? =
        prefs(context).getString(KEY_ADHKAR_SESSION, null)

    fun writeAdhkarSessionJson(context: Context, json: String) {
        prefs(context).edit().putString(KEY_ADHKAR_SESSION, json).commit()
    }

    @Synchronized
    fun addPendingEvent(context: Context, event: JSONObject) {
        val raw = prefs(context).getString(KEY_PENDING_EVENTS, null) ?: "[]"
        val list = runCatching { JSONArray(raw) }.getOrDefault(JSONArray())
        list.put(event)
        prefs(context).edit().putString(KEY_PENDING_EVENTS, list.toString()).commit()
    }

    @Synchronized
    fun takePendingEvents(context: Context): String {
        val value = prefs(context).getString(KEY_PENDING_EVENTS, "[]") ?: "[]"
        prefs(context).edit().remove(KEY_PENDING_EVENTS).commit()
        return value
    }

    // ── Per-Widget Instance Configuration (`config.<appWidgetId>`) ────────────

    fun writeConfig(context: Context, appWidgetId: Int, json: String) {
        prefs(context).edit().putString(configKey(appWidgetId), json).commit()
    }

    fun readConfigJson(context: Context, appWidgetId: Int): String? =
        prefs(context).getString(configKey(appWidgetId), null)

    /** The reciters chosen on the placed widgets. */
    fun configuredReciterIds(context: Context): Set<String> =
        prefs(context).all.mapNotNullTo(mutableSetOf<String>()) { (key, value) ->
            if (!key.startsWith(CONFIG_KEY_PREFIX) || value !is String) return@mapNotNullTo null
            runCatching { JSONObject(value).opt("reciterId") as? String }.getOrNull()
        }

    fun deleteConfigs(context: Context, appWidgetIds: IntArray) {
        if (appWidgetIds.isEmpty()) return
        val editor = prefs(context).edit()
        for (id in appWidgetIds) editor.remove(configKey(id))
        editor.apply()
    }

    /** Exports all key-value strings in `bayaan_widgets` as a JSON object for Rust `classifyWidgetPrefsKeys`. */
    fun dumpKeysJson(context: Context): String {
        val obj = JSONObject()
        for ((k, v) in prefs(context).all) {
            obj.put(k, v ?: JSONObject.NULL)
        }
        return obj.toString()
    }

    // ── Artwork Requests & Disk Directory ─────────────────────────────────────

    @Synchronized
    fun recordArtworkRequests(context: Context, surahIds: List<Int>, reciterIds: List<String>) {
        if (surahIds.isEmpty() && reciterIds.isEmpty()) return
        val raw = prefs(context).getString(KEY_ARTWORK_REQUESTS, null) ?: "{}"
        val obj = runCatching { JSONObject(raw) }.getOrDefault(JSONObject())
        val existingSurahs = buildSet {
            val arr = obj.optJSONArray("surahIds")
            if (arr != null) {
                for (i in 0 until arr.length()) add(arr.optInt(i))
            }
        }
        val existingReciters = buildList {
            val arr = obj.optJSONArray("reciterIds")
            if (arr != null) {
                for (i in 0 until arr.length()) add(arr.optString(i))
            }
        }
        val mergedSurahs = (existingSurahs + surahIds.filter { it in 1..114 }).distinct().sorted()
        val mergedReciters = existingReciters.toMutableList().apply {
            for (id in reciterIds) {
                if (id.isNotBlank() && id !in this) add(id)
            }
        }.takeLast(MAX_REQUESTED_RECITERS)

        if (mergedSurahs != existingSurahs.sorted() || mergedReciters != existingReciters) {
            val encoded = JSONObject()
                .put("surahIds", JSONArray(mergedSurahs))
                .put("reciterIds", JSONArray(mergedReciters))
                .toString()
            prefs(context).edit().putString(KEY_ARTWORK_REQUESTS, encoded).apply()
        }
    }

    fun readArtworkRequestsJson(context: Context): String =
        prefs(context).getString(KEY_ARTWORK_REQUESTS, null) ?: "{}"

    /** Removes already-cached surah and reciter IDs from the pending `artworkRequests` queue. */
    @Synchronized
    fun pruneSatisfiedArtworkRequests(
        context: Context,
        cachedSurahs: Set<Int>,
        cachedReciters: Set<String>,
    ) {
        val raw = prefs(context).getString(KEY_ARTWORK_REQUESTS, null) ?: return
        val obj = runCatching { JSONObject(raw) }.getOrNull() ?: return
        val remainingSurahs = buildList {
            val arr = obj.optJSONArray("surahIds")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    val id = arr.optInt(i)
                    if (id in 1..114 && id !in cachedSurahs) add(id)
                }
            }
        }.distinct().sorted()
        val remainingReciters = buildList {
            val arr = obj.optJSONArray("reciterIds")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    val id = arr.optString(i)
                    if (id.isNotBlank() && id !in cachedReciters) add(id)
                }
            }
        }.distinct()
        if (remainingSurahs.isEmpty() && remainingReciters.isEmpty()) {
            prefs(context).edit().remove(KEY_ARTWORK_REQUESTS).apply()
        } else {
            val encoded = JSONObject()
                .put("surahIds", JSONArray(remainingSurahs))
                .put("reciterIds", JSONArray(remainingReciters))
                .toString()
            prefs(context).edit().putString(KEY_ARTWORK_REQUESTS, encoded).apply()
        }
    }

    @Synchronized
    fun clearArtworkRequests(context: Context) {
        prefs(context).edit().remove(KEY_ARTWORK_REQUESTS).apply()
    }

    fun artworkDir(context: Context): File =
        File(context.applicationContext.filesDir, "widgets/artwork").apply { mkdirs() }

    /** Scans `<filesDir>/widgets/artwork/` for cached `surah-<id>.jpg` and `reciter-<id>.jpg` files. */
    fun scanCachedArtwork(context: Context): Pair<List<UShort>, List<String>> {
        val dir = artworkDir(context)
        val surahs = mutableListOf<UShort>()
        val reciters = mutableListOf<String>()
        dir.listFiles()?.forEach { file ->
            if (!file.isFile || file.length() <= 0L) return@forEach
            val name = file.name
            if (name.startsWith("surah-") && name.endsWith(".jpg")) {
                val id = name.removePrefix("surah-").removeSuffix(".jpg").toIntOrNull()
                if (id != null && id in 1..114) surahs.add(id.toUShort())
            } else if (name.startsWith("reciter-") && name.endsWith(".jpg")) {
                val id = name.removePrefix("reciter-").removeSuffix(".jpg")
                if (id.isNotEmpty()) reciters.add(id)
            }
        }
        return surahs.sorted() to reciters.sorted()
    }
}
