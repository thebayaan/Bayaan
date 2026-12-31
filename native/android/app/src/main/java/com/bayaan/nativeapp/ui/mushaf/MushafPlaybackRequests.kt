package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.media.MushafPlayerPreferences
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.floatOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject

/** Mushaf player choices kept across launches (`mushafPlayerStore.ts` `partialize`). */
@Immutable
internal data class SavedMushafPlayback(
    val rewayatId: String?,
    val rate: Float,
    val verseRepeatCount: Int,
    val rangeRepeatCount: Int,
)

/** Read from the one place [MushafPlayerPreferences] writes to, which the migration from React Native fills too. */
internal fun readSavedMushafPlayback(repository: BayaanRepository): SavedMushafPlayback {
    val state: JsonObject? = repository.getPreferenceSync(MushafPlayerPreferences.KEY)?.let { raw ->
        runCatching { Json.parseToJsonElement(raw).jsonObject["state"]?.jsonObject }.getOrNull()
    }
    fun value(key: String): JsonPrimitive? = state?.get(key) as? JsonPrimitive
    return SavedMushafPlayback(
        rewayatId = value("rewayatId")?.contentOrNull?.takeIf { it.isNotBlank() },
        rate = value("rate")?.floatOrNull?.takeIf { it.isFinite() }?.let(PlaybackRates::clamp) ?: 1.0f,
        verseRepeatCount = value("savedVerseRepeatCount")?.intOrNull?.takeIf { it >= 0 } ?: 1,
        rangeRepeatCount = value("savedRangeRepeatCount")?.intOrNull?.takeIf { it >= 0 } ?: 1,
    )
}

/** One selectable recording: a reciter has one row for each rewayah and style they recorded. */
@Immutable
data class MushafReciterOption(
    val rewayatId: String,
    val reciterName: String,
    val reciterNameArabic: String?,
    val rewayahId: RewayahId?,
    val rewayahName: String,
    val style: RecitationStyle,
)

internal fun mushafReciterOptions(reciters: List<Reciter>): List<MushafReciterOption> =
    reciters.flatMap { reciter ->
        reciter.rewayat
            .filter { it.serverUrl.isNotBlank() && it.hasTimestamps }
            .map { recording ->
                MushafReciterOption(
                    rewayatId = recording.id,
                    reciterName = reciter.name,
                    reciterNameArabic = reciter.nameArabic,
                    rewayahId = recording.rewayahId,
                    rewayahName = recording.name,
                    style = recording.style,
                )
            }
    }.distinctBy { it.rewayatId }

/**
 * The recording chosen for the Mushaf, or null when none was chosen (or it left the catalogue).
 * The app's default reciter never stands in for it: the reader asks instead.
 */
internal fun chosenMushafRecording(
    reciters: List<Reciter>,
    savedRewayatId: String?,
): ReciterRewayah? =
    reciters.firstNotNullOfOrNull { reciter ->
        reciter.rewayat.firstOrNull { it.id == savedRewayatId && it.serverUrl.isNotBlank() }
    }

/** Whether the recording has [surah] and, when its timings are listed, timings for it. */
internal fun ReciterRewayah.covers(surah: Int): Boolean =
    (surahList.isEmpty() || surah in surahList) &&
        (timestampsSurahList.isEmpty() || surah in timestampsSurahList)
