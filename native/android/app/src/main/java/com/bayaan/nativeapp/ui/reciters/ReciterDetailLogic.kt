package com.bayaan.nativeapp.ui.reciters

import com.bayaan.core.ffi.FfiBuiltSurahList
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlin.math.abs
import kotlin.math.sign

private const val SWIPE_FLING_DP_PER_SECOND = 1_000f

/** The surah list built for one rewayah; [visibleIds] is what it shows, in order. */
internal data class BuiltSurahs(
    val streamId: String,
    val list: FfiBuiltSurahList?,
    val visibleIds: List<Int>,
)

/**
 * Queue order for a tap on [surahId]: it, the surahs below it, then those above
 * (`ReciterProfile.tsx` `handleSurahPress`). Null when it is not in [ids].
 */
internal fun rotateFromSurah(ids: List<Int>, surahId: Int): List<Int>? {
    val index = ids.indexOf(surahId)
    return if (index < 0) null else ids.drop(index) + ids.take(index)
}

/**
 * Tab shown after a horizontal swipe over the list: a quarter of [widthPx] or a fling moves one tab.
 * Leftwards is the next tab in every language, as the React Native pager is always left to right.
 */
internal fun swipeTargetTab(
    current: Int,
    tabCount: Int,
    dragPx: Float,
    velocityDpPerSecond: Float,
    widthPx: Float,
): Int {
    val movement = when {
        abs(velocityDpPerSecond) > SWIPE_FLING_DP_PER_SECOND -> velocityDpPerSecond
        abs(dragPx) > widthPx / 4f -> dragPx
        else -> 0f
    }
    return (current - movement.sign.toInt()).coerceIn(0, (tabCount - 1).coerceAtLeast(0))
}

private fun List<FfiCatalogRewayahStream>.namedStream(rewayat: String?): FfiCatalogRewayahStream? =
    if (rewayat.isNullOrBlank()) {
        null
    } else {
        firstOrNull { it.id == rewayat || it.slug.equals(rewayat, ignoreCase = true) }
    }

/**
 * The stream a recitation link plays, or null when it names nothing playable
 * (`app/reciter/[slug]/[surah].tsx` `resolveLinkedTrack`). A rewayah named by the link is never swapped
 * for another one; without a known rewayah the first stream in catalogue order that has the surah is used.
 */
internal fun resolveLinkedStream(
    catalogRewayat: List<FfiCatalogRewayahStream>,
    initialRewayatId: String?,
    surahId: Int,
): FfiCatalogRewayahStream? {
    val named = catalogRewayat.namedStream(initialRewayatId)
    if (named != null) return named.takeIf { streamHasSurah(it, surahId) }
    return catalogRewayat.firstOrNull { streamHasSurah(it, surahId) }
}

/**
 * Tab of the rewayah [streamId] in [streams], or of the first one when it is gone
 * (`ReciterProfile.tsx` `selectedRewayat`).
 */
internal fun rewayahTabIndex(streams: List<FfiCatalogRewayahStream>, streamId: String): Int =
    streams.indexOfFirst { it.id == streamId }.coerceAtLeast(0) + 1

/** Tab to open first: 0 is My Uploads, 1..N are [streams]. A link opens the tab of the stream it plays. */
internal fun computeInitialTabIndex(
    streams: List<FfiCatalogRewayahStream>,
    catalogRewayat: List<FfiCatalogRewayahStream>,
    initialRewayatId: String?,
    initialSurahId: Int?,
    savedRewayahPref: String?,
): Int {
    if (streams.isEmpty()) return 0
    val targetId = catalogRewayat.namedStream(initialRewayatId)?.id
        ?: initialSurahId?.let { resolveLinkedStream(catalogRewayat, null, it)?.id }
        ?: savedRewayahPref
    return streams.indexOfFirst { it.id == targetId }.coerceAtLeast(0) + 1
}

/**
 * Catalogue stream id for the rewayah an upload is tagged with (`utils/track.ts` `createUserUploadTrack`),
 * the raw rewayah name when the reciter has no such stream, or null when the upload has no rewayah.
 */
internal fun resolveUploadRewayahId(
    upload: FfiUserUpload,
    streams: List<FfiCatalogRewayahStream>,
): String? {
    val rewayah = upload.rewayah?.takeIf { it.isNotBlank() } ?: return null
    val style = upload.style?.takeIf { it.isNotBlank() }
    return streams.firstOrNull {
        it.rawName == rewayah && (style == null || it.rawStyle.equals(style, ignoreCase = true))
    }?.id ?: rewayah
}

/** Title shown for an upload on this page, in its menu and in the player (`getUploadDisplayTitle`). */
internal fun uploadDisplayTitle(upload: FfiUserUpload, surah: SurahMeta?, isRtl: Boolean): String =
    UserUpload.fromFfi(upload).displayTitle(surah?.let { surahDisplayName(it, isRtl) })
