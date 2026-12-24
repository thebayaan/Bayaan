package com.bayaan.nativeapp.ui.surahs

import android.content.Context
import android.widget.Toast
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.streamForSurah
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.buildSurahPlaybackTrack
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.reciters.resolveDefaultReciterPlayback
import com.bayaan.nativeapp.ui.reciters.savedRewayatIdForReciter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * The default reciter's recording of [surah], for Play next and Add to queue: the same one that
 * playing with the default reciter uses. Null when there is none. When the reciter has not recorded
 * the surah this says so and opens the reciters who have it, as playing does.
 */
internal suspend fun buildDefaultReciterTrack(
    context: Context,
    surah: SurahMeta,
    pickedReciterId: String,
    engine: BayaanEngine,
    repository: BayaanRepository,
    strings: BayaanStrings,
    onBrowseRecitersForSurah: (SurahMeta) -> Unit,
): AudioTrack? {
    val target = withContext(Dispatchers.IO) {
        resolveDefaultReciterPlayback(engine, pickedReciterId, surah.id)
    }
    return when (target) {
        is SurahPlaybackTarget.Play ->
            buildSurahPlaybackTrack(surah, target.reciter, target.stream, engine, repository, strings)
        is SurahPlaybackTarget.Unavailable -> {
            val message = strings.format(
                "sheets:selectReciter.surahUnavailable",
                mapOf(
                    "reciter" to reciterLocalizedName(target.reciter, strings.isRtl),
                    "surah" to surahDisplayName(surah, strings.isRtl),
                ),
            )
            val hint = strings.get("sheets:selectReciter.surahUnavailableHint")
            Toast.makeText(context, "$message\n$hint", Toast.LENGTH_LONG).show()
            onBrowseRecitersForSurah(surah)
            null
        }
        SurahPlaybackTarget.None -> null
    }
}

/**
 * [surah] by a reciter already chosen, in [rewayatId] while it has the surah, otherwise in the
 * rewayah the user last picked for that reciter. No other reciter is ever substituted.
 */
internal suspend fun buildReciterSurahTrack(
    surah: SurahMeta,
    reciterId: String,
    rewayatId: String?,
    engine: BayaanEngine,
    repository: BayaanRepository,
    strings: BayaanStrings,
): AudioTrack? {
    val reciter = withContext(Dispatchers.IO) {
        runCatching { engine.getReciter(reciterId) }.getOrNull()
    }
    // Not in the catalogue: the repository knows the other kinds of reciter.
    if (reciter == null) {
        return runCatching { repository.buildSurahTrack(surah.id, reciterId, rewayatId) }
            .getOrNull()
            ?.takeIf { it.url.isNotBlank() || !it.localPath.isNullOrBlank() }
    }
    val stream = withContext(Dispatchers.IO) {
        reciter.streamForSurah(
            surahId = surah.id,
            requestedId = rewayatId,
            savedId = savedRewayatIdForReciter(engine, reciter.id),
        )
    } ?: return null
    return buildSurahPlaybackTrack(surah, reciter, stream, engine, repository, strings)
}
