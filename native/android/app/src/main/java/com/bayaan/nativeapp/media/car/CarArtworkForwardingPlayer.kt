package com.bayaan.nativeapp.media.car

import android.net.Uri
import androidx.media3.common.FlagSet
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.nativeapp.media.DelegatingPlayerListener
import java.util.concurrent.ConcurrentHashMap

/**
 * Thin Media3 [ForwardingPlayer] decorator used by [com.bayaan.nativeapp.media.BayaanMediaService]
 * to rewrite Now Playing [MediaMetadata.artworkUri] through [CarArtworkProvider] (`content://`)
 * whenever an Android Auto / AAOS head unit is connected (`carMode == true`).
 *
 * Guarantees that even when playback originates from the phone UI (Home, Surahs, Reciters,
 * Mushaf, Adhkar, Collection) with a raw `https://` artwork URL or `null`, Android Auto always
 * receives an allowlisted `content://<package>.bayaancar.artwork/...` URI instead of an
 * `http(s)://` URL that Android Auto rejects (`R1-MAJOR-1`).
 */
@androidx.annotation.OptIn(UnstableApi::class)
class CarArtworkForwardingPlayer(
    player: Player,
    private val isCarModeActive: () -> Boolean,
    private val nowPlayingArtworkProvider: () -> FfiCarArtwork?,
    private val isLightArtworkProvider: () -> Boolean = { false },
    private val carArtworkUriResolver: (FfiCarArtwork, Boolean) -> Uri? = { art, light ->
        CarArtworkProvider.uriFor(art, isLight = light)
    },
) : ForwardingPlayer(player) {

    private val listenerWrappers = ConcurrentHashMap<Player.Listener, CarMetadataAwareListener>()

    override fun getMediaMetadata(): MediaMetadata =
        resolveMetadata(super.getMediaMetadata())

    override fun addListener(listener: Player.Listener) {
        val wrapper = CarMetadataAwareListener(listener)
        val existing = listenerWrappers.put(listener, wrapper)
        if (existing != null) {
            super.removeListener(existing)
        }
        super.addListener(wrapper)
    }

    override fun removeListener(listener: Player.Listener) {
        val existing = listenerWrappers.remove(listener)
        if (existing != null) {
            super.removeListener(existing)
        } else {
            super.removeListener(listener)
        }
    }

    /**
     * Emits an immediate [Player.Listener.onMediaMetadataChanged] notification so Android Auto
     * refreshes Now Playing artwork immediately when connecting/disconnecting or when the active
     * track's [FfiCarArtwork] changes.
     */
    fun notifyCarMetadataChanged() {
        val resolved = mediaMetadata
        val events = Player.Events(
            FlagSet.Builder()
                .add(Player.EVENT_MEDIA_METADATA_CHANGED)
                .build(),
        )
        listenerWrappers.keys.forEach { listener ->
            listener.onMediaMetadataChanged(resolved)
            listener.onEvents(this, events)
        }
    }

    internal fun resolveMetadata(delegateMetadata: MediaMetadata): MediaMetadata {
        if (!isCarModeActive()) return delegateMetadata
        val existingUri = delegateMetadata.artworkUri
        if (existingUri != null && existingUri.scheme.equals("content", ignoreCase = true) &&
            // The phone's picture: a car has its own.
            !CarArtworkProvider.isSharedFileUri(existingUri)
        ) {
            return delegateMetadata
        }
        val artwork = nowPlayingArtworkProvider() ?: return delegateMetadata
        val carUri = carArtworkUriResolver(artwork, isLightArtworkProvider()) ?: return delegateMetadata
        return delegateMetadata.buildUpon()
            .setArtworkUri(carUri)
            .build()
    }

    private inner class CarMetadataAwareListener(
        delegate: Player.Listener,
    ) : DelegatingPlayerListener(delegate) {

        override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
            delegate.onMediaMetadataChanged(resolveMetadata(mediaMetadata))
        }

        override fun onEvents(player: Player, events: Player.Events) {
            delegate.onEvents(this@CarArtworkForwardingPlayer, events)
        }
    }
}
