package com.bayaan.nativeapp.ui.surahs

import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import java.util.Locale

/** Locale-appropriate Surah display name (`nameArabic` in Arabic RTL, Latin `name` otherwise). */
fun surahDisplayName(surah: SurahMeta, isRtl: Boolean): String =
    if (isRtl) surah.nameArabic else surah.name

/** English meaning on LTR locales; `null` in Arabic so rows display localized ayah count. */
fun surahMeaningOrNull(surah: SurahMeta, isRtl: Boolean): String? =
    if (isRtl) null else surah.translatedNameEnglish.takeIf { it.isNotBlank() }

/**
 * Formats Juz header labels strictly via verified i18n keys + Rust localized digits (`B-01`,
 * `A5A-V06`, `A5B-V08`):
 * - Juz 30 -> `"JUZ 'AMMA"` (LTR) / `"جزء عمّ"` (AR)
 * - Juz 1..29 -> `"JUZ 1"` (LTR uppercase) / `"الجزء ١"` (AR Eastern Arabic-Indic digits)
 */
fun formatLocalizedJuzHeader(juzNum: Int, strings: BayaanStrings): String {
    val raw = if (juzNum == 30) {
        strings.get("home:juz.amma")
    } else {
        strings.format(
            key = "common:labels.juzNumber",
            params = mapOf("number" to strings.formatNumber(juzNum)),
        )
    }
    return if (strings.isRtl) raw else raw.uppercase(Locale.getDefault())
}

/** Formats seconds using verified `collection:systemPlaylist.duration*` i18n keys + Rust digits. */
fun formatPlaylistEstimatedDuration(
    estimatedDurationSecs: Long,
    strings: BayaanStrings,
): String? {
    if (estimatedDurationSecs <= 0L) return null
    val totalMinutes = (estimatedDurationSecs / 60L).coerceAtLeast(1L)
    val hours = totalMinutes / 60L
    val minutes = totalMinutes % 60L
    return when {
        hours > 0L && minutes > 0L -> strings.format(
            key = "collection:systemPlaylist.durationHoursMinutes",
            params = mapOf(
                "hours" to strings.formatNumber(hours),
                "minutes" to strings.formatNumber(minutes),
            ),
        )
        hours > 0L -> strings.format(
            key = "collection:systemPlaylist.durationHours",
            params = mapOf("hours" to strings.formatNumber(hours)),
        )
        else -> strings.format(
            key = "collection:systemPlaylist.durationMinutes",
            params = mapOf("minutes" to strings.formatNumber(minutes)),
        )
    }
}
