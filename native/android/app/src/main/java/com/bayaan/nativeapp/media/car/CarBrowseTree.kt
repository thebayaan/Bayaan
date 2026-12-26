package com.bayaan.nativeapp.media.car

import android.net.Uri
import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaConstants
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarBrowseTarget
import com.bayaan.core.ffi.FfiCarCompletionStatus
import com.bayaan.core.ffi.FfiCarItem
import com.bayaan.core.ffi.FfiCarItemAction
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarReciter
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.core.ffi.FfiCarSurah
import com.bayaan.core.ffi.FfiCarTabKind
import java.net.URLDecoder
import java.net.URLEncoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put

/**
 * Full 4-tab Android Auto `MediaLibrarySession` browse hierarchy backed 100% by typed
 * Rust [FfiCarSnapshot] data from [CarSnapshotStore] (zero hardcoded surah or reciter lists).
 *
 * Exact parity with `origin/develop` (`modules/bayaan-car/android/.../CarBrowseTree.kt`):
 * - **4 Root Tabs:** `tab:home` ("Home", grid), `tab:library` ("Library", grid),
 *   `tab:reciters` ("Reciters", grid, capped at `250`), `tab:surahs` ("Surahs", list,
 *   all 114 surahs grouped across Juz 1–30).
 * - **Extras:** `CONTENT_STYLE_BROWSABLE/PLAYABLE/SINGLE_ITEM/GROUP_TITLE`,
 *   `COMPLETION_STATUS` + `COMPLETION_PERCENTAGE`, and `android.media.extra.DOWNLOAD_STATUS = 2L`.
 * - **Pagination:** `slice(items, page, pageSize)` clamped safely at `MAX_CHILDREN = 500`.
 */
@androidx.annotation.OptIn(UnstableApi::class)
object CarBrowseTree {
    const val ROOT_ID: String = "root"
    const val TAB_HOME: String = "tab:home"
    const val TAB_LIBRARY: String = "tab:library"
    const val TAB_RECITERS: String = "tab:reciters"
    const val TAB_SURAHS: String = "tab:surahs"

    const val PREFIX_PLAY: String = "play:"
    const val PREFIX_LIST: String = "list:"
    const val PREFIX_RECITER: String = "reciter:"
    const val PREFIX_REWAYAH: String = "rewayah:"
    const val PREFIX_SURAH: String = "surah:"
    const val MESSAGE_ID: String = "message"

    const val DOWNLOAD_STATUS_EXTRA: String = "android.media.extra.DOWNLOAD_STATUS"
    const val STATUS_DOWNLOADED: Long = 2L

    const val MAX_CHILDREN: Int = 500
    const val MAX_RECITERS: Int = 250

    /** Canonical 4-tab order matching Rust `FfiCarTabKind` and `develop-ref`. */
    val defaultTabs: List<Pair<String, String>> = listOf(
        TAB_HOME to "Home",
        TAB_LIBRARY to "Library",
        TAB_RECITERS to "Reciters",
        TAB_SURAHS to "Surahs",
    )

    private fun urlEncode(text: String): String = URLEncoder.encode(text, "UTF-8")

    private fun urlDecode(text: String): String? =
        runCatching { URLDecoder.decode(text, "UTF-8") }.getOrNull()

    /**
     * Serializes a typed Rust [FfiCarPlayRequest] into canonical camelCase JSON matching
     * `develop-ref`'s `CarPlayRequest` wire contract.
     */
    fun serializePlayRequest(request: FfiCarPlayRequest): String = buildJsonObject {
        when (request) {
            is FfiCarPlayRequest.Surah -> {
                put("kind", "surah")
                put("reciterId", request.reciterId)
                put("rewayatId", request.rewayatId)
                put("surahId", request.surahId.toInt())
                request.startAt?.let { put("startAt", it) }
            }
            is FfiCarPlayRequest.Playlist -> {
                put("kind", "playlist")
                put("playlistId", request.playlistId)
                put("system", request.system)
                request.startIndex?.let { put("startIndex", it.toInt()) }
            }
            is FfiCarPlayRequest.Loved -> {
                put("kind", "loved")
                request.shuffle?.let { put("shuffle", it) }
                request.startIndex?.let { put("startIndex", it.toInt()) }
            }
            is FfiCarPlayRequest.Downloads -> {
                put("kind", "downloads")
                request.startIndex?.let { put("startIndex", it.toInt()) }
            }
            is FfiCarPlayRequest.Uploads -> {
                put("kind", "uploads")
                request.startIndex?.let { put("startIndex", it.toInt()) }
            }
            is FfiCarPlayRequest.Resume -> {
                put("kind", "resume")
                request.recitationId?.let { put("recitationId", it) }
            }
            FfiCarPlayRequest.Random -> {
                put("kind", "random")
            }
        }
    }.toString()

    /** Deserializes canonical camelCase JSON back into a typed [FfiCarPlayRequest]. */
    fun deserializePlayRequest(json: String): FfiCarPlayRequest? = runCatching {
        val obj = Json.parseToJsonElement(json) as? JsonObject ?: return null
        val kind = (obj["kind"] as? JsonPrimitive)?.contentOrNull ?: return null
        when (kind) {
            "surah" -> {
                val reciterId = (obj["reciterId"] as? JsonPrimitive)?.contentOrNull ?: return null
                val rewayatId = (obj["rewayatId"] as? JsonPrimitive)?.contentOrNull ?: ""
                val surahId = (obj["surahId"] as? JsonPrimitive)?.intOrNull
                    ?.takeIf { it in 1..114 } ?: return null
                val startAt = (obj["startAt"] as? JsonPrimitive)?.doubleOrNull
                FfiCarPlayRequest.Surah(
                    reciterId = reciterId,
                    rewayatId = rewayatId,
                    surahId = surahId.toUShort(),
                    startAt = startAt,
                )
            }
            "playlist" -> {
                val playlistId = (obj["playlistId"] as? JsonPrimitive)?.contentOrNull ?: return null
                val system = (obj["system"] as? JsonPrimitive)?.booleanOrNull ?: false
                val startIndex = (obj["startIndex"] as? JsonPrimitive)?.intOrNull
                    ?.takeIf { it >= 0 }?.toUInt()
                FfiCarPlayRequest.Playlist(
                    playlistId = playlistId,
                    system = system,
                    startIndex = startIndex,
                )
            }
            "loved" -> FfiCarPlayRequest.Loved(
                shuffle = (obj["shuffle"] as? JsonPrimitive)?.booleanOrNull,
                startIndex = (obj["startIndex"] as? JsonPrimitive)?.intOrNull
                    ?.takeIf { it >= 0 }?.toUInt(),
            )
            "downloads" -> FfiCarPlayRequest.Downloads(
                startIndex = (obj["startIndex"] as? JsonPrimitive)?.intOrNull
                    ?.takeIf { it >= 0 }?.toUInt(),
            )
            "uploads" -> FfiCarPlayRequest.Uploads(
                startIndex = (obj["startIndex"] as? JsonPrimitive)?.intOrNull
                    ?.takeIf { it >= 0 }?.toUInt(),
            )
            "resume" -> FfiCarPlayRequest.Resume(
                recitationId = (obj["recitationId"] as? JsonPrimitive)?.contentOrNull,
            )
            "random" -> FfiCarPlayRequest.Random
            else -> null
        }
    }.getOrNull()

    /**
     * Playable media ID encoding a [FfiCarPlayRequest] plus an optional disambiguating [key]
     * when the same request appears twice on one screen (e.g., Friday's Al-Kahf card and
     * Jump back in). Android Auto keys rows by `mediaId`, so IDs must remain unique.
     */
    fun playId(request: FfiCarPlayRequest, key: String? = null): String =
        playIdFromJson(serializePlayRequest(request), key)

    fun playIdFromJson(requestJson: String, key: String? = null): String =
        PREFIX_PLAY + urlEncode(requestJson) + (key?.let { "~" + urlEncode(it) } ?: "")

    fun requestJsonFromPlayId(mediaId: String): String? {
        if (!mediaId.startsWith(PREFIX_PLAY)) return null
        // URLEncoder always escapes '~', so splitting before '~' isolates the encoded request cleanly.
        val encoded = mediaId.removePrefix(PREFIX_PLAY).substringBefore('~')
        return urlDecode(encoded)
    }

    fun playRequestFromPlayId(mediaId: String): FfiCarPlayRequest? =
        requestJsonFromPlayId(mediaId)?.let(::deserializePlayRequest)

    fun surahRequest(reciterId: String, rewayatId: String, surahId: Int): FfiCarPlayRequest.Surah =
        FfiCarPlayRequest.Surah(
            reciterId = reciterId,
            rewayatId = rewayatId,
            surahId = surahId.coerceIn(1, 114).toUShort(),
            startAt = null,
        )

    /** Safe pagination slice clamped at [MAX_CHILDREN] (500) matching `develop-ref`. */
    fun <T> slice(items: List<T>, page: Int, pageSize: Int): List<T> {
        if (page < 0 || pageSize <= 0 || items.isEmpty()) return emptyList()
        val from = page.toLong() * pageSize.toLong()
        if (from >= items.size) return emptyList()
        val to = minOf(items.size.toLong(), from + pageSize.toLong(), from + MAX_CHILDREN.toLong())
        return items.subList(from.toInt(), to.toInt())
    }

    /** Root browse node for `onGetLibraryRoot`. */
    fun root(appName: String = CarBrand.name): MediaItem =
        browsable(
            id = ROOT_ID,
            title = appName,
            subtitle = null,
            extras = null,
            artwork = null,
            mediaType = MediaMetadata.MEDIA_TYPE_FOLDER_MIXED,
        )

    /** Resolves ordered root tab pairs from Rust [snapshot.tabs] (strictly 4 root tabs). */
    fun rootTabs(
        snapshot: FfiCarSnapshot?,
        tabTitleResolver: ((FfiCarTabKind) -> String)? = null,
    ): List<Pair<String, String>> {
        val orderedKinds = snapshot?.tabs?.takeIf { it.isNotEmpty() } ?: listOf(
            FfiCarTabKind.HOME,
            FfiCarTabKind.LIBRARY,
            FfiCarTabKind.RECITERS,
            FfiCarTabKind.SURAHS,
        )
        return orderedKinds.map { tab ->
            val id = when (tab) {
                FfiCarTabKind.HOME -> TAB_HOME
                FfiCarTabKind.LIBRARY -> TAB_LIBRARY
                FfiCarTabKind.RECITERS -> TAB_RECITERS
                FfiCarTabKind.SURAHS -> TAB_SURAHS
            }
            val defaultTitle = when (tab) {
                FfiCarTabKind.HOME -> "Home"
                FfiCarTabKind.LIBRARY -> "Library"
                FfiCarTabKind.RECITERS -> "Reciters"
                FfiCarTabKind.SURAHS -> "Surahs"
            }
            val resolved = tabTitleResolver?.invoke(tab)?.trim()?.takeIf { it.isNotEmpty() } ?: defaultTitle
            id to resolved
        }
    }

    /**
     * Resolves localized Android Auto root tab labels from Rust i18n keys (`common:tabs.home`,
     * `common:tabs.collection`, `common:terms.reciters`, `common:tabs.surahs`), preserving
     * Android Auto's canonical English `"Library"` label when the active locale is English.
     */
    fun localizedTabTitle(
        tab: FfiCarTabKind,
        translate: (String) -> String,
    ): String {
        fun lookup(key: String, fallback: String): String {
            val value = runCatching { translate(key) }.getOrNull()
            return value?.takeIf { it.isNotBlank() && it != key } ?: fallback
        }
        return when (tab) {
            FfiCarTabKind.HOME -> lookup("common:tabs.home", "Home")
            FfiCarTabKind.LIBRARY -> {
                val home = lookup("common:tabs.home", "Home")
                if (home.equals("Home", ignoreCase = true)) {
                    "Library"
                } else {
                    lookup("common:tabs.collection", "Library")
                }
            }
            FfiCarTabKind.RECITERS -> lookup("common:terms.reciters", "Reciters")
            FfiCarTabKind.SURAHS -> lookup("common:tabs.surahs", "Surahs")
        }
    }

    /**
     * Builds children for `onGetChildren(parentId, ...)` directly from Rust [snapshot].
     * Returns `null` for unknown node IDs so callers can distinguish unknown vs empty nodes,
     * or empty/message lists matching Android Auto UX for recognized browse tabs.
     */
    fun children(
        parentId: String,
        snapshot: FfiCarSnapshot?,
        isLightArtwork: Boolean = false,
        emptyMessage: String = DEFAULT_EMPTY_MESSAGE,
        tabTitleResolver: ((FfiCarTabKind) -> String)? = null,
    ): List<MediaItem> {
        if (parentId == ROOT_ID) {
            return rootTabs(snapshot, tabTitleResolver).map { (id, title) ->
                browsable(
                    id = id,
                    title = title,
                    subtitle = null,
                    extras = gridStyle(id != TAB_SURAHS),
                    artwork = null,
                    mediaType = tabMediaType(id),
                )
            }
        }

        if (snapshot == null) {
            return listOf(message(CarBrand.unavailableMessage()))
        }

        return when {
            parentId == TAB_HOME -> homeChildren(snapshot, isLightArtwork).orIfEmpty(emptyMessage)

            parentId == TAB_LIBRARY -> snapshot.libraryItems
                .map { toMediaItem(it, group = null, grid = false, isLightArtwork = isLightArtwork) }
                .orIfEmpty(emptyMessage)

            parentId == TAB_RECITERS -> recitersTabChildren(snapshot, isLightArtwork)
                .orIfEmpty(emptyMessage)

            parentId == TAB_SURAHS -> surahsTabChildren(snapshot, isLightArtwork)
                .orIfEmpty(emptyMessage)

            parentId.startsWith(PREFIX_LIST) -> {
                val listId = parentId.removePrefix(PREFIX_LIST)
                snapshot.lists
                    .firstOrNull { it.id == listId }
                    ?.items
                    ?.map { toMediaItem(it, group = null, grid = false, isLightArtwork = isLightArtwork) }
                    .orEmpty()
                    .orIfEmpty(emptyMessage)
            }

            parentId.startsWith(PREFIX_RECITER) -> {
                val reciterId = parentId.removePrefix(PREFIX_RECITER)
                reciterChildren(snapshot, reciterId, isLightArtwork)
            }

            parentId.startsWith(PREFIX_REWAYAH) -> {
                val payload = parentId.removePrefix(PREFIX_REWAYAH)
                val parts = payload.split(":", limit = 2)
                val reciterId = parts.getOrElse(0) { "" }
                val rewayatId = parts.getOrElse(1) { "" }
                rewayahSurahs(snapshot, reciterId, rewayatId, isLightArtwork)
            }

            parentId.startsWith(PREFIX_SURAH) -> {
                val surahId = parentId.removePrefix(PREFIX_SURAH).toIntOrNull() ?: 0
                surahReciters(snapshot, surahId, isLightArtwork)
            }

            else -> emptyList()
        }
    }

    /**
     * Resolves a single node for `MediaLibrarySession.Callback.onGetItem(mediaId)`.
     * Covers root, all 4 tabs, lists, reciters, rewayat, surahs, and playable `play:*` items.
     */
    fun getItem(
        mediaId: String,
        snapshot: FfiCarSnapshot?,
        isLightArtwork: Boolean = false,
        tabTitleResolver: ((FfiCarTabKind) -> String)? = null,
    ): MediaItem? {
        if (mediaId == ROOT_ID) return root()
        rootTabs(snapshot, tabTitleResolver).firstOrNull { it.first == mediaId }?.let { (id, title) ->
            return browsable(
                id = id,
                title = title,
                subtitle = null,
                extras = gridStyle(id != TAB_SURAHS),
                artwork = null,
                mediaType = tabMediaType(id),
            )
        }
        if (snapshot == null) return null

        return when {
            mediaId.startsWith(PREFIX_LIST) -> {
                val listId = mediaId.removePrefix(PREFIX_LIST)
                val list = snapshot.lists.firstOrNull { it.id == listId } ?: return null
                val libEntry = snapshot.libraryItems.firstOrNull { item ->
                    val action = item.action as? FfiCarItemAction.Browse
                    (action?.target as? FfiCarBrowseTarget.List)?.listId == listId
                }
                browsable(
                    id = mediaId,
                    title = list.title,
                    subtitle = libEntry?.subtitle,
                    extras = null,
                    artwork = libEntry?.artwork,
                    isLightArtwork = isLightArtwork,
                    mediaType = MediaMetadata.MEDIA_TYPE_FOLDER_PLAYLISTS,
                )
            }

            mediaId.startsWith(PREFIX_RECITER) -> {
                val reciterId = mediaId.removePrefix(PREFIX_RECITER)
                val reciter = snapshot.reciters.firstOrNull { it.id == reciterId } ?: return null
                toReciterItem(
                    reciter = reciter,
                    group = if (reciter.isFavorite) "Favorite reciters" else "All reciters",
                    isLightArtwork = isLightArtwork,
                )
            }

            mediaId.startsWith(PREFIX_REWAYAH) -> {
                val payload = mediaId.removePrefix(PREFIX_REWAYAH)
                val parts = payload.split(":", limit = 2)
                val reciterId = parts.getOrElse(0) { "" }
                val rewayatId = parts.getOrElse(1) { "" }
                val reciter = snapshot.reciters.firstOrNull { it.id == reciterId } ?: return null
                val rewayah = reciter.rewayat.firstOrNull { it.id == rewayatId } ?: return null
                browsable(
                    id = mediaId,
                    title = rewayah.name,
                    subtitle = "${rewayah.surahIds.size} surahs",
                    extras = null,
                    artwork = reciter.artwork,
                    reciterName = reciter.name,
                    isLightArtwork = isLightArtwork,
                    mediaType = MediaMetadata.MEDIA_TYPE_FOLDER_ALBUMS,
                )
            }

            mediaId.startsWith(PREFIX_SURAH) -> {
                val surahId = mediaId.removePrefix(PREFIX_SURAH).toIntOrNull() ?: return null
                val surah = snapshot.surahs.firstOrNull { it.id.toInt() == surahId } ?: return null
                val groupTitle = snapshot.juzGroups
                    .firstOrNull { group -> group.surahIds.any { it.toInt() == surahId } }
                    ?.title
                toSurahBrowseItem(surah, groupTitle, isLightArtwork)
            }

            mediaId.startsWith(PREFIX_PLAY) -> resolvePlayableItem(mediaId, snapshot, isLightArtwork)

            else -> null
        }
    }

    private fun resolvePlayableItem(
        mediaId: String,
        snapshot: FfiCarSnapshot,
        isLightArtwork: Boolean,
    ): MediaItem? {
        val request = playRequestFromPlayId(mediaId) ?: return null
        return when (request) {
            is FfiCarPlayRequest.Surah -> {
                val surah = snapshot.surahs.firstOrNull { it.id == request.surahId } ?: return null
                val reciter = snapshot.reciters.firstOrNull { it.id == request.reciterId }
                val extras = Bundle()
                val downloadKey = "${request.reciterId}:${request.rewayatId}:${request.surahId}"
                if (downloadKey in snapshot.downloadedKeys) {
                    extras.putLong(DOWNLOAD_STATUS_EXTRA, STATUS_DOWNLOADED)
                }
                playable(
                    id = mediaId,
                    title = surah.name,
                    subtitle = reciter?.name,
                    artwork = FfiCarArtwork.Surah(request.surahId),
                    extras = extras,
                    isLightArtwork = isLightArtwork,
                )
            }
            is FfiCarPlayRequest.Playlist -> {
                val listKey = if (request.system) "system:${request.playlistId}" else "playlist:${request.playlistId}"
                val list = snapshot.lists.firstOrNull { it.id == listKey }
                val firstArtwork = list?.items?.firstOrNull()?.artwork
                    ?: FfiCarArtwork.Icon(com.bayaan.core.ffi.FfiCarIconName.PLAYLIST, null)
                playable(
                    id = mediaId,
                    title = list?.title ?: request.playlistId,
                    subtitle = null,
                    artwork = firstArtwork,
                    extras = Bundle(),
                    isLightArtwork = isLightArtwork,
                    mediaType = MediaMetadata.MEDIA_TYPE_PLAYLIST,
                )
            }
            is FfiCarPlayRequest.Loved -> playable(
                id = mediaId,
                title = "Loved",
                subtitle = null,
                artwork = FfiCarArtwork.Icon(com.bayaan.core.ffi.FfiCarIconName.LOVED, null),
                extras = Bundle(),
                isLightArtwork = isLightArtwork,
                mediaType = MediaMetadata.MEDIA_TYPE_PLAYLIST,
            )
            is FfiCarPlayRequest.Downloads -> playable(
                id = mediaId,
                title = "Downloads",
                subtitle = null,
                artwork = FfiCarArtwork.Icon(com.bayaan.core.ffi.FfiCarIconName.DOWNLOADS, null),
                extras = Bundle().apply { putLong(DOWNLOAD_STATUS_EXTRA, STATUS_DOWNLOADED) },
                isLightArtwork = isLightArtwork,
                mediaType = MediaMetadata.MEDIA_TYPE_PLAYLIST,
            )
            is FfiCarPlayRequest.Uploads -> playable(
                id = mediaId,
                title = "Uploads",
                subtitle = null,
                artwork = FfiCarArtwork.Icon(com.bayaan.core.ffi.FfiCarIconName.UPLOADS, null),
                extras = Bundle(),
                isLightArtwork = isLightArtwork,
                mediaType = MediaMetadata.MEDIA_TYPE_PLAYLIST,
            )
            is FfiCarPlayRequest.Resume -> {
                val firstRecent = snapshot.searchRecents.firstOrNull()
                playable(
                    id = mediaId,
                    title = firstRecent?.title ?: "Resume",
                    subtitle = firstRecent?.subtitle,
                    artwork = firstRecent?.artwork ?: FfiCarArtwork.Icon(com.bayaan.core.ffi.FfiCarIconName.RANDOM, null),
                    extras = Bundle(),
                    isLightArtwork = isLightArtwork,
                )
            }
            FfiCarPlayRequest.Random -> playable(
                id = mediaId,
                title = "Surprise me",
                subtitle = "Any surah, any reciter",
                artwork = FfiCarArtwork.Icon(com.bayaan.core.ffi.FfiCarIconName.RANDOM, null),
                extras = Bundle(),
                isLightArtwork = isLightArtwork,
            )
        }
    }

    private fun homeChildren(snapshot: FfiCarSnapshot, isLightArtwork: Boolean): List<MediaItem> {
        val out = ArrayList<MediaItem>()
        for (section in snapshot.homeSections) {
            // Untitled section ("Surprise me") stands alone outside any group.
            val group = section.title.ifEmpty { null }
            for (item in section.items) {
                out.add(toMediaItem(item, group = group, grid = true, isLightArtwork = isLightArtwork))
            }
        }
        return out
    }

    private fun recitersTabChildren(snapshot: FfiCarSnapshot, isLightArtwork: Boolean): List<MediaItem> {
        // Rust already sorts favorites-first and caps at 250; apply defensive cap & stable partition.
        val sorted = snapshot.reciters
            .sortedByDescending { it.isFavorite }
            .take(MAX_RECITERS)
        return sorted.map { reciter ->
            toReciterItem(
                reciter = reciter,
                group = if (reciter.isFavorite) "Favorite reciters" else "All reciters",
                isLightArtwork = isLightArtwork,
            )
        }
    }

    private fun surahsTabChildren(snapshot: FfiCarSnapshot, isLightArtwork: Boolean): List<MediaItem> {
        val surahsById = snapshot.surahs.associateBy { it.id }
        val groups = snapshot.juzGroups.ifEmpty { snapshot.juz30Groups }
        val seenSurahIds = HashSet<UShort>(snapshot.surahs.size)
        val out = ArrayList<MediaItem>(snapshot.surahs.size)
        for (juz in groups) {
            val groupLabel = juz.title.ifBlank { "Juz ${juz.number}" }
            for (sid in juz.surahIds) {
                if (!seenSurahIds.add(sid)) continue
                val surah = surahsById[sid] ?: continue
                out.add(toSurahBrowseItem(surah, groupLabel, isLightArtwork))
            }
        }
        return out
    }

    private fun reciterChildren(
        snapshot: FfiCarSnapshot,
        reciterId: String,
        isLightArtwork: Boolean,
    ): List<MediaItem> {
        val reciter = snapshot.reciters.firstOrNull { it.id == reciterId } ?: return emptyList()
        if (reciter.rewayat.size == 1) {
            return rewayahSurahs(snapshot, reciter.id, reciter.rewayat[0].id, isLightArtwork)
        }
        return reciter.rewayat.map { rewayah ->
            browsable(
                id = "$PREFIX_REWAYAH${reciter.id}:${rewayah.id}",
                title = rewayah.name,
                subtitle = "${rewayah.surahIds.size} surahs",
                extras = null,
                artwork = reciter.artwork,
                reciterName = reciter.name,
                isLightArtwork = isLightArtwork,
                mediaType = MediaMetadata.MEDIA_TYPE_FOLDER_ALBUMS,
            )
        }
    }

    private fun rewayahSurahs(
        snapshot: FfiCarSnapshot,
        reciterId: String,
        rewayatId: String,
        isLightArtwork: Boolean,
    ): List<MediaItem> {
        val reciter = snapshot.reciters.firstOrNull { it.id == reciterId } ?: return emptyList()
        val rewayah = reciter.rewayat.firstOrNull { it.id == rewayatId } ?: return emptyList()
        val surahsById = snapshot.surahs.associateBy { it.id }
        val downloadedSet = snapshot.downloadedKeys.toHashSet()
        return rewayah.surahIds.mapNotNull { sid ->
            val surah = surahsById[sid] ?: return@mapNotNull null
            val extras = Bundle()
            if ("${reciter.id}:${rewayah.id}:$sid" in downloadedSet) {
                extras.putLong(DOWNLOAD_STATUS_EXTRA, STATUS_DOWNLOADED)
            }
            playable(
                id = playId(surahRequest(reciter.id, rewayah.id, sid.toInt())),
                title = "${sid.toInt()}. ${surah.name}",
                subtitle = surah.translation,
                artwork = FfiCarArtwork.Surah(sid),
                extras = extras,
                isLightArtwork = isLightArtwork,
            )
        }
    }

    private fun surahReciters(
        snapshot: FfiCarSnapshot,
        surahId: Int,
        isLightArtwork: Boolean,
    ): List<MediaItem> {
        if (surahId !in 1..114) return emptyList()
        val surahUShort = surahId.toUShort()
        val surah = snapshot.surahs.firstOrNull { it.id == surahUShort } ?: return emptyList()
        val downloadedSet = snapshot.downloadedKeys.toHashSet()
        val out = ArrayList<MediaItem>()

        val top = snapshot.topReciterId?.let { topId ->
            snapshot.reciters.firstOrNull { it.id == topId }
        }
        top?.rewayat?.firstOrNull { surahUShort in it.surahIds }?.let { rw ->
            val extras = groupTitle(surah.name).apply {
                if ("${top.id}:${rw.id}:$surahId" in downloadedSet) {
                    putLong(DOWNLOAD_STATUS_EXTRA, STATUS_DOWNLOADED)
                }
            }
            out.add(
                playable(
                    id = playId(surahRequest(top.id, rw.id, surahId), key = "top"),
                    title = "Play with ${top.name}",
                    subtitle = surah.name,
                    artwork = FfiCarArtwork.Surah(surahUShort),
                    extras = extras,
                    isLightArtwork = isLightArtwork,
                ),
            )
        }

        for (reciter in snapshot.reciters) {
            val rw = reciter.rewayat.firstOrNull { surahUShort in it.surahIds } ?: continue
            val extras = groupTitle("Choose reciter").apply {
                if ("${reciter.id}:${rw.id}:$surahId" in downloadedSet) {
                    putLong(DOWNLOAD_STATUS_EXTRA, STATUS_DOWNLOADED)
                }
            }
            out.add(
                playable(
                    id = playId(surahRequest(reciter.id, rw.id, surahId), key = reciter.id),
                    title = reciter.name,
                    subtitle = if (reciter.rewayat.size > 1) rw.name else null,
                    artwork = reciter.artwork,
                    reciterName = reciter.name,
                    extras = extras,
                    isLightArtwork = isLightArtwork,
                ),
            )
        }
        return out
    }

    private fun toSurahBrowseItem(
        surah: FfiCarSurah,
        group: String?,
        isLightArtwork: Boolean,
    ): MediaItem = browsable(
        id = "$PREFIX_SURAH${surah.id}",
        title = "${surah.id}. ${surah.name}",
        subtitle = surah.translation,
        extras = group?.let(::groupTitle),
        artwork = FfiCarArtwork.Surah(surah.id),
        isLightArtwork = isLightArtwork,
        mediaType = MediaMetadata.MEDIA_TYPE_FOLDER_ALBUMS,
    )

    private fun toReciterItem(
        reciter: FfiCarReciter,
        group: String,
        isLightArtwork: Boolean,
    ): MediaItem = browsable(
        id = "$PREFIX_RECITER${reciter.id}",
        title = reciter.name,
        subtitle = if (reciter.rewayat.size > 1) "${reciter.rewayat.size} rewayat" else null,
        extras = groupTitle(group),
        artwork = reciter.artwork,
        reciterName = reciter.name,
        isLightArtwork = isLightArtwork,
        mediaType = MediaMetadata.MEDIA_TYPE_ARTIST,
    )

    internal fun toMediaItem(
        item: FfiCarItem,
        group: String?,
        grid: Boolean = false,
        isLightArtwork: Boolean = false,
    ): MediaItem {
        val extras = group?.let(::groupTitle) ?: Bundle()
        // Per-item hint: a playable inside a grid tab otherwise follows the tab's list playable style.
        if (grid && item.action is FfiCarItemAction.Play) {
            extras.putInt(
                MediaConstants.EXTRAS_KEY_CONTENT_STYLE_SINGLE_ITEM,
                MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM,
            )
        }
        when (item.completionStatus) {
            FfiCarCompletionStatus.PARTIALLY_PLAYED -> {
                extras.putInt(
                    MediaConstants.EXTRAS_KEY_COMPLETION_STATUS,
                    MediaConstants.EXTRAS_VALUE_COMPLETION_STATUS_PARTIALLY_PLAYED,
                )
                item.progress?.let { pct ->
                    extras.putDouble(
                        MediaConstants.EXTRAS_KEY_COMPLETION_PERCENTAGE,
                        pct.coerceIn(0.0, 1.0),
                    )
                }
            }
            FfiCarCompletionStatus.FULLY_PLAYED -> {
                extras.putInt(
                    MediaConstants.EXTRAS_KEY_COMPLETION_STATUS,
                    MediaConstants.EXTRAS_VALUE_COMPLETION_STATUS_FULLY_PLAYED,
                )
                item.progress?.let { pct ->
                    extras.putDouble(
                        MediaConstants.EXTRAS_KEY_COMPLETION_PERCENTAGE,
                        pct.coerceIn(0.0, 1.0),
                    )
                }
            }
            FfiCarCompletionStatus.NOT_PLAYED -> {
                // Honor raw progress if populated even when status wasn't flagged.
                item.progress?.takeIf { it > 0.0 && it < 1.0 }?.let { pct ->
                    extras.putInt(
                        MediaConstants.EXTRAS_KEY_COMPLETION_STATUS,
                        MediaConstants.EXTRAS_VALUE_COMPLETION_STATUS_PARTIALLY_PLAYED,
                    )
                    extras.putDouble(MediaConstants.EXTRAS_KEY_COMPLETION_PERCENTAGE, pct)
                }
            }
        }
        if (item.isDownloaded) {
            extras.putLong(DOWNLOAD_STATUS_EXTRA, STATUS_DOWNLOADED)
        }

        return when (val action = item.action) {
            is FfiCarItemAction.Play -> playable(
                id = playId(action.request, key = item.id),
                title = item.title,
                subtitle = item.subtitle,
                artwork = item.artwork,
                extras = extras,
                isLightArtwork = isLightArtwork,
            )
            is FfiCarItemAction.Browse -> when (val target = action.target) {
                is FfiCarBrowseTarget.List -> browsable(
                    id = "$PREFIX_LIST${target.listId}",
                    title = item.title,
                    subtitle = item.subtitle,
                    extras = extras,
                    artwork = item.artwork,
                    isLightArtwork = isLightArtwork,
                    mediaType = MediaMetadata.MEDIA_TYPE_FOLDER_PLAYLISTS,
                )
                is FfiCarBrowseTarget.Reciter -> browsable(
                    id = "$PREFIX_RECITER${target.reciterId}",
                    title = item.title,
                    subtitle = item.subtitle,
                    extras = extras,
                    artwork = item.artwork,
                    reciterName = item.title,
                    isLightArtwork = isLightArtwork,
                    mediaType = MediaMetadata.MEDIA_TYPE_ARTIST,
                )
                is FfiCarBrowseTarget.SurahReciters -> browsable(
                    id = "$PREFIX_SURAH${target.surahId}",
                    title = item.title,
                    subtitle = item.subtitle,
                    extras = extras,
                    artwork = item.artwork,
                    isLightArtwork = isLightArtwork,
                    mediaType = MediaMetadata.MEDIA_TYPE_FOLDER_ALBUMS,
                )
            }
        }
    }

    private fun List<MediaItem>.orIfEmpty(emptyMessage: String): List<MediaItem> =
        ifEmpty { listOf(message(emptyMessage)) }

    private fun tabMediaType(tabId: String): Int = when (tabId) {
        TAB_HOME -> MediaMetadata.MEDIA_TYPE_FOLDER_MIXED
        TAB_LIBRARY -> MediaMetadata.MEDIA_TYPE_FOLDER_PLAYLISTS
        TAB_RECITERS -> MediaMetadata.MEDIA_TYPE_FOLDER_ARTISTS
        TAB_SURAHS -> MediaMetadata.MEDIA_TYPE_FOLDER_ALBUMS
        else -> MediaMetadata.MEDIA_TYPE_FOLDER_MIXED
    }

    private fun groupTitle(title: String): Bundle = Bundle().apply {
        putString(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_GROUP_TITLE, title)
    }

    private fun gridStyle(grid: Boolean): Bundle = Bundle().apply {
        val style = if (grid) {
            MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM
        } else {
            MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_LIST_ITEM
        }
        putInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE, style)
        putInt(
            MediaConstants.EXTRAS_KEY_CONTENT_STYLE_PLAYABLE,
            MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_LIST_ITEM,
        )
    }

    private fun message(text: String): MediaItem = MediaItem.Builder()
        .setMediaId(MESSAGE_ID)
        .setMediaMetadata(
            MediaMetadata.Builder()
                .setTitle(text)
                .setIsBrowsable(false)
                .setIsPlayable(false)
                .build(),
        )
        .build()

    /** A reciter without a catalog image shows the bundled portrait before the initials tile. */
    private fun artworkUri(artwork: FfiCarArtwork, reciterName: String?, isLight: Boolean): Uri? {
        val portrait = reciterName
            ?.takeIf { artwork is FfiCarArtwork.Monogram }
            ?.let(CarArtworkProvider::reciterUriFor)
        return portrait ?: CarArtworkProvider.uriFor(artwork, isLight = isLight)
    }

    private fun browsable(
        id: String,
        title: String,
        subtitle: String?,
        extras: Bundle?,
        artwork: FfiCarArtwork? = null,
        reciterName: String? = null,
        isLightArtwork: Boolean = false,
        mediaType: Int = MediaMetadata.MEDIA_TYPE_FOLDER_MIXED,
    ): MediaItem = MediaItem.Builder()
        .setMediaId(id)
        .setMediaMetadata(
            MediaMetadata.Builder()
                .setTitle(title)
                .setSubtitle(subtitle)
                .setIsBrowsable(true)
                .setIsPlayable(false)
                .setMediaType(mediaType)
                .setExtras(extras)
                .apply {
                    artwork?.let { setArtworkUri(artworkUri(it, reciterName, isLightArtwork)) }
                }
                .build(),
        )
        .build()

    private fun playable(
        id: String,
        title: String,
        subtitle: String?,
        artwork: FfiCarArtwork,
        extras: Bundle,
        reciterName: String? = null,
        isLightArtwork: Boolean = false,
        mediaType: Int = MediaMetadata.MEDIA_TYPE_MUSIC,
    ): MediaItem = MediaItem.Builder()
        .setMediaId(id)
        .setMediaMetadata(
            MediaMetadata.Builder()
                .setTitle(title)
                .setDisplayTitle(title)
                .setSubtitle(subtitle)
                .setArtist(subtitle)
                .setIsBrowsable(false)
                .setIsPlayable(true)
                .setMediaType(mediaType)
                .setExtras(extras)
                .setArtworkUri(artworkUri(artwork, reciterName, isLightArtwork))
                .build(),
        )
        .build()

    private const val DEFAULT_EMPTY_MESSAGE: String = "Nothing here yet"
}
