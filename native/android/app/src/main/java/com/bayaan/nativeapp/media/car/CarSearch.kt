package com.bayaan.nativeapp.media.car

import android.os.Bundle
import android.provider.MediaStore
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.util.UnstableApi
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarVoiceMatch
import com.bayaan.core.ffi.FfiCarVoiceMatchKind
import com.bayaan.core.ffi.FfiLocalTimeContext

/**
 * Structured hints extracted from Android Auto / Google Assistant `requestMetadata.extras`
 * or `LibraryParams.extras`.
 */
data class CarSearchHints(
    val artistHint: String? = null,
    val wantsPlaylist: Boolean = false,
    val shuffle: Boolean = false,
)

/**
 * Android Auto voice and text search handler (`onSearch`, `onGetSearchResult`, and voice
 * `onSetMediaItems` resolution) powered 100% by Rust `BayaanEngine.carVoiceSearch(...)`.
 *
 * Zero fuzzy-matching, Levenshtein, phonetic folding, honorific stripping, or alias tables
 * are duplicated in Kotlin — Rust owns the single cross-platform voice search engine shared
 * with iOS SiriKit (`crates/bayaan-content/src/widget_car_planner.rs::car_voice_search`).
 */
@androidx.annotation.OptIn(UnstableApi::class)
class CarSearch(
    private val engine: CarEnginePort,
    private val timeProvider: () -> FfiLocalTimeContext = { CarLocalTimeContextFactory.now() },
) {
    /**
     * Executes Rust voice search against the live snapshot and returns at most [MAX_RESULTS] (10)
     * ranked [FfiCarVoiceMatch] results.
     */
    fun searchMatches(
        query: String?,
        artistHint: String? = null,
        wantsPlaylist: Boolean = false,
        shuffle: Boolean = false,
        maxResults: Int = MAX_RESULTS,
        time: FfiLocalTimeContext = timeProvider(),
    ): List<FfiCarVoiceMatch> {
        val limit = maxResults.coerceIn(1, MAX_RESULTS).toUInt()
        return runCatching {
            engine.carVoiceSearch(
                query = query,
                artistHint = artistHint,
                wantsPlaylist = wantsPlaylist,
                shuffle = shuffle,
                maxResults = limit,
                time = time,
            )
        }.getOrDefault(emptyList())
    }

    /** Executes Rust voice search and maps every hit into a playable Android Auto [MediaItem]. */
    fun searchMediaItems(
        query: String?,
        extras: Bundle? = null,
        maxResults: Int = MAX_RESULTS,
        isLightArtwork: Boolean = false,
        time: FfiLocalTimeContext = timeProvider(),
    ): List<MediaItem> {
        val hints = extractSearchHints(extras)
        val matches = matchesWithHints(query, hints, maxResults, time)
        return matches.map { match -> toMediaItem(match, isLightArtwork = isLightArtwork) }
    }

    /**
     * Resolves a tapped browse item OR a direct voice-command `MediaItem` (`MEDIA_PLAY_FROM_SEARCH`)
     * into a typed [FfiCarPlayRequest]:
     * - Encoded `play:...` media ID -> decoded directly.
     * - Blank voice query (`"play something"`) -> [FfiCarPlayRequest.Resume].
     * - Non-blank voice query -> best match from Rust `carVoiceSearch`.
     */
    fun resolvePlayRequest(
        item: MediaItem,
        time: FfiLocalTimeContext = timeProvider(),
    ): FfiCarPlayRequest? {
        CarBrowseTree.playRequestFromPlayId(item.mediaId)?.let { return it }
        val query = item.requestMetadata.searchQuery ?: return null
        val hints = extractSearchHints(item.requestMetadata.extras)
        if (query.isBlank() && hints.artistHint.isNullOrBlank()) {
            return FfiCarPlayRequest.Resume(recitationId = null)
        }
        return matchesWithHints(query, hints, maxResults = 1, time = time).firstOrNull()?.request
    }

    /**
     * Assistant sends the artist extra beside the full spoken text, and Rust only splits
     * "Al-Kahf by Mishary" (or reads "Sudais" as a reciter) when it gets no artist. So when the
     * hinted search finds nothing, the spoken text is searched on its own.
     */
    private fun matchesWithHints(
        query: String?,
        hints: CarSearchHints,
        maxResults: Int,
        time: FfiLocalTimeContext,
    ): List<FfiCarVoiceMatch> {
        fun search(artistHint: String?) = searchMatches(
            query = query,
            artistHint = artistHint,
            wantsPlaylist = hints.wantsPlaylist,
            shuffle = hints.shuffle,
            maxResults = maxResults,
            time = time,
        )
        val hinted = search(hints.artistHint)
        return if (hinted.isEmpty() && hints.artistHint != null && !query.isNullOrBlank()) {
            search(artistHint = null)
        } else {
            hinted
        }
    }

    companion object {
        const val MAX_RESULTS: Int = 10
        const val EXTRA_SHUFFLE: String = "android.media.extra.SHUFFLE"
        private const val PLAYLIST_FOCUS_MIME: String = "vnd.android.cursor.item/playlist"

        /** Extracts Android Auto / Assistant search extras into typed [CarSearchHints]. */
        fun extractSearchHints(extras: Bundle?): CarSearchHints {
            if (extras == null) return CarSearchHints()
            val artist = extras.getString(MediaStore.EXTRA_MEDIA_ARTIST)
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
            val focus = extras.getString(MediaStore.EXTRA_MEDIA_FOCUS)
            val wantsPlaylist = focus.equals(PLAYLIST_FOCUS_MIME, ignoreCase = true)
            val shuffle = extras.getBoolean(EXTRA_SHUFFLE, false)
            return CarSearchHints(
                artistHint = artist,
                wantsPlaylist = wantsPlaylist,
                shuffle = shuffle,
            )
        }

        /** Converts a Rust [FfiCarVoiceMatch] into a playable Android Auto [MediaItem]. */
        fun toMediaItem(
            match: FfiCarVoiceMatch,
            isLightArtwork: Boolean = false,
        ): MediaItem {
            val mediaType = when (match.kind) {
                FfiCarVoiceMatchKind.PLAYLIST -> MediaMetadata.MEDIA_TYPE_PLAYLIST
                FfiCarVoiceMatchKind.ITEM -> MediaMetadata.MEDIA_TYPE_MUSIC
            }
            val metadata = MediaMetadata.Builder()
                .setTitle(match.title)
                .setDisplayTitle(match.title)
                .setSubtitle(match.artist)
                .setArtist(match.artist)
                .setIsBrowsable(false)
                .setIsPlayable(true)
                .setMediaType(mediaType)
                .setArtworkUri(CarArtworkProvider.uriFor(match.artwork, isLight = isLightArtwork))
                .build()
            return MediaItem.Builder()
                .setMediaId(CarBrowseTree.playId(match.request, key = match.identifier))
                .setMediaMetadata(metadata)
                .build()
        }
    }
}
