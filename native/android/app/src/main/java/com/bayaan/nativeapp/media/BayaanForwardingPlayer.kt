package com.bayaan.nativeapp.media

import android.net.Uri
import androidx.media3.common.FlagSet
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import java.util.concurrent.ConcurrentHashMap

/**
 * Pure stateless mapper translating Rust [RemoteCapabilities], [FfiAudioChannel],
 * [AdhkarTrackControls], `carMode`, and [LockScreenMetadata] into Media3 [Player.Commands]
 * and [MediaMetadata].
 *
 * Kept pure so JVM unit tests and Robolectric tests verify dynamic Main / Mushaf / Adhkar
 * (Play-All vs single-dhikr) transport exposure and artwork URI sanitization directly.
 */
object RemoteCapabilitiesMapper {

    /** Matches `audio_contract_reference.json:644`: lock-screen ±10s skip increment. */
    const val LOCK_SCREEN_SEEK_INCREMENT_MS: Long = 10_000L

    /**
     * Authoritative lock-screen artwork URI allowlist (`ANDROID_SPEC.md` §4.3 / `audio_contract_reference.json:631`).
     * Bare drawable names, `data:` URLs, and blank strings are omitted gracefully.
     */
    private val LOADABLE_ARTWORK_URI_REGEX: Regex =
        Regex("^(https?|file|content)://.+", RegexOption.IGNORE_CASE)

    /** Transport command IDs exclusively governed by Rust [RemoteCapabilities] & channel rules. */
    val MANAGED_TRANSPORT_COMMANDS: Set<Int> = setOf(
        Player.COMMAND_PLAY_PAUSE,
        Player.COMMAND_STOP,
        Player.COMMAND_SEEK_TO_NEXT,
        Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
        Player.COMMAND_SEEK_TO_PREVIOUS,
        Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
        Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM,
        Player.COMMAND_SEEK_BACK,
        Player.COMMAND_SEEK_FORWARD,
    )

    /** Returns a sanitized loadable artwork URI string (`https://`, `http://`, `file://`, `content://`) or `null`. */
    fun sanitizeArtworkUriString(raw: String?): String? {
        val trimmed = raw?.trim() ?: return null
        return trimmed.takeIf { LOADABLE_ARTWORK_URI_REGEX.matches(it) }
    }

    /** Parses a validated artwork [Uri], returning `null` for non-loadable strings. */
    fun sanitizeArtworkUri(raw: String?): Uri? =
        sanitizeArtworkUriString(raw)?.let { runCatching { Uri.parse(it) }.getOrNull() }

    /** Resolves whether Next transport is enabled for the active channel & Adhkar mode. */
    fun canSkipNext(
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
    ): Boolean = when (activeChannel) {
        FfiAudioChannel.ADHKAR -> adhkarTrackControls?.next == true
        FfiAudioChannel.IDLE, FfiAudioChannel.WORD, FfiAudioChannel.MIC_ACTIVE -> false
        FfiAudioChannel.MAIN, FfiAudioChannel.MUSHAF -> capabilities.canSkipNext
    }

    /** Resolves whether Previous transport is enabled for the active channel & Adhkar mode. */
    fun canSkipPrevious(
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
    ): Boolean = when (activeChannel) {
        FfiAudioChannel.ADHKAR -> adhkarTrackControls?.previous == true
        FfiAudioChannel.IDLE, FfiAudioChannel.WORD, FfiAudioChannel.MIC_ACTIVE -> false
        FfiAudioChannel.MAIN, FfiAudioChannel.MUSHAF -> capabilities.canSkipPrevious
    }

    /**
     * Pure JVM-safe mapping from Rust [RemoteCapabilities] + channel context to the exact set
     * of Media3 [Player.Command] constants advertised on Android lock screen / SystemUI / BT / Auto:
     * - **Main:** Play/Pause/Stop, Next/Prev, Scrub, ±10s Seek Back/Forward (suppressed in `carMode`).
     * - **Mushaf:** Play/Pause/Stop, Next/Prev (verse stepping when tracking enabled), NO ±10s seek.
     * - **Adhkar Play-All (`adhkarTrackControls != null`):** Play/Pause/Stop, explicit
     *   `COMMAND_SEEK_TO_NEXT[_MEDIA_ITEM]` & `COMMAND_SEEK_TO_PREVIOUS[_MEDIA_ITEM]` per
     *   `adhkarTrackControls`, NO ±10s seek.
     * - **Adhkar Single-Dhikr (`adhkarTrackControls == null`):** Play/Pause/Stop ONLY —
     *   NO Next/Prev and NO ±10s seek!
     */
    fun resolveTransportCommandIds(
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
        carMode: Boolean = false,
    ): Set<Int> {
        if (activeChannel == FfiAudioChannel.IDLE ||
            activeChannel == FfiAudioChannel.WORD ||
            activeChannel == FfiAudioChannel.MIC_ACTIVE
        ) {
            return emptySet()
        }
        return buildSet {
            if (capabilities.canPlay || capabilities.canPause) {
                add(Player.COMMAND_PLAY_PAUSE)
                add(Player.COMMAND_STOP)
            } else if (capabilities.canStop) {
                add(Player.COMMAND_STOP)
            }
            if (canSkipNext(capabilities, activeChannel, adhkarTrackControls)) {
                add(Player.COMMAND_SEEK_TO_NEXT)
                add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
            }
            if (canSkipPrevious(capabilities, activeChannel, adhkarTrackControls)) {
                add(Player.COMMAND_SEEK_TO_PREVIOUS)
                add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
            }
            if (capabilities.canSeek) {
                add(Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)
                if (activeChannel == FfiAudioChannel.MAIN && !carMode) {
                    add(Player.COMMAND_SEEK_BACK)
                    add(Player.COMMAND_SEEK_FORWARD)
                }
            }
        }
    }

    /** Pure command-ID merge mirroring [mergeCommands] for JVM verification. */
    fun mergeCommandIds(
        baseCommandIds: Set<Int>,
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
        carMode: Boolean = false,
    ): Set<Int> = (baseCommandIds - MANAGED_TRANSPORT_COMMANDS) +
        resolveTransportCommandIds(capabilities, activeChannel, adhkarTrackControls, carMode)

    /**
     * Merges Rust [capabilities] & channel context onto [baseCommands], explicitly controlling
     * transport commands so Android SystemUI, lock screen, Bluetooth AVRCP, Wear OS, and
     * Android Auto advertise Next/Previous even when ExoPlayer holds a single media item
     * (Adhkar Play-All or verse-synced Mushaf surah) and hide Next/Previous on single-dhikr playback.
     */
    @androidx.annotation.OptIn(UnstableApi::class)
    fun mergeCommands(
        baseCommands: Player.Commands,
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
        carMode: Boolean = false,
    ): Player.Commands {
        val builder = baseCommands.buildUpon()
        MANAGED_TRANSPORT_COMMANDS.forEach(builder::remove)
        resolveTransportCommandIds(capabilities, activeChannel, adhkarTrackControls, carMode)
            .forEach(builder::add)
        return builder.build()
    }

    /** Builds a complete [Player.Commands] instance directly from [capabilities] & channel context. */
    @androidx.annotation.OptIn(UnstableApi::class)
    fun toCommands(
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
        carMode: Boolean = false,
    ): Player.Commands = mergeCommands(
        baseCommands = Player.Commands.Builder()
            .add(Player.COMMAND_GET_CURRENT_MEDIA_ITEM)
            .add(Player.COMMAND_GET_METADATA)
            .add(Player.COMMAND_SET_SPEED_AND_PITCH)
            .build(),
        capabilities = capabilities,
        activeChannel = activeChannel,
        adhkarTrackControls = adhkarTrackControls,
        carMode = carMode,
    )

    /** Converts Rust's single authoritative [LockScreenMetadata] to Media3 [MediaMetadata]. */
    fun toMediaMetadata(metadata: LockScreenMetadata): MediaMetadata = MediaMetadata.Builder()
        .setTitle(metadata.title)
        .setDisplayTitle(metadata.title)
        .setArtist(metadata.artist)
        .setAlbumTitle(metadata.album)
        .setSubtitle(metadata.album)
        .setArtworkUri(sanitizeArtworkUri(metadata.artworkUrl))
        .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
        .setIsPlayable(true)
        .setIsBrowsable(false)
        .build()

    internal fun sourceToChannel(source: AudioSourceKind): FfiAudioChannel = when (source) {
        AudioSourceKind.MAIN -> FfiAudioChannel.MAIN
        AudioSourceKind.MUSHAF -> FfiAudioChannel.MUSHAF
        AudioSourceKind.ADHKAR -> FfiAudioChannel.ADHKAR
        AudioSourceKind.AMBIENT -> FfiAudioChannel.IDLE
    }
}

/**
 * Media3 [ForwardingPlayer] wrapping the single primary [androidx.media3.exoplayer.ExoPlayer]
 * inside [BayaanMediaService].
 *
 * Structurally eliminates RN #468 (broken Adhkar Next/Previous & missing Android
 * notification) and #503 (Mushaf / Main / Adhkar lock-screen ownership races):
 * - Advertises `COMMAND_SEEK_TO_NEXT[_MEDIA_ITEM]`, `COMMAND_SEEK_TO_PREVIOUS[_MEDIA_ITEM]`,
 *   and `COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM` dynamically from Rust [RemoteCapabilities],
 *   `activeChannel`, `adhkarTrackControls`, and `carMode`.
 * - Enforces Adhkar Play-All vs single-dhikr transport rules without touching ExoPlayer's
 *   internal single-item timeline.
 * - Routes every remote transport action (SystemUI, lock screen, Bluetooth, Wear OS,
 *   Android Auto) directly into Rust's `UnifiedAudioState` via [onRemoteCommand].
 * - Validates lock-screen artwork URIs (`^(https?|file|content)://`) with graceful null fallback.
 */
@androidx.annotation.OptIn(UnstableApi::class)
class BayaanForwardingPlayer(
    player: Player,
    private val onRemoteCommand: (AudioCommand) -> Unit,
) : ForwardingPlayer(player) {

    @Volatile
    private var capabilities: RemoteCapabilities = RemoteCapabilities()

    @Volatile
    private var activeChannel: FfiAudioChannel = FfiAudioChannel.IDLE

    @Volatile
    private var adhkarTrackControls: AdhkarTrackControls? = null

    @Volatile
    private var carMode: Boolean = false

    @Volatile
    private var authoritativeMetadata: MediaMetadata? = null

    private val listenerWrappers = ConcurrentHashMap<Player.Listener, CapabilityAwareListener>()

    /**
     * Pushes a fresh authoritative [LockScreenMetadata], [RemoteCapabilities], and channel
     * context from Rust `UnifiedAudioState`, immediately notifying attached Media3 session listeners.
     */
    fun updateLockScreen(
        metadata: LockScreenMetadata,
        newCapabilities: RemoteCapabilities,
        channel: FfiAudioChannel = RemoteCapabilitiesMapper.sourceToChannel(metadata.source),
        newAdhkarTrackControls: AdhkarTrackControls? = adhkarTrackControls,
        newCarMode: Boolean = carMode,
    ) {
        capabilities = newCapabilities
        activeChannel = channel
        adhkarTrackControls = if (channel == FfiAudioChannel.ADHKAR) newAdhkarTrackControls else null
        carMode = newCarMode
        authoritativeMetadata = RemoteCapabilitiesMapper.toMediaMetadata(metadata)
        notifyListeners(metadataChanged = true)
    }

    /**
     * Updates channel/Adhkar/Car transport context in place WITHOUT clearing Now Playing metadata
     * (`audio_contract_reference.json:674` — e.g. Adhkar advancing from item 0 to item 1).
     */
    fun updateLockScreenContext(
        channel: FfiAudioChannel,
        newAdhkarTrackControls: AdhkarTrackControls?,
        newCarMode: Boolean,
    ) {
        val effectiveAdhkar = if (channel == FfiAudioChannel.ADHKAR) newAdhkarTrackControls else null
        val changed = activeChannel != channel ||
            adhkarTrackControls != effectiveAdhkar ||
            carMode != newCarMode
        activeChannel = channel
        adhkarTrackControls = effectiveAdhkar
        carMode = newCarMode
        if (changed) {
            notifyListeners(metadataChanged = false)
        }
    }

    /** Clears authoritative lock-screen metadata and disables transport commands cleanly. */
    fun clearLockScreen() {
        capabilities = RemoteCapabilities()
        activeChannel = FfiAudioChannel.IDLE
        adhkarTrackControls = null
        authoritativeMetadata = MediaMetadata.EMPTY
        notifyListeners(metadataChanged = true)
    }

    override fun getAvailableCommands(): Player.Commands =
        RemoteCapabilitiesMapper.mergeCommands(
            baseCommands = super.getAvailableCommands(),
            capabilities = capabilities,
            activeChannel = activeChannel,
            adhkarTrackControls = adhkarTrackControls,
            carMode = carMode,
        )

    override fun isCommandAvailable(command: Int): Boolean =
        availableCommands.contains(command)

    override fun hasNextMediaItem(): Boolean =
        RemoteCapabilitiesMapper.canSkipNext(capabilities, activeChannel, adhkarTrackControls)

    override fun hasPreviousMediaItem(): Boolean =
        RemoteCapabilitiesMapper.canSkipPrevious(capabilities, activeChannel, adhkarTrackControls)

    override fun isCurrentMediaItemSeekable(): Boolean =
        capabilities.canSeek && super.isCurrentMediaItemSeekable()

    override fun getSeekBackIncrement(): Long = RemoteCapabilitiesMapper.LOCK_SCREEN_SEEK_INCREMENT_MS

    override fun getSeekForwardIncrement(): Long = RemoteCapabilitiesMapper.LOCK_SCREEN_SEEK_INCREMENT_MS

    override fun getMediaMetadata(): MediaMetadata =
        authoritativeMetadata ?: super.getMediaMetadata()

    override fun addListener(listener: Player.Listener) {
        val wrapper = CapabilityAwareListener(listener)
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

    // ── Remote transport routing -> Rust UnifiedAudioState ───────────────────

    override fun play() {
        onRemoteCommand(AudioCommand.Play)
    }

    override fun pause() {
        onRemoteCommand(AudioCommand.Pause)
    }

    override fun setPlayWhenReady(playWhenReady: Boolean) {
        onRemoteCommand(if (playWhenReady) AudioCommand.Play else AudioCommand.Pause)
    }

    override fun stop() {
        onRemoteCommand(AudioCommand.Stop)
    }

    override fun seekToNext() {
        if (!hasNextMediaItem()) return
        onRemoteCommand(AudioCommand.SkipNext)
    }

    override fun seekToNextMediaItem() {
        if (!hasNextMediaItem()) return
        onRemoteCommand(AudioCommand.SkipNext)
    }

    override fun seekToPrevious() {
        if (!hasPreviousMediaItem()) return
        onRemoteCommand(AudioCommand.SkipPrevious)
    }

    override fun seekToPreviousMediaItem() {
        if (!hasPreviousMediaItem()) return
        onRemoteCommand(AudioCommand.SkipPrevious)
    }

    override fun seekTo(positionMs: Long) {
        if (!capabilities.canSeek) return
        onRemoteCommand(AudioCommand.SeekTo(positionMs.coerceAtLeast(0L)))
    }

    override fun seekTo(mediaItemIndex: Int, positionMs: Long) {
        if (!capabilities.canSeek) return
        onRemoteCommand(AudioCommand.SeekTo(positionMs.coerceAtLeast(0L)))
    }

    override fun seekBack() {
        if (!capabilities.canSeek || activeChannel != FfiAudioChannel.MAIN || carMode) return
        val target = (currentPosition - seekBackIncrement).coerceAtLeast(0L)
        onRemoteCommand(AudioCommand.SeekTo(target))
    }

    override fun seekForward() {
        if (!capabilities.canSeek || activeChannel != FfiAudioChannel.MAIN || carMode) return
        val maxPosition = duration.takeIf { it > 0L } ?: Long.MAX_VALUE
        val target = (currentPosition + seekForwardIncrement).coerceAtMost(maxPosition)
        onRemoteCommand(AudioCommand.SeekTo(target))
    }

    override fun setPlaybackSpeed(speed: Float) {
        onRemoteCommand(AudioCommand.SetRate(speed.coerceIn(0.5f, 2.0f)))
    }

    override fun setPlaybackParameters(playbackParameters: PlaybackParameters) {
        onRemoteCommand(AudioCommand.SetRate(playbackParameters.speed.coerceIn(0.5f, 2.0f)))
    }

    // ── Prevent MediaSessionImpl from bypassing Rust UnifiedAudioState ───────

    override fun setMediaItem(mediaItem: MediaItem) = Unit

    override fun setMediaItem(mediaItem: MediaItem, startPositionMs: Long) = Unit

    override fun setMediaItem(mediaItem: MediaItem, resetPosition: Boolean) = Unit

    override fun setMediaItems(mediaItems: List<MediaItem>) = Unit

    override fun setMediaItems(mediaItems: List<MediaItem>, resetPosition: Boolean) = Unit

    override fun setMediaItems(
        mediaItems: List<MediaItem>,
        startIndex: Int,
        startPositionMs: Long,
    ) = Unit

    override fun addMediaItem(mediaItem: MediaItem) = Unit

    override fun addMediaItem(index: Int, mediaItem: MediaItem) = Unit

    override fun addMediaItems(mediaItems: List<MediaItem>) = Unit

    override fun addMediaItems(index: Int, mediaItems: List<MediaItem>) = Unit

    override fun prepare() = Unit

    private fun notifyListeners(metadataChanged: Boolean) {
        val mergedCommands = availableCommands
        val currentMetadata = mediaMetadata
        val eventsBuilder = FlagSet.Builder()
            .add(Player.EVENT_AVAILABLE_COMMANDS_CHANGED)
        if (metadataChanged) {
            eventsBuilder.add(Player.EVENT_MEDIA_METADATA_CHANGED)
        }
        val events = Player.Events(eventsBuilder.build())
        listenerWrappers.keys.forEach { listener ->
            listener.onAvailableCommandsChanged(mergedCommands)
            if (metadataChanged) {
                listener.onMediaMetadataChanged(currentMetadata)
            }
            listener.onEvents(this, events)
        }
    }

    /**
     * Ensures raw ExoPlayer command and metadata events never overwrite Rust's
     * authoritative [RemoteCapabilities], channel rules, or [LockScreenMetadata].
     */
    private inner class CapabilityAwareListener(
        private val delegate: Player.Listener,
    ) : Player.Listener by delegate {

        override fun onAvailableCommandsChanged(availableCommands: Player.Commands) {
            delegate.onAvailableCommandsChanged(this@BayaanForwardingPlayer.availableCommands)
        }

        override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
            delegate.onMediaMetadataChanged(this@BayaanForwardingPlayer.mediaMetadata)
        }

        override fun onEvents(player: Player, events: Player.Events) {
            delegate.onEvents(this@BayaanForwardingPlayer, events)
        }
    }
}
