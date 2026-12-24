package com.bayaan.nativeapp.ui.reciters

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.resolveDefaultReciter
import com.bayaan.nativeapp.core.streamForSurah
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** What to do when the user asks to play a surah without picking a reciter. */
enum class SurahPlaybackAction {
    ASK_RECITER,
    BROWSE_ALL,
    BROWSE_FAVORITES,
    PLAY_DEFAULT,
    PLAY_RANDOM,
}

/** Port of `utils/surahPlaybackChoice.ts`, driven by the "Reciter choice" setting. */
fun resolveSurahPlaybackAction(
    askEveryTime: Boolean,
    defaultReciterSelection: String?,
    hasDefaultReciter: Boolean,
): SurahPlaybackAction {
    if (askEveryTime) return SurahPlaybackAction.ASK_RECITER
    return when (defaultReciterSelection) {
        "browseAll" -> SurahPlaybackAction.BROWSE_ALL
        "searchFavorites" -> SurahPlaybackAction.BROWSE_FAVORITES
        "useDefault" ->
            if (hasDefaultReciter) SurahPlaybackAction.PLAY_DEFAULT else SurahPlaybackAction.ASK_RECITER
        "randomReciter" -> SurahPlaybackAction.PLAY_RANDOM
        else -> SurahPlaybackAction.ASK_RECITER
    }
}

/** Whether [stream] has a recording of [surahId]. An empty list means all, as in Rust `has_surah`. */
fun streamHasSurah(stream: FfiCatalogRewayahStream, surahId: Int): Boolean =
    stream.surahList.isEmpty() || stream.surahList.any { it.toInt() == surahId }

/** Whether [reciter] has recorded [surahId] in any rewayah. */
fun reciterHasSurah(reciter: FfiCatalogReciter, surahId: Int): Boolean =
    reciter.rewayat.any { streamHasSurah(it, surahId) }

/**
 * Port of `pickRewayatId` (`utils/rewayatPreference.ts`): the first of [candidateIds] the reciter
 * still has, otherwise the first stream. With a [surahId] only streams that have that surah count,
 * and the result is null when none does, so a file that does not exist is never played.
 */
fun pickRewayatStream(
    rewayat: List<FfiCatalogRewayahStream>,
    candidateIds: List<String?>,
    surahId: Int? = null,
): FfiCatalogRewayahStream? {
    val pool = if (surahId == null) rewayat else rewayat.filter { streamHasSurah(it, surahId) }
    return candidateIds.firstNotNullOfOrNull { id ->
        if (id.isNullOrBlank()) null else pool.firstOrNull { it.id == id }
    } ?: pool.firstOrNull()
}

/** The rewayah the user last chose for this reciter, including the one migrated from the RN app. */
fun savedRewayatIdForReciter(engine: BayaanEngine, reciterId: String): String? =
    readReciterRewayahPreference(engine, reciterId)

/** Saves the rewayah to open and play for this reciter from now on (`setReciterPreference`). */
fun saveRewayatIdForReciter(engine: BayaanEngine, reciterId: String, rewayatId: String) =
    saveReciterRewayahPreference(engine, reciterId, rewayatId)

/** The recording to play for a surah the user did not pick a reciter for. */
sealed interface SurahPlaybackTarget {
    data class Play(
        val reciter: FfiCatalogReciter,
        val stream: FfiCatalogRewayahStream,
    ) : SurahPlaybackTarget

    /** [reciter] has not recorded the surah. */
    data class Unavailable(val reciter: FfiCatalogReciter) : SurahPlaybackTarget

    /** The catalogue is not loaded, or nobody has recorded the surah. */
    data object None : SurahPlaybackTarget
}

/** `playWithReciter` (`hooks/useReciterSelection.ts`) for the default reciter. */
fun resolveDefaultReciterPlayback(
    engine: BayaanEngine,
    pickedId: String?,
    surahId: Int,
): SurahPlaybackTarget {
    val reciter = resolveDefaultReciter(engine, pickedId) ?: return SurahPlaybackTarget.None
    val stream = reciter.streamForSurah(
        surahId = surahId,
        savedId = savedRewayatIdForReciter(engine, reciter.id),
    ) ?: return SurahPlaybackTarget.Unavailable(reciter)
    return SurahPlaybackTarget.Play(reciter, stream)
}

/**
 * `playWithRandomReciter` (`hooks/useReciterSelection.ts`): one reciter who has the surah, in the
 * first rewayah that has it. The saved rewayah is not used here, as in RN.
 */
fun resolveRandomReciterPlayback(
    engine: BayaanEngine,
    surahId: Int,
    random: Random = Random.Default,
): SurahPlaybackTarget {
    val available = runCatching {
        engine.browseReciters(
            filter = FfiBrowseRecitersFilter(
                surahId = surahId.toUShort(),
                query = null,
                teacher = null,
                student = null,
                styles = emptyList(),
                rewayatChipKeys = emptyList(),
                sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
            ),
            arabic = false,
            cancel = null,
        )
    }.getOrDefault(emptyList()).filter { reciterHasSurah(it, surahId) }
    val reciter = available.randomOrNull(random) ?: return SurahPlaybackTarget.None
    val stream = reciter.rewayat.first { streamHasSurah(it, surahId) }
    return SurahPlaybackTarget.Play(reciter, stream)
}

/** Builds the queue track for [surah], preferring the downloaded file. Null when there is no url. */
suspend fun buildSurahPlaybackTrack(
    surah: SurahMeta,
    reciter: FfiCatalogReciter,
    stream: FfiCatalogRewayahStream,
    engine: BayaanEngine,
    repository: BayaanRepository,
    strings: BayaanStrings,
): AudioTrack? = withContext(Dispatchers.IO) {
    val localPath = repository.resolveLocalSurahPath(reciter.id, stream.id, surah.id)
    val url = localPath ?: runCatching {
        engine.buildSurahAudioUrl(reciter.id, stream.id, surah.id.toUShort())
    }.getOrDefault("")
    if (url.isBlank()) return@withContext null
    AudioTrack(
        id = "${reciter.id}:${stream.id}:${surah.id}",
        source = AudioSourceKind.MAIN,
        title = surahDisplayName(surah, strings.isRtl),
        subtitle = localizedRewayahShortName(stream, engine, strings),
        artist = reciterLocalizedName(reciter, strings.isRtl),
        url = url,
        localPath = localPath,
        artworkUrl = reciter.imageUrl,
        surah = surah.id,
        reciterId = reciter.id,
        rewayahId = stream.id,
    )
}
