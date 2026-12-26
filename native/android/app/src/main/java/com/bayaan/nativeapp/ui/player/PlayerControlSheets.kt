package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.player.sheets.AmbientMixerSheet
import com.bayaan.nativeapp.ui.player.sheets.FollowAlongInfoSheet
import com.bayaan.nativeapp.ui.player.sheets.RepeatSeed
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerOptions
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerSheet
import com.bayaan.nativeapp.ui.player.sheets.SpeedPickerSheet
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull

private class OpenedRepeat(val track: AudioTrack, val surahId: Int, val ayah: Int, val seed: RepeatSeed?)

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
            val effectiveRepeatState = if (state.activeChannel == FfiAudioChannel.MUSHAF && state.mushafState?.active == true) {
                val ms = state.mushafState
                RepeatStudioUiState(
                    isActive = ms.verseRepeatCount.toInt() != 1 || ms.rangeRepeatCount.toInt() != 1 || ms.rangeStartAyah != null,
                    source = AudioSourceKind.MUSHAF,
                    surah = ms.currentSurah.toInt(),
                    fromAyah = ms.rangeStartAyah?.toInt() ?: ms.currentAyah.toInt(),
                    toAyah = ms.rangeEndAyah?.toInt() ?: ms.currentAyah.toInt(),
                    verseRepeatCount = ms.verseRepeatCount.toInt(),
                    rangeRepeatCount = ms.rangeRepeatCount.toInt(),
                )
            } else {
                state.repeatStudio
            }
            // The verses belong to the surah the sheet was opened for, also when the next one begins meanwhile.
            val opened = remember { OpenedRepeat(track, surahId ?: 1, currentAyah, repeatSeed) }
            RepeatStudioSheet(
                surahId = opened.surahId,
                currentAyah = opened.ayah,
                seed = opened.seed,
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
