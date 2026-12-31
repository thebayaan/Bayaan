package com.bayaan.nativeapp.ui.player

import android.content.Context
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.ui.theme.BayaanColors
import kotlin.math.roundToInt

/** Pure formatting + presentation helpers shared by MiniPlayer, Full Player and Queue (JVM-testable). */
object PlayerFormat {

    /** `m:ss` / `h:mm:ss` with localized digits. */
    fun clock(millis: Long, numbering: NumberingSystem = NumberingSystem.LATN): String {
        val totalSeconds = millis.coerceAtLeast(0L) / 1000L
        val hours = totalSeconds / 3600L
        val minutes = (totalSeconds % 3600L) / 60L
        val seconds = totalSeconds % 60L
        val raw = if (hours > 0L) {
            "$hours:${minutes.toString().padStart(2, '0')}:${seconds.toString().padStart(2, '0')}"
        } else {
            "$minutes:${seconds.toString().padStart(2, '0')}"
        }
        return numbering.formatText(raw)
    }

    /** Remaining time label `"- m:ss"` matching `develop-ref` `ProgressBar.tsx:70`. */
    fun remaining(positionMs: Long, durationMs: Long, numbering: NumberingSystem = NumberingSystem.LATN): String =
        "- " + clock((durationMs - positionMs).coerceAtLeast(0L), numbering)

    /** Playback rate label e.g. `1x`, `1.25x`, `0.5x` with localized digits and decimal separator. */
    fun speed(rate: Float, numbering: NumberingSystem = NumberingSystem.LATN): String {
        val rounded = (rate * 100f).toInt() / 100f
        val body = when {
            rounded == rounded.toInt().toFloat() -> rounded.toInt().toString()
            (rounded * 10f) == (rounded * 10f).toInt().toFloat() -> "%.1f".format(java.util.Locale.ROOT, rounded)
            else -> "%.2f".format(java.util.Locale.ROOT, rounded)
        }
        val localized = numbering.formatText(body)
        val decimal = if (numbering == NumberingSystem.ARAB) '\u066B' else '.'
        return localized.replace('.', decimal) + "x"
    }

    /** Localized `0%..100%` volume label (`٪` in Arabic/Persian, `%` elsewhere). */
    fun percent(fraction: Float, language: LanguageCode = LanguageCode.EN): String {
        val safe = if (fraction.isNaN()) 0f else fraction.coerceIn(0f, 1f)
        val pct = (safe * 100f).roundToInt()
        val sign = if (language == LanguageCode.AR || language == LanguageCode.FA) "\u066A" else "%"
        return language.numberingSystem.formatDigits(pct) + sign
    }

    fun sourceLabel(source: AudioSourceKind?): String = when (source) {
        AudioSourceKind.MAIN -> "Quran"
        AudioSourceKind.MUSHAF -> "Mushaf Follow-Along"
        AudioSourceKind.ADHKAR -> "Adhkar"
        AudioSourceKind.AMBIENT -> "Ambient"
        null -> "Bayaan"
    }

    /** Fraction `0..1` of [positionMs] within [durationMs]. */
    fun progress(positionMs: Long, durationMs: Long): Float =
        if (durationMs > 0L) (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f) else 0f

    /** Converts a scrubber fraction into an absolute millisecond position. */
    fun positionForFraction(fraction: Float, durationMs: Long): Long =
        (fraction.coerceIn(0f, 1f) * durationMs.coerceAtLeast(0L).toFloat()).toLong()

    fun isActivelyPlaying(status: PlaybackStatus): Boolean =
        status == PlaybackStatus.PLAYING || status == PlaybackStatus.BUFFERING

    /** True while primary recitation is playing, buffering, or actively loading (`stopAmbientSampling` parity). */
    fun isPrimaryPlaybackActive(status: PlaybackStatus): Boolean =
        isActivelyPlaying(status) || status == PlaybackStatus.LOADING

    fun isLoading(status: PlaybackStatus): Boolean =
        status == PlaybackStatus.LOADING || status == PlaybackStatus.BUFFERING

    /** Production repeat toggle order: none → queue → track → none. */
    fun nextRepeatMode(current: RepeatMode): RepeatMode = when (current) {
        RepeatMode.OFF -> RepeatMode.ALL
        RepeatMode.ALL -> RepeatMode.ONE
        RepeatMode.ONE -> RepeatMode.OFF
        RepeatMode.AYAH_RANGE -> RepeatMode.OFF
    }

    /**
     * Whether a Loved entry is the playing recitation (`isSameLovedRecitation`). An upload is matched only by
     * its own id. A catalogue recitation also matches an old entry saved without a rewayah.
     */
    fun matchesFavoriteSurah(
        favSurahNumber: Int,
        favReciterId: String?,
        favRewayatId: String?,
        surahId: Int,
        reciterId: String?,
        rewayatId: String?,
        favUserRecitationId: String? = null,
        uploadId: String? = null,
    ): Boolean = when {
        uploadId != null -> favUserRecitationId == uploadId
        !favUserRecitationId.isNullOrBlank() -> false
        favSurahNumber != surahId || favReciterId.orEmpty() != reciterId.orEmpty() -> false
        else -> favRewayatId.isNullOrEmpty() || favRewayatId == rewayatId
    }

    /** Whether the player shows the verses of [track]; they may still have no timings. */
    fun showsVerses(track: AudioTrack?, source: AudioSourceKind?): Boolean =
        track?.surah != null && source != AudioSourceKind.ADHKAR
}

// @ai-start
/** The accent of the tablet player's active controls and of the player's notices. */
internal fun BayaanColors.playerActiveAccent(): Color = primary

/** How an active control of the player is drawn: its glyph and the fill behind it. */
internal data class ActiveTint(val glyph: Color, val fill: Color)

/** The phone's controls stay in the text colour (`ControlButtons/index.tsx`). */
internal fun BayaanColors.phoneActiveTint() = ActiveTint(glyph = text, fill = text(0.08f))

/** The iPad player's tools take the accent (`useToolColors` in `tablet/PlayerParts.tsx`). */
internal fun BayaanColors.tabletActiveTint() = ActiveTint(glyph = primary, fill = primary.copy(alpha = 0.12f))
// @ai-end

/** Resolves the process-wide Rust [BayaanEngine] handle safely (returns `null` in previews/unit tests). */
internal fun resolveBayaanEngine(context: Context): BayaanEngine? =
    runCatching { (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine }.getOrNull()

/** Formats latin-digit text with the [NumberingSystem]'s digits via Rust `bayaan-i18n`. */
fun NumberingSystem.formatText(raw: String): String =
    RustQuranMetadata.formatText(this, raw)

/** Formats an integer with the [NumberingSystem]'s digits via Rust `bayaan-i18n`. */
fun NumberingSystem.formatDigits(value: Int): String =
    RustQuranMetadata.formatDigits(this, value)
