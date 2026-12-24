package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.media.MushafPlayerPreferences
import com.bayaan.nativeapp.ui.mushaf.MushafViewModel.Companion.KEY_AUTO_PAGE_TURN
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

/** Plays from [verseKey] to the end of its surah. */
fun MushafViewModel.playMushafFromVerse(verseKey: VerseKey) {
    val lastAyah = RustQuranMetadata.maxAyahForSurah(verseKey.surah)
    startMushafPlayback(
        start = verseKey,
        rangeEnd = lastAyah?.let { VerseKey(verseKey.surah, it) },
    )
}

/** The only place that starts Mushaf audio. */
private fun MushafViewModel.startMushafPlayback(
    start: VerseKey,
    rangeStart: VerseKey? = null,
    rangeEnd: VerseKey? = null,
    verseRepeat: Int = 1,
    rangeRepeat: Int = 1,
) {
    restartOnResume = false
    playbackStartJob?.cancel()
    playbackStartJob = viewModelScope.launch {
        val recording = chosenMushafRecording(repository.getReciters(), savedRewayatId)
        if (recording == null) {
            _uiState.update { it.copy(pendingPlaybackStart = start) }
            return@launch
        }
        if (!recording.covers(start.surah)) {
            emitToast(
                i18nKey = "reader:playback.timestampsUnavailable",
                fallback = "Timestamps unavailable for this reciter on this surah. Try a different reciter.",
            )
            return@launch
        }
        // The verse playing must not go on, or run into its surah's end, while timings load.
        val player = playerBridge.uiState.value
        if (player.activeChannel == FfiAudioChannel.MUSHAF && player.mushafState?.let { it.active && !it.paused } == true) {
            playerBridge.dispatch(AudioCommand.MushafPause)
        }
        playerBridge.dispatch(
            AudioCommand.PlayMushafFromVerse(
                start = start,
                rangeStart = rangeStart,
                rangeEnd = rangeEnd,
                verseRepeat = verseRepeat,
                rangeRepeat = rangeRepeat,
                reciterId = recording.reciterId,
                rewayatId = recording.id,
                rate = savedPlaybackRate,
            ),
        )
    }
}

/** The playback options were closed: the next one opens on the page again. */
fun MushafViewModel.clearPendingPlaybackStart() {
    _uiState.update { it.copy(pendingPlaybackStart = null) }
}

/** First and last verse of the page on screen, or null when the page data is unavailable. */
suspend fun MushafViewModel.currentPageVerses(): Pair<VerseKey, VerseKey>? {
    val state = _uiState.value
    val bounds = orNull { repository.getPageBounds(state.script, state.currentPage) } ?: return null
    return bounds.firstVerse.toAppModel() to bounds.lastVerse.toAppModel()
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
        restartOnResume || !state.hasVerseTimings -> restartFromPlayingVerse()
        else -> playerBridge.dispatch(AudioCommand.MushafResume)
    }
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
    restartOnResume = false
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
    val clamped = rate.coerceIn(0.5f, 2.0f)
    savedPlaybackRate = clamped
    _uiState.update { it.copy(playbackRate = clamped) }
    viewModelScope.launch {
        repository.setPreference(KEY_MUSHAF_PLAYBACK_RATE, clamped.toString())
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
        repository.setPreference(KEY_MUSHAF_REWAYAT_ID, rewayatId)
        val reciterName = _uiState.value.availableReciters
            .firstOrNull { reciter -> reciter.rewayat.any { it.id == rewayatId } }
            ?.name
        saveMushafChoice { it.copy(rewayatId = rewayatId, reciterName = reciterName) }
        val state = _uiState.value
        when {
            !state.isAudioActive -> Unit
            state.isAudioPlaying || state.isAudioLoading -> restartFromPlayingVerse()
            else -> restartOnResume = true
        }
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
    )
}

/** Plays the range chosen in the options sheet and remembers its repeat counts. */
fun MushafViewModel.playSelectedRange(startVerse: VerseKey, endVerse: VerseKey, verseRepeatCount: Int, rangeRepeatCount: Int) {
    _uiState.update {
        it.copy(savedVerseRepeatCount = verseRepeatCount, savedRangeRepeatCount = rangeRepeatCount)
    }
    viewModelScope.launch {
        repository.setPreference(KEY_MUSHAF_VERSE_REPEAT, verseRepeatCount.toString())
        repository.setPreference(KEY_MUSHAF_RANGE_REPEAT, rangeRepeatCount.toString())
        saveMushafChoice {
            it.copy(verseRepeatCount = verseRepeatCount, rangeRepeatCount = rangeRepeatCount)
        }
    }
    configureAbRepeat(startVerse, endVerse, verseRepeatCount, rangeRepeatCount)
}

/**
 * Starts playback of `startVerse..endVerse`. A count of 0 is endless: by default one verse loops
 * as a verse and several loop as a range.
 */
fun MushafViewModel.configureAbRepeat(
    startVerse: VerseKey,
    endVerse: VerseKey = startVerse,
    verseRepeatCount: Int = if (startVerse == endVerse) 0 else 1,
    rangeRepeatCount: Int = 0,
) {
    val orderedStart = minOf(startVerse, endVerse)
    startMushafPlayback(
        start = orderedStart,
        rangeStart = orderedStart,
        rangeEnd = maxOf(startVerse, endVerse),
        verseRepeat = verseRepeatCount,
        rangeRepeat = rangeRepeatCount,
    )
}

/** Drops the range and the repeat counts; playback goes on from the current verse. */
fun MushafViewModel.clearAbRepeat() {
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
