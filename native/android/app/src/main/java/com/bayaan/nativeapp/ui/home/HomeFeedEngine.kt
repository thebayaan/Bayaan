package com.bayaan.nativeapp.ui.home

import android.content.Context
import androidx.compose.runtime.Stable
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiFavoriteReciter
import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiHomeCardOptionsInput
import com.bayaan.core.ffi.FfiHomeCardOptionsPlan
import com.bayaan.core.ffi.FfiHomeFeed
import com.bayaan.core.ffi.FfiHomeFeedOptions
import com.bayaan.core.ffi.FfiHomeRichFeed
import com.bayaan.core.ffi.FfiIpadShelfLayout
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiRandomRecitationPick
import com.bayaan.core.ffi.FfiSurahMeshPalette
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.shareRecitationUrl as ffiShareRecitationUrl
import com.bayaan.core.ffi.shareReciterUrl as ffiShareReciterUrl
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionNames
import java.time.DayOfWeek
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.Locale

/**
 * Thin typed facade over shared Rust [BayaanEngine] UniFFI calls consumed by the Android Home
 * screen (`ui/home/`). Keeps Kotlin strictly free of duplicated Home business logic, shelf
 * ordering, shuffle math, random pick weighting, remaining-time formatting, option-sheet
 * capability gating, and tablet peek layout math. The one exception is [collapseRecents], which
 * reduces the per-surah history rows to one Continue Listening card per reciter or upload.
 */
@Stable
interface HomeFeedEngine {
    fun getHomeFeed(time: FfiLocalTimeContext): FfiHomeFeed
    fun buildRichHomeFeed(time: FfiLocalTimeContext, options: FfiHomeFeedOptions): FfiHomeRichFeed
    fun resolveHomeCardOptions(input: FfiHomeCardOptionsInput): FfiHomeCardOptionsPlan
    fun computeIpadShelfLayout(paneWidth: Double): FfiIpadShelfLayout
    fun pickRandomRecitations(count: UInt, seed: Long): List<FfiRandomRecitationPick>
    fun formatRemainingTime(remainingSeconds: Double, effectiveDurationSeconds: Double): String
    fun pickHeroTheme(sessionSeed: Long): FfiHeroColorTheme
    fun meshPaletteForSurah(surahId: UShort): FfiSurahMeshPalette
    fun meshPaletteForKey(key: String): FfiSurahMeshPalette
    fun adhkarIllustrationForSuperCategory(superId: String): FfiAdhkarIllustrationSet?

    fun clearListeningHistory(): UInt
    fun removeListeningHistoryEntry(id: String): Boolean
    fun recordListeningHistory(entry: FfiListeningHistoryEntry, incrementPlays: Boolean)
    fun listListeningHistory(limit: UInt): List<FfiListeningHistoryEntry>

    fun toggleFavoriteReciter(reciterId: String, rewayatId: String?, nowMs: Long): Boolean
    fun listFavoriteReciters(): List<FfiFavoriteReciter>

    fun isLovedRecitation(
        surahNumber: UShort,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
    ): Boolean

    fun toggleLovedRecitation(
        surahNumber: UShort,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean

    fun listFavoriteSurahs(): List<FfiFavoriteSurah>

    fun listPlaylists(): List<FfiUserPlaylist>
    fun createPlaylist(playlist: FfiUserPlaylist)
    fun listPlaylistTracks(playlistId: String): List<FfiPlaylistTrack>
    fun addPlaylistTrackDedup(track: FfiPlaylistTrack, nowMs: Long): Boolean
    fun validatePlaylistName(name: String): String
    fun pickNextPlaylistColor(existingColors: List<String>): String

    fun listUserUploads(): List<FfiUserUpload>

    /** Who an own recording is by, as its tags say now. */
    fun uploadReciterName(upload: FfiUserUpload, isArabic: Boolean): String
    fun buildSurahAudioUrl(reciterId: String, rewayahId: String?, surah: UShort): String
    fun surahs(): List<FfiSurahMeta>
    fun surah(number: UShort): FfiSurahMeta
    fun getReciter(id: String): FfiCatalogReciter?
    fun getPreference(key: String): String?
    fun setPreference(key: String, value: String, updatedAtMs: Long)

    fun shareReciterUrl(slug: String): String
    fun shareRecitationUrl(
        reciterSlug: String,
        surahNum: UShort,
        rewayahId: String?,
        timestampSec: ULong?,
    ): String
}

/** Direct UniFFI implementation delegating 100% of Home logic to shared Rust [BayaanEngine]. */
class UniFfiHomeFeedEngine(
    val engine: BayaanEngine,
) : HomeFeedEngine {
    override fun getHomeFeed(time: FfiLocalTimeContext): FfiHomeFeed =
        engine.getHomeFeed(time)

    override fun buildRichHomeFeed(
        time: FfiLocalTimeContext,
        options: FfiHomeFeedOptions,
    ): FfiHomeRichFeed = engine.buildRichHomeFeed(time, options)

    override fun resolveHomeCardOptions(input: FfiHomeCardOptionsInput): FfiHomeCardOptionsPlan =
        engine.resolveHomeCardOptions(input)

    override fun computeIpadShelfLayout(paneWidth: Double): FfiIpadShelfLayout =
        engine.computeIpadShelfLayout(paneWidth)

    override fun pickRandomRecitations(count: UInt, seed: Long): List<FfiRandomRecitationPick> =
        engine.pickRandomRecitations(count, seed)

    override fun formatRemainingTime(
        remainingSeconds: Double,
        effectiveDurationSeconds: Double,
    ): String = engine.formatRemainingTime(remainingSeconds, effectiveDurationSeconds)

    override fun pickHeroTheme(sessionSeed: Long): FfiHeroColorTheme =
        engine.pickHeroTheme(sessionSeed)

    override fun meshPaletteForSurah(surahId: UShort): FfiSurahMeshPalette =
        engine.meshPaletteForSurah(surahId)

    override fun meshPaletteForKey(key: String): FfiSurahMeshPalette =
        engine.meshPaletteForKey(key)

    override fun adhkarIllustrationForSuperCategory(superId: String): FfiAdhkarIllustrationSet? =
        engine.adhkarIllustrationForSuperCategory(superId)

    override fun clearListeningHistory(): UInt = engine.clearListeningHistory()

    override fun removeListeningHistoryEntry(id: String): Boolean =
        engine.removeListeningHistoryEntry(id)

    override fun recordListeningHistory(entry: FfiListeningHistoryEntry, incrementPlays: Boolean) =
        engine.recordListeningHistory(entry, incrementPlays)

    override fun listListeningHistory(limit: UInt): List<FfiListeningHistoryEntry> =
        engine.listListeningHistory(limit)

    override fun toggleFavoriteReciter(
        reciterId: String,
        rewayatId: String?,
        nowMs: Long,
    ): Boolean = engine.toggleFavoriteReciter(reciterId, rewayatId, nowMs)

    override fun listFavoriteReciters(): List<FfiFavoriteReciter> =
        engine.listFavoriteReciters()

    override fun isLovedRecitation(
        surahNumber: UShort,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
    ): Boolean = engine.isLovedRecitation(surahNumber, reciterId, rewayatId, userRecitationId)

    override fun toggleLovedRecitation(
        surahNumber: UShort,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean = engine.toggleLovedRecitation(
        surahNumber,
        reciterId,
        rewayatId,
        userRecitationId,
        nowMs,
    )

    override fun listFavoriteSurahs(): List<FfiFavoriteSurah> = engine.listFavoriteSurahs()

    override fun listPlaylists(): List<FfiUserPlaylist> = engine.listPlaylists()

    override fun createPlaylist(playlist: FfiUserPlaylist) = engine.createPlaylist(playlist)

    override fun listPlaylistTracks(playlistId: String): List<FfiPlaylistTrack> =
        engine.listPlaylistTracks(playlistId)

    override fun addPlaylistTrackDedup(track: FfiPlaylistTrack, nowMs: Long): Boolean =
        engine.addPlaylistTrackDedup(track, nowMs)

    override fun validatePlaylistName(name: String): String = engine.validatePlaylistName(name)

    override fun pickNextPlaylistColor(existingColors: List<String>): String =
        engine.pickNextPlaylistColor(existingColors)

    override fun listUserUploads(): List<FfiUserUpload> = engine.listUserUploads()

    override fun uploadReciterName(upload: FfiUserUpload, isArabic: Boolean): String {
        val customReciters = engine.listCustomReciters().associateBy { it.id }
        return CollectionNames().uploadReciter(engine, upload, customReciters, isArabic).name
    }

    override fun buildSurahAudioUrl(
        reciterId: String,
        rewayahId: String?,
        surah: UShort,
    ): String = engine.buildSurahAudioUrl(reciterId, rewayahId, surah)

    override fun surahs(): List<FfiSurahMeta> = engine.surahs()

    override fun surah(number: UShort): FfiSurahMeta = engine.surah(number)

    override fun getReciter(id: String): FfiCatalogReciter? = engine.getReciter(id)

    override fun getPreference(key: String): String? = engine.getPreference(key)

    override fun setPreference(key: String, value: String, updatedAtMs: Long) =
        engine.setPreference(key, value, updatedAtMs)

    override fun shareReciterUrl(slug: String): String = ffiShareReciterUrl(slug)

    override fun shareRecitationUrl(
        reciterSlug: String,
        surahNum: UShort,
        rewayahId: String?,
        timestampSec: ULong?,
    ): String = ffiShareRecitationUrl(reciterSlug, surahNum, rewayahId, timestampSec)
}

/** Resolves the process-wide Rust [BayaanEngine] when running inside [BayaanApplication]. */
fun resolveHomeFeedEngine(context: Context): HomeFeedEngine? =
    (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine?.let(::UniFfiHomeFeedEngine)

/**
 * Builds the exact [FfiLocalTimeContext] expected by Rust (`localWeekday` in Gregorian
 * `1 = Sun .. 7 = Sat` matching `Calendar.SUNDAY .. Calendar.SATURDAY`).
 */
fun localTimeContextOf(
    dateTime: LocalDateTime,
    zoneId: ZoneId = ZoneId.systemDefault(),
): FfiLocalTimeContext {
    val zoned = dateTime.atZone(zoneId)
    val weekday = if (dateTime.dayOfWeek == DayOfWeek.SUNDAY) 1 else dateTime.dayOfWeek.value + 1
    return FfiLocalTimeContext(
        nowUnixMs = zoned.toInstant().toEpochMilli(),
        localYmd = "%04d-%02d-%02d".format(
            Locale.US,
            dateTime.year,
            dateTime.monthValue,
            dateTime.dayOfMonth,
        ),
        localHour = dateTime.hour.toUByte(),
        localWeekday = weekday.toUByte(),
        tzOffsetMinutes = zoned.offset.totalSeconds / 60,
    )
}

/**
 * Resolves a Rust-provided Home i18n key (`"home:home.continueListening"`, `"common:terms.adhkar"`,
 * or bare `"browseAllHero.titles.fullCollection"` inside `"home"`) via [BayaanStrings].
 */
internal fun resolveHomeI18nKey(
    rawKey: String,
    strings: BayaanStrings,
    fallback: String,
): String {
    val normalized = if (rawKey.contains(':')) rawKey else "home:$rawKey"
    return strings.get(normalized, fallback = fallback)
}

/**
 * Localizes the Rust-computed `formatRemainingTime` label (`"12m"`, `"1h"`, `"45s"`, `"—"`)
 * using verified `home:duration.{seconds,minutes,hours}` keys and Rust localized digits.
 */
internal fun localizeRemainingTime(
    rustFormatted: String,
    strings: BayaanStrings,
): String {
    if (rustFormatted.length < 2) return rustFormatted
    val unit = rustFormatted.last()
    val numeric = rustFormatted.dropLast(1).toLongOrNull() ?: return rustFormatted
    val key = when (unit) {
        's' -> "home:duration.seconds"
        'm' -> "home:duration.minutes"
        'h' -> "home:duration.hours"
        else -> return rustFormatted
    }
    return strings.format(
        key = key,
        params = mapOf("value" to strings.formatNumber(numeric)),
        fallback = rustFormatted,
    )
}
