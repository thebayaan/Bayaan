package com.bayaan.nativeapp.ui.collection

import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.listSaver

private const val TOKEN_PLAYLIST = "playlist"
private const val TOKEN_RECITER_DOWNLOADS = "reciter-downloads"

/** Stable token of a destination: its saved form and its key in the Collection saveable state holder. */
internal fun CollectionDestination.encode(): String = when (this) {
    CollectionDestination.Hub -> "hub"
    CollectionDestination.Playlists -> "playlists"
    is CollectionDestination.PlaylistDetail -> "$TOKEN_PLAYLIST:$playlistId"
    CollectionDestination.FavoriteReciters -> "favorite-reciters"
    CollectionDestination.Downloads -> "downloads"
    is CollectionDestination.ReciterDownloads -> "$TOKEN_RECITER_DOWNLOADS:$reciterId"
    CollectionDestination.Loved -> "loved"
    CollectionDestination.Bookmarks -> "bookmarks"
    CollectionDestination.Highlights -> "highlights"
    CollectionDestination.Notes -> "notes"
}

/** Reverse of [encode]. Only the first `:` separates, so ids may contain more of them. */
internal fun CollectionDestination.Companion.decode(token: String): CollectionDestination? {
    val id = token.substringAfter(':', missingDelimiterValue = "")
    return when (token.substringBefore(':')) {
        "hub" -> CollectionDestination.Hub
        "playlists" -> CollectionDestination.Playlists
        TOKEN_PLAYLIST -> id.takeIf { it.isNotEmpty() }?.let(CollectionDestination::PlaylistDetail)
        "favorite-reciters" -> CollectionDestination.FavoriteReciters
        "downloads" -> CollectionDestination.Downloads
        TOKEN_RECITER_DOWNLOADS -> id.takeIf { it.isNotEmpty() }?.let(CollectionDestination::ReciterDownloads)
        "loved" -> CollectionDestination.Loved
        "bookmarks" -> CollectionDestination.Bookmarks
        "highlights" -> CollectionDestination.Highlights
        "notes" -> CollectionDestination.Notes
        else -> null
    }
}

internal val collectionNavStackSaver: Saver<List<CollectionDestination>, Any> =
    listSaver<List<CollectionDestination>, String>(
        save = { stack -> stack.map { it.encode() } },
        restore = { tokens ->
            tokens.mapNotNull { CollectionDestination.decode(it) }
                .ifEmpty { listOf(CollectionDestination.Hub) }
        },
    )
