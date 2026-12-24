package com.bayaan.nativeapp.ui.reciters

import com.bayaan.core.ffi.BayaanEngine

/** Same key the Rust migration writes for the `reciterPreferences` map of the React Native app. */
internal const val RECITER_REWAYAH_PREF_PREFIX = "reciterPreferences:"

/** Key used by earlier native builds. */
private const val LEGACY_RECITER_REWAYAH_PREF_PREFIX = "reciter_pref:"

/**
 * The rewayah last picked for [reciterId], or null. A value under the legacy key is always the newer
 * one ([saveReciterRewayahPreference] clears it), so it wins and is moved to the canonical key.
 */
internal fun readReciterRewayahPreference(engine: BayaanEngine, reciterId: String): String? {
    val legacy = engine.savedRewayahId("$LEGACY_RECITER_REWAYAH_PREF_PREFIX$reciterId")
    if (legacy != null) {
        saveReciterRewayahPreference(engine, reciterId, legacy)
        return legacy
    }
    return engine.savedRewayahId("$RECITER_REWAYAH_PREF_PREFIX$reciterId")
}

private fun BayaanEngine.savedRewayahId(key: String): String? =
    runCatching { getPreference(key) }.getOrNull()?.trim()?.trim('"')?.trim()?.takeIf { it.isNotEmpty() }

internal fun saveReciterRewayahPreference(engine: BayaanEngine, reciterId: String, rewayatId: String) {
    runCatching {
        engine.setPreference(
            "$RECITER_REWAYAH_PREF_PREFIX$reciterId",
            rewayatId,
            System.currentTimeMillis(),
        )
        engine.deletePreference("$LEGACY_RECITER_REWAYAH_PREF_PREFIX$reciterId")
    }
}
