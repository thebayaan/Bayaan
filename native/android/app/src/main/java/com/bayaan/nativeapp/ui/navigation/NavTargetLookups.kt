package com.bayaan.nativeapp.ui.navigation

import android.content.Context
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.widget.WidgetEngineLocator
import java.util.TimeZone
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

private const val ADHKAR_SESSION_PREF_KEY: String = "adhkar-session-v1"

/**
 * Resolves a persisted `"adhkar-session-v1"` entry from Rust `UserDb` for cold-launch
 * `bayaan://adhkar-playing` links (`develop-ref/app/adhkar-playing.tsx`), checking session
 * expiry via Rust `adhkarIsSessionExpired` when the engine is available.
 */
internal suspend fun resolvePersistedAdhkarPlayingTarget(
    context: android.content.Context,
    repository: BayaanRepository,
    nowMs: Long = System.currentTimeMillis(),
): Pair<String, String?>? {
    val raw = runCatching { repository.getPreference(ADHKAR_SESSION_PREF_KEY) }.getOrNull()
        ?.takeIf { it.isNotBlank() }
        ?: return null
    val obj = runCatching { JSONObject(raw) }.getOrNull() ?: return null
    val listId = obj.optString("listId").trim().takeIf { it.isNotEmpty() } ?: return null
    val lastActiveAtMs = obj.optLong("lastActiveAtMs", 0L)
    if (lastActiveAtMs > 0L) {
        val engine = runCatching {
            (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
        }.getOrNull() ?: WidgetEngineLocator.engineOrNull(context)
        if (engine != null) {
            val tzOffsetSec = TimeZone.getDefault().getOffset(nowMs) / 1000
            val expired = runCatching {
                engine.adhkarIsSessionExpired(
                    listId = listId,
                    lastActiveAtMs = lastActiveAtMs,
                    tzOffsetSeconds = tzOffsetSec,
                    nowMs = nowMs,
                )
            }.getOrDefault(false)
            if (expired) return null
        }
    }
    val items = obj.optJSONArray("items")
    val idx = obj.optInt("index", 0).coerceAtLeast(0)
    val dhikrId = if (items != null && items.length() > 0) {
        items.optJSONObject(idx.coerceAtMost(items.length() - 1))
            ?.optString("dhikrId")
            ?.trim()
            ?.removePrefix("adhkar:")
            ?.takeIf { it.isNotEmpty() }
    } else {
        null
    }
    return listId to dhikrId
}

/** The page of the first word a search matched: a long ayah can run over several pages. */
internal suspend fun pageOfMatchedWord(
    context: Context,
    script: MushafScript,
    rewayah: RewayahId,
    verse: VerseKey,
    words: List<Int>,
): Int? {
    val first = words.minOrNull() ?: return null
    val engine = (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine ?: return null
    return withContext(Dispatchers.IO) {
        runCatching {
            engine.mushafVerseWords(script.toFfi(), rewayah.toFfi(), verse.toFfi())
                .firstOrNull { it.position.toInt() == first }?.pageNumber?.toInt()
        }.getOrNull()
    }
}
