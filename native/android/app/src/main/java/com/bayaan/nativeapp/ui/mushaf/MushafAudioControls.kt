package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.media.MushafPlayerPreferences
import com.bayaan.nativeapp.ui.mushaf.MushafViewModel.Companion.KEY_AUTO_PAGE_TURN
import java.util.WeakHashMap
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

/** Plays from [verseKey], or from the shown rewayah's own verse [unitKey] in it, to the end of its surah. */
fun MushafViewModel.playMushafFromVerse(verseKey: VerseKey, unitKey: String? = null) {
    val lastAyah = RustQuranMetadata.maxAyahForSurah(verseKey.surah)
    startMushafPlayback(
        start = verseKey,
        rangeEnd = lastAyah?.let { VerseKey(verseKey.surah, it) },
        startUnitKey = unitKey,
    )
}

/**
 * A chosen range in the numbering of its rewayah, with the Hafs verses it lies in. The player knows only those,
 * so this is kept as long as the app's data, for the reader and the full player, and counts while that range runs.
 */
internal class RepeatedUnits(
    private val rewayah: RewayahId,
    private val keys: Pair<String, String>,
    private val hafsStart: VerseKey?,
    private val hafsEnd: VerseKey?,
) {
    companion object {
        private val kept = WeakHashMap<BayaanRepository, RepeatedUnits>()

        fun keep(repository: BayaanRepository, range: RepeatedUnits?) = synchronized(kept) {
            if (range == null) kept.remove(repository) else kept[repository] = range
        }

        fun of(repository: BayaanRepository, start: VerseKey?, end: VerseKey?): Pair<RewayahId, Pair<String, String>>? =
            synchronized(kept) { kept[repository] }
                ?.takeIf { start != null && it.hafsStart == start && it.hafsEnd == end }
                ?.let { it.rewayah to it.keys }
    }
}

/**
 * The only place that starts Mushaf audio. The unit keys name verses of the shown rewayah, which can
 * divide a Hafs verse; [rangeUnitKeys] are the first and last verse of the range.
 */
private fun MushafViewModel.startMushafPlayback(
    start: VerseKey,
    rangeStart: VerseKey? = null,
    rangeEnd: VerseKey? = null,
    verseRepeat: Int = 1,
    rangeRepeat: Int = 1,
    startUnitKey: String? = null,
    rangeUnitKeys: Pair<String, String>? = null,
) {
    val rewayah = _uiState.value.rewayah
    RepeatedUnits.keep(repository, rangeUnitKeys?.let { RepeatedUnits(rewayah, it, rangeStart, rangeEnd) })
    playbackStartJob?.cancel()
    playbackStartJob = viewModelScope.launch {
        val recording = chosenMushafRecording(repository.getReciters(), savedRewayatId)
        if (recording == null) {
            _uiState.update { it.copy(pendingPlaybackStart = start, pendingPlaybackUnitKey = startUnitKey) }
            return@launch
        }
        if (!recording.covers(start.surah)) {
            emitToast(
                i18nKey = "reader:playback.timestampsUnavailable",
                fallback = "Timestamps unavailable for this reciter on this surah. Try a different reciter.",
            )
            return@launch
        }
        val startUnit = startUnitKey?.let { audioUnit(rewayah, it) }
        val firstUnit = rangeUnitKeys?.let { audioUnit(rewayah, it.first) }
        val lastUnit = rangeUnitKeys?.let { audioUnit(rewayah, it.second) }
        // The verse playing must not go on, or run into its surah's end, while timings load.
        val player = playerBridge.uiState.value
        if (player.activeChannel == FfiAudioChannel.MUSHAF && player.mushafState?.let { it.active && !it.paused } == true) {
            playerBridge.dispatch(AudioCommand.MushafPause)
        }
        playerBridge.dispatch(
            AudioCommand.PlayMushafFromVerse(
                start = startUnit?.let { VerseKey(it.surah.toInt(), it.hafsFirstAyah.toInt()) } ?: start,
                rangeStart = rangeStart,
                rangeEnd = rangeEnd,
                verseRepeat = verseRepeat,
                rangeRepeat = rangeRepeat,
                reciterId = recording.reciterId,
                rewayatId = recording.id,
                rate = savedPlaybackRate,
                startUnit = startUnit,
                rangeStartUnit = firstUnit.takeIf { lastUnit != null },
                rangeEndUnit = lastUnit.takeIf { firstUnit != null },
            ),
        )
    }
}

/** The verse [unitKey] of [rewayah] as the player takes it; null in Hafs, whose keys say it already. */
private suspend fun MushafViewModel.audioUnit(rewayah: RewayahId, unitKey: String): FfiAudioUnitTarget? {
    if (rewayah == RewayahId.HAFS) return null
    val surah = unitVerseKeyOrNull(unitKey)?.surah ?: return null
    return unitsFor(rewayah, surah).firstOrNull { it.key == unitKey }?.toAudioUnit(rewayah)
}

internal fun FfiVerseUnit.toAudioUnit(rewayah: RewayahId): FfiAudioUnitTarget? {
    val hafsAyat = hafsKeys.mapNotNull { VerseKey.parse(it)?.ayah }
    return FfiAudioUnitTarget(
        rewayah = rewayah.toFfi(),
        surah = surah,
        ayah = ayah,
        hafsFirstAyah = (hafsAyat.firstOrNull() ?: return null).toUShort(),
        hafsLastAyah = hafsAyat.last().toUShort(),
    )
}

/** The playback options were closed: the next one opens on the page again. */
fun MushafViewModel.clearPendingPlaybackStart() {
    _uiState.update { it.copy(pendingPlaybackStart = null, pendingPlaybackUnitKey = null) }
}

/** First and last verse of the page on screen, or null when the page data is unavailable. */
suspend fun MushafViewModel.currentPageVerses(): Pair<VerseKey, VerseKey>? {
    val state = _uiState.value
    val bounds = orNull { repository.getPageBounds(state.script, state.currentPage) } ?: return null
    return bounds.firstVerse.toAppModel() to bounds.lastVerse.toAppModel()
}

/**
 * The verse the options offer to end with when they open to play from [verse]: the last one of its page,
 * or of its surah while the page data is unavailable.
 */
suspend fun MushafViewModel.offeredRangeEnd(verse: VerseKey): VerseKey {
    val script = _uiState.value.script
    val pageEnd = orNull {
        val page = repository.getPageForVerse(verse, script)
        repository.getPageBounds(script, page)?.lastVerse?.toAppModel()
    }
    val surahEnd = VerseKey(verse.surah, RustQuranMetadata.maxAyahForSurah(verse.surah) ?: verse.ayah)
    return maxOf(verse, pageEnd ?: surahEnd)
}

/** Plays on from the first verse of the page on screen, with no range and no repeat. */
fun MushafViewModel.playCurrentPage() {
    viewModelScope.launch {
        val (firstVerse, _) = currentPageVerses() ?: return@launch
        startMushafPlayback(firstVerse)
    }
}

fun MushafViewModel.togglePlayPause() {
    val state = _uiState.value
    when {
        !state.isAudioActive -> playCurrentPage()
        state.isAudioLoading -> Unit
        state.isAudioPlaying -> playerBridge.dispatch(AudioCommand.MushafPause)
        // Paused before its timings arrived: the player holds no audio of this session to resume.
        holdsAnotherRecording() || !state.hasVerseTimings -> restartFromPlayingVerse()
        else -> playerBridge.dispatch(AudioCommand.MushafResume)
    }
}

/**
 * Whether Play starts another recording than the paused one: one chosen during the pause, here or in a reader
 * closed since. A recording that lacks the paused surah cannot take over, so the paused one goes on.
 */
private fun MushafViewModel.holdsAnotherRecording(): Boolean {
    val state = _uiState.value
    val chosen = state.mushafRewayatId ?: return false
    val paused = playerBridge.uiState.value.mushafState ?: return false
    if (paused.rewayatId == chosen) return false
    return chosenMushafRecording(state.availableReciters, chosen)?.covers(paused.currentSurah.toInt()) != false
}

/** The options sheet opened: it answers a refusal, and lists reciters added meanwhile. */
fun MushafViewModel.onAudioOptionsOpened() {
    // Cleared in the player too, so the bar does not show it again when the reader is reopened.
    if (_uiState.value.playbackError != null) playerBridge.dispatch(AudioCommand.DismissPlaybackFailure)
    _uiState.update { it.copy(playbackError = null) }
    hydrateRustCatalogs()
}

fun MushafViewModel.stopPlayback() {
    _uiState.update { it.copy(playbackError = null) }
    playbackStartJob?.cancel()
    playerBridge.dispatch(AudioCommand.MushafStop)
}

fun MushafViewModel.skipNextAyah() = stepVerse(AudioCommand.MushafNextVerse)

fun MushafViewModel.skipPreviousAyah() = stepVerse(AudioCommand.MushafPreviousVerse)

private fun MushafViewModel.stepVerse(command: AudioCommand) {
    if (!_uiState.value.canStepVerses) return
    if (playerBridge.uiState.value.activeChannel != FfiAudioChannel.MUSHAF) {
        // Rust steps only the session that owns the player, as after a word clip. Take it back and
        // stay paused, so the step moves the verse without starting the audio.
        playerBridge.dispatch(AudioCommand.MushafResume)
        playerBridge.dispatch(AudioCommand.MushafPause)
    }
    playerBridge.dispatch(command)
}

/** Sets and saves the Mushaf's own speed; the main player keeps its speed. */
fun MushafViewModel.setPlaybackRate(rate: Float) {
    val clamped = PlaybackRates.clamp(rate)
    savedPlaybackRate = clamped
    _uiState.update { it.copy(playbackRate = clamped) }
    viewModelScope.launch {
        saveMushafChoice { it.copy(rate = clamped) }
    }
    if (_uiState.value.isAudioActive) {
        playerBridge.dispatch(AudioCommand.MushafSetRate(clamped))
    }
}

/** Chooses the recording for Mushaf playback only; the app's default reciter does not change. */
fun MushafViewModel.selectReciter(rewayatId: String) {
    if (rewayatId == _uiState.value.mushafRewayatId && rewayatId == savedRewayatId) return
    savedRewayatId = rewayatId
    _uiState.update { it.copy(mushafRewayatId = rewayatId) }
    viewModelScope.launch {
        val reciterName = _uiState.value.availableReciters
            .firstOrNull { reciter -> reciter.rewayat.any { it.id == rewayatId } }
            ?.name
        saveMushafChoice { it.copy(rewayatId = rewayatId, reciterName = reciterName) }
        val state = _uiState.value
        // Paused audio stays silent: the next Play starts the new recording.
        if (state.isAudioActive && (state.isAudioPlaying || state.isAudioLoading)) restartFromPlayingVerse()
    }
}

/** Kept where the Mushaf player looks too, so a start from outside the reader uses the choice. */
private suspend fun MushafViewModel.saveMushafChoice(transform: (MushafPlayerPreferences) -> MushafPlayerPreferences) {
    mushafChoiceWrites.withLock { orNull { MushafPlayerPreferences.update(repository, transform) } }
}

private fun MushafViewModel.restartFromPlayingVerse() {
    val state = _uiState.value
    val verse = state.activePlayingVerse ?: state.playingSurah?.let { VerseKey(it, 1) } ?: return
    startMushafPlayback(
        start = verse,
        rangeStart = state.repeatRangeStart,
        rangeEnd = state.repeatRangeEnd,
        verseRepeat = state.verseRepeatCount,
        rangeRepeat = state.rangeRepeatCount,
        startUnitKey = state.playingUnitKeys.singleOrNull(),
        rangeUnitKeys = repeatedUnitKeys
            ?.takeIf { (rewayah, _) -> rewayah == state.rewayah && state.repeatRangeStart != null }
            ?.second,
    )
}

/** Plays the range chosen in the options sheet and remembers its repeat counts. */
fun MushafViewModel.playSelectedRange(
    startVerse: VerseKey,
    endVerse: VerseKey,
    verseRepeatCount: Int,
    rangeRepeatCount: Int,
    unitKeys: List<String> = emptyList(),
) {
    _uiState.update {
        it.copy(savedVerseRepeatCount = verseRepeatCount, savedRangeRepeatCount = rangeRepeatCount)
    }
    viewModelScope.launch {
        saveMushafChoice {
            it.copy(verseRepeatCount = verseRepeatCount, rangeRepeatCount = rangeRepeatCount)
        }
    }
    configureAbRepeat(
        startVerse = startVerse,
        endVerse = endVerse,
        unitKeys = unitKeys,
        verseRepeatCount = verseRepeatCount,
        rangeRepeatCount = rangeRepeatCount,
    )
}

/**
 * Starts playback of `startVerse..endVerse`. A count of 0 is endless: by default one verse loops
 * as a verse and several loop as a range. [unitKeys] are the chosen verses in the shown rewayah's own
 * numbering, in order; they keep the range to those verses where the rewayah divides a Hafs verse.
 */
fun MushafViewModel.configureAbRepeat(
    startVerse: VerseKey,
    endVerse: VerseKey = startVerse,
    unitKeys: List<String> = emptyList(),
    verseRepeatCount: Int = if (unitKeys.size == 1 || unitKeys.isEmpty() && startVerse == endVerse) 0 else 1,
    rangeRepeatCount: Int = 0,
) {
    val orderedStart = minOf(startVerse, endVerse)
    startMushafPlayback(
        start = orderedStart,
        rangeStart = orderedStart,
        rangeEnd = maxOf(startVerse, endVerse),
        verseRepeat = verseRepeatCount,
        rangeRepeat = rangeRepeatCount,
        startUnitKey = unitKeys.firstOrNull(),
        rangeUnitKeys = if (unitKeys.isEmpty()) null else unitKeys.first() to unitKeys.last(),
    )
}

/** Drops the range and the repeat counts; playback goes on from the current verse. */
fun MushafViewModel.clearAbRepeat() {
    RepeatedUnits.keep(repository, null)
    playerBridge.dispatch(AudioCommand.MushafSetRange(start = null, end = null))
    playerBridge.dispatch(AudioCommand.MushafSetRepeatCounts(verseRepeat = 1, rangeRepeat = 1))
}

fun MushafViewModel.toggleAutoPageTurn() {
    val next = !_uiState.value.autoPageTurnEnabled
    _uiState.update { it.copy(autoPageTurnEnabled = next) }
    viewModelScope.launch {
        repository.setPreference(KEY_AUTO_PAGE_TURN, next.toString())
    }
}

/** Plays one word on the word channel, so the recitation keeps its queue and position. */
fun MushafViewModel.playWordAudio(verseKey: VerseKey, wordPosition: Int, audioUrl: String? = null) {
    playerBridge.dispatch(
        AudioCommand.PlayWord(
            verseKey = verseKey,
            wordPosition = wordPosition.coerceAtLeast(1),
            urlOverride = audioUrl?.takeIf { it.isNotBlank() },
        ),
    )
}
