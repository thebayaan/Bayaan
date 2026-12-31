package com.bayaan.nativeapp.media

import android.net.Uri
import androidx.media3.common.FlagSet
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.media.car.CarArtworkProvider
import java.io.File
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

    /**
     * Parses a validated artwork [Uri], returning `null` for non-loadable strings. The session is read by
     * other processes (system UI, watches, Bluetooth), which cannot open the app's own files, so a
     * picture shipped with the app gets the address [CarArtworkProvider] serves it under.
     */
    fun sanitizeArtworkUri(raw: String?): Uri? {
        val uri = sanitizeArtworkUriString(raw)?.let { runCatching { Uri.parse(it) }.getOrNull() } ?: return null
        val file = uri.path?.takeIf { uri.scheme.equals("file", ignoreCase = true) }?.let(::File) ?: return uri
        return CarArtworkProvider.sharedUriFor(file) ?: uri
    }

    /**
     * Resolves whether Next transport is enabled for the active channel & Adhkar mode.
     *
     * In [carMode] Rust withholds [adhkarTrackControls] because CarPlay registers its own Next and
     * Previous. Android has no such second registration, so the session keeps them, bounded by
     * [capabilities] (which are off for a single dhikr and at the ends of the list).
     */
    fun canSkipNext(
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
        carMode: Boolean = false,
    ): Boolean = when (activeChannel) {
        FfiAudioChannel.ADHKAR ->
            adhkarTrackControls?.next ?: (carMode && capabilities.canSkipNext)
        FfiAudioChannel.IDLE, FfiAudioChannel.WORD, FfiAudioChannel.MIC_ACTIVE -> false
        FfiAudioChannel.MAIN, FfiAudioChannel.MUSHAF -> capabilities.canSkipNext
    }

    /** Resolves whether Previous transport is enabled, by the same rules as [canSkipNext]. */
    fun canSkipPrevious(
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
        carMode: Boolean = false,
    ): Boolean = when (activeChannel) {
        FfiAudioChannel.ADHKAR ->
            adhkarTrackControls?.previous ?: (carMode && capabilities.canSkipPrevious)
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
     * - **Idle:** Play ONLY. Media3 drops a Play press whose command is not advertised, and with
     *   nothing loaded that press is what starts playback resumption (car, headset).
     */
    fun resolveTransportCommandIds(
        capabilities: RemoteCapabilities,
        activeChannel: FfiAudioChannel = FfiAudioChannel.MAIN,
        adhkarTrackControls: AdhkarTrackControls? = null,
        carMode: Boolean = false,
    ): Set<Int> {
        if (activeChannel == FfiAudioChannel.IDLE) return setOf(Player.COMMAND_PLAY_PAUSE)
        if (activeChannel == FfiAudioChannel.WORD ||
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
            if (canSkipNext(capabilities, activeChannel, adhkarTrackControls, carMode)) {
                add(Player.COMMAND_SEEK_TO_NEXT)
                add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
            }
            if (canSkipPrevious(capabilities, activeChannel, adhkarTrackControls, carMode)) {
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

    /**
     * Converts Rust's single authoritative [LockScreenMetadata] to Media3 [MediaMetadata]. Verse
     * audio has no album: the value Rust carries there is an internal recitation id.
     */
    fun toMediaMetadata(metadata: LockScreenMetadata): MediaMetadata {
        val album = metadata.album.takeIf { it.isNotBlank() && metadata.source != AudioSourceKind.MUSHAF }
        return MediaMetadata.Builder()
            .setTitle(metadata.title)
            .setDisplayTitle(metadata.title)
            .setArtist(metadata.artist)
            .setAlbumTitle(album)
            .setSubtitle(album)
            .setArtworkUri(sanitizeArtworkUri(metadata.artworkUrl))
            .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
            .setIsPlayable(true)
            .setIsBrowsable(false)
            .build()
    }

    /** Maps the app's repeat mode to Media3's; a repeated verse range has no Media3 counterpart. */
    internal fun toPlayerRepeatMode(mode: RepeatMode): Int = when (mode) {
        RepeatMode.ONE -> Player.REPEAT_MODE_ONE
        RepeatMode.ALL -> Player.REPEAT_MODE_ALL
        RepeatMode.OFF, RepeatMode.AYAH_RANGE -> Player.REPEAT_MODE_OFF
    }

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
 * - Presents the recitation queue from [updateQueue] as the session's timeline, so Android Auto can
 *   list it and jump in it, although the wrapped player holds one item at a time.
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

    private var queueItems: List<MediaItem> = emptyList()
    private var queueIndex: Int = 0
    private var cachedQueue: SessionQueueTimeline? = null
    private var cachedQueueSource: Timeline? = null

    /** The queue that listeners were last told about; `null` while the wrapped timeline shows. */
    private var announcedQueue: SessionQueueTimeline? = null

    @Volatile
    private var sessionRepeatMode: Int = Player.REPEAT_MODE_OFF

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
        notifyQueueIfChanged()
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
            notifyQueueIfChanged()
        }
    }

    /**
     * Sets the recitation queue shown to media controllers. The items' media ids are the track ids.
     * It is presented only while the Main channel plays one of its items.
     */
    fun updateQueue(items: List<MediaItem>, index: Int) {
        queueItems = items
        queueIndex = index
        notifyQueueIfChanged()
    }

    /** Reports the app's repeat mode to media controllers. */
    fun updateRepeatMode(mode: RepeatMode) {
        val next = RemoteCapabilitiesMapper.toPlayerRepeatMode(mode)
        if (next == sessionRepeatMode) return
        sessionRepeatMode = next
        val events = Player.Events(FlagSet.Builder().add(Player.EVENT_REPEAT_MODE_CHANGED).build())
        listenerWrappers.keys.forEach { listener ->
            listener.onRepeatModeChanged(next)
            listener.onEvents(this, events)
        }
    }

    /** Clears authoritative lock-screen metadata and every transport command except Play. */
    fun clearLockScreen() {
        capabilities = RemoteCapabilities()
        activeChannel = FfiAudioChannel.IDLE
        adhkarTrackControls = null
        authoritativeMetadata = MediaMetadata.EMPTY
        // A track that failed is still in the player for the lock screen; without it nothing is left to show.
        if (playbackState == Player.STATE_IDLE) super.clearMediaItems()
        notifyListeners(metadataChanged = true)
        notifyQueueIfChanged()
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
        RemoteCapabilitiesMapper.canSkipNext(capabilities, activeChannel, adhkarTrackControls, carMode)

    override fun hasPreviousMediaItem(): Boolean =
        RemoteCapabilitiesMapper.canSkipPrevious(capabilities, activeChannel, adhkarTrackControls, carMode)

    override fun isCurrentMediaItemSeekable(): Boolean =
        capabilities.canSeek && super.isCurrentMediaItemSeekable()

    override fun getSeekBackIncrement(): Long = RemoteCapabilitiesMapper.LOCK_SCREEN_SEEK_INCREMENT_MS

    override fun getSeekForwardIncrement(): Long = RemoteCapabilitiesMapper.LOCK_SCREEN_SEEK_INCREMENT_MS

    override fun getMediaMetadata(): MediaMetadata =
        authoritativeMetadata ?: super.getMediaMetadata()

    // ── Recitation queue presented as the session timeline ───────────────────

    override fun getCurrentTimeline(): Timeline = presentedQueue() ?: super.getCurrentTimeline()

    override fun getMediaItemCount(): Int = presentedQueue()?.items?.size ?: super.getMediaItemCount()

    override fun getMediaItemAt(index: Int): MediaItem =
        presentedQueue()?.items?.get(index) ?: super.getMediaItemAt(index)

    override fun getCurrentMediaItem(): MediaItem? =
        presentedQueue()?.let { it.items[it.currentIndex] } ?: super.getCurrentMediaItem()

    override fun getCurrentMediaItemIndex(): Int =
        presentedQueue()?.currentIndex ?: super.getCurrentMediaItemIndex()

    override fun getCurrentPeriodIndex(): Int =
        presentedQueue()?.currentIndex ?: super.getCurrentPeriodIndex()

    override fun getNextMediaItemIndex(): Int =
        presentedQueue()?.let { it.getNextWindowIndex(it.currentIndex, Player.REPEAT_MODE_OFF, false) }
            ?: super.getNextMediaItemIndex()

    override fun getPreviousMediaItemIndex(): Int =
        presentedQueue()?.let { it.getPreviousWindowIndex(it.currentIndex, Player.REPEAT_MODE_OFF, false) }
            ?: super.getPreviousMediaItemIndex()

    override fun getRepeatMode(): Int = sessionRepeatMode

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
        val queue = presentedQueue()
        if (queue != null && mediaItemIndex != queue.currentIndex) {
            if (mediaItemIndex in queue.items.indices) {
                onRemoteCommand(AudioCommand.SelectQueueIndex(mediaItemIndex))
            }
            return
        }
        seekTo(positionMs)
    }

    override fun seekToDefaultPosition() {
        // Media3 rewinds an ended track before every Play from outside the app. After the "End of surah"
        // timer verse audio goes on with what follows instead.
        if (activeChannel == FfiAudioChannel.MUSHAF && playbackState == Player.STATE_ENDED) return
        seekTo(0L)
    }

    override fun seekToDefaultPosition(mediaItemIndex: Int) = seekTo(mediaItemIndex, 0L)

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
        onRemoteCommand(AudioCommand.SetRate(PlaybackRates.clamp(speed)))
    }

    override fun setPlaybackParameters(playbackParameters: PlaybackParameters) {
        onRemoteCommand(AudioCommand.SetRate(PlaybackRates.clamp(playbackParameters.speed)))
    }

    override fun setRepeatMode(repeatMode: Int) {
        val mode = when (repeatMode) {
            Player.REPEAT_MODE_ONE -> RepeatMode.ONE
            Player.REPEAT_MODE_ALL -> RepeatMode.ALL
            else -> RepeatMode.OFF
        }
        onRemoteCommand(AudioCommand.SetRepeatMode(mode))
    }

    override fun setShuffleModeEnabled(shuffleModeEnabled: Boolean) = Unit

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

    override fun removeMediaItem(index: Int) = Unit

    override fun removeMediaItems(fromIndex: Int, toIndex: Int) = Unit

    override fun moveMediaItem(currentIndex: Int, newIndex: Int) = Unit

    override fun moveMediaItems(fromIndex: Int, toIndex: Int, newIndex: Int) = Unit

    override fun replaceMediaItem(index: Int, mediaItem: MediaItem) = Unit

    override fun replaceMediaItems(fromIndex: Int, toIndex: Int, mediaItems: List<MediaItem>) = Unit

    override fun clearMediaItems() = Unit

    override fun prepare() = Unit

    /**
     * The queue to show for the item in the wrapped player, or `null` to show the wrapped timeline.
     * The index follows the loaded item, so it is right as soon as the next surah loads, before
     * [updateQueue] confirms it.
     */
    private fun presentedQueue(): SessionQueueTimeline? {
        val items = queueItems
        if (activeChannel != FfiAudioChannel.MAIN || items.size <= 1) return null
        val playingId = super.getCurrentMediaItem()?.mediaId ?: return null
        val index = indexInQueue(items, playingId, queueIndex) ?: return null
        val source = super.getCurrentTimeline()
        cachedQueue
            ?.takeIf { it.items === items && it.currentIndex == index && cachedQueueSource === source }
            ?.let { return it }
        return SessionQueueTimeline(items, index, source).also {
            cachedQueue = it
            cachedQueueSource = source
        }
    }

    /** Finds [mediaId] at [hint], then right after it, then anywhere: a surah can be queued twice. */
    private fun indexInQueue(items: List<MediaItem>, mediaId: String?, hint: Int): Int? =
        sequenceOf(hint, hint + 1).firstOrNull { items.getOrNull(it)?.mediaId == mediaId }
            ?: items.indexOfFirst { it.mediaId == mediaId }.takeIf { it >= 0 }

    private fun notifyQueueIfChanged() {
        val queue = presentedQueue()
        val announced = announcedQueue
        if (queue?.items === announced?.items && queue?.currentIndex == announced?.currentIndex) return
        announcedQueue = queue
        val timeline = currentTimeline
        val item = currentMediaItem
        val events = Player.Events(
            FlagSet.Builder()
                .add(Player.EVENT_TIMELINE_CHANGED)
                .add(Player.EVENT_MEDIA_ITEM_TRANSITION)
                .build(),
        )
        listenerWrappers.keys.forEach { listener ->
            listener.onTimelineChanged(timeline, Player.TIMELINE_CHANGE_REASON_PLAYLIST_CHANGED)
            listener.onMediaItemTransition(item, Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED)
            listener.onEvents(this, events)
        }
    }

    /** Moves a position in the wrapped player's single window to its place in the queue. */
    private fun placeInQueue(position: Player.PositionInfo): Player.PositionInfo {
        val queue = presentedQueue() ?: return position
        val index = indexInQueue(queue.items, position.mediaItem?.mediaId, queue.currentIndex)
            ?: queue.currentIndex
        val uid = queue.getUidOfPeriod(index)
        return Player.PositionInfo(
            uid,
            index,
            queue.items[index],
            uid,
            index,
            position.positionMs,
            position.contentPositionMs,
            position.adGroupIndex,
            position.adIndexInAdGroup,
        )
    }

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
     * Ensures raw ExoPlayer command, metadata, timeline and repeat events never overwrite Rust's
     * authoritative [RemoteCapabilities], channel rules, [LockScreenMetadata], queue or repeat mode.
     */
    private inner class CapabilityAwareListener(
        delegate: Player.Listener,
    ) : DelegatingPlayerListener(delegate) {

        override fun onAvailableCommandsChanged(availableCommands: Player.Commands) {
            delegate.onAvailableCommandsChanged(this@BayaanForwardingPlayer.availableCommands)
        }

        override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
            delegate.onMediaMetadataChanged(this@BayaanForwardingPlayer.mediaMetadata)
        }

        override fun onTimelineChanged(timeline: Timeline, reason: Int) {
            announcedQueue = presentedQueue()
            delegate.onTimelineChanged(announcedQueue ?: timeline, reason)
        }

        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
            delegate.onMediaItemTransition(this@BayaanForwardingPlayer.currentMediaItem, reason)
        }

        override fun onPositionDiscontinuity(
            oldPosition: Player.PositionInfo,
            newPosition: Player.PositionInfo,
            reason: Int,
        ) {
            delegate.onPositionDiscontinuity(
                placeInQueue(oldPosition),
                placeInQueue(newPosition),
                reason,
            )
        }

        override fun onRepeatModeChanged(repeatMode: Int) {
            delegate.onRepeatModeChanged(sessionRepeatMode)
        }

        override fun onEvents(player: Player, events: Player.Events) {
            delegate.onEvents(this@BayaanForwardingPlayer, events)
        }
    }
}
