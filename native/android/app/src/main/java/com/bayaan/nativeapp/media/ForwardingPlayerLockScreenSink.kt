package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.model.LockScreenMetadata

/** Bridges [LockScreenSink] directly to [BayaanForwardingPlayer] with full channel/Adhkar/Car context. */
class ForwardingPlayerLockScreenSink(
    private val forwardingPlayer: BayaanForwardingPlayer,
) : LockScreenSink {
    override fun updateLockScreen(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) {
        forwardingPlayer.updateLockScreen(metadata, capabilities)
    }

    override fun updateLockScreen(
        metadata: LockScreenMetadata,
        capabilities: RemoteCapabilities,
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {
        forwardingPlayer.updateLockScreen(
            metadata = metadata,
            newCapabilities = capabilities,
            channel = channel,
            newAdhkarTrackControls = adhkarTrackControls,
            newCarMode = carMode,
        )
    }

    override fun updateLockScreenContext(
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {
        forwardingPlayer.updateLockScreenContext(
            channel = channel,
            newAdhkarTrackControls = adhkarTrackControls,
            newCarMode = carMode,
        )
    }

    override fun clearLockScreen() {
        forwardingPlayer.clearLockScreen()
    }
}
