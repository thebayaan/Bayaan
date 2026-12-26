package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.uploadId
import com.bayaan.nativeapp.media.BayaanPlaybackController.Companion.POSITION_PERSIST_INTERVAL_MS
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

/** The reciter id of an upload without a reciter, as the RN app stores it. */
private const val UPLOAD_RECITER_ID = "upload"

internal fun BayaanPlaybackController.recordListeningHistoryForTrack(
    track: AudioTrack,
    startPositionMs: Long,
    incrementPlays: Boolean,
) {
    if (track.source != AudioSourceKind.MAIN) return
    val uploadId = track.uploadId
    val surah = track.surah
    if (uploadId == null && surah == null) return
    val reciterId = track.reciterId?.takeIf { it.isNotBlank() }
        ?: if (uploadId != null) UPLOAD_RECITER_ID else return

    val now = clockMs()
    val entry = FfiListeningHistoryEntry(
        // The id Rust's `update_listening_position` builds.
        id = uploadId?.let { "upload-$it" } ?: "$reciterId:${track.rewayahId.orEmpty()}:$surah",
        reciterId = reciterId,
        rewayatId = track.rewayahId,
        surahNumber = surah?.takeIf { it in 1..114 }?.toUShort(),
        positionMs = startPositionMs.coerceAtLeast(0L).toULong(),
        durationMs = (track.durationMs ?: 0L).coerceAtLeast(0L).toULong(),
        isUserUpload = uploadId != null,
        userRecitationId = uploadId,
        titleOverride = track.title,
        artistOverride = track.artist.ifBlank { null },
        playCount = if (incrementPlays) 1U else 0U,
        updatedAtMs = now,
    )
    lastPersistedTrackId = track.id
    lastPersistedPositionAtMs = now
    scope.launch {
        historyWriteMutex.withLock {
            runSuspendCatching { repository.recordListeningHistory(entry, incrementPlays = incrementPlays) }
        }
    }
}

internal fun BayaanPlaybackController.savePlaceIfPaused() {
    if (_uiState.value.status == PlaybackStatus.PAUSED) persistListeningPositionIfEligible(force = true)
}

internal fun BayaanPlaybackController.persistListeningPositionIfEligible(
    force: Boolean,
    overrideDurationMs: Long? = null,
) {
    val current = _uiState.value
    val track = current.currentTrack ?: return
    // Reading along in the Mushaf leaves the main player's place alone.
    if (track.source != AudioSourceKind.MAIN || current.activeChannel == FfiAudioChannel.MUSHAF) return

    val now = clockMs()
    if (!force &&
        lastPersistedTrackId == track.id &&
        now - lastPersistedPositionAtMs < POSITION_PERSIST_INTERVAL_MS
    ) {
        return
    }

    val posMs = livePositionMs(current)
    val durMs = overrideDurationMs?.takeIf { it > 0L }
        ?: primaryEngine.durationMs.takeIf { it > 0L && playerHoldsCurrentTrack(current) }
        ?: current.durationMs
    if (track.id == unheardTrackId && posMs == 0L) return
    // A finished queue leaves its last track rewound; that is not "nothing heard".
    if (current.status == PlaybackStatus.ENDED && posMs < durMs) return

    lastPersistedTrackId = track.id
    lastPersistedPositionAtMs = now
    saveMainPlace(current, track, posMs, durMs)

    val uploadId = track.uploadId
    if (uploadId != null) {
        scope.launch {
            historyWriteMutex.withLock {
                runSuspendCatching { repository.updateUploadListeningPosition(uploadId, posMs, durMs) }
            }
        }
        return
    }

    val surah = track.surah ?: return
    val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return
    scope.launch {
        historyWriteMutex.withLock {
            runSuspendCatching {
                repository.updateListeningPosition(
                    reciterId = reciterId,
                    rewayatId = track.rewayahId,
                    surahNumber = surah,
                    positionMs = posMs,
                    durationMs = durMs,
                    updatedAtMs = now,
                )
            }
        }
    }
}
