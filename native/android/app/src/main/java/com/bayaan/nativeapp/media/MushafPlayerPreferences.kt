package com.bayaan.nativeapp.media

import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.media.PlaybackSessionStore.Companion.parseObject
import com.bayaan.nativeapp.media.PlaybackSessionStore.Companion.primitive
import com.bayaan.nativeapp.media.PlaybackSessionStore.Companion.text
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put

/**
 * The Mushaf player's choices that outlive a playback: reciter stream, speed and the play options'
 * repeat counts (`0` loops, `1` plays once).
 *
 * Kept under the React Native app's `mushaf-player-store` key in its version 1 shape, so an upgrade
 * keeps them.
 */
data class MushafPlayerPreferences(
    val rewayatId: String? = null,
    val reciterName: String? = null,
    val rate: Float? = null,
    val verseRepeatCount: Int = 1,
    val rangeRepeatCount: Int = 1,
) {
    companion object {
        const val KEY: String = "mushaf-player-store"

        suspend fun load(repository: BayaanRepository): MushafPlayerPreferences {
            val state = savedState(repository)
            return MushafPlayerPreferences(
                rewayatId = state?.text("rewayatId")?.takeIf { it.isNotBlank() },
                reciterName = state?.text("reciterName")?.takeIf { it.isNotBlank() },
                rate = state?.get("rate").primitive()?.doubleOrNull
                    ?.toFloat()
                    ?.takeIf { it.isFinite() && it > 0f }
                    ?.let(PlaybackRates::clamp),
                verseRepeatCount = state?.get("savedVerseRepeatCount").primitive()?.intOrNull
                    ?.takeIf { it >= 0 } ?: 1,
                rangeRepeatCount = state?.get("savedRangeRepeatCount").primitive()?.intOrNull
                    ?.takeIf { it >= 0 } ?: 1,
            )
        }

        /** Saves what [transform] changes. Calls must not overlap. */
        suspend fun update(
            repository: BayaanRepository,
            transform: (MushafPlayerPreferences) -> MushafPlayerPreferences,
        ) {
            val current = load(repository)
            val next = transform(current)
            if (next == current) return
            val state = JsonObject(
                savedState(repository).orEmpty() + mapOf(
                    "rewayatId" to JsonPrimitive(next.rewayatId),
                    "reciterName" to JsonPrimitive(next.reciterName),
                    "rate" to JsonPrimitive(next.rate ?: 1.0f),
                    "savedVerseRepeatCount" to JsonPrimitive(next.verseRepeatCount),
                    "savedRangeRepeatCount" to JsonPrimitive(next.rangeRepeatCount),
                ),
            )
            repository.setPreference(
                KEY,
                buildJsonObject {
                    put("state", state)
                    put("version", 1)
                }.toString(),
            )
        }

        private suspend fun savedState(repository: BayaanRepository): JsonObject? {
            val root = parseObject(repository.getPreference(KEY)) ?: return null
            return root["state"] as? JsonObject ?: root
        }
    }
}
