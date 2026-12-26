package com.bayaan.nativeapp.ui.search

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * A recent ayah's reference in the numbering of the mushaf's [rewayah] (`hitLabel`,
 * `components/mushaf/mushafSearchVerses.ts:149-172`). [unitAyah] is its verse number there; without
 * one the stored Hafs number is shown and said to be Hafs.
 */
internal fun recentVerseLabel(
    verseKey: VerseKey,
    surah: SurahMeta?,
    rewayah: RewayahId,
    unitAyah: Int?,
    strings: BayaanStrings,
): String {
    if (rewayah == RewayahId.HAFS) return formatLocalizedVerseLabel(verseKey, surah, strings)
    val shown = if (unitAyah != null) rewayah else RewayahId.HAFS
    val reference = formatLocalizedVerseLabel(
        VerseKey(verseKey.surah, unitAyah ?: verseKey.ayah),
        surah,
        strings,
    )
    val name = strings.get("content:rewayah.short.${shown.canonicalSlug}", fallback = shown.shortLabel)
    return "$reference · $name"
}

/** The verse number of the unit holding [wordId], or null for a word no verse holds. */
internal fun unitAyahForWord(wordId: Long, units: List<FfiVerseUnit>): Int? =
    units.firstOrNull { wordId >= it.firstWordId.toLong() && wordId <= it.lastWordId.toLong() }
        ?.ayah
        ?.toInt()

/**
 * The [rewayah] verse number of each recent ayah, by target id: the verse holding its first matched
 * word (`firstHitSlot`). An ayah that cannot be resolved is left out.
 */
internal suspend fun loadRecentUnitAyahs(
    recents: List<SearchRecentItem>,
    rewayah: RewayahId,
    engine: BayaanEngine,
    repository: BayaanRepository,
): Map<String, Int> = withContext(Dispatchers.IO) {
    if (rewayah == RewayahId.HAFS) return@withContext emptyMap()
    val verses = recents
        .filter { it.kind == SearchRecentKind.VERSE }
        .mapNotNull { recent -> VerseKey.parse(recent.targetId)?.let { it to recent } }
    val result = HashMap<String, Int>()
    verses.groupBy { (key, _) -> key.surah }.forEach { (surah, inSurah) ->
        val units = orNull { repository.rewayahVerseUnitsForSurah(rewayah, surah) } ?: return@forEach
        inSurah.forEach { (key, recent) ->
            val slot = recent.positions.minOrNull() ?: 1
            // Every rewayah's text keeps the Hafs word ids, so the Hafs word finds the unit.
            val word = orNull {
                engine.mushafVerseWords(
                    script = FfiMushafScript.MADANI1421,
                    rewayah = FfiRewayahId.HAFS,
                    verseKey = FfiVerseKey(surah = key.surah.toUShort(), ayah = key.ayah.toUShort()),
                ).firstOrNull { it.position.toInt() == slot && !it.isAyahEnd }
            }
            val ayah = word?.let { unitAyahForWord(it.id.toLong(), units) }
            if (ayah != null) result[recent.targetId] = ayah
        }
    }
    result
}

private inline fun <T> orNull(block: () -> T): T? = try {
    block()
} catch (cancelled: CancellationException) {
    throw cancelled
} catch (_: Exception) {
    null
}
