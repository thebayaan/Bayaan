package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * Says why playback stopped or lost its verse tracking: the player's own notice is only shown in
 * the full player, which the reader covers. Notices from before the reader opened are not repeated.
 */
internal fun MushafViewModel.observePlaybackNotices() {
    val initial = playerBridge.uiState.value
    var lastFailure = initial.playbackFailureNotice
    var lastNotice = initial.activeNotice
    var lastError = initial.errorMessage
    // One that only another reciter clears stays on the bar, as React Native keeps it.
    var lastMushafError = initial.mushafPlaybackError
        ?.takeIf { it.canRetry || initial.mushafState?.active == true }
    viewModelScope.launch {
        playerBridge.uiState.collect { ps ->
            val session = ps.mushafState?.takeIf { it.active }
            val mushafError = ps.mushafPlaybackError
            val failure = ps.playbackFailureNotice
            val error = ps.errorMessage
            val notice = ps.activeNotice
            val isNewFailure = (failure != null && failure != lastFailure) || (error != null && error != lastError)
            if (mushafError != null && mushafError != lastMushafError) {
                showMushafError(mushafError, isSessionActive = session != null)
            } else if (isNewFailure) {
                // Not named by the Mushaf player, or not yet: then its own message replaces this one.
                emitToast(
                    i18nKey = "player:playback.failedTitle",
                    fallback = "Couldn't play this recitation",
                )
            } else if (
                notice != null && notice != lastNotice &&
                notice.kind == FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH &&
                session?.ignoredStartVerseKey != null
            ) {
                val surah = RustQuranMetadata.surahById(session.currentSurah.toInt())
                val surahName = if (_uiState.value.language.isRtl) surah?.nameArabic else surah?.name
                emitToast(
                    i18nKey = "reader:playback.fromBeginning",
                    fallback = "This surah plays from the beginning without verse tracking for this reciter.",
                    params = mapOf("surah" to surahName.orEmpty()),
                )
            }
            val isErrorDismissed = mushafError == null && lastMushafError?.canRetry == false
            if ((session != null || isErrorDismissed) && _uiState.value.playbackError != null) {
                _uiState.update { it.copy(playbackError = null) }
            }
            lastFailure = failure
            lastNotice = notice
            lastError = error
            lastMushafError = mushafError
        }
    }
}

internal fun MushafViewModel.selectedRewayatId(reciters: List<Reciter>): String? =
    chosenMushafRecording(reciters, savedRewayatId)?.id

@Immutable
internal data class MushafAudioSlice(
    val activeVerses: Set<VerseKey>,
    val verseLabel: String?,
    val surah: Int?,
    val isActive: Boolean,
    val isPlaying: Boolean,
    val isLoading: Boolean,
    val isTrackingUnavailable: Boolean,
    val hasTimings: Boolean,
    val canStepVerses: Boolean,
    val rate: Float?,
    val rangeStart: VerseKey?,
    val rangeEnd: VerseKey?,
    val verseRepeatCount: Int,
    val rangeRepeatCount: Int,
    val isIdle: Boolean,
    val trackId: String?,
    val trackReciterId: String?,
    val trackRewayahId: String?,
    val rewayatId: String?,
    /** The reciter's current verse, when his recording has its own rewayah's numbering. */
    val ownEntryKey: String?,
    val basmalaSurah: Int?,
)

/**
 * Projects Rust's Mushaf session. It stays active while paused behind the main player, adhkar or
 * a word clip; audio of those other owners never shows up as Mushaf playback. Only the `track*`
 * fields describe whatever track the player holds.
 */
internal fun MushafViewModel.toAudioSlice(ps: PlayerUiState): MushafAudioSlice {
    val session = ps.mushafState?.takeIf { it.active }
    val ownsPlayer = ps.activeChannel == FfiAudioChannel.MUSHAF
    val isRunning = session != null && !session.paused && ownsPlayer
    val isTrackingUnavailable = session?.numberingMode == FfiTimingNumberingMode.DISABLED
    // Stepping takes the player over, so it waits while another source is sounding or the mic is open.
    val isPlayerFree = ownsPlayer || !(ps.isActivelyPlaying || ps.isLoadingTrack || ps.micActive)
    // `currentAyah` counts the reciter's own verses; the reader highlights by Hafs key.
    val verseKeys = session?.takeUnless { it.inBasmalaIntro }?.currentVerseKeys.orEmpty()
    return MushafAudioSlice(
        activeVerses = verseKeys.mapNotNullTo(LinkedHashSet()) { VerseKey.parse(it) },
        verseLabel = session?.takeUnless { it.inBasmalaIntro }?.currentVerseLabel,
        surah = session?.currentSurah?.toInt()?.takeIf { it > 0 },
        isActive = session != null,
        isPlaying = isRunning && ps.isActivelyPlaying,
        isLoading = isRunning && ps.isLoadingTrack,
        isTrackingUnavailable = isTrackingUnavailable,
        hasTimings = session?.hasTimestamps == true,
        canStepVerses = session?.hasTimestamps == true && !isTrackingUnavailable && isPlayerFree,
        rate = session?.rate,
        rangeStart = verseKeyOrNull(session?.rangeStartSurah, session?.rangeStartAyah),
        rangeEnd = verseKeyOrNull(session?.rangeEndSurah, session?.rangeEndAyah),
        verseRepeatCount = session?.verseRepeatCount?.toInt() ?: 1,
        rangeRepeatCount = session?.rangeRepeatCount?.toInt() ?: 1,
        isIdle = ps.status == PlaybackStatus.IDLE,
        trackId = ps.currentTrack?.id,
        trackReciterId = ps.currentTrack?.reciterId,
        trackRewayahId = ps.currentTrack?.rewayahId,
        rewayatId = session?.rewayatId,
        ownEntryKey = session
            ?.takeIf { it.numberingMode == FfiTimingNumberingMode.RIWAYAH }
            ?.let { "${it.currentSurah}:${it.currentAyah}" },
        basmalaSurah = session?.takeIf { it.inBasmalaIntro }?.currentSurah?.toInt(),
    )
}

private fun MushafViewModel.verseKeyOrNull(surah: UShort?, ayah: UShort?): VerseKey? =
    if (surah != null && ayah != null) VerseKey(surah.toInt(), ayah.toInt()) else null

/**
 * A load failure may clear on another try: a notice, and Play stays. Only another reciter helps
 * with the rest, so the idle bar offers that instead; a running session has no idle bar.
 */
private fun MushafViewModel.showMushafError(error: MushafPlaybackError, isSessionActive: Boolean) {
    val fallback = when (error) {
        MushafPlaybackError.TIMESTAMPS_UNAVAILABLE ->
            "Timestamps unavailable for this reciter on this surah. Try a different reciter."
        MushafPlaybackError.TIMESTAMPS_LOAD_FAILED ->
            "Couldn't load the verse timings. Check your internet connection and try again."
        MushafPlaybackError.AUDIO_LOAD_FAILED ->
            "Couldn't play the audio for this surah. Check your internet connection and try again."
        MushafPlaybackError.VERSE_TIMING_UNAVAILABLE ->
            "Verse-by-verse playback isn't available for this reciter on this surah. Try a different reciter."
    }
    if (error.canRetry || isSessionActive) {
        emitToast(
            i18nKey = "reader:playback.unavailable",
            fallback = "Playback unavailable",
            subtitle = repository.localizedString("reader", error.messageKey.substringAfter(':'), fallback),
        )
        return
    }
    _uiState.update { state ->
        state.copy(
            playbackError = MushafToastMessage(i18nKey = error.messageKey, fallback = fallback),
            // The bar now says what a notice of the same failure said a moment ago.
            toast = state.toast?.takeUnless {
                it.i18nKey == "player:playback.failedTitle" || it.i18nKey == "reader:playback.unavailable"
            },
        )
    }
}

internal suspend fun MushafViewModel.unitsFor(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> =
    unitsBySurah[rewayah to surah]
        ?: orNull { repository.rewayahVerseUnitsForSurah(rewayah, surah) }.orEmpty().also {
            if (it.isNotEmpty()) unitsBySurah[rewayah to surah] = it
        }

/**
 * The verses of [rewayah] being recited: exactly the reciter's own when he recites it in its own
 * numbering, else every verse holding a Hafs verse he recites (`playbackBandUnitKeys`). Empty in Hafs.
 */
internal suspend fun MushafViewModel.playingUnits(audio: MushafAudioSlice, rewayah: RewayahId): List<FfiVerseUnit> {
    val surah = audio.surah
    if (rewayah == RewayahId.HAFS || surah == null || audio.activeVerses.isEmpty()) return emptyList()
    val units = unitsFor(rewayah, surah)
    if (audio.ownEntryKey != null && recordingRewayah(audio.rewayatId) == rewayah) {
        units.firstOrNull { it.key == audio.ownEntryKey }?.let { return listOf(it) }
    }
    val hafsKeys = audio.activeVerses.mapTo(HashSet()) { it.asKeyString() }
    return units.filter { unit -> unit.hafsKeys.any(hafsKeys::contains) }
}

private fun MushafViewModel.recordingRewayah(rewayatId: String?): RewayahId? =
    _uiState.value.availableReciters.firstNotNullOfOrNull { reciter ->
        reciter.rewayat.firstOrNull { it.id == rewayatId }
    }?.rewayahId

internal suspend fun MushafViewModel.observePlayingTrackRewayahTransition(
    audio: MushafAudioSlice,
) {
    if (audio.trackId == null || audio.isIdle) {
        lastObservedTrackRewayahKey = null
        return
    }
    val rawRewayah = audio.trackRewayahId?.trim()?.takeIf { it.isNotEmpty() }
    val resolvedPair: Pair<RewayahId, Boolean> = if (rawRewayah == null) {
        RewayahId.HAFS to false
    } else {
        resolveTrackRewayah(
            reciterId = audio.trackReciterId,
            rawRewayah = rawRewayah,
        )
    }
    val (resolvedRewayah, isFallback) = resolvedPair
    val key = "${resolvedRewayah.canonicalSlug}|${if (isFallback) "fb" else "ok"}"
    if (lastObservedTrackRewayahKey == null) {
        lastObservedTrackRewayahKey = key
        return
    }
    if (lastObservedTrackRewayahKey == key) return
    lastObservedTrackRewayahKey = key

    if (isFallback) {
        emitToast(
            i18nKey = "content:toasts.showingInHafs",
            fallback = "Showing in Hafs",
        )
    } else {
        emitToast(
            i18nKey = "content:toasts.nowReading",
            fallback = "Now reading",
            subtitle = shortLabel(resolvedRewayah),
        )
    }
}

/**
 * Resolves a playing track's `(reciterId, rewayahId)` to `(RewayahId, isFallback)` matching
 * `develop-ref/hooks/useCurrentTrackRewayah.ts:40-54`:
 * 1. First look up `(reciterId, streamUuid)` in the reciter catalog (availableReciters or
 *    `repository.getReciter(reciterId)`) and trust Rust's `ReciterRewayah.rewayahId`
 *    (`CatalogRewayahStream.mushaf_rewayah`).
 * 2. Only when no catalog stream matches, let Rust read it as a name.
 */
private suspend fun MushafViewModel.resolveTrackRewayah(
    reciterId: String?,
    rawRewayah: String,
): Pair<RewayahId, Boolean> {
    val cachedReciters = _uiState.value.availableReciters
    val reciter = if (!reciterId.isNullOrBlank()) {
        cachedReciters.firstOrNull { it.id == reciterId }
            ?: try {
                repository.getReciter(reciterId)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                null
            }
    } else {
        null
    }
    val catalogStream = reciter?.rewayat?.firstOrNull { it.id == rawRewayah }
        ?: cachedReciters.asSequence()
            .flatMap { it.rewayat.asSequence() }
            .firstOrNull { it.id == rawRewayah }
    if (catalogStream != null) {
        return catalogStream.rewayahId?.let { it to false } ?: (RewayahId.HAFS to true)
    }
    val matched = repository.bundledRewayahNamed(rawRewayah)
    return if (matched != null) {
        matched to false
    } else {
        RewayahId.HAFS to true
    }
}

/**
 * The rewayah a recording or upload names ("Warsh A'n Nafi'", "warsh"), or null when the name is unknown or this
 * app has no text for it.
 */
internal fun BayaanRepository.bundledRewayahNamed(name: String): RewayahId? =
    audioResolveTrackRewayah(rewayahName = name.replace('_', '-'), rawRewayahId = null, hadExplicitRewayah = true)
        .takeIf { !it.isFallback }
        ?.rewayah?.toAppModel()
