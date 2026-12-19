package com.bayaan.nativeapp.ui.player

import android.content.Context
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.PrimaryAccent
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

    /** Sleep timer badge text (`mm:ss` remaining with localized digits, or `End` for end-of-surah). */
    fun sleepBadge(
        remainingMs: Long,
        stopAtEndOfSurah: Boolean,
        isActive: Boolean,
        numbering: NumberingSystem = NumberingSystem.LATN,
    ): String? = when {
        !isActive -> null
        stopAtEndOfSurah -> "End"
        else -> clock(remainingMs, numbering)
    }

    /**
     * Strict 1:1 Rust `UserDb::is_favorite_surah` key match on
     * `(surah_number, reciter_id.unwrap_or(""), rewayat_id.unwrap_or(""))` (`R2-MINOR-1`).
     */
    fun matchesFavoriteSurah(
        favSurahNumber: Int,
        favReciterId: String?,
        favRewayatId: String?,
        surahId: Int,
        reciterId: String?,
        rewayatId: String?,
    ): Boolean = favSurahNumber == surahId &&
        favReciterId.orEmpty() == reciterId.orEmpty() &&
        favRewayatId.orEmpty() == rewayatId.orEmpty()

    /** True when the track in [state] should show the follow-along (Quran) view. */
    fun canFollowAlong(state: PlayerUiState): Boolean {
        val track = state.currentTrack ?: return false
        return track.surah != null && state.activeSource != AudioSourceKind.ADHKAR
    }
}

/** Canonical `origin/develop` default primary accent: Blue `#2196F3` (`store/themeStore.ts:71`). */
internal val PlayerDefaultBlueAccent: Color = PrimaryAccent.Blue.color

/**
 * Active player accent color: guarantees default Blue (`#2196F3`) whenever the app is on its
 * default accent, while respecting any explicit non-default user accent choice.
 */
internal fun BayaanColors.playerActiveAccent(): Color =
    if (accentChoice == PrimaryAccent.Default && PrimaryAccent.Default != PrimaryAccent.Blue) {
        PlayerDefaultBlueAccent
    } else {
        primary
    }

/** Resolves the process-wide Rust [BayaanEngine] handle safely (returns `null` in previews/unit tests). */
internal fun resolveBayaanEngine(context: Context): BayaanEngine? =
    runCatching { (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine }.getOrNull()

/** Formats latin-digit text with the [NumberingSystem]'s digits via Rust `bayaan-i18n`. */
fun NumberingSystem.formatText(raw: String): String =
    RustQuranMetadata.formatText(this, raw)

/** Formats an integer with the [NumberingSystem]'s digits via Rust `bayaan-i18n`. */
fun NumberingSystem.formatDigits(value: Int): String =
    RustQuranMetadata.formatDigits(this, value)
