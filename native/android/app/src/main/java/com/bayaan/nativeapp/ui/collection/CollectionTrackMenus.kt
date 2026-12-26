package com.bayaan.nativeapp.ui.collection

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.shareRecitationUrl
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon

/** The recitation a track row stands for. */
@Immutable
data class CollectionTrackRef(
    val surahNumber: Int,
    val reciterId: String?,
    val rewayatId: String?,
    val uploadId: String? = null,
    /** Surah the row can tell about; null for an upload that is not filed under one. */
    val infoSurah: Int? = surahNumber,
)

internal fun ResolvedLovedTrack.toTrackRef() = CollectionTrackRef(
    surahNumber = surahNumber,
    reciterId = reciterId,
    rewayatId = rewayatId,
    uploadId = userRecitationId?.takeIf { it.isNotBlank() },
    infoSurah = if (isUpload) uploadSurahNumber else surahNumber,
)

internal fun ResolvedPlaylistTrack.toTrackRef() = CollectionTrackRef(
    surahNumber = surahNumber,
    reciterId = reciterId,
    rewayatId = rewayatId,
    uploadId = userRecitationId?.takeIf { it.isNotBlank() },
    infoSurah = if (isUpload) uploadSurahNumber else surahNumber,
)

internal fun ResolvedDownloadedSurah.toTrackRef() = CollectionTrackRef(
    surahNumber = surahNumber,
    reciterId = reciterId,
    rewayatId = rewayatId.takeIf { it.isNotBlank() },
)

/** The shared actions of a track row. A null one is not offered. */
@Immutable
data class CollectionTrackMenuCallbacks(
    val onToggleLove: ((CollectionTrackRef) -> Unit)? = null,
    val onAddToCollection: ((CollectionTrackRef) -> Unit)? = null,
    val onShare: ((CollectionTrackRef) -> Unit)? = null,
    val onLearnAboutSurah: ((surahNumber: Int) -> Unit)? = null,
)

/** Whether [ref] is in [loved]; a row saved without a rewayah counts for all of them, as in Rust. */
internal fun isLovedCollectionTrack(loved: List<ResolvedLovedTrack>, ref: CollectionTrackRef): Boolean =
    loved.any {
        if (ref.uploadId != null) {
            it.userRecitationId == ref.uploadId
        } else {
            !it.isUpload && it.surahNumber == ref.surahNumber && it.reciterId == ref.reciterId &&
                (it.storedRewayatId.isNullOrBlank() || it.storedRewayatId == ref.rewayatId)
        }
    }

/** A catalogue recording the catalogue can name has a link; an upload has none. */
internal fun canShareRecitation(reciters: List<FfiCatalogReciter>, ref: CollectionTrackRef): Boolean {
    if (ref.uploadId != null) return false
    val reciter = reciters.firstOrNull { it.id == ref.reciterId } ?: return false
    return reciter.slug.isNotBlank() && reciter.rewayat.any { it.id == ref.rewayatId }
}

/** The text and link for Share (`surahOptions.tsx` `handleShare`); null when [ref] cannot be shared. */
internal fun recitationShareText(
    strings: BayaanStrings,
    reciters: List<FfiCatalogReciter>,
    ref: CollectionTrackRef,
    surahName: String,
): String? {
    if (!canShareRecitation(reciters, ref)) return null
    val slug = reciters.first { it.id == ref.reciterId }.slug
    val url = shareRecitationUrl(slug, ref.surahNumber.toUShort(), ref.rewayatId, null)
    val text = strings.format(
        "sheets:options.shareListenSurah",
        mapOf("surah" to surahName, "appName" to "Bayaan"),
    )
    return "$text\n$url"
}

/** Download as a row's menu shows it. */
internal sealed interface CollectionDownloadEntry {
    /** Nothing to download: an upload, or a reciter who left the catalogue. */
    data object None : CollectionDownloadEntry
    data class Available(val onDownload: () -> Unit) : CollectionDownloadEntry
    data class Running(val progress: Float) : CollectionDownloadEntry
    data object Done : CollectionDownloadEntry
}

/**
 * The rows every track menu shares, in the order of `surahOptions.tsx`: love, download, queue, add to
 * collection, share, go to reciter, learn. The caller adds its own rows around them.
 */
internal fun collectionTrackActions(
    strings: BayaanStrings,
    ref: CollectionTrackRef,
    menu: CollectionTrackMenuCallbacks,
    isLoved: Boolean,
    download: CollectionDownloadEntry = CollectionDownloadEntry.None,
    onQueue: () -> Unit,
    onGoToReciter: (() -> Unit)? = null,
    /** False for a recording of a reciter who left the catalogue: it cannot be played or saved again. */
    playable: Boolean = true,
    canShare: Boolean = false,
): List<CollectionOptionAction> = buildList {
    val love = menu.onToggleLove
    if (love != null && playable) {
        add(
            CollectionOptionAction(
                label = if (isLoved) {
                    strings.get("sheets:options.removeFromLoved", "Remove from Loved")
                } else {
                    strings.get("sheets:options.addToLoved", "Add to Loved")
                },
                icon = BayaanIcon.Heart,
                onClick = { love(ref) },
            ),
        )
    }
    when (download) {
        CollectionDownloadEntry.None -> Unit
        is CollectionDownloadEntry.Available -> add(
            CollectionOptionAction(
                label = strings.get("common:actions.download", "Download"),
                icon = BayaanIcon.Download,
                onClick = download.onDownload,
            ),
        )
        is CollectionDownloadEntry.Running -> add(
            CollectionOptionAction(
                label = strings.format(
                    "sheets:options.downloading",
                    mapOf("percent" to strings.formatNumber((download.progress * 100f).toInt())),
                ),
                icon = BayaanIcon.Download,
                enabled = false,
                onClick = {},
            ),
        )
        CollectionDownloadEntry.Done -> add(
            CollectionOptionAction(
                label = strings.get("sheets:options.downloaded", "Downloaded"),
                icon = BayaanIcon.Check,
                enabled = false,
                onClick = {},
            ),
        )
    }
    add(
        CollectionOptionAction(
            label = strings.get("sheets:options.addToQueue", "Add to Queue"),
            icon = BayaanIcon.Queue,
            enabled = playable,
            onClick = onQueue,
        ),
    )
    val addToCollection = menu.onAddToCollection
    // An upload saved without a surah cannot be filed in a playlist.
    if (addToCollection != null && playable && ref.surahNumber in 1..114) {
        add(
            CollectionOptionAction(
                label = strings.get("sheets:options.addToCollection", "Add to Collection"),
                icon = BayaanIcon.Plus,
                onClick = { addToCollection(ref) },
            ),
        )
    }
    val share = menu.onShare
    if (share != null && canShare) {
        add(
            CollectionOptionAction(
                label = strings.get("common:actions.share", "Share"),
                icon = BayaanIcon.Share,
                onClick = { share(ref) },
            ),
        )
    }
    if (onGoToReciter != null) {
        add(
            CollectionOptionAction(
                label = strings.get("sheets:options.goToReciter", "Go to Reciter"),
                vectorIcon = CollectionProfileIconFilled,
                onClick = onGoToReciter,
            ),
        )
    }
    val learn = menu.onLearnAboutSurah
    val infoSurah = ref.infoSurah
    if (learn != null && infoSurah != null && infoSurah in 1..114) {
        add(
            CollectionOptionAction(
                label = strings.get("sheets:options.learnAboutSurah", "Learn About Surah"),
                vectorIcon = Icons.Outlined.Info,
                onClick = { learn(infoSurah) },
            ),
        )
    }
}
