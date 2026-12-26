package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.search.localizedSurahName
import com.bayaan.nativeapp.ui.study.hafsVerseRef
import com.bayaan.nativeapp.ui.study.localizeDigits

/** Where a verse found in the reader's search, its history or its bookmark chips leads. */
@Immutable
data class MushafVerseTarget(
    /** Hafs verse to open: the one holding the verse's first word, or a search hit's own verse. */
    val verseKey: VerseKey,
    /** The rewayah to read it in. Differs from the one on screen for a bookmark saved in another. */
    val rewayah: RewayahId = RewayahId.HAFS,
    /** The verse of [rewayah] it is. Null in Hafs, or when no verse of [rewayah] can be named. */
    val unit: FfiVerseUnit? = null,
    /** Words of [verseKey] a text search matched. Empty: the whole verse. */
    val flashPositions: Set<Int> = emptySet(),
)

/** A stored Hafs location: `"S:A"`, or `"S:A:W"` for a verse that starts inside a Hafs verse. */
internal data class HafsAnchor(val surah: Int, val ayah: Int, val word: Int = 1) {
    val verseKey: VerseKey get() = VerseKey(surah, ayah)

    companion object {
        fun parse(key: String): HafsAnchor? {
            val parts = key.trim().split(':').map { it.toIntOrNull() ?: return null }
            if (parts.size !in 2..3 || parts[0] !in 1..TOTAL_SURAHS || parts.drop(1).any { it < 1 }) return null
            return HafsAnchor(parts[0], parts[1], parts.getOrElse(2) { 1 })
        }
    }
}

/** The verse holding a word, or null for the Fatihah basmala the Madani and Basri counts leave unnumbered. */
private fun List<FfiVerseUnit>.unitAt(location: HafsAnchor): FfiVerseUnit? = lastOrNull { unit ->
    val start = HafsAnchor.parse(unit.anchorKey) ?: return@lastOrNull false
    compareValuesBy(start, location, HafsAnchor::ayah, HafsAnchor::word) <= 0
}

private fun unitTarget(rewayah: RewayahId, unit: FfiVerseUnit): MushafVerseTarget? =
    HafsAnchor.parse(unit.anchorKey)?.let { MushafVerseTarget(it.verseKey, rewayah, unit) }

/**
 * Verse [ayah] of [surah] as typed: in the numbering of [rewayah], whose verses are [units]. Null when it
 * has no such verse or its verses did not load, never a Hafs verse under its number.
 */
internal fun typedVerseTarget(
    surah: SurahMeta,
    ayah: Int,
    rewayah: RewayahId,
    units: List<FfiVerseUnit>,
): MushafVerseTarget? {
    if (rewayah == RewayahId.HAFS) {
        return if (ayah in 1..surah.versesCount) MushafVerseTarget(VerseKey(surah.id, ayah)) else null
    }
    return units.firstOrNull { it.ayah.toInt() == ayah }?.let { unitTarget(rewayah, it) }
}

/** The verse of [rewayah] at a stored location, or the first after it for the unnumbered basmala. */
internal fun storedVerseTarget(
    anchor: HafsAnchor,
    rewayah: RewayahId,
    units: List<FfiVerseUnit>,
): MushafVerseTarget {
    val unit = if (rewayah == RewayahId.HAFS) null else units.unitAt(anchor) ?: units.firstOrNull()
    return unit?.let { unitTarget(rewayah, it) } ?: MushafVerseTarget(anchor.verseKey, rewayah)
}

/** The verse of [rewayah] holding the first matched word of a text hit. It opens at that word. */
internal fun hitVerseTarget(
    verseKey: VerseKey,
    positions: Set<Int>,
    rewayah: RewayahId,
    units: List<FfiVerseUnit>,
): MushafVerseTarget {
    val firstWord = HafsAnchor(verseKey.surah, verseKey.ayah, positions.minOrNull() ?: 1)
    val unit = if (rewayah == RewayahId.HAFS) null else units.unitAt(firstWord)
    return MushafVerseTarget(verseKey, rewayah, unit, positions)
}

internal fun BayaanStrings.rewayahShortName(rewayah: RewayahId): String =
    get("content:rewayah.short.${rewayah.canonicalSlug}", fallback = rewayah.shortLabel)

private fun BayaanStrings.surahName(surahId: Int, surah: SurahMeta?): String =
    surah?.let { localizedSurahName(it, isRtl) }
        ?: format("common:labels.surahNumber", mapOf("number" to formatNumber(surahId)), "Surah $surahId")

/**
 * "Al-Baqarah 2:255", "Al-Baqarah 2:254 · Warsh", or "Al-Baqarah 2:255 · Hafs" when the verse has no
 * number in the rewayah on screen.
 */
internal fun verseTargetLabel(target: MushafVerseTarget, surah: SurahMeta?, strings: BayaanStrings): String {
    val number = target.unit?.key ?: target.verseKey.asKeyString()
    val label = "${strings.surahName(target.verseKey.surah, surah)} ${strings.localizeDigits(number)}"
    if (target.rewayah == RewayahId.HAFS) return label
    val numbering = if (target.unit != null) target.rewayah else RewayahId.HAFS
    return "$label · ${strings.rewayahShortName(numbering)}"
}

/** A bookmark as the search shows it: its stored location and the rewayah it was saved in (null: unknown). */
internal data class MushafSavedVerse(
    val id: String,
    val anchor: HafsAnchor,
    val rewayah: RewayahId?,
)

/** A bookmark's own verse in the rewayah it was saved in, naming that rewayah when another is on screen. */
internal fun savedVerseLabel(
    saved: MushafSavedVerse,
    units: List<FfiVerseUnit>,
    shown: RewayahId,
    surah: SurahMeta?,
    strings: BayaanStrings,
): String {
    val rewayah = saved.rewayah ?: RewayahId.HAFS
    val hafsNumber = saved.anchor.verseKey.asKeyString()
    val number = when {
        rewayah == RewayahId.HAFS -> hafsNumber
        units.isEmpty() -> null
        else -> units.unitAt(saved.anchor)?.key ?: hafsVerseRef(hafsNumber, rewayah, strings)
    }
    return buildString {
        append(strings.surahName(saved.anchor.surah, surah))
        if (number != null) append(' ').append(strings.localizeDigits(number))
        if (rewayah != shown) append(" · ").append(strings.rewayahShortName(rewayah))
    }
}
