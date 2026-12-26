package com.bayaan.nativeapp.ui.surahs

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.home.historyEntryMatchesTrack
import com.bayaan.nativeapp.ui.home.resumeSeekPositionMs
import com.bayaan.nativeapp.ui.reciters.buildSurahPlaybackTrack
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** How long to wait for the main channel to report itself active again. */
private const val MAIN_CHANNEL_WAIT_MS = 2_000L

/** How far back a recitation is looked for behind newer uploads, each of which has a row of its own. */
private const val RESUMABLE_LOOKBACK = 200u

/** What the Continue Listening card shows. */
internal data class LatestListening(
    val entry: FfiListeningHistoryEntry,
    val reciterName: String?,
    val reciterCanonicalName: String?,
    val reciterImageUrl: String?,
)

/** The newest recitation the card can resume (`findResumableIndex`): uploads resume from Home. */
internal suspend fun loadLatestListening(engine: BayaanEngine, isRtl: Boolean): LatestListening? =
    withContext(Dispatchers.IO) {
        val entry = runCatching { engine.listListeningHistory(RESUMABLE_LOOKBACK) }.getOrNull()
            ?.firstOrNull { !it.isUserUpload && it.surahNumber != null }
            ?: return@withContext null
        val reciter = runCatching { engine.getReciter(entry.reciterId) }.getOrNull()
        val name = reciter?.let { reciterLocalizedName(it, isRtl) }
            ?: runCatching { engine.reciterDisplayName(entry.reciterId, isRtl) }.getOrNull()
            ?: entry.artistOverride
        LatestListening(entry, name, reciter?.name ?: entry.artistOverride ?: name, reciter?.imageUrl)
    }

/** [entry] with the player's own position while it holds that recitation, so the bar moves. */
internal fun liveListeningEntry(
    entry: FfiListeningHistoryEntry,
    state: PlayerUiState,
): FfiListeningHistoryEntry {
    if (!isListeningEntryLoaded(entry, state) || state.durationMs <= 0L) return entry
    return entry.copy(
        positionMs = state.positionMs.coerceAtLeast(0L).toULong(),
        durationMs = state.durationMs.toULong(),
    )
}

/** True while the main player holds the recitation of [entry], so its card only plays or pauses. */
internal fun isListeningEntryLoaded(entry: FfiListeningHistoryEntry, state: PlayerUiState): Boolean {
    if (state.activeSource != AudioSourceKind.MAIN) return false
    val track = state.currentTrack ?: return false
    return historyEntryMatchesTrack(entry, track)
}

/** The surahs of [surahIds] from [surahId] on, wrapping round; only [surahId] when it is not listed. */
internal fun resumeSurahOrder(surahIds: List<Int>, surahId: Int): List<Int> {
    val sorted = surahIds.distinct().sorted()
    val start = sorted.indexOf(surahId)
    return if (start < 0) listOf(surahId) else sorted.drop(start) + sorted.take(start)
}

/**
 * The queue Continue Listening carries on with (`services/player/utils/resumeRecent.ts`): the
 * reciter's whole rewayah, starting at the entry's surah. Empty when that surah cannot be played.
 */
internal suspend fun buildResumeQueue(
    entry: FfiListeningHistoryEntry,
    engine: BayaanEngine,
    repository: BayaanRepository,
    strings: BayaanStrings,
): List<AudioTrack> = withContext(Dispatchers.IO) {
    val surahId = entry.surahNumber?.toInt() ?: return@withContext emptyList()
    val surahs = runCatching { engine.surahs().map { it.toAppSurahMeta() } }
        .getOrDefault(emptyList())
        .associateBy { it.id }
    val surah = surahs[surahId] ?: return@withContext emptyList()
    val built = buildReciterSurahTrack(surah, entry.reciterId, entry.rewayatId, engine, repository, strings)
        ?: return@withContext emptyList()
    val first = built.copy(durationMs = built.durationMs ?: entry.durationMs.toLong().takeIf { it > 0L })
    val reciter = runCatching { engine.getReciter(entry.reciterId) }.getOrNull()
    val stream = reciter?.rewayat?.firstOrNull { it.id == first.rewayahId }
        ?: return@withContext listOf(first)
    // An empty surah list means the whole Quran.
    val listed = stream.surahList.map { it.toInt() }.ifEmpty { (1..TOTAL_SURAHS).toList() }
    listOf(first) + resumeSurahOrder(listed, surahId).drop(1).mapNotNull { id ->
        surahs[id]?.let { buildSurahPlaybackTrack(it, reciter, stream, engine, repository, strings) }
    }
}

/**
 * Carries on with the recitation of [entry] from where it stopped. A main queue that adhkar or
 * Mushaf audio paused is kept when its current track is the entry's; otherwise a new one is loaded.
 */
internal suspend fun resumeListeningEntry(
    entry: FfiListeningHistoryEntry,
    engine: BayaanEngine,
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    strings: BayaanStrings,
) {
    // The card does not follow position writes, so read the row again.
    val saved = withContext(Dispatchers.IO) {
        runCatching { engine.listListeningHistory(RESUMABLE_LOOKBACK) }.getOrNull()?.firstOrNull { it.id == entry.id }
    } ?: entry
    val seekMs = resumeSeekPositionMs(saved.positionMs.toLong(), saved.durationMs.toLong())

    if (resumePausedMainQueue(entry, repository, playerBridge)) {
        // A channel stopped before the other audio began is back at the start.
        if (seekMs == null) return
        val resumed = withTimeoutOrNull(MAIN_CHANNEL_WAIT_MS) {
            playerBridge.uiState.first { it.activeSource == AudioSourceKind.MAIN }
        }
        if (resumed != null && resumed.positionMs < 1_000L && seekMs > resumed.positionMs) {
            playerBridge.dispatch(AudioCommand.SeekTo(seekMs))
        }
        return
    }

    val tracks = buildResumeQueue(entry, engine, repository, strings)
    if (tracks.isEmpty()) return
    playerBridge.dispatch(
        AudioCommand.LoadQueue(
            source = AudioSourceKind.MAIN,
            tracks = tracks,
            startIndex = 0,
            autoPlay = true,
        ),
    )
    seekMs?.let { playerBridge.dispatch(AudioCommand.SeekTo(it)) }
}

private suspend fun resumePausedMainQueue(
    entry: FfiListeningHistoryEntry,
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
): Boolean {
    val source = playerBridge.uiState.value.activeSource
    if (source != AudioSourceKind.ADHKAR && source != AudioSourceKind.MUSHAF) return false
    val snapshot = try {
        repository.audioQueueSnapshot(AudioSourceKind.MAIN)
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        return false
    }
    val current = snapshot.tracks.getOrNull(snapshot.currentIndex.toInt())?.toAppModel() ?: return false
    if (!historyEntryMatchesTrack(entry, current)) return false
    playerBridge.dispatch(AudioCommand.ActivateSource(AudioSourceKind.MAIN))
    playerBridge.dispatch(AudioCommand.Play)
    return true
}
