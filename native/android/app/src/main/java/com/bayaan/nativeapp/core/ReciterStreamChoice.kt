package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS

/** Mishary Alafasi: the default reciter until the user picks one. */
const val BUILT_IN_DEFAULT_RECITER_ID = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"

/** Prefix of the preference holding the rewayah last chosen on a reciter's page. */
private const val RECITER_REWAYAH_PREF_PREFIX = "reciter_pref:"

/** The same choice carried over from the React Native app. */
private const val MIGRATED_RECITER_REWAYAH_PREF_PREFIX = "reciterPreferences:"

/** Preference keys that can hold the user's rewayah for [reciterId], newest source first. */
fun reciterRewayahPreferenceKeys(reciterId: String): List<String> = listOf(
    "$RECITER_REWAYAH_PREF_PREFIX$reciterId",
    "$MIGRATED_RECITER_REWAYAH_PREF_PREFIX$reciterId",
)

/**
 * The recitation of this reciter to play [surahId] in, or null when none of them has it.
 *
 * A reciter's first catalogue rewayah need not have every surah (Mishary Alafasi's first one has
 * six) and need not be Hafs, so callers must not take `rewayat.first()`. Among the recitations that
 * have the surah: [requestedId], then [savedId], then Hafs, then the most complete one.
 */
fun Reciter.streamForSurah(
    surahId: Int,
    requestedId: String? = null,
    savedId: String? = null,
): ReciterRewayah? = chooseStream(
    streams = rewayat,
    requestedId = requestedId,
    savedId = savedId,
    id = { it.id },
    hasSurah = { it.surahList.isEmpty() || surahId in it.surahList },
    isHafs = { it.rewayahId == RewayahId.HAFS },
    surahCount = { it.surahList.size },
)

/** [streamForSurah] for callers holding the raw catalogue record. */
fun FfiCatalogReciter.streamForSurah(
    surahId: Int,
    requestedId: String? = null,
    savedId: String? = null,
): FfiCatalogRewayahStream? = chooseStream(
    streams = rewayat,
    requestedId = requestedId,
    savedId = savedId,
    id = { it.id },
    hasSurah = { it.surahList.isEmpty() || surahId.toUShort() in it.surahList },
    isHafs = { it.mushafRewayah == FfiRewayahId.HAFS },
    surahCount = { it.surahList.size },
)

private fun <T : Any> chooseStream(
    streams: List<T>,
    requestedId: String?,
    savedId: String?,
    id: (T) -> String,
    hasSurah: (T) -> Boolean,
    isHafs: (T) -> Boolean,
    surahCount: (T) -> Int,
): T? {
    val withSurah = streams.filter(hasSurah)
    return withSurah.firstOrNull { id(it) == requestedId }
        ?: withSurah.firstOrNull { id(it) == savedId }
        ?: withSurah.firstOrNull(isHafs)
        // An empty surah list means the whole Quran.
        ?: withSurah.maxByOrNull { stream -> surahCount(stream).takeIf { it > 0 } ?: TOTAL_SURAHS }
}

/**
 * The default reciter for the user's [pickedId]: the pick while the catalogue has it, otherwise the
 * built-in default, otherwise any Hafs reciter. Null while the catalogue is not loaded.
 */
fun resolveDefaultReciter(engine: BayaanEngine, pickedId: String?): FfiCatalogReciter? =
    chooseDefaultReciter(
        pickedId = pickedId,
        byId = { id -> runCatching { engine.getReciter(id) }.getOrNull() },
        all = {
            runCatching { engine.searchReciters(null, null, null, false) }.getOrDefault(emptyList())
        },
        hasHafs = { reciter -> reciter.rewayat.any { it.mushafRewayah == FfiRewayahId.HAFS } },
    )

internal fun <T : Any> chooseDefaultReciter(
    pickedId: String?,
    byId: (String) -> T?,
    all: () -> List<T>,
    hasHafs: (T) -> Boolean,
): T? {
    pickedId?.takeIf { it.isNotBlank() }?.let(byId)?.let { return it }
    byId(BUILT_IN_DEFAULT_RECITER_ID)?.let { return it }
    val reciters = all()
    return reciters.firstOrNull(hasHafs) ?: reciters.firstOrNull()
}
