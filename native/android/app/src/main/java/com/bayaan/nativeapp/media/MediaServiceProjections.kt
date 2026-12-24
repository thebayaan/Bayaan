package com.bayaan.nativeapp.media

import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.media.car.CarArtworkProvider

/**
 * The ayah for the car's "Ayah X of Y" label, or `null` when the recitation has no usable ayah
 * timestamps or no ayah has started yet. Never the track's own ayah: whole-surah tracks carry 1.
 */
internal fun carLabelAyah(state: PlayerUiState): Int? = state.activeVerseKey?.ayah?.takeIf {
    state.activeChannel == FfiAudioChannel.MAIN &&
        state.isFollowAlongAvailable &&
        !state.isInBasmalaIntro &&
        state.activeMappedAyah != null
}

/** Whether [event] may change the loved state that the session's heart button shows. */
internal fun changesLovedTracks(event: FfiEngineEvent): Boolean =
    event is FfiEngineEvent.UserDataChanged && FfiUserDataDomain.LOVED_TRACKS in event.domains

/** The recitation queue in the shape [BayaanForwardingPlayer.updateQueue] presents to controllers. */
internal data class SessionQueue(val tracks: List<AudioTrack>, val index: Int)

/** Only the Main channel has a queue to show; a car cannot jump in verse or adhkar audio. */
internal fun sessionQueue(state: PlayerUiState): SessionQueue =
    if (state.activeChannel == FfiAudioChannel.MAIN) {
        SessionQueue(state.queue, state.queueIndex)
    } else {
        SessionQueue(emptyList(), 0)
    }

internal fun toQueueMediaItem(track: AudioTrack): MediaItem = MediaItem.Builder()
    .setMediaId(track.id)
    .setMediaMetadata(
        MediaMetadata.Builder()
            .setTitle(track.title)
            .setDisplayTitle(track.title)
            .setArtist(track.artist)
            .setArtworkUri(
                track.surah?.takeIf { it in 1..114 }
                    ?.let { CarArtworkProvider.uriFor(FfiCarArtwork.Surah(it.toUShort())) },
            )
            .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
            .setIsPlayable(true)
            .setIsBrowsable(false)
            .build(),
    )
    .build()
