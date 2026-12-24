package com.bayaan.nativeapp.media

import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.core.BayaanRepository

/**
 * Process-scoped holder allowing [BayaanMediaService] (instantiated by Android OS)
 * and the Compose UI layer to share one authoritative [BayaanPlaybackController]
 * and [BayaanRepository] without duplicating Media3 sessions.
 */
object BayaanAudioRuntime {
    @Volatile
    var repository: BayaanRepository? = null

    @Volatile
    var controller: BayaanPlaybackController? = null

    @Volatile
    var audioFocusCoordinator: AudioFocusCoordinator? = null

    fun configure(
        repository: BayaanRepository,
        controller: BayaanPlaybackController? = null,
        audioFocusCoordinator: AudioFocusCoordinator? = null,
    ) {
        this.repository = repository
        if (controller != null) {
            this.controller = controller
        }
        if (audioFocusCoordinator != null) {
            this.audioFocusCoordinator = audioFocusCoordinator
        }
    }
}
