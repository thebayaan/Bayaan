package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.FfiAdhkarPlayAllItem
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import java.util.Locale
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/**
 * Lossless JSON codec persisting [FfiAdhkarPlaybackSession] in Rust `UserDb` (`adhkar-session-v1`),
 * 100% schema-compatible with Rust A10 migration (`crates/bayaan-db/src/user_migrate.rs:6265-6408`)
 * and iOS `Codable` (lowercase `"all"`/`"single"` and `"paused"`/`"playing"`/`"loading"`, while
 * decoding both lowercase and uppercase enum values case-insensitively).
 */
internal object AdhkarSessionJson {
    fun encode(session: FfiAdhkarPlaybackSession): String = buildJsonObject {
        put("listId", session.listId)
        put("listTitle", session.listTitle)
        put("index", session.index.toInt())
        put(
            "mode",
            when (session.mode) {
                FfiAdhkarPlaybackMode.ALL -> "all"
                FfiAdhkarPlaybackMode.SINGLE -> "single"
            },
        )
        put("loopSingle", session.loopSingle)
        put(
            "status",
            when (session.status) {
                FfiAdhkarPlaybackStatus.PLAYING -> "playing"
                FfiAdhkarPlaybackStatus.PAUSED -> "paused"
                FfiAdhkarPlaybackStatus.LOADING -> "loading"
            },
        )
        put("error", session.error)
        put("trackToken", session.trackToken.toLong())
        put("positionSec", session.positionSec)
        if (session.durationSec != null) put("durationSec", session.durationSec)
        put("lastActiveAtMs", session.lastActiveAtMs)
        put(
            "items",
            buildJsonArray {
                for (item in session.items) {
                    add(
                        buildJsonObject {
                            put("index", item.index.toInt())
                            put("dhikrId", item.dhikrId)
                            put("categoryId", item.categoryId)
                            if (item.audioFile != null) put("audioFile", item.audioFile)
                            if (item.remoteUrl != null) put("remoteUrl", item.remoteUrl)
                            put("playable", item.playable)
                            put("repeatCount", item.repeatCount.toInt())
                            put("preview", item.preview)
                        },
                    )
                }
            },
        )
    }.toString()

    fun decode(raw: String): FfiAdhkarPlaybackSession? = runCatching {
        val obj = Json.parseToJsonElement(raw).jsonObject
        val arr = obj["items"] as? JsonArray ?: return@runCatching null
        val listId = obj["listId"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
            ?: return@runCatching null
        val items = ArrayList<FfiAdhkarPlayAllItem>(arr.size)
        for (i in 0 until arr.size) {
            val it = arr[i] as? JsonObject ?: continue
            val dhikrId = it["dhikrId"]?.jsonPrimitive?.contentOrNull?.takeIf { s -> s.isNotBlank() }
                ?: continue
            items += FfiAdhkarPlayAllItem(
                index = (it["index"]?.jsonPrimitive?.intOrNull ?: i).coerceAtLeast(0).toUInt(),
                dhikrId = dhikrId,
                categoryId = it["categoryId"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                audioFile = it["audioFile"]?.jsonPrimitive?.contentOrNull?.takeIf { s -> s.isNotEmpty() },
                remoteUrl = it["remoteUrl"]?.jsonPrimitive?.contentOrNull?.takeIf { s -> s.isNotEmpty() },
                playable = it["playable"]?.jsonPrimitive?.booleanOrNull ?: true,
                repeatCount = (it["repeatCount"]?.jsonPrimitive?.intOrNull ?: 1).coerceAtLeast(1).toUShort(),
                preview = it["preview"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            )
        }
        val modeRaw = obj["mode"]?.jsonPrimitive?.contentOrNull?.trim()?.lowercase(Locale.ROOT) ?: "all"
        val mode = when (modeRaw) {
            "single" -> FfiAdhkarPlaybackMode.SINGLE
            "all" -> FfiAdhkarPlaybackMode.ALL
            else -> FfiAdhkarPlaybackMode.valueOf(modeRaw.uppercase(Locale.ROOT))
        }
        val statusRaw = obj["status"]?.jsonPrimitive?.contentOrNull?.trim()?.lowercase(Locale.ROOT) ?: "paused"
        val status = when (statusRaw) {
            "playing" -> FfiAdhkarPlaybackStatus.PLAYING
            "loading" -> FfiAdhkarPlaybackStatus.LOADING
            "paused" -> FfiAdhkarPlaybackStatus.PAUSED
            else -> FfiAdhkarPlaybackStatus.valueOf(statusRaw.uppercase(Locale.ROOT))
        }
        val rawIndex = (obj["index"]?.jsonPrimitive?.intOrNull ?: 0).coerceAtLeast(0)
        val clampedIndex = if (items.isEmpty()) 0 else rawIndex.coerceAtMost(items.lastIndex)
        FfiAdhkarPlaybackSession(
            listId = listId,
            listTitle = obj["listTitle"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            items = items,
            index = clampedIndex.toUInt(),
            mode = mode,
            loopSingle = obj["loopSingle"]?.jsonPrimitive?.booleanOrNull ?: false,
            status = status,
            error = obj["error"]?.jsonPrimitive?.booleanOrNull ?: false,
            trackToken = (obj["trackToken"]?.jsonPrimitive?.longOrNull ?: 1L).coerceAtLeast(0L).toULong(),
            positionSec = (obj["positionSec"]?.jsonPrimitive?.doubleOrNull ?: 0.0)
                .let { if (it.isFinite() && it >= 0.0) it else 0.0 },
            durationSec = obj["durationSec"]?.jsonPrimitive?.doubleOrNull
                ?.takeIf { it.isFinite() && it >= 0.0 },
            lastActiveAtMs = obj["lastActiveAtMs"]?.jsonPrimitive?.longOrNull ?: System.currentTimeMillis(),
        )
    }.getOrNull()
}
