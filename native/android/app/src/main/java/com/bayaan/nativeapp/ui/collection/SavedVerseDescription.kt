package com.bayaan.nativeapp.ui.collection

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings

/**
 * A saved bookmark, highlight or note. The stored numbers are Hafs anchors; the display numbers are
 * those of the rewayah it was saved in, and are 0 when the stored ones are to be shown.
 */
interface SavedVerse {
    val surahNumber: Int
    val ayahNumber: Int
    val savedKeys: List<String>
    val displaySurah: Int
    val displayAyah: Int
    val displayEndSurah: Int
    val displayEndAyah: Int
    val isHafsReference: Boolean
}

/** Hafs location of a stored verse key: `S:A` ([word] null) or `S:A:W`. */
internal data class SavedAnchor(val surah: Int, val ayah: Int, val word: Int?) {
    val hafsKey: String get() = "$surah:$ayah"
}

private val SAVED_ANCHOR_REGEX = Regex("(\\d{1,3}):(\\d{1,3})(?::(\\d{1,3}))?")

internal fun parseSavedAnchor(key: String): SavedAnchor? {
    val (surah, ayah, word) = SAVED_ANCHOR_REGEX.matchEntire(key)?.destructured ?: return null
    val anchor = SavedAnchor(surah.toInt(), ayah.toInt(), word.toIntOrNull())
    return anchor.takeIf { it.surah in 1..114 && it.ayah >= 1 && (it.word == null || it.word >= 1) }
}

private const val VERSE_KEYS_TAG = "verse_keys:"

/** Every verse key of a note. Notes made in the Mushaf name their range only in a `verse_keys:` tag. */
internal fun savedNoteKeys(verseKeys: List<String>, tags: List<String>, verseKey: String): List<String> =
    verseKeys.ifEmpty {
        tags.firstOrNull { it.startsWith(VERSE_KEYS_TAG) }
            ?.removePrefix(VERSE_KEYS_TAG)
            ?.split(',')
            ?.map { it.trim() }
            ?.filter { parseSavedAnchor(it) != null }
            .orEmpty()
            .ifEmpty { listOf(verseKey) }
    }

/** Numbers and text of a saved row. See [SavedVerse] for the numbers. */
internal data class SavedVerseDescription(
    val text: String,
    val displaySurah: Int = 0,
    val displayAyah: Int = 0,
    val displayEndSurah: Int = 0,
    val displayEndAyah: Int = 0,
    val isHafsReference: Boolean = false,
)

/**
 * Reads saved rows in their own rewayah: `BayaanEngine.describeSavedVerse` names the verses and gives
 * their text (`unitAnnotations.ts:describeSavedVerse`).
 */
internal class SavedVerseReader(
    private val engine: BayaanEngine,
    private val hafsVerseText: (FfiRewayahId, surah: Int, ayah: Int) -> String,
    private val sanitize: (String) -> String,
) {
    fun describe(rewayah: FfiRewayahId, keys: List<String>, surah: Int, ayah: Int): SavedVerseDescription {
        if (rewayah == FfiRewayahId.HAFS) {
            return SavedVerseDescription(text = textOfHafsVerses(rewayah, keys, surah, ayah))
        }
        val saved = runCatching { engine.describeSavedVerse(rewayah, keys) }
            .onFailure { Log.w("SavedVerseReader", "Describing $keys in $rewayah failed", it) }
            .getOrNull()
        val first = saved?.unitKeys?.firstOrNull()?.let(::parseSavedAnchor)
        val last = saved?.unitKeys?.lastOrNull()?.let(::parseSavedAnchor)
        if (first == null || last == null) {
            return SavedVerseDescription(
                text = textOfHafsVerses(rewayah, keys, surah, ayah),
                isHafsReference = true,
            )
        }
        return SavedVerseDescription(
            // Each verse comes with its own marker, which the cards do not draw.
            text = sanitize(saved.text).ifBlank { textOfHafsVerses(rewayah, keys, surah, ayah) },
            displaySurah = first.surah,
            displayAyah = first.ayah,
            displayEndSurah = last.surah,
            displayEndAyah = last.ayah,
        )
    }

    private fun textOfHafsVerses(rewayah: FfiRewayahId, keys: List<String>, surah: Int, ayah: Int): String =
        keys.mapNotNull(::parseSavedAnchor)
            .distinctBy { it.hafsKey }
            .map { hafsVerseText(rewayah, it.surah, it.ayah) }
            .filter { it.isNotBlank() }
            .joinToString(" ")
            .ifBlank { hafsVerseText(rewayah, surah, ayah) }
}

/** Reference of a saved row: the numbers of its own rewayah, or the Hafs ones, marked when they stand in for them. */
internal fun formatSavedVerseRef(strings: BayaanStrings, saved: SavedVerse): String {
    if (saved.displayAyah > 0) {
        return formatVerseRangeRef(
            strings,
            first = saved.displaySurah to saved.displayAyah,
            last = saved.displayEndSurah to saved.displayEndAyah,
        )
    }
    if (!saved.isHafsReference) return formatMultiVerseRef(strings, saved)
    val anchors = saved.savedKeys.mapNotNull(::parseSavedAnchor).map { it.surah to it.ayah }
    val stored = saved.surahNumber to saved.ayahNumber
    // "Hafs" is not translated in the React Native app either (`formatHafsReference`).
    return "Hafs " + formatVerseRangeRef(strings, anchors.firstOrNull() ?: stored, anchors.lastOrNull() ?: stored)
}

private fun formatVerseRangeRef(strings: BayaanStrings, first: Pair<Int, Int>, last: Pair<Int, Int>): String {
    val start = formatSingleVerseRef(strings, first.first, first.second)
    return when {
        last == first || last.second <= 0 -> start
        last.first == first.first ->
            "${strings.formatNumber(first.first)}:${strings.formatNumber(first.second)}–${strings.formatNumber(last.second)}"
        else -> "$start–${formatSingleVerseRef(strings, last.first, last.second)}"
    }
}
