package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.mushaf.unitVerseKeyOrNull
import com.bayaan.nativeapp.ui.player.sheets.AmbientMixerSheet
import com.bayaan.nativeapp.ui.player.sheets.FollowAlongInfoSheet
import com.bayaan.nativeapp.ui.player.sheets.RepeatSeed
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerOptions
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerSheet
import com.bayaan.nativeapp.ui.player.sheets.SpeedPickerSheet
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull

private class OpenedRepeat(
    val track: AudioTrack,
    val surahId: Int,
    val ayah: Int,
    val recitedVerse: VerseKey?,
    val seed: RepeatSeed?,
)

/** The part of a Mushaf session's repeat that lies in the surah it plays, in Hafs verses; [ayah] without a range. */
private fun repeatOf(session: FfiMushafPlaybackSnapshot, ayah: Int): RepeatStudioUiState {
    val surah = session.currentSurah.toInt()
    val lastAyah = RustQuranMetadata.surahById(surah)?.versesCount ?: ayah
    val start = session.rangeStartAyah?.toInt()
    val end = session.rangeEndAyah?.toInt()
    return RepeatStudioUiState(
        isActive = session.verseRepeatCount.toInt() != 1 || session.rangeRepeatCount.toInt() != 1 || start != null,
        source = AudioSourceKind.MUSHAF,
        surah = surah,
        fromAyah = if (start == null) ayah else if (session.rangeStartSurah?.toInt() == surah) start else 1,
        toAyah = if (end == null) ayah else if (session.rangeEndSurah?.toInt() == surah) end else lastAyah,
        verseRepeatCount = session.verseRepeatCount.toInt(),
        rangeRepeatCount = session.rangeRepeatCount.toInt(),
    )
}

/** The control sheet that is open over the player, if any. */
@Composable
internal fun PlayerControlSheets(
    overlayState: MutableState<PlayerOverlayState>,
    state: PlayerUiState,
    actions: PlayerActions,
    language: LanguageCode,
    surahId: Int?,
    repeatSeed: RepeatSeed?,
    track: AudioTrack,
    trackRewayah: RewayahId?,
    prefs: UserPreferences,
    useTabletOptionsDropdown: Boolean,
    /** The surah whose text was asked for; the player may have gone on to the next one since. */
    aboutSurah: SurahMeta?,
    strings: BayaanStrings,
    optionsOf: @Composable (AudioTrack) -> PlayerTrackOptions,
    repository: BayaanRepository?,
    isTablet: Boolean,
    shell: PlayerShell,
    onDismiss: () -> Unit,
) {
    var overlay by overlayState
    when (overlay.sheet) {
        PlayerSheet.SPEED -> {
            SpeedPickerSheet(
                currentSpeed = state.playbackRate,
                onSpeedChange = actions.onSetPlaybackRate,
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                language = language,
            )
        }
        PlayerSheet.SLEEP_TIMER -> {
            SleepTimerSheet(
                timer = state.sleepTimer,
                onChoice = { choice -> SleepTimerOptions.dispatch(actions, choice) },
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                language = language,
            )
        }
        PlayerSheet.REPEAT_STUDIO -> {
            val currentAyah = state.activeVerseKey?.takeIf { it.surah == surahId }?.ayah ?: 1
            val repeatsReaderVerses = state.activeChannel == FfiAudioChannel.MUSHAF && state.mushafState?.active == true
            val effectiveRepeatState = if (repeatsReaderVerses && state.mushafState != null) {
                repeatOf(state.mushafState, currentAyah)
            } else {
                state.repeatStudio
            }
            // The verses belong to the surah the sheet was opened for, also when the next one begins meanwhile.
            val opened = remember {
                val recited = state.recitedVerse()?.reciterVerseKey?.let(::unitVerseKeyOrNull)
                OpenedRepeat(track, surahId ?: 1, currentAyah, recited, repeatSeed)
            }
            val openedRewayah = rememberTrackRewayah(repository, opened.track)
                ?: trackRewayah.takeIf { track.id == opened.track.id }
                ?: RewayahId.HAFS.takeIf { repository == null }
            RepeatStudioSheet(
                surahId = opened.surahId,
                currentAyah = opened.ayah,
                recitedVerse = opened.recitedVerse,
                seed = opened.seed,
                rewayah = openedRewayah,
                currentRate = state.playbackRate,
                repeatStudio = effectiveRepeatState,
                activeSource = state.activeSource,
                rewayatId = opened.track.rewayahId,
                mushafRewayah = prefs.rewayah,
                onStart = { request, rate ->
                    if (state.activeSource == AudioSourceKind.MAIN && track.id != opened.track.id) {
                        state.queue.indexOfFirst { it.id == opened.track.id }.takeIf { it >= 0 }?.let(actions.onSelectQueueItem)
                    }
                    actions.onStartRepeatStudio(request, rate)
                },
                onStop = actions.onStopRepeatStudio,
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                language = language,
                offersQuarterSpeed = repeatsReaderVerses,
            )
        }
        PlayerSheet.AMBIENT -> {
            AmbientMixerSheet(
                ambient = state.ambient,
                isPrimaryActive = PlayerFormat.isPrimaryPlaybackActive(state.status),
                actions = actions,
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                language = language,
            )
        }
        PlayerSheet.OPTIONS -> {
            if (!useTabletOptionsDropdown) {
                // They stay with the recording they were opened for when the next one begins.
                val opened = optionsOf(remember { track })
                val uploadId = uploadIdOf(opened.track.id)
                val surah = remember(opened.track.surah) { opened.track.surah?.let(RustQuranMetadata::surahById) }
                PlayerOptionsSheet(
                    title = if (surah == null && uploadId != null) opened.track.title else opened.text.title,
                    subtitle = when {
                        uploadId == null -> opened.text.artist
                        surah != null -> surahMeaningOrNull(surah, strings.isRtl).orEmpty()
                        else -> strings.get("sheets:uploads.upload", fallback = "Upload")
                    },
                    options = opened.options,
                    download = opened.download,
                    isLoved = opened.isLoved,
                    onSelect = opened.onSelect,
                    onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }
        }
        PlayerSheet.DISPLAY_OPTIONS -> {
            if (repository != null) {
                PlayerDisplayOptionsSheet(
                    repository = repository,
                    isTablet = isTablet,
                    onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }
        }
        PlayerSheet.FOLLOW_ALONG_INFO -> {
            FollowAlongInfoSheet(
                onOpenReciter = shell.openReciter?.let { open ->
                    { id: String ->
                        onDismiss()
                        open(id)
                    }
                },
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
            )
        }
        PlayerSheet.ABOUT_SURAH -> {
            if (aboutSurah != null) {
                AboutSurahSheet(
                    surah = aboutSurah,
                    onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }
        }
        null -> Unit
    }
}
