package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.nativeapp.core.model.VerseKey

/** The Hafs verses a row holds: several where the rewayah joins them (Warsh 2:1 holds Hafs 2:1 and 2:2). */
internal fun VerseByVerseDisplayEntry.VerseRow.hafsVerseKeys(): Set<VerseKey> =
    readingVerse.hafsKeys.mapNotNullTo(linkedSetOf(verseKey)) { key ->
        val (surah, ayah) = key.split(':').map { it.toIntOrNull() }.takeIf { it.size >= 2 } ?: return@mapNotNullTo null
        if (surah != null && ayah != null) VerseKey(surah, ayah) else null
    }

/**
 * Whether the row is one of the given verses. [unitKeys] are in the row's own numbering and, when known,
 * decide alone: only they tell the parts of a divided Hafs verse from each other.
 */
internal fun VerseByVerseDisplayEntry.VerseRow.holdsAny(
    verses: Set<VerseKey>,
    unitKeys: Collection<String>,
): Boolean = when {
    readingVerse.isUnnumberedBasmala -> false
    unitKeys.isNotEmpty() -> readingVerse.unitKey in unitKeys
    else -> verses.isNotEmpty() && hafsVerseKeys().any(verses::contains)
}

/** Index of the first row that is [unitKey], or holds [verseKey] when that is not known; null when not on the page. */
internal fun List<VerseByVerseDisplayEntry>.rowIndexOf(verseKey: VerseKey?, unitKey: String? = null): Int? {
    val verses = setOfNotNull(verseKey)
    val unitKeys = listOfNotNull(unitKey)
    return indexOfFirst { it is VerseByVerseDisplayEntry.VerseRow && it.holdsAny(verses, unitKeys) }.takeIf { it >= 0 }
}

/** Index of the header [surah] starts under, or null when it does not start on the page. */
internal fun List<VerseByVerseDisplayEntry>.surahHeaderIndexOf(surah: Int?): Int? =
    indexOfFirst { it is VerseByVerseDisplayEntry.SurahHeader && it.banner.surahNumber.toInt() == surah }
        .takeIf { it >= 0 }
