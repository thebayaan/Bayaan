package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.layout.size
import com.bayaan.nativeapp.i18n.BayaanStrings

internal fun formatSingleVerseRef(strings: BayaanStrings, surah: Int, ayah: Int): String =
    strings.format(
        key = "common:labels.verseKey",
        params = mapOf(
            "surah" to strings.formatNumber(surah),
            "ayah" to strings.formatNumber(ayah),
        ),
        fallback = "${strings.formatNumber(surah)}:${strings.formatNumber(ayah)}",
    )

internal fun formatMultiVerseRef(strings: BayaanStrings, note: SavedVerse): String {
    if (note.savedKeys.size <= 1) {
        return formatSingleVerseRef(strings, note.surahNumber, note.ayahNumber)
    }
    val parsedAyahs = note.savedKeys.mapNotNull { key ->
        val segs = key.split(':')
        val s = segs.getOrNull(0)?.toIntOrNull()
        val a = segs.getOrNull(1)?.toIntOrNull()
        if (s != null && a != null) s to a else null
    }
    if (parsedAyahs.size <= 1) {
        return formatSingleVerseRef(strings, note.surahNumber, note.ayahNumber)
    }
    val first = parsedAyahs.first()
    val last = parsedAyahs.last()
    return if (first.first == last.first) {
        "${strings.formatNumber(first.first)}:${strings.formatNumber(first.second)}–${strings.formatNumber(last.second)}"
    } else {
        "${formatSingleVerseRef(strings, first.first, first.second)}–${formatSingleVerseRef(strings, last.first, last.second)}"
    }
}
